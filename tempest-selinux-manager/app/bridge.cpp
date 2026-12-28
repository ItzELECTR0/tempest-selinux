#include "bridge.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>
#include <selinux/selinux.h>

#ifndef TEMPEST_CLI
#define TEMPEST_CLI "/usr/bin/setempest"
#define TEMPEST_AUTH "/usr/bin/pkexec"
#endif

Bridge::Bridge() {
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
    const auto live = selected.value("active").toString().toUtf8();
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
    } else if (action == "set") {
        summary = "Start a 15-minute trial for " + name + " using the " + choice +
                  " profile. Keep an independent administrator login. Test a new session before confirming.";
        if (option) summary += "\nSystem label repairs survive rollback.";
    } else if (action == "rollback") {
        summary = "Restore the previous mapping for " + name + ". Sign in again to use it.";
    } else if (action == "confirm") {
        summary = "Keep the new mapping for " + name + " and stop automatic recovery. Confirm only after a successful fresh login.";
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
    data = next;
    valid = true;
    updateDisplayedMode(data.value("mode").toString());
    return true;
}

void Bridge::reject(const QString &reason) {
    if (current == "overview") {
        valid = false;
        data.clear();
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
    if (code != 0) {
        if (current == "overview") return reject("Could not load SELinux status. Check that tempest-selinux-utils provides /usr/bin/setempest and refresh.");
        return reject(QString::fromUtf8(response + diagnostic).trimmed() + "\nCommand failed. Check current state before retrying.");
    }
    if (current == "overview" || current == "saved") {
        if (!load()) return reject("Invalid status data. Check the installed TEMPEST utilities version.");
    } else {
        output = QString::fromUtf8(response + diagnostic).trimmed();
    }
    const QString action = current == "sync" && editor.review ? "syncApplied" : current;
    tempest_finish(&editor, true);
    emit updated();
    emit result(action, true);
}
