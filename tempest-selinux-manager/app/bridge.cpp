#include "bridge.h"
#include <QCryptographicHash>
#include <QFile>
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
    connect(&process, &QProcess::readyReadStandardOutput, this, &Bridge::read);
    connect(&process, &QProcess::readyReadStandardError, this, &Bridge::read);
    connect(&process, &QProcess::finished, this, &Bridge::done);
    connect(&process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) reject(process.errorString());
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

QString Bridge::releaseIdentity() const {
#ifdef TEMPEST_RELEASE_ID
    return QString::fromLatin1(TEMPEST_RELEASE_ID);
#else
    return {};
#endif
}

bool Bridge::verifiedRelease() const {
    const auto doc = QJsonDocument::fromJson(response).object();
    if (doc["schema"].toInt() != 1 || doc["state"] != "verified" ||
        doc["identity"].toString() != releaseIdentity()) return false;
    // The running image can differ from the installed manager after an upgrade.
    QFile image("/proc/self/exe");
    QCryptographicHash hash(QCryptographicHash::Sha256);
    return image.open(QIODevice::ReadOnly) && hash.addData(&image) &&
           doc["manager"].toString().toLatin1() == hash.result().toHex();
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
    if (action == "verify") {
        if (releaseIdentity().isEmpty()) return;
        verificationState = "checking";
    }
    current = action;
    selected.clear();
    if (action == "session") checks.clear();
    if ((action == "session" || action == "labels" || action == "watch" || action == "sync") &&
        data.value("tools").toInt() != 1)
        return reject("Update the TEMPEST utilities to use this tool.");
    if (action == "watch") {
        if (data.value("watchService").toInt() != 1)
            return reject("Update the TEMPEST utilities to manage background monitoring.");
        selected = service;
    }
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
    const auto saved = selected.value(action == "watch" ? "startup" : "saved").toString().toUtf8();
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
        if (choice == "start")
            summary = "Start monitoring Steam and Wine for " + account + "? Repairs begin now and continue after you close TEMPEST. Your login setting stays the same.";
        else if (choice == "stop")
            summary = "Stop monitoring Steam and Wine for " + account + " now? Existing repairs and your login setting stay in place.";
        else if (choice == "enable")
            summary = "Start monitoring Steam and Wine whenever " + account + " signs in? This leaves the current session unchanged.";
        else
            summary = "Turn off automatic startup for " + account + "? This leaves the current session unchanged.";
    } else {
        const QString scope = choice == "all" ? "Steam and Wine" : choice == "nvidia" ? "NVIDIA devices" :
                              choice == "steam" ? "Steam" : "Wine";
        summary = "Repair file labels for " + scope + ". These changes persist.";
    }
    emit updated();
    if (action == "labels" && !name.isEmpty())
        summary += "\nOnly check the Wine runner at " + name;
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

void Bridge::start(bool approved) {
    if (!tempest_start(&editor, approved)) return;
    overflow = failure = false;
    response.clear();
    diagnostic.clear();
    output.clear();
    const auto args = arguments();
    if (current == "watch") service.clear();
    emit updated();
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
    service.clear();
    data = next;
    valid = true;
    updateDisplayedMode(data.value("mode").toString());
    return true;
}

void Bridge::reject(const QString &reason) {
    if (current == "verify" || current == "overview") verificationState = "failed";
    if (current == "overview") {
        valid = false;
        data.clear();
        service.clear();
        mapping.clear();
        updateDisplayedMode({});
    }
    tempest_finish(&editor, false);
    failure = true;
    output = reason;
    emit updated();
    emit result(current, false);
}

bool Bridge::loadTool(const QJsonObject &doc, bool success) {
    if (doc.value("schema").toInt() != 1 || doc.contains("failure")) return false;
    if (current == "session") {
        const QStringList profiles{"user", "unconfined", "podman"};
        if (!profiles.contains(doc["profile"].toString())) return false;
        for (auto key : {"manager", "bus", "audio", "graphics", "settings"})
            if (doc.value(key).toString().isEmpty()) return false;
        checks = doc.toVariantMap();
        return true;
    }
    if (current == "sync") {
        if (!success) return false;
        output = editor.review ? "Policy reloaded. Check any temporary settings." :
            "Preview complete. Sync will repair policy labels, install the packaged modules and reload the policy. Nothing has changed.";
        return true;
    }
    const auto checked = doc["checked"].toInteger(-1);
    if (checked < 0) return false;
    if (arguments().at(1) == "nvidia") {
        if (!success) return false;
        output = checked == 0 ? "No NVIDIA devices found." :
            QString("NVIDIA device labels verified (%1).").arg(checked);
        return true;
    }
    const auto fixes = doc["fixes"].toInteger(-1);
    const auto errors = doc["failures"].toInteger(-1);
    if (fixes < 0 || fixes > checked || errors < 0 || (errors == 0) != success) return false;
    output = checked == 0 && !errors ? "No eligible files found. Check the installation or runner folder." :
        QString("Checked %1 items. ").arg(checked) +
        (editor.review ? QString("Repaired %1.").arg(fixes) :
         fixes ? QString("%1 %2 repair.").arg(fixes).arg(fixes == 1 ? "needs" : "need") : QString("No repairs needed."));
    if (errors) output += QString(" Couldn’t process %1 items. Check file access and try again.").arg(errors);
    return true;
}

