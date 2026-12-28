import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: pane
    required property var host
    property bool all: host.localItems.length === 0
    property string selection: ""
    property var filtered: host.items.filter(b => {
        const term = search.text.toLowerCase().trim()
        return (all || b.name.startsWith("tempest_")) && (b.name + " " + b.title + " " + b.description).toLowerCase().includes(term)
    })
    property var item: filtered.find(b => b.name === selection) || filtered[0] || ({})
    property bool editable: item.active === "on" || item.active === "off"
    property bool stored: item.saved === "on" || item.saved === "off"
    property bool runtime: false
    property string target: "off"
    property string key: item.name || ""
    onKeyChanged: target = item.active === "on" ? "off" : "on"
    Shortcut {
        sequences: [ StandardKey.Find ]
        enabled: pane.visible && pane.enabled
        onActivated: { search.forceActiveFocus(); search.selectAll() }
    }
    spacing: 14
    RowLayout {
        spacing: 10
        Field {
            id: search
            objectName: "search"
            Layout.fillWidth: true
            placeholderText: "Search names or descriptions"
            Accessible.name: "Search booleans"
        }
        Btn { text: "TEMPEST"; primary: !pane.all; onClicked: pane.all = false }
        Btn { text: "All booleans"; primary: pane.all; onClicked: pane.all = true }
    }
    Words {
        visible: !pane.host.info.complete
        text: "The running policy could not be fully enumerated."
        color: Theme.warning
    }
    RowLayout {
        Layout.fillHeight: true
        spacing: 16
        Panel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 44
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 8
                Words {
                    Layout.margins: 9
                    text: pane.filtered.length === 1 ? "1 SETTING" : pane.filtered.length + " SETTINGS"
                    size: 11
                    font.letterSpacing: 1.2
                    subtle: true
                }
                ListView {
                    id: list
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 3
                    model: pane.filtered
                    ScrollBar.vertical: ScrollBar {}
                    currentIndex: pane.filtered.findIndex(b => b.name === pane.key)
                    onModelChanged: Qt.callLater(() => { if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain) })
                    delegate: Button {
                        id: entry
                        required property var modelData
                        required property int index
                        width: ListView.view.width - 8
                        height: 58
                        Accessible.name: modelData.title + ", " + modelData.active
                        onClicked: pane.selection = modelData.name
                        background: Rectangle {
                            color: entry.modelData.name === pane.key ? Theme.selection : entry.hovered ? Theme.containerHigh : "transparent"
                            radius: Theme.radiusSmall
                            border.color: entry.visualFocus ? Theme.accentText : "transparent"
                        }
                        contentItem: RowLayout {
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                spacing: 3
                                Words {
                                    text: entry.modelData.title
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    font.weight: Font.Medium
                                    Layout.fillWidth: true
                                }
                                Words {
                                    visible: entry.modelData.name !== entry.modelData.title
                                    text: entry.modelData.name
                                    Layout.fillWidth: true
                                    size: 11
                                    subtle: true
                                    elide: Text.ElideMiddle
                                    maximumLineCount: 1
                                }
                            }
                            Words {
                                text: entry.modelData.active
                                size: 12
                                Layout.rightMargin: 8
                                color: text === "on" ? Theme.accentText : text === "off" ? Theme.textMuted : Theme.warning
                            }
                        }
                    }
                }
            }
        }
        Panel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 56
            Words { anchors.centerIn: parent; visible: !pane.key; text: "No settings match your search."; subtle: true }
            ScrollView {
                anchors.fill: parent
                anchors.margins: 21
                id: scroll
                clip: true
                visible: pane.key !== ""
                contentWidth: availableWidth
                ColumnLayout {
                    width: scroll.availableWidth
                    spacing: 14
                    Words { text: pane.item.title || ""; size: 20; Layout.fillWidth: true }
                    Words { text: pane.key; color: Theme.accentText; font.family: "monospace"; size: 12; Layout.fillWidth: true }
                    Words { text: pane.item.description || ""; Layout.fillWidth: true; lineHeight: 1.24; subtle: true }
                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.outlineVariant }
                    RowLayout {
                        Words { text: "Active"; subtle: true }
                        Words { text: pane.item.active || "-"; font.weight: Font.DemiBold }
                        Item { Layout.fillWidth: true }
                        Words { text: "Saved"; subtle: true }
                        Words { text: pane.item.saved === "unknown" ? "Not loaded" : pane.item.saved || "-"; font.weight: Font.DemiBold }
                    }
                    Words { visible: pane.stored && pane.item.active !== pane.item.saved; color: Theme.warning; text: "Active and saved values differ." }
                    Words { text: "Change to"; font.weight: Font.DemiBold; Layout.topMargin: 9 }
                    RowLayout {
                        enabled: pane.editable
                        Btn { text: "On"; primary: pane.target === "on"; Layout.fillWidth: true; onClicked: pane.target = "on" }
                        Btn { text: "Off"; primary: pane.target === "off"; Layout.fillWidth: true; onClicked: pane.target = "off" }
                    }
                    CheckBox { text: "Runtime only"; checked: pane.runtime; onToggled: pane.runtime = checked }
                    Words {
                        Layout.fillWidth: true
                        text: !pane.editable ? "This setting cannot be edited in the running policy." :
                              pane.runtime ? "A policy reload or reboot can reset this change." :
                              !pane.stored ? "Read the saved values as an administrator to review a persistent change." :
                              "The change takes effect now and survives reboot."
                        subtle: true
                        size: 13
                    }
                    Btn {
                        property bool needSaved: !pane.runtime && !pane.stored
                        text: needSaved ? "Load saved values" : "Review change"
                        enabled: pane.editable && (needSaved || pane.item.active !== pane.target || (!pane.runtime && pane.item.saved !== pane.target))
                        primary: true
                        Layout.fillWidth: true
                        onClicked: needSaved ? pane.host.request("saved") : pane.host.request("boolean", pane.key, pane.target, pane.runtime)
                    }
                }
            }
        }
    }
}
