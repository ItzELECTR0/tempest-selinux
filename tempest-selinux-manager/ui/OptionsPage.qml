import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes

ScrollView {
    id: view
    contentWidth: availableWidth
    clip: true
    readonly property bool compact: availableHeight < 660
    property bool folderFailed: false
    property bool revealPicker: false
    onContentHeightChanged: {
        if (revealPicker) {
            revealPicker = false
            contentItem.contentY = Math.max(0, contentHeight - availableHeight)
        }
    }
    onVisibleChanged: if (visible) folderFailed = !Appearance.prepareThemes()

    component Section: Panel {
        default property alias items: body.data
        Layout.fillWidth: true
        implicitHeight: body.implicitHeight + 2 * body.anchors.margins
        ColumnLayout {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: view.compact ? 16 : 20
            spacing: view.compact ? 10 : 14
        }
    }

    ColumnLayout {
        width: view.availableWidth - 10
        spacing: view.compact ? 12 : 16
        Section {
            RowLayout {
                Layout.fillWidth: true
                Words { text: "Theme"; size: 18; Layout.fillWidth: true }
                Btn {
                    text: "Open themes folder"
                    onClicked: view.folderFailed = !Appearance.openThemesFolder()
                }
            }
            Flow {
                id: themes
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: Appearance.themes
                    Btn {
                        required property string modelData
                        width: Math.min(implicitWidth, themes.width)
                        text: modelData === "material" ? "Material" : modelData
                        Accessible.name: text
                        primary: Appearance.theme === modelData
                        Accessible.role: Accessible.RadioButton
                        checked: primary
                        onClicked: Appearance.theme = modelData
                    }
                }
            }
            Words {
                Layout.fillWidth: true
                text: view.folderFailed ? "Couldn't open " + Appearance.themesFolder :
                      Appearance.warning || "Add JSON files to the themes folder to use a custom palette."
                color: view.folderFailed || Appearance.warning ? Theme.warning : Theme.textMuted
                size: 13
            }
        }

        Section {
            RowLayout {
                Layout.fillWidth: true
                Words { text: "Mode"; size: 18; Layout.fillWidth: true }
                Words {
                    text: Appearance.modeFixed ? "Set by this theme" :
                          Appearance.mode === "system" ? (Theme.dark ? "Using dark" : "Using light") : ""
                    subtle: true
                    size: 13
                }
            }
            RowLayout {
                spacing: 12
                Repeater {
                    model: ["System", "Light", "Dark"]
                    Button {
                        id: mode
                        required property string modelData
                        readonly property string key: modelData.toLowerCase()
                        readonly property bool chosen: key === (Appearance.modeFixed ? (Theme.dark ? "dark" : "light") : Appearance.mode)
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: view.compact ? 108 : 116
                        enabled: !Appearance.modeFixed
                        opacity: enabled || chosen ? 1 : 0.55
                        Accessible.name: modelData
                        Accessible.role: Accessible.RadioButton
                        checked: chosen
                        onClicked: Appearance.mode = key
                        background: Rectangle {
                            color: mode.chosen ? Theme.selection : mode.hovered ? Theme.containerHighest : Theme.containerLow
                            radius: Theme.radiusSmall
                            border.color: mode.visualFocus ? Theme.text : mode.chosen ? Theme.accentText : Theme.outlineVariant
                            border.width: mode.chosen || mode.visualFocus ? 2 : 1
                        }
                        contentItem: ColumnLayout {
                            spacing: 6
                            Item {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 114
                                Layout.preferredHeight: 60
                                Layout.topMargin: 6
                                Repeater {
                                    model: mode.key === "system" ? [false, true] : [mode.key === "dark"]
                                    Item {
                                        id: half
                                        required property bool modelData
                                        required property int index
                                        width: mode.key === "system" ? 57 : 114
                                        height: 60
                                        x: index * width
                                        clip: true
                                        Rectangle {
                                            x: -half.x
                                            width: 114; height: 60; radius: 6
                                            color: half.modelData ? "#17191d" : "#f7f8fa"
                                            border.color: Qt.alpha(Theme.text, 0.25)
                                            Rectangle { x: 7; y: 7; width: 25; height: 46; radius: 3; color: half.modelData ? "#34383f" : "#dee2e6" }
                                            Rectangle { x: 39; y: 10; width: 41; height: 5; radius: 2; color: half.modelData ? "#dfe4ea" : "#42454a" }
                                            Rectangle { x: 39; y: 22; width: 66; height: 4; radius: 2; color: half.modelData ? "#555962" : "#c2c7ce" }
                                            Rectangle { x: 39; y: 31; width: 48; height: 4; radius: 2; color: half.modelData ? "#555962" : "#c2c7ce" }
                                            Rectangle { x: 77; y: 42; width: 28; height: 10; radius: 5; color: Theme.accent; border.color: Qt.alpha(Theme.accentForeground, 0.3) }
                                        }
                                    }
                                }
                            }
                            Words { text: mode.modelData; Layout.alignment: Qt.AlignHCenter; font.weight: Font.Medium }
                        }
                    }
                }
            }
        }

        Section {
            RowLayout {
                Layout.fillWidth: true
                Words { text: "Accent color"; size: 18; Layout.fillWidth: true }
                Words {
                    text: Appearance.accents.find(a => a.id === Appearance.accent)?.label || ""
                    subtle: true
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 10
                Repeater {
                    model: Appearance.accents.length
                    Button {
                        id: swatch
                        required property int index
                        readonly property var item: Appearance.accents[index] || ({id: "", label: "", color: "transparent"})
                        readonly property bool chosen: Appearance.accent === item.id
                        width: 44; height: 44
                        padding: 5
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: item.label + " accent"
                        checked: chosen
                        onClicked: {
                            view.revealPicker = item.id === "custom" && !chosen
                            Appearance.accent = item.id
                        }
                        ToolTip.visible: hovered || visualFocus
                        ToolTip.text: item.label
                        ToolTip.delay: 300
                        background: Rectangle {
                            radius: width / 2
                            color: swatch.hovered ? Theme.containerHighest : "transparent"
                            border.color: swatch.visualFocus ? Theme.text : swatch.chosen ? Theme.accentText : "transparent"
                            border.width: 2
                        }
                        contentItem: Rectangle {
                            radius: width / 2
                            color: swatch.item.id === "custom" && !swatch.chosen ? Theme.containerHigh : swatch.item.color
                            border.color: Qt.alpha(Theme.text, 0.24)
                            Shape {
                                visible: swatch.chosen || swatch.item.id === "custom"
                                anchors.centerIn: parent
                                width: 20; height: 20
                                ShapePath {
                                    fillColor: "transparent"
                                    strokeColor: swatch.chosen ? Theme.accentForeground : Theme.text
                                    strokeWidth: 2.2
                                    capStyle: ShapePath.RoundCap
                                    joinStyle: ShapePath.RoundJoin
                                    PathSvg { path: swatch.chosen ? "M4 10l4 4 8-9" : "M10 4v12 M4 10h12" }
                                }
                            }
                        }
                    }
                }
            }
            ColorPicker {
                Layout.fillWidth: true
                visible: Appearance.accent === "custom"
                color: Appearance.customAccent
                onEdited: value => Appearance.customAccent = value
            }
        }
    }
}
