#include "themesource.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QUrl>
#include <cmath>

namespace {
const char *PortalService = "org.freedesktop.portal.Desktop";
const char *PortalPath = "/org/freedesktop/portal/desktop";
const char *PortalSettings = "org.freedesktop.portal.Settings";
const QString Material = QStringLiteral("material");

struct Accent {
    const char *id;
    const char *label;
    const char *dark;
    const char *light;
};

const Accent Accents[] = {
    {"default", QT_TRANSLATE_NOOP("ThemeSource", "Default"), nullptr, nullptr},
    {"system", QT_TRANSLATE_NOOP("ThemeSource", "System"), nullptr, nullptr},
    {"orange", QT_TRANSLATE_NOOP("ThemeSource", "Orange"), "#ff9433", "#c8650a"},
    {"red", QT_TRANSLATE_NOOP("ThemeSource", "Red"), "#ff6b6b", "#c62828"},
    {"pink", QT_TRANSLATE_NOOP("ThemeSource", "Pink"), "#f48fb1", "#c2185b"},
    {"purple", QT_TRANSLATE_NOOP("ThemeSource", "Purple"), "#b39ddb", "#6a3fb5"},
    {"blue", QT_TRANSLATE_NOOP("ThemeSource", "Blue"), "#64b5f6", "#1565c0"},
    {"teal", QT_TRANSLATE_NOOP("ThemeSource", "Teal"), "#4dd0c4", "#00796b"},
    {"green", QT_TRANSLATE_NOOP("ThemeSource", "Green"), "#81c784", "#2e7d32"},
    {"yellow", QT_TRANSLATE_NOOP("ThemeSource", "Yellow"), "#ffd54f", "#a37800"},
    {"custom", QT_TRANSLATE_NOOP("ThemeSource", "Custom"), nullptr, nullptr},
};

QColor mix(const QColor &a, const QColor &b, double t) {
    return QColor::fromRgbF(a.redF() + (b.redF() - a.redF()) * t, a.greenF() + (b.greenF() - a.greenF()) * t,
                            a.blueF() + (b.blueF() - a.blueF()) * t);
}

QColor contrastOn(const QColor &c) {
    auto linear = [](double x) { return x <= 0.04045 ? x / 12.92 : std::pow((x + 0.055) / 1.055, 2.4); };
    const double luminance = 0.2126 * linear(c.redF()) + 0.7152 * linear(c.greenF()) + 0.0722 * linear(c.blueF());
    return luminance > 0.179 ? QColor(Qt::black) : QColor(Qt::white);
}

QVariantMap material(const QColor &surface, const QColor &text, const QColor &primary, const QColor &error) {
    return {{"surface", surface.name()},
            {"surface_container_low", mix(surface, text, 0.04).name()},
            {"surface_container", mix(surface, text, 0.07).name()},
            {"surface_container_high", mix(surface, text, 0.10).name()},
            {"surface_container_highest", mix(surface, text, 0.15).name()},
            {"on_surface", text.name()},
            {"on_surface_variant", mix(text, surface, 0.38).name()},
            {"outline", mix(surface, text, 0.32).name()},
            {"outline_variant", mix(surface, text, 0.17).name()},
            {"primary", primary.name()},
            {"on_primary", contrastOn(primary).name()},
            {"error", error.name()},
            {"shadow", "#000000"}};
}

QVariantMap materialFor(bool dark) {
    return dark ? material(QColor("#14171b"), QColor("#edf3f4"), QColor(Qt::white), QColor("#ffb4ab"))
                : material(QColor("#f4f7f5"), QColor("#1b2421"), QColor(Qt::black), QColor("#ba1a1a"));
}

QVariant unwrap(QVariant v) {
    while (v.metaType() == QMetaType::fromType<QDBusVariant>()) v = v.value<QDBusVariant>().variant();
    return v;
}

QColor portalAccentFrom(const QVariant &value) {
    const QVariant v = unwrap(value);
    if (v.metaType() != QMetaType::fromType<QDBusArgument>()) return {};
    const QDBusArgument arg = v.value<QDBusArgument>();
    if (arg.currentSignature() != "(ddd)") return {};
    double r = -1, g = -1, b = -1;
    arg.beginStructure();
    arg >> r >> g >> b;
    arg.endStructure();
    const auto unit = [](double c) { return c >= 0.0 && c <= 1.0; };
    return unit(r) && unit(g) && unit(b) ? QColor::fromRgbF(r, g, b) : QColor();
}

void applyColors(QVariantMap &colors, const QJsonObject &overrides) {
    for (auto it = overrides.begin(); it != overrides.end(); ++it)
        if (colors.contains(it.key()) && QColor::isValidColorName(it.value().toString()))
            colors[it.key()] = it.value().toString();
}
}

