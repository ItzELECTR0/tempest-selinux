#include "bridge.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>
#include <pwd.h>
#include <unistd.h>
#include <selinux/selinux.h>

#ifndef TEMPEST_CLI
#define TEMPEST_CLI "/usr/bin/setempest"
#define TEMPEST_AUTH "/usr/bin/pkexec"
#endif

Bridge::Bridge() {
    if (const auto *pw = getpwuid(getuid())) account = QString::fromUtf8(pw->pw_name);
    auto env = QProcessEnvironment::systemEnvironment();
    env.insert("TEMPEST_SU", "disabled");
    process.setProcessEnvironment(env);
    watcher.setProcessEnvironment(env);
    connect(&process, &QProcess::readyReadStandardOutput, this, &Bridge::read);
    connect(&process, &QProcess::readyReadStandardError, this, &Bridge::read);
    connect(&process, &QProcess::finished, this, &Bridge::done);
    connect(&process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) reject(process.errorString());
    });
    watcher.setProcessChannelMode(QProcess::MergedChannels);
    connect(&watcher, &QProcess::readyReadStandardOutput, this, [this] {
        watcherLog = (watcherLog + QString::fromUtf8(watcher.readAllStandardOutput())).right(2048);
        emit updated();
    });
    connect(&watcher, &QProcess::stateChanged, this, &Bridge::updated);
    connect(&watcher, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            watcherLog = watcher.errorString();
            emit updated();
        }
    });
    connect(&watcher, &QProcess::finished, this, [this] {
        watcherLog += stopping ? "Watcher stopped." : "Watcher exited unexpectedly.";
        emit updated();
    });
}

QStringList Bridge::arguments() const {
    QStringList args;
    for (unsigned i = 0; i < editor.count; ++i) args << QString::fromUtf8(editor.args[i]);
    return args;
}

QString Bridge::command() const {
    return "setempest " + arguments().join(' ');
}

bool Bridge::profileRequest() const {
    return current == "inspect" || current == "set" || current == "permanent" ||
           current == "confirm" || current == "rollback";
}

static QString describe(const QVariant &value) {
    if (value.isNull()) return "Inherited from the system";
    const auto row = value.toMap();
    return row.value("user").toString() + "  " + row.value("range").toString();
}

static QVariantMap targetMapping(const QString &choice) {
    return {{"user", choice == "user" ? "user_u" : "unconfined_u"},
            {"range", choice == "user" ? "s0" : "s0-s0:c0.c1023"}};
}

bool Bridge::loadProfile(const QJsonObject &doc) {
    const auto validRow = [](const QJsonValue &item) {
        return item.isNull() || (!item["user"].toString().isEmpty() && !item["range"].toString().isEmpty());
    };
    const QStringList states{"none", "other", "user", "unconfined", "podman"};
    const auto token = doc["expect"].toString();
    if (doc["schema"].toInt() != 1 || doc["store"] != "tempest" ||
        doc["login"].toString() != account || doc["uid"].toInteger(-1) != getuid() ||
        !validRow(doc["mapping"]) || !validRow(doc["previous"]) ||
        !states.contains(doc["pending"].toString()) || token.contains(QChar::Null) ||
        !token.startsWith(QString::number(getuid()) + "|") || token.toUtf8().size() >= 4096) return false;
    const auto next = doc.toVariantMap();
    if (editor.review) {
        const auto row = next.value("mapping");
        const auto pending = next.value("pending").toString();
        if (current == "set" || current == "permanent") {
            const auto choice = arguments().at(3);
            if (row.toMap() != targetMapping(choice) ||
                pending != (current == "set" ? choice : "none")) return false;
        } else if (pending != "none" ||
                   row != mapping.value(current == "rollback" ? "previous" : "mapping")) return false;
    }
    mapping = next;
    return true;
}