void Bridge::done(int code, QProcess::ExitStatus status) {
    read();
    if (status != QProcess::NormalExit) return reject("Command interrupted. Refresh before retrying.");
    if (editor.admin && code == 126) return reject("Authorization cancelled. Your draft is unchanged.");
    if (editor.admin && code == 127) return reject("Authorization failed. Check your desktop polkit agent and permissions.");
    if (overflow) return reject("Output exceeds 1 MiB. Verify the result in a terminal.");
    if (current == "verify") {
        if (code != 0 || !verifiedRelease())
            return reject("Could not verify the installed release. Check the packages and restart the manager.");
        verificationState = "verified";
    }
    if (profileRequest()) {
        const auto doc = QJsonDocument::fromJson(response).object();
        if (code != 0 || !loadProfile(doc)) {
            const auto reason = doc.value("failure").toString();
            if (current == "confirm" && (reason == "WrongManagerContext" || reason == "InactiveUnit" || reason == "LoginRequired"))
                return reject("Trial still pending. Sign in with fresh user services and confirm before rollback. A restart may be needed.");
            if (reason == "LoginNotReady" || reason == "NvidiaLabelMismatch")
                return reject("Login checks failed. Check system labels and policy settings before switching.");
            mapping.clear();
            if (reason == "ProfileChanged" || reason == "AccountChanged")
                return reject("Your saved profile or trial changed. Reload it and review again.");
            if (current == "inspect") return reject("Could not read your login settings. Check the installed policy and utilities.");
            return reject("Could not verify the saved profile. Reload it before signing out or trying again.");
        }
    }
    if (current == "watch") {
        const auto doc = QJsonDocument::fromJson(response).object();
        const auto active = doc["active"].toString();
        const auto startup = doc["startup"].toString();
        const QStringList states{"active", "inactive", "failed", "activating", "deactivating", "reloading", "maintenance", "refreshing"};
        const QStringList settings{"enabled", "disabled", "enabled-runtime"};
        if (doc["schema"].toInt() == 1 && doc["unit"] == "tempest-watch.service" &&
            doc["preview"] == false && states.contains(active) && settings.contains(startup))
            service = doc.toVariantMap();
        if (service.isEmpty()) {
            if (doc["failure"] == "WatchUnitUnavailable")
                return reject("The monitoring service is missing or unavailable. Check the installed TEMPEST utilities.");
            return reject("Couldn’t read the monitoring service. Refresh or sign in again to reconnect to user services.");
        }
        if (doc["failure"] == "WatchStateChanged")
            return reject("Monitoring changed elsewhere. Review the current settings and try again.");
        const auto choice = arguments().at(1);
        if (choice == "start" && active == "failed")
            return reject("Monitoring failed to start. Check that the TEMPEST policy is running and your user services are unconfined.");
        if (code != 0 || !doc["failure"].isNull() ||
            (choice == "start" && active != "active") || (choice == "stop" && active != "inactive") ||
            (choice == "enable" && startup != "enabled") || (choice == "disable" && startup != "disabled"))
            return reject("Couldn’t confirm the change. Check the current settings before retrying.");
    }
    if (current == "session" || current == "labels" || current == "sync") {
        const auto doc = QJsonDocument::fromJson(response).object();
        if (!loadTool(doc, code == 0)) {
            const auto reason = doc.value("failure").toString();
            if (reason == "TrialPending") return reject("Finish the login trial before syncing the policy.");
            if (reason == "PolicyHelperUnavailable") return reject("Install the matching TEMPEST policy package before syncing.");
            if (reason == "NvidiaLabelMismatch") return reject("Some NVIDIA labels could not be verified. Repair the device labels and check again.");
            if (reason == "BadRunner" || reason == "InvalidRunnerParent") return reject("Choose an existing Wine runner using its full path.");
            if (current == "sync") return reject(editor.review ?
                "Sync failed. Some changes may already be saved. Check the policy before restarting." :
                "Preview failed. Check that the TEMPEST policy is installed and running.");
            if (current == "session") return reject("Could not verify this desktop profile. Check SELinux status and sign in again.");
            return reject("Could not verify the labels. Check file access and the installed policy.");
        }
        if (code != 0) return reject(output);
    } else if (code != 0) {
        if (current == "overview") return reject("Could not load SELinux status. Check that tempest-selinux-utils provides /usr/bin/setempest and refresh.");
        return reject(QString::fromUtf8(response + diagnostic).trimmed() + "\nCommand failed. Check current state before retrying.");
    }
    if (current == "overview" || current == "saved") {
        if (!load()) return reject("Invalid status data. Check the installed TEMPEST utilities version.");
    }
    QString action = current;
    if (profileRequest() && arguments().contains("--dry-run")) action = "profilePreview";
    if (current == "sync" && editor.review) action = "syncApplied";
    tempest_finish(&editor, true);
    emit updated();
    emit result(action, true);
}