ThemeSource::ThemeSource(QString configFolder, QObject *parent)
    : QObject(parent), m_settings(QDir(configFolder).filePath("TEMPEST.conf"), QSettings::IniFormat),
      m_folder(QDir(configFolder).filePath("themes")) {
    m_theme = m_settings.value("theme", Material).toString();
    m_mode = m_settings.value("mode", "system").toString();
    m_accent = m_settings.value("accent", "default").toString();
    m_customAccent = QColor(m_settings.value("customAccent", "#71dfc6").toString());
    if (m_mode != "system" && m_mode != "light" && m_mode != "dark") m_mode = "system";
    if (!m_customAccent.isValid()) m_customAccent = QColor("#71dfc6");

    bool knownAccent = false;
    for (const Accent &accent : Accents)
        if (m_accent == accent.id) knownAccent = true;
    if (!knownAccent) m_accent = "default";

    QDBusConnection::sessionBus().connect(PortalService, PortalPath, PortalSettings, "SettingChanged", this,
                                          SLOT(portalSettingChanged(QString,QString,QDBusVariant)));
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, &ThemeSource::rescan);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &ThemeSource::rescan);
    readPortal();
    rescan();
}

QString ThemeSource::theme() const {
    return m_themes.contains(m_theme) ? m_theme : Material;
}

void ThemeSource::rescan() {
    const auto watch = QDir(m_folder).exists() ? m_folder : QFileInfo(m_folder).absolutePath();
    for (const auto &old : m_watcher.directories())
        if (old != watch) m_watcher.removePath(old);
    if (QDir(watch).exists() && !m_watcher.directories().contains(watch)) m_watcher.addPath(watch);
    QStringList themes{Material};
    for (const QFileInfo &file : QDir(m_folder).entryInfoList({"*.json"}, QDir::Files | QDir::CaseSensitive, QDir::Name)) {
        const auto name = file.completeBaseName();
        if (file.isFile() && !name.isEmpty() && name != Material) themes.append(name);
    }
    if (themes != m_themes) {
        m_themes = themes;
        emit themesChanged();
    }
    loadTheme();
}

bool ThemeSource::prepareThemes() {
    if (!QDir().mkpath(m_folder)) return false;
    rescan();
    return true;
}

bool ThemeSource::openThemesFolder() {
    return prepareThemes() && QDesktopServices::openUrl(QUrl::fromLocalFile(m_folder));
}

void ThemeSource::setTheme(const QString &theme) {
    if (theme == m_theme || !m_themes.contains(theme)) return;
    m_theme = theme;
    m_settings.setValue("theme", theme);
    loadTheme();
}

void ThemeSource::setMode(const QString &mode) {
    if (mode == m_mode || (mode != "system" && mode != "light" && mode != "dark")) return;
    m_mode = mode;
    m_settings.setValue("mode", mode);
    rebuild();
}

QString ThemeSource::accent() const {
    return m_accent == "system" && !m_portalAccent.isValid() ? "default" : m_accent;
}

void ThemeSource::setAccent(const QString &accent) {
    bool knownAccent = false;
    for (const Accent &item : Accents)
        if (accent == item.id) knownAccent = true;
    if (!knownAccent || accent == m_accent) return;
    m_accent = accent;
    m_settings.setValue("accent", accent);
    rebuild();
}

void ThemeSource::setCustomAccent(const QColor &color) {
    if (!color.isValid() || color == m_customAccent) return;
    m_customAccent = color;
    m_settings.setValue("customAccent", color.name());
    rebuild();
}

QColor ThemeSource::accentColor(const QString &id, bool dark, const QColor &themePrimary) const {
    if (id == "system" && m_portalAccent.isValid()) return m_portalAccent;
    if (id == "custom" && m_customAccent.isValid()) return m_customAccent;
    for (const Accent &accent : Accents)
        if (id == accent.id && accent.dark) return QColor(dark ? accent.dark : accent.light);
    return themePrimary;
}

