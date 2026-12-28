import QtQuick
import QtQuick.Controls

TextField {
    id: field
    color: Theme.text
    placeholderTextColor: Theme.textMuted
    font.pixelSize: 14
    selectByMouse: true
    implicitHeight: 40
    leftPadding: 14; rightPadding: 14
    background: Rectangle {
        radius: Theme.radiusSmall
        color: Theme.surface
        border.color: field.activeFocus ? Theme.accentText : Theme.outline
    }
}
