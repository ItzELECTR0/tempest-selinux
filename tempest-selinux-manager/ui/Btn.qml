import QtQuick
import QtQuick.Controls

Button {
    id: control
    property bool primary: false
    property bool flatStyle: false
    padding: 10
    leftPadding: 16; rightPadding: 16
    implicitHeight: 38
    opacity: enabled ? 1 : 0.45
    contentItem: Words {
        text: control.text
        font.weight: Font.DemiBold
        size: 13
        color: control.primary ? Theme.accentForeground : Theme.text
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        radius: Theme.radiusSmall
        color: control.primary ? (control.hovered ? Qt.tint(Theme.accent, Qt.alpha(Theme.accentForeground, 0.09)) : Theme.accent) :
               control.hovered ? Theme.containerHighest : control.flatStyle ? "transparent" : Theme.containerHigh
        border.color: control.visualFocus ? Theme.text : control.primary || control.flatStyle ? "transparent" : Theme.outline
        border.width: control.visualFocus ? 2 : 1
        opacity: control.down ? 0.7 : 1
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
}