QVariantList ThemeSource::accents() const {
    QVariantList out;
    for (const Accent &accent : Accents) {
        const QString id = QString::fromLatin1(accent.id);
        if (id == "system" && !m_portalAccent.isValid()) continue;
        const QColor color = accentColor(id, m_dark, m_themePrimary);
        out.append(QVariantMap{{"id", id}, {"label", tr(accent.label)}, {"color", color.name()}});
    }
    return out;
}

void ThemeSource::readPortal() {
    for (const QString &key : {QStringLiteral("color-scheme"), QStringLiteral("accent-color")}) {
        auto call = QDBusMessage::createMethodCall(PortalService, PortalPath, PortalSettings, "ReadOne");
        call << QStringLiteral("org.freedesktop.appearance") << key;
        auto *pending = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call, 1500), this);
        connect(pending, &QDBusPendingCallWatcher::finished, this, [this, key](QDBusPendingCallWatcher *reply) {
            reply->deleteLater();
            if (reply->isError() || reply->reply().arguments().isEmpty()) return;
            portalSettingChanged("org.freedesktop.appearance", key, QDBusVariant(reply->reply().arguments().first()));
        });
    }
}

void ThemeSource::portalSettingChanged(const QString &ns, const QString &key, const QDBusVariant &value) {
    if (ns != "org.freedesktop.appearance") return;
    if (key == "color-scheme") m_portalScheme = unwrap(value.variant()).toInt();
    else if (key == "accent-color") m_portalAccent = portalAccentFrom(value.variant());
    else return;
    rebuild();
}

void ThemeSource::loadTheme() {
    m_warning.clear();
    m_definition = {};
    const auto selected = theme();
    const QString path = selected == Material ? QString() : QDir(m_folder).filePath(selected + ".json");
    for (const auto &old : m_watcher.files())
        if (old != path) m_watcher.removePath(old);
    if (!path.isEmpty()) {
        if (!m_watcher.files().contains(path)) m_watcher.addPath(path);
        QFile file(path);
        QJsonDocument doc;
        if (QFileInfo(path).isFile() && file.open(QIODevice::ReadOnly) && file.size() <= 1024 * 1024)
            doc = QJsonDocument::fromJson(file.read(1024 * 1024));
        if (doc.isObject()) m_definition = doc.object();
        else m_warning = tr("Can't read %1.json. Using Material until the file is fixed.").arg(selected);
    }
    rebuild();
}

void ThemeSource::rebuild() {
    // Portal color-scheme: 1 prefers dark, 2 prefers light, 0 has no preference (we default to dark).
    bool dark = m_mode == "dark" || (m_mode != "light" && m_portalScheme != 2);
    bool fixed = false;
    int radius = 16;
    QVariantMap colors;

    if (!m_definition.isEmpty()) {
        const auto &json = m_definition;
        const QString baseMode = json.value("base").toString();
        if (baseMode == "dark" || baseMode == "light") {
            dark = baseMode == "dark";
            fixed = true;
        }
        QJsonObject overrides = json.value("colors").toObject();
        const QJsonObject perMode = json.value(dark ? "dark" : "light").toObject();
        for (auto it = perMode.begin(); it != perMode.end(); ++it) overrides.insert(it.key(), it.value());
        // A file that only sets surface and text still gets matching containers and lines.
        const QVariantMap defaults = materialFor(dark);
        const auto pick = [&](const char *key) {
            const QString v = overrides.value(key).toString();
            return QColor::isValidColorName(v) ? QColor(v) : QColor(defaults.value(key).toString());
        };
        colors = material(pick("surface"), pick("on_surface"), pick("primary"), pick("error"));
        applyColors(colors, overrides);
        radius = qBound(0, json.value("radius").toInt(radius), 40);
    } else {
        colors = materialFor(dark);
    }

    m_themePrimary = QColor(colors.value("primary").toString());
    if (accent() != "default") {
        const QColor primary = accentColor(accent(), dark, m_themePrimary);
        colors["primary"] = primary.name();
        colors["on_primary"] = contrastOn(primary).name();
    }

    m_colors = colors;
    m_dark = dark;
    m_modeFixed = fixed;
    m_radius = radius;
    emit changed();
}
