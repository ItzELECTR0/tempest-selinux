#include "bridge.h"
#include "themesource.h"
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QQuickItem>
#include <QTemporaryDir>
#include <QTest>

extern "C" int security_getenforce() { return 1; }

class UiTest : public QObject {
    Q_OBJECT
    static QQuickItem *findItem(QQuickItem *root, const QString &name) {
        if (root->objectName() == name) return root;
        for (auto child : root->childItems())
            if (auto match = findItem(child, name)) return match;
        return nullptr;
    }
private slots:
    void tools() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        qputenv("TEST_MODE", "success");
        qputenv("TEST_WATCH", dir.filePath("watch").toUtf8());
        QQuickStyle::setStyle("Basic");
        ThemeSource appearance(dir.path());
        Bridge bridge;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("backend", &bridge);
        engine.rootContext()->setContextProperty("Appearance", &appearance);
        engine.load(QUrl("qrc:/ui/App.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QTRY_COMPARE(bridge.verification(), "verified");
        auto badge = findItem(window->contentItem(), "releaseBadge");
        QVERIFY(badge && badge->isVisible());
        QCOMPARE(badge->property("text").toString(), "Release files verified");
        window->setProperty("page", 4);
        auto login = window->findChild<QObject *>("loginPage");
        QVERIFY(login && !login->property("loaded").toBool());
        bridge.request("inspect", {}, {}, false, false);
        QTRY_VERIFY(login->property("loaded").toBool());
        auto click = [window](const char *name) {
            auto item = findItem(window->contentItem(), name);
            QVERIFY2(item && item->isEnabled() && item->isVisible(), name);
            QVERIFY(QMetaObject::invokeMethod(item, "click"));
        };
        click("unconfinedChoice");
        click("permanentMode");
        click("saveProfile");
        QVERIFY(bridge.privileged() && bridge.command().contains("--permanent"));
        click("approveChange");
        QTRY_VERIFY(!bridge.busy());
        QVERIFY(!bridge.failed());
        QVERIFY(login->property("message").toString().contains("permanently"));
        window->resize(900, 620);
        window->setProperty("page", 2);
        QTRY_VERIFY(!bridge.session().isEmpty());
        QVERIFY(!bridge.privileged() && bridge.failed());
        QCOMPARE(bridge.session()["manager"].toString(), "WrongManagerContext");
        window->setProperty("page", 3);
        QTRY_COMPARE(bridge.watchService()["active"].toString(), "inactive");
        auto change = [&](const char *name, const QString &state, const QString &startup) {
            click(name);
            QVERIFY(!bridge.privileged());
            click("approveChange");
            QTRY_VERIFY(!bridge.busy());
            QVERIFY(!bridge.failed());
            QCOMPARE(bridge.watchService()["active"].toString(), state);
            QCOMPARE(bridge.watchService()["startup"].toString(), startup);
        };
        change("toggleWatch", "active", "disabled");
        change("toggleWatchLogin", "active", "enabled");
        change("toggleWatch", "inactive", "enabled");
        change("toggleWatchLogin", "inactive", "disabled");
        click("checkTool");
        QTRY_VERIFY(!bridge.busy());
        QVERIFY(!bridge.privileged() && bridge.report().contains("42") && bridge.report().contains("3"));
        QFile state(dir.filePath("watch"));
        QVERIFY(state.open(QIODevice::WriteOnly));
        state.write("active enabled\n");
        state.close();
        click("refreshWatch");
        QTRY_COMPARE(bridge.watchService()["active"].toString(), "active");
        QCOMPARE(bridge.watchService()["startup"].toString(), "enabled");
        window->setProperty("page", 5);
        QVERIFY(!findItem(window->contentItem(), "toggleWatch")->isVisible());
        click("checkTool");
        QTRY_VERIFY(!bridge.busy());
        QVERIFY(bridge.privileged() && bridge.report().contains("Preview complete"));
        bridge.request("sync", {}, {}, false, false);
        click("approveChange");
        QTRY_VERIFY(!bridge.busy());
        QVERIFY(bridge.failed() && bridge.report().contains("login trial"));
    }
};

QTEST_MAIN(UiTest)
#include "ui_test.moc"
