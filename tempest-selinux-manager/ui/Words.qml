import QtQuick

Text {
    property int size: 14
    property bool subtle: false
    color: subtle ? Theme.textMuted : Theme.text
    textFormat: Text.PlainText
    font.pixelSize: size
    font.weight: size >= 17 ? Font.DemiBold : Font.Normal
    wrapMode: Text.Wrap
}
