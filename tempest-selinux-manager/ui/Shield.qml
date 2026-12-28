import QtQuick
import QtQuick.Shapes

Item {
    implicitWidth: 38
    implicitHeight: implicitWidth

    Shape {
        anchors.centerIn: parent
        width: 64
        height: 64
        scale: Math.min(parent.width, parent.height) / 64
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: Theme.accent
            strokeColor: Qt.alpha(Theme.text, 0.3)
            strokeWidth: 1
            PathSvg { path: "M32 2 58 12v16q0 21-26 34Q6 49 6 28V12Z" }
        }
        ShapePath {
            fillColor: Theme.accentForeground
            strokeWidth: -1
            PathSvg { path: "M36 9 16 35h13l-3 17 22-28H34Z" }
        }
    }
}
