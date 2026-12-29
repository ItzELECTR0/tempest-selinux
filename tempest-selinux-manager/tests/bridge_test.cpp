#include "bridge.h"
#include <QTest>
#include <QTemporaryDir>
#include <QSignalSpy>
#include <selinux/selinux.h>

static int liveMode = 1;
extern "C" int security_getenforce() { return liveMode; }

class BridgeTest : public QObject {
    Q_OBJECT
private slots:
    void watchService() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto path = dir.filePath("watch");
        qputenv("TEST_WATCH", path.toUtf8());
        qputenv("TEST_MODE", "success");
        auto load = [](Bridge &bridge) {
            bridge.request("overview", {}, {}, false, false);
            QTRY_VERIFY(!bridge.busy());
            bridge.request("watch", {}, "status", false, false);
            QTRY_VERIFY(!bridge.busy());
        };
        {
            Bridge bridge;
            load(bridge);
            QCOMPARE(bridge.watchService()["active"].toString(), "inactive");
            bridge.request("watch", {}, "start", false, false);
            bridge.cancel();
            bridge.approve();
            QVERIFY(!bridge.busy() && !QFile::exists(path));
            bridge.request("watch", {}, "start", false, false);
            bridge.approve();
            QTRY_VERIFY(!bridge.busy());
            QCOMPARE(bridge.watchService()["active"].toString(), "active");
        }
        Bridge next;
        load(next);
        QCOMPARE(next.watchService()["active"].toString(), "active");
        next.request("watch", {}, "enable", false, false);
        QCOMPARE(next.command(), "setempest watch enable --expect active disabled --json");
        QFile state(path);
        QVERIFY(state.open(QIODevice::WriteOnly));
        state.write("inactive disabled\n");
        state.close();
        next.approve();
        QTRY_VERIFY(!next.busy());
        QVERIFY(next.failed() && next.report().contains("changed elsewhere"));
        QCOMPARE(next.watchService()["active"].toString(), "inactive");
        QCOMPARE(next.watchService()["startup"].toString(), "disabled");
        QVERIFY(state.open(QIODevice::WriteOnly));
        state.write("unknown enabled\n");
        state.close();
        next.request("watch", {}, "status", false, false);
        QTRY_VERIFY(!next.busy());
        QVERIFY(next.failed() && next.watchService().isEmpty());