void Bridge::request(QString action, QString name, QString choice, bool option, bool preview) {
    if (busy() || awaiting) return;
    if (action != "overview" && !valid) return reject("Refresh status with setempest before editing.");
    if (action == "watch" && watching()) return;
    current = action;
    selected.clear();
    if (action == "boolean") {
        for (const auto &row : data.value("booleans").toList()) {
            if (row.toMap().value("name").toString() == name) {
                selected = row.toMap();
                break;
            }
        }
        if (selected.isEmpty()) return reject("Refresh the policy settings.");
    }
    if (profileRequest()) {
        name = account;
        if (data.value("tools").toInt() != 1 || data.value("store") != "tempest" || account.isEmpty())
            return reject("A matching TEMPEST policy and utilities are required.");
        const auto pending = mapping.value("pending").toString();
        if (action != "inspect" && (mapping.isEmpty() || pending == "other" ||
            (action == "set" && pending != "none") ||
            (action == "permanent" && pending != "none" && pending != choice) ||
            ((action == "rollback" || action == "confirm") && pending == "none")))
            return reject("Reload your saved profile before making this change.");
    }
    const auto live = profileRequest() ? mapping.value("expect").toString().toUtf8()
                                       : selected.value("active").toString().toUtf8();
    const auto saved = selected.value("saved").toString().toUtf8();
    if (name.contains(QChar::Null) || choice.contains(QChar::Null) ||
        !tempest_plan(&editor, action.toUtf8(), name.toUtf8(), choice.toUtf8(), live, saved, option, preview))
        return reject("Check the selected value, login name or absolute runner path.");
    if (!editor.review) return start(false);
    awaiting = true;
    QString summary;
    if (action == "boolean") {
        summary = selected["title"].toString() + "\n" + selected["description"].toString()
                  + "\n\nActive     " + live + "  →  " + choice;
        summary += option ? "\nRuntime only. A reload or reboot can reset it."
                          : "\nSaved     " + saved + "  →  " + choice + "\nApplies system-wide and survives reboot.";
    } else if (profileRequest()) {
        const auto before = describe(mapping.value("mapping"));
        const auto previous = describe(mapping.value("previous"));
        summary = "Account   " + account + "   ·   tempest\nSaved   " + before + "\n";
        if (action == "rollback") {
            summary += "Restore   " + previous + "\n\nEnd the trial. Sign in again to use the previous profile.";
        } else if (action == "confirm") {
            summary += "\nKeep the trial profile and stop automatic rollback. Confirm only after testing a fresh login.";
        } else {
            summary += "Next login   " + describe(targetMapping(choice)) + "\n\n";
            summary += action == "permanent"
                ? "Save permanently without automatic rollback. You’ll need administrator access to switch back."
                : "Start a 15-minute trial. Test a fresh login and confirm before the previous profile is restored.";
            summary += " Keep a separate administrator signed in.";
            if (option) summary += "\nSystem label repairs persist after rollback.";
        }
    } else if (action == "sync") {
        summary = "Repair store labels, import packaged modules and reload TEMPEST. Temporary settings may reset.";
    } else if (action == "watch") {
        summary = "Repair runtime labels now and on updates until stopped or the manager closes.";
    } else {
        summary = "Apply SELinux label repairs for " + choice + ". These changes persist.";
    }
    emit updated();
    emit review(action, summary);
}

void Bridge::cancel() {
    if (!busy()) awaiting = false;
}

void Bridge::approve() {
    if (!awaiting) return;
    awaiting = false;
    start(true);
}

void Bridge::stopWatcher() {
    if (watching()) {
        stopping = true;
        watcher.terminate();
    }
}

void Bridge::start(bool approved) {
    if (!tempest_start(&editor, approved)) return;
    overflow = failure = false;
    response.clear();
    diagnostic.clear();
    output.clear();
    const auto args = arguments();
    emit updated();
    if (current == "watch") {
        watcherLog.clear();
        stopping = false;
        watcher.start(TEMPEST_CLI, args);
        tempest_finish(&editor, true);
        emit updated();
        return;
    }
    if (editor.admin) {
        process.start(TEMPEST_AUTH, QStringList{"--disable-internal-agent", TEMPEST_CLI} + args);
    } else {
        process.start(TEMPEST_CLI, args);
    }
    process.closeWriteChannel();
}

void Bridge::read() {
    auto append = [this](QByteArray &dest, const QByteArray &bytes) {
        const auto room = 1024 * 1024 - dest.size();
        if (room < bytes.size()) overflow = true;
        dest.append(bytes.left(room));
    };
    append(response, process.readAllStandardOutput());
    append(diagnostic, process.readAllStandardError());
}

