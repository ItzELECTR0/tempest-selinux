#pragma once
#include "core.h"
#include <QObject>
#include <QProcess>
#include <QVariantMap>

class Bridge : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap snapshot READ snapshot NOTIFY updated)
    Q_PROPERTY(QString releaseIdentity READ releaseIdentity CONSTANT)
    Q_PROPERTY(QString verification READ verification NOTIFY updated)
    Q_PROPERTY(QString login READ login CONSTANT)
    Q_PROPERTY(QVariantMap profile READ profile NOTIFY updated)
    Q_PROPERTY(QVariantMap session READ session NOTIFY updated)
    Q_PROPERTY(QString mode READ mode NOTIFY modeChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY updated)
    Q_PROPERTY(bool watching READ watching NOTIFY updated)
    Q_PROPERTY(QString watchReport READ watchReport NOTIFY updated)
    Q_PROPERTY(QString report READ report NOTIFY updated)
    Q_PROPERTY(QString command READ command NOTIFY updated)
    Q_PROPERTY(bool failed READ failed NOTIFY updated)
    Q_PROPERTY(bool ready READ ready NOTIFY updated)
    Q_PROPERTY(bool privileged READ privileged NOTIFY updated)
public:
    Bridge();
    QVariantMap snapshot() const { return data; }
    QString releaseIdentity() const;
    QString verification() const { return verificationState; }
    QString login() const { return account; }
    QVariantMap profile() const { return mapping; }
    QVariantMap session() const { return checks; }
    QString mode() const { return activeMode; }
    Q_INVOKABLE void pollMode();
    bool busy() const { return editor.pending; }
    bool watching() const { return watcher.state() != QProcess::NotRunning; }
    bool failed() const { return failure; }
    bool ready() const { return valid; }
    bool privileged() const { return editor.admin; }
    QString watchReport() const { return watcherLog; }
    QString report() const { return output; }
    QString command() const;
    Q_INVOKABLE void request(QString action, QString name, QString choice, bool option, bool preview);
    Q_INVOKABLE void approve();
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void stopWatcher();
signals:
    void updated();
    void modeChanged();
    void review(QString action, QString summary);
    void result(QString action, bool success);
private:
    QString activeMode, account, verificationState;
    bool verifiedRelease() const;
    QVariantMap mapping, checks;
    bool loadTool(const QJsonObject &doc, bool success);
    bool profileRequest() const;
    bool loadProfile(const QJsonObject &doc);
    void updateDisplayedMode(const QString &mode);
    Editor editor{};
    QProcess process, watcher;
    QByteArray response, diagnostic;
    QVariantMap data, selected;
    QString current, output, watcherLog;
    bool stopping = false;
    bool valid = false, failure = false, overflow = false, awaiting = false;
    QStringList arguments() const;
    void start(bool approved);
    void read();
    void done(int code, QProcess::ExitStatus status);
    void reject(const QString &reason);
    bool load();
};
