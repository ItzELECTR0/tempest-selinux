#include "bridge.h"
#include "themesource.h"
#include <QStandardPaths>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <unistd.h>

int main(int argc, char **argv) {
    if (geteuid() == 0) {
        qCritical("Run TEMPEST Manager as your desktop user.");
        return 1;
    }
    QGuiApplication app(argc, argv);
    app.setDesktopFileName("net.electris.TEMPEST");
    QQuickStyle::setStyle("Basic");
    ThemeSource appearance(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/TEMPEST");
    Bridge bridge;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("backend", &bridge);
    engine.rootContext()->setContextProperty("Appearance", &appearance);
    engine.load(QUrl("qrc:/ui/App.qml"));
    if (engine.rootObjects().isEmpty()) return 1;
    return app.exec();
}
