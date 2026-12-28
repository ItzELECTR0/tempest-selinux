pragma Singleton
import QtQuick

QtObject {
    readonly property var colors: Appearance.colors
    readonly property bool dark: Appearance.dark

    readonly property color surface: colors.surface
    readonly property color containerLow: colors.surface_container_low
    readonly property color container: colors.surface_container
    readonly property color containerHigh: colors.surface_container_high
    readonly property color containerHighest: colors.surface_container_highest
    readonly property color text: colors.on_surface
    readonly property color textMuted: colors.on_surface_variant
    readonly property color outline: colors.outline
    readonly property color outlineVariant: colors.outline_variant
    readonly property color accent: colors.primary
    readonly property color accentForeground: colors.on_primary
    readonly property color accentText: Qt.tint(accent, Qt.alpha(text, dark ? 0.42 : 0.52))
    readonly property color scrim: Qt.alpha(colors.shadow, 0.65)
    readonly property color selection: Qt.tint(containerHigh, Qt.rgba(accent.r, accent.g, accent.b, dark ? 0.22 : 0.16))
    readonly property color warning: dark ? "#e7c78f" : "#8a5700"
    readonly property color error: colors.error
    readonly property color success: dark ? "#9ad5a6" : "#2e7d32"

    readonly property int radius: Appearance.radius
    readonly property int radiusSmall: Math.round(radius * 0.6)
    readonly property string fontFamily: Qt.application.font.family
    readonly property int textSize: 13
}