        qputenv("TEST_MODE", "no-watch");
        Bridge older;
        load(older);
        QVERIFY(older.ready() && older.failed() && older.report().contains("Update"));
        older.request("labels", {}, "all", false, true);
        QTRY_VERIFY(!older.busy());
        QVERIFY(!older.failed());
    }

    void malformed() {
        qputenv("TEST_MODE", "malformed");
        Bridge bridge;
        bridge.request("overview", {}, {}, false, false);
        QTRY_VERIFY(!bridge.busy());
        QVERIFY(bridge.failed() && !bridge.ready());
    }

    void disabled() {
        qputenv("TEST_MODE", "disabled");
        Bridge bridge;
        bridge.request("overview", {}, {}, false, false);
        QTRY_VERIFY(!bridge.busy());
        bridge.pollMode();
        QCOMPARE(bridge.mode(), "disabled");
    }

    void liveEnforcement() {
        qputenv("TEST_MODE", "success");
        Bridge bridge;
        bridge.request("overview", {}, {}, false, false);
        QTRY_VERIFY(!bridge.busy());
        QCOMPARE(bridge.mode(), "enforcing");
        bridge.request("saved", {}, {}, false, false);
        QTRY_VERIFY(!bridge.busy());
        QVERIFY(bridge.snapshot()["saved"].toBool());
        bridge.request("boolean", "tempest_user_admin", "on", false, false);
        const auto cmd = bridge.command();
        const auto snapshot = bridge.snapshot();
        QSignalSpy changes(&bridge, &Bridge::modeChanged);
        QSignalSpy updates(&bridge, &Bridge::updated);
        bridge.pollMode();
        QCOMPARE(changes.size(), 0);
        liveMode = 0;
        bridge.pollMode();
        QCOMPARE(bridge.mode(), "permissive");
        bridge.pollMode();
        QCOMPARE(changes.size(), 1);
        liveMode = -1;
        bridge.pollMode();
        QCOMPARE(bridge.mode(), "unknown");
        liveMode = 1;
        bridge.pollMode();
        QCOMPARE(bridge.mode(), "enforcing");
        QCOMPARE(changes.size(), 3);
        QCOMPARE(updates.size(), 0);
        QCOMPARE(bridge.command(), cmd);
        QCOMPARE(bridge.snapshot(), snapshot);
        bridge.cancel();
    }

    void edit_data() {
        QTest::addColumn<QString>("mode");
        QTest::addColumn<QString>("error");
        QTest::newRow("cancel") << "cancel" << "cancelled";
        QTest::newRow("deny") << "deny" << "Authorization failed";
        QTest::newRow("stale") << "stale" << "BooleanChanged";
        QTest::newRow("partial") << "partial" << "BooleanWriteUnverified";
        QTest::newRow("commit") << "success" << "";
    }

    void edit() {
        QFETCH(QString, mode);
        QFETCH(QString, error);
        qputenv("TEST_MODE", mode.toUtf8());
        Bridge bridge;
        QSignalSpy reviews(&bridge, &Bridge::review);
        bridge.request("overview", {}, {}, false, false);
        QVERIFY(bridge.busy());
        bridge.request("sync", {}, {}, false, false);
        QTRY_VERIFY(!bridge.busy());
        QVERIFY(bridge.ready() && reviews.isEmpty());
        bridge.request("saved", {}, {}, false, false);
        QTRY_VERIFY(!bridge.busy());
        if (mode == "cancel" || mode == "deny") {
            QVERIFY(bridge.failed() && bridge.report().contains(error));
            QVERIFY(!bridge.snapshot()["saved"].toBool());
            return;
        }
        QVERIFY(bridge.snapshot()["saved"].toBool());
        bridge.request("boolean", "tempest_user_admin", "on", false, false);
        QCOMPARE(reviews.size(), 1);
        QCOMPARE(bridge.command(), "setempest bool tempest_user_admin on --expect off --expect-saved off");
        QVERIFY(!bridge.busy());
        const auto cmd = bridge.command();
        bridge.request("list", {}, {}, false, false);
        QCOMPARE(bridge.command(), cmd);
        bridge.approve();
        QTRY_VERIFY(!bridge.busy());
        QCOMPARE(bridge.failed(), !error.isEmpty());
        if (!error.isEmpty()) {
            QVERIFY(bridge.report().contains(error));
            QCOMPARE(bridge.command(), cmd);
        }
    }

    void signatures_data() {
        QTest::addColumn<QString>("mode");
        for (auto mode : {"success", "wrong-key", "replaced", "unsigned", "missing"})
            QTest::newRow(mode) << QString(mode);
    }

    void signatures() {
        QFETCH(QString, mode);
        qputenv("TEST_MODE", mode.toUtf8());
        Bridge bridge;
        bridge.request("overview", {}, {}, false, false);
        QTRY_VERIFY(bridge.ready());
        bridge.request("verify", {}, {}, false, false);
        QVERIFY(!bridge.privileged() && bridge.busy());
        QCOMPARE(bridge.verification(), "checking");
        QTRY_VERIFY(!bridge.busy());
        QCOMPARE(bridge.verification(), mode == "success" ? "verified" : "failed");
        QVERIFY(bridge.ready());
    }

    void loginProfile_data() {
        QTest::addColumn<QString>("mode");
        for (auto mode : {"success", "old", "stale", "partial", "pending", "deny"})
            QTest::newRow(mode) << QString(mode);
    }

    void loginProfile() {
        QFETCH(QString, mode);
        qputenv("TEST_MODE", mode.toUtf8());
        Bridge bridge;
        QSignalSpy reviews(&bridge, &Bridge::review);
        bridge.request("overview", {}, {}, false, false);
        QTRY_VERIFY(!bridge.busy());
        bridge.request("inspect", "another-account", {}, false, false);
        QTRY_VERIFY(!bridge.busy());
        if (mode == "old" || mode == "deny") {
            QVERIFY(bridge.failed() && bridge.profile().isEmpty());
            return;
        }
        QCOMPARE(bridge.profile()["login"].toString(), bridge.login());
        if (mode == "pending") {
            bridge.request("confirm", {}, {}, false, false);
            bridge.approve();
            QTRY_VERIFY(!bridge.busy());
            QVERIFY(bridge.failed() && bridge.report().contains("still pending"));
            bridge.request("rollback", {}, {}, false, false);
            bridge.approve();
            QTRY_VERIFY(!bridge.busy());
            QVERIFY(!bridge.failed() && bridge.profile()["mapping"].isNull());
            return;
        }
        bridge.request("permanent", "someone-else", "unconfined", false, false);
        QCOMPARE(reviews.size(), 1);
        QCOMPARE(bridge.command(), "setempest profile set " + bridge.login() +
                 " unconfined --permanent --expect " + bridge.profile()["expect"].toString() + " --json");
        bridge.cancel();
        bridge.approve();
        QVERIFY(!bridge.busy() && bridge.profile()["mapping"].isNull());
        bridge.request("permanent", {}, "unconfined", false, false);
        bridge.approve();
        QTRY_VERIFY(!bridge.busy());
        if (mode != "success") {
            QVERIFY(bridge.failed() && bridge.profile().isEmpty());
            return;
        }
        QVERIFY(!bridge.failed());
        QCOMPARE(bridge.profile()["mapping"].toMap()["user"].toString(), "unconfined_u");
        QCOMPARE(bridge.profile()["pending"].toString(), "none");
    }

    void externalEdit() {
        qputenv("TEST_MODE", "changed");
        Bridge bridge;
        bridge.request("overview", {}, {}, false, false);
        QTRY_VERIFY(!bridge.busy());
        bridge.request("boolean", "tempest_user_admin", "off", true, false);
        QVERIFY(bridge.command().endsWith("--expect on --runtime"));
        bridge.cancel();
        bridge.approve();
        QVERIFY(!bridge.busy());
    }
};

QTEST_GUILESS_MAIN(BridgeTest)
#include "bridge_test.moc"
