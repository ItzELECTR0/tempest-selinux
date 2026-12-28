import QtQuick
import QtQuick.Shapes

Item {
    id: glyph
    required property int kind
    property color ink: Theme.textMuted
    implicitWidth: 22
    implicitHeight: 22
    Shape {
        anchors.fill: parent
        ShapePath {
            fillColor: "transparent"
            strokeColor: glyph.ink
            strokeWidth: 1.65
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            PathSvg {
                path: [
                    "M3 3h6v6H3z M13 3h6v6h-6z M3 13h6v6H3z M13 13h6v6h-6z",
                    "M3 6h4m6 0h6M3 16h8m6 0h2M7 6a3 3 0 1 0 6 0a3 3 0 1 0 -6 0M11 16a3 3 0 1 0 6 0a3 3 0 1 0 -6 0",
                    "M2 4h18v12H2z M7 20h8M11 16v4M6 8l3 2 -3 2m5 0h4",
                    "M3 3h8l9 9 -8 8 -9 -9z M7 7h1v1H7z",
                    "M7 7a4 4 0 1 0 8 0a4 4 0 1 0 -8 0M3 19q0 -5 8 -5t8 5",
                    "M3 7l8 -4 8 4 -8 4z M3 11l8 4 8 -4M3 15l8 4 8 -4",
                    "M9 2h4l.6 2.6 2 .9 2.3-1.3 2 3.5-2 1.8v3l2 1.8-2 3.5-2.3-1.3-2 .9L13 20H9l-.6-2.6-2-.9-2.3 1.3-2-3.5 2-1.8v-3l-2-1.8 2-3.5 2.3 1.3 2-.9Z M8 11a3 3 0 1 0 6 0a3 3 0 1 0 -6 0",
                    "M8 5l6 6 -6 6"
                ][glyph.kind]
            }
        }
    }
}
