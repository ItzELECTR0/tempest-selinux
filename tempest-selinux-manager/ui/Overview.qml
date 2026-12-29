import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

ScrollView {
    id: view
    required property var host
    property var info: host.info
    readonly property bool enforcing: backend.mode === "enforcing"
    contentWidth: availableWidth
    clip: true
    ColumnLayout {
        width: view.availableWidth
        spacing: 20
        Panel {
            Layout.fillWidth: true
            implicitHeight: 152
            color: Qt.tint(Theme.surface, Qt.alpha(Theme.accent, Theme.dark ? 0.13 : 0.09))
            border.color: Qt.alpha(Theme.accent, 0.32)
            clip: true
            Canvas {
                anchors.fill: parent
                onWidthChanged: requestPaint()
                readonly property real corner: Theme.radius
                onCornerChanged: requestPaint()
                readonly property color stroke: Qt.alpha(Theme.accent, 0.3)
                onStrokeChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.beginPath()
                    ctx.roundedRect(0, 0, width, height, corner, corner)
                    ctx.clip()
                    ctx.strokeStyle = stroke
                    ctx.lineWidth = 1
                    for (let i = 0; i < 17; i++) {
                        ctx.beginPath()
                        ctx.moveTo(width - 440 + i * 12, height + 12)
                        ctx.bezierCurveTo(width - 120, height - i * 5, width - 190 + i * 5, -30 + i * 11, width + 10, i * 9 - 34)
                        ctx.stroke()
                    }
                }
            }
            ColumnLayout {
                anchors.left: parent.left
                anchors.leftMargin: 26
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Words { text: "CURRENT MODE"; font.letterSpacing: 1.4; size: 11; color: Theme.accentText }
                Words { text: backend.mode || "Unavailable"; size: 33; font.capitalization: Font.Capitalize }
                Words {
                    text: view.enforcing ? "SELinux is blocking disallowed operations." :
                          backend.mode === "permissive" ? "Denials are logged without enforcement." : "Check the SELinux configuration."
                    color: Theme.text
                }
            }
            Shield {
                anchors.right: parent.right
                anchors.rightMargin: 58
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 86
            }
        }
        Panel {
            id: badge
            visible: !!backend.releaseIdentity
            Layout.fillWidth: true
            implicitHeight: integrity.implicitHeight + 32
            readonly property bool verified: backend.verification === "verified"
            readonly property bool failed: backend.verification === "failed"
            border.color: failed ? Theme.warning : Theme.outlineVariant
            ColumnLayout {
                id: integrity
                anchors.fill: parent
                anchors.margins: 16
                spacing: 6
                RowLayout {
                    Rectangle {
                        width: 9; height: 9; radius: 5
                        color: badge.verified ? Theme.success : badge.failed ? Theme.warning : Theme.textMuted
                    }
                    Words {
                        objectName: "releaseBadge"
                        Layout.leftMargin: 5
                        Layout.fillWidth: true
                        text: badge.verified ? "Release files verified" : badge.failed ?
                            "Release verification failed" : "Checking release files…"
                        font.weight: Font.DemiBold
                    }
                    Btn {
                        text: "Verify again"
                        flatStyle: true
                        implicitHeight: 30
                        onClicked: view.host.request("verify")
                    }
                }
                Words {
                    visible: badge.failed
                    Layout.fillWidth: true
                    color: Theme.warning
                    text: "Restart after an update. If this persists, check the installed packages against your trusted repository."
                }
                Words {
                    Layout.fillWidth: true
                    size: 12
                    subtle: true
                    text: (backend.releaseIdentity.split(":")[1] || "") + "   ·   " +
                          (backend.releaseIdentity.split(":")[2] || "").slice(0, 12) +
                          "   ·   Key " + backend.releaseIdentity.split(":")[0]
                }
            }
        }
        Panel {
            Layout.fillWidth: true
            implicitHeight: facts.implicitHeight + 20
            ColumnLayout {
                id: facts
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 22
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0
                Repeater {
                    model: [
                        ["Configured policy", view.info.store],
                        ["Configured boot mode", view.info.configured],
                        ["Session context", view.info.context],
                        ["Available booleans", view.host.items.filter(b => b.active !== "missing").length + " total   /   " + view.host.localItems.length + " TEMPEST"]
                    ]
                    ColumnLayout {
                        id: fact
                        required property var modelData
                        required property int index
                        spacing: 0
                        Rectangle { visible: fact.index > 0; Layout.fillWidth: true; height: 1; color: Theme.outlineVariant }
                        RowLayout {
                            Layout.minimumHeight: 47
                            Words { text: fact.modelData[0]; subtle: true; Layout.preferredWidth: 180 }
                            Words {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignRight
                                text: fact.modelData[1] || "Unavailable"
                                font.family: fact.index === 2 ? "monospace" : Qt.application.font.family
                                size: fact.index === 2 ? 13 : 14
                                color: fact.index === 1 && text !== backend.mode ? Theme.warning : Theme.text
                            }
                        }
                    }
                }
            }
        }
        Words {
            visible: backend.ready && (backend.mode === "unknown" || backend.mode !== view.info.configured || !view.info.complete || !view.host.localItems.length)
            color: Theme.warning
            Layout.fillWidth: true
            text: backend.mode === "unknown" ? "Unable to read the current enforcement mode." :
                  !view.info.complete ? "Some policy settings could not be enumerated." :
                  !view.host.localItems.length ? "No TEMPEST settings are available. General SELinux booleans remain available." :
                  "The active mode differs from the configured boot mode."
        }
        Words { text: "Quick actions"; size: 18; Layout.topMargin: 4 }
        RowLayout {
            spacing: 14
            Repeater {
                model: ["Review booleans", "Check session", "Inspect labels"]
                Button {
                    id: quick
                    required property int index
                    required property string modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 76
                    Accessible.name: modelData
                    onClicked: view.host.page = index + 1
                    background: Panel {
                        color: quick.hovered ? Theme.containerHigh : Theme.container
                        border.color: quick.visualFocus ? Theme.accentText : Theme.outlineVariant
                    }
                    contentItem: RowLayout {
                        spacing: 10
                        Glyph { Layout.leftMargin: 12; kind: quick.index + 1; ink: Theme.accentText }
                        Words { text: quick.modelData; Layout.fillWidth: true; font.weight: Font.Medium }
                        Glyph { kind: 7; Layout.rightMargin: 8 }
                    }
                }
            }
        }
    }
}