void Bridge::updateDisplayedMode(const QString &mode) {
    if (activeMode == mode) return;
    activeMode = mode;
    emit modeChanged();
}

void Bridge::pollMode() {
    if (!valid || activeMode == "disabled") return;
    const int live = security_getenforce();
    updateDisplayedMode(live == 1 ? "enforcing" : live == 0 ? "permissive" : "unknown");
}

bool Bridge::load() {
    auto next = QJsonDocument::fromJson(response).object().toVariantMap();
    bool saved = current == "saved";
    if (next.value("schema").toInt() != 1 || next.value("booleans").typeId() != QMetaType::QVariantList ||
        next.value("saved").typeId() != QMetaType::Bool || next.value("saved").toBool() != saved ||
        next.value("complete").typeId() != QMetaType::Bool) return false;
    for (auto key : {"mode", "configured", "store", "context"})
        if (next.value(key).toString().isEmpty()) return false;
    QSet<QString> keys;
    const QStringList values{"on", "off", "missing", "unknown", "unreadable"};
    for (const auto &item : next.value("booleans").toList()) {
        const auto row = item.toMap();
        const auto key = row.value("name").toString();
        if (key.contains(QChar::Null) || key.size() > 255) return false;
        if (key.isEmpty() || keys.contains(key) || row.value("title").toString().isEmpty() ||
            !values.contains(row.value("active").toString()) || !values.contains(row.value("saved").toString())) return false;
        keys.insert(key);
    }
    if (saved) next["context"] = data["context"];
    if (next.value("store") != "tempest" || next.value("tools").toInt() != 1) mapping.clear();
    data = next;
    valid = true;
    updateDisplayedMode(data.value("mode").toString());
    return true;
}

void Bridge::reject(const QString &reason) {
    if (current == "overview") {
        valid = false;
        data.clear();
        mapping.clear();
        updateDisplayedMode({});
    }
    tempest_finish(&editor, false);
    failure = true;
    output = reason;
    emit updated();
    emit result(current, false);
}

void Bridge::done(int code, QProcess::ExitStatus status) {
    read();
    if (status != QProcess::NormalExit) return reject("Command interrupted. Refresh before retrying.");
    if (editor.admin && code == 126) return reject("Authorization cancelled. Your draft is unchanged.");
    if (editor.admin && code == 127) return reject("Authorization failed. Check your desktop polkit agent and permissions.");
    if (overflow) return reject("Output exceeds 1 MiB. Verify the result in a terminal.");
    if (profileRequest()) {
        const auto doc = QJsonDocument::fromJson(response).object();
        if (code != 0 || !loadProfile(doc)) {
            const auto reason = doc.value("failure").toString();
            if (current == "confirm" && (reason == "WrongManagerContext" || reason == "InactiveUnit" || reason == "LoginRequired"))
                return reject("Trial still pending. Sign in with fresh user services and confirm before rollback. A restart may be needed.");
            mapping.clear();
            if (reason == "ProfileChanged" || reason == "AccountChanged")
                return reject("Your saved profile or trial changed. Reload it and review again.");
            if (reason == "LoginNotReady" || reason == "NvidiaLabelMismatch")
                return reject("Login checks failed. Check system labels and policy settings before switching.");
            if (current == "inspect") return reject("Could not read your login settings. Check the installed policy and utilities.");
            return reject("Could not verify the saved profile. Reload it before signing out or trying again.");
        }
    }
    if (code != 0) {
        if (current == "overview") return reject("Could not load SELinux status. Check that tempest-selinux-utils provides /usr/bin/setempest and refresh.");
        return reject(QString::fromUtf8(response + diagnostic).trimmed() + "\nCommand failed. Check current state before retrying.");
    }
    if (current == "overview" || current == "saved") {
        if (!load()) return reject("Invalid status data. Check the installed TEMPEST utilities version.");
    } else if (!profileRequest()) {
        output = QString::fromUtf8(response + diagnostic).trimmed();
    }
    const QString action = profileRequest() && arguments().contains("--dry-run") ? "profilePreview" : current == "sync" && editor.review ? "syncApplied" : current;
    tempest_finish(&editor, true);
    emit updated();
    emit result(action, true);
}
