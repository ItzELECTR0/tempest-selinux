#include "themesource.h"
#include <QDir>
#include <QSaveFile>
#include <QTemporaryDir>
#include <QTest>

class AppearanceTest : public QObject {
    Q_OBJECT

    static void replace(const QString &path, const QByteArray &data) {
        QSaveFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        QCOMPARE(file.write(data), data.size());
        QVERIFY(file.commit());
    }

private slots:
    void preferences() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        {
            ThemeSource source(dir.path());
            QCOMPARE(source.theme(), "material");
            QCOMPARE(source.mode(), "system");
            QCOMPARE(source.accent(), "default");
            QVERIFY(source.dark());
            QCOMPARE(source.colors()["primary"].toString(), "#ffffff");
            QCOMPARE(source.colors()["on_primary"].toString(), "#000000");
            source.setMode("light");
            QCOMPARE(source.colors()["primary"].toString(), "#000000");
            QCOMPARE(source.colors()["on_primary"].toString(), "#ffffff");
            source.setAccent("teal");
            QCOMPARE(source.colors()["primary"].toString(), "#00796b");
            source.setAccent("purple");
            auto light = source.colors()["primary"];
            source.setMode("dark");
            QVERIFY(source.colors()["primary"] != light);
            source.setCustomAccent(QColor("#ffffff"));
            source.setAccent("custom");
            QCOMPARE(source.colors()["on_primary"].toString(), "#000000");
            source.setCustomAccent(QColor("#112233"));
            source.setMode("invalid");
            source.setAccent("invalid");
        }
        ThemeSource restored(dir.path());
        QCOMPARE(restored.mode(), "dark");
        QCOMPARE(restored.accent(), "custom");
        QCOMPARE(restored.colors()["primary"].toString(), "#112233");
        QCOMPARE(restored.colors()["on_primary"].toString(), "#ffffff");
    }

    void liveTheme() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        ThemeSource source(dir.filePath("TEMPEST"));
        QVERIFY(!QDir(source.themesFolder()).exists());
        QVERIFY(source.prepareThemes());
        source.setMode("light");
        const auto path = source.themesFolder() + "/Waves.json";
        replace(path, "{\"base\":\"dark\",\"radius\":12,\"colors\":{\"surface\":\"#111111\",\"primary\":\"#aaaaff\"},"
                      "\"dark\":{\"primary\":\"#eeffee\",\"on_surface\":\"#ffffff\",\"outline\":\"bad\"}}");
        QTRY_VERIFY(source.themes().contains("Waves"));
        source.setTheme("../Waves");
        QCOMPARE(source.theme(), "material");
        source.setTheme("Waves");
        QVERIFY(source.modeFixed() && source.dark());
        QCOMPARE(source.mode(), "light");
        QCOMPARE(source.radius(), 12);
        QCOMPARE(source.colors()["primary"].toString(), "#eeffee");
        QCOMPARE(source.colors()["surface_container"].toString(), "#222222");
        QVERIFY(QColor::isValidColorName(source.colors()["outline"].toString()));
        replace(path, "broken");
        QTRY_VERIFY(!source.warning().isEmpty());
        QVERIFY(!source.modeFixed() && !source.dark());
        replace(path, "{\"light\":{\"primary\":\"#001122\"}}");
        QTRY_COMPARE(source.colors()["primary"].toString(), "#001122");
        QVERIFY(source.warning().isEmpty());
        QVERIFY(QFile::remove(path));
        QTRY_COMPARE(source.theme(), "material");
        replace(path, "{\"radius\":100}");
        QTRY_COMPARE(source.radius(), 40);
        source.setTheme("material");
        QCOMPARE(source.radius(), 16);
    }

    void systemMode() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        ThemeSource source(dir.path());
        auto scheme = [&](uint value) {
            QVERIFY(QMetaObject::invokeMethod(&source, "portalSettingChanged",
                Q_ARG(QString, "org.freedesktop.appearance"), Q_ARG(QString, "color-scheme"),
                Q_ARG(QDBusVariant, QDBusVariant(value))));
        };
        scheme(2);
        QVERIFY(!source.dark());
        source.setMode("dark");
        scheme(2);
        QVERIFY(source.dark());
        source.setMode("system");
        QVERIFY(!source.dark());
        scheme(0);
        QVERIFY(source.dark());
    }
};

QTEST_GUILESS_MAIN(AppearanceTest)
#include "appearance_test.moc"
