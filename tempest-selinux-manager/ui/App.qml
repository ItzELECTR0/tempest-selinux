import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: root
    title: "TEMPEST | SELinux Manager"
    visible: true
    width: 1120
    height: 760
    minimumWidth: 900
    minimumHeight: 620
    color: Theme.surface
    palette.window: Theme.surface
    palette.windowText: Theme.text
    palette.text: Theme.text
    palette.buttonText: Theme.text
    palette.highlight: Theme.accent
    palette.highlightedText: Theme.accentForeground
    palette.base: Theme.surface
    palette.button: Theme.container
    palette.light: Theme.containerHigh
    palette.mid: Theme.outline
    palette.dark: Theme.textMuted
    palette.toolTipBase: Theme.containerHighest
    palette.toolTipText: Theme.text
    readonly property int optionsPage: pages.length - 1
    readonly property bool inOptions: page === optionsPage
    property int page: 0
    readonly property var pages: ["Overview", "Booleans", "Session", "File labels", "My login", "Policy sync", "Options"]
    readonly property var subheads: ["Your current SELinux session and system configuration.",
        "Control which operations SELinux allows across the system.",
        "Check the desktop, user services and graphics devices together.",
        "Inspect or repair the labels used by games and graphics drivers.",
        "Choose how SELinux protects your account the next time you sign in.",
        "Apply the installed policy to the running system.",
        "Personalize how TEMPEST looks for your account."]
    property var info: backend.snapshot
    property var items: info.booleans || []
    property var localItems: items.filter(b => b.name.startsWith("tempest_") && b.active !== "missing")
    property string notice: ""
    property bool showOutput: false
    function request(action, name="", choice="", option=false, preview=false) {
        backend.request(action, name, choice, option, preview)
    }
    function refresh() {
        if (page === 2 && info.tools === 1) sessionPage.check()
        else request("overview")
    }
    onPageChanged: { notice = ""; showOutput = false }
    Component.onCompleted: refresh()
    Timer {
        interval: 2000
        repeat: true
        running: backend.ready && backend.mode !== "disabled" && root.visible && root.visibility !== Window.Minimized
        triggeredOnStart: true
        onTriggered: backend.pollMode()
    }
    onClosing: event => { if (backend.busy) event.accepted = false }
    Shortcut { sequences: [ StandardKey.Refresh ]; enabled: root.page <= 2 && !backend.busy && !reviewBox.opened; onActivated: root.refresh() }
    Connections {
        target: backend
        function onReview(action, summary) {
            reviewBox.summary = summary
            reviewBox.open()
        }
        function onResult(action, success) {
            root.showOutput = !success && (action === "overview" || action === "saved" || action === "boolean")
            if (success && action === "overview" && backend.releaseIdentity) root.request("verify")
            if (success && (action === "boolean" || action === "syncApplied")) {
                root.notice = action === "boolean" ? "Change verified. Saved values can be reloaded." : ""
                messageTimer.restart()
                Qt.callLater(root.refresh)
            }
        }
    }
    Timer { id: messageTimer; interval: 6500; onTriggered: root.notice = "" }

    RowLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: root.width < 1020 ? 190 : 222
            color: Theme.containerLow
            Rectangle { width: 1; anchors.right: parent.right; height: parent.height; color: Theme.outlineVariant }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 6
                RowLayout {
                    Layout.topMargin: 13
                    Layout.leftMargin: 7
                    Layout.bottomMargin: 34
                    spacing: 10
                    Shield {}
                    Column {
                        Words { text: "TEMPEST"; size: 18; font.letterSpacing: 1.5 }
                        Words { text: "SELinux Manager"; size: 12; subtle: true }
                    }
                }
                Repeater {
                    model: root.pages
                    ColumnLayout {
                        id: nav
                        required property int index
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: nav.index === root.optionsPage
                        Item { visible: nav.index === root.optionsPage; Layout.fillHeight: true }
                        Words {
                            visible: nav.index === 0 || nav.index === 2
                            text: nav.index === 0 ? "SYSTEM" : "TOOLS"
                            size: 11
                            font.letterSpacing: 1.2
                            color: Theme.textMuted
                            Layout.leftMargin: 12
                            Layout.topMargin: nav.index === 0 ? 0 : 20
                            Layout.bottomMargin: 6
                        }
                        Button {
                            id: tab
                            objectName: "nav" + nav.index
                            Accessible.name: nav.modelData
                            property bool selected: root.page === nav.index
                            Layout.fillWidth: true
                            implicitHeight: 44
                            enabled: !backend.busy && (backend.ready || nav.index === 0 || nav.index === root.optionsPage)
                            opacity: enabled ? 1 : 0.5
                            onClicked: { root.page = nav.index; root.showOutput = false }
                            contentItem: RowLayout {
                                spacing: 12
                                Glyph { kind: nav.index; ink: caption.color; Layout.leftMargin: 8 }
                                Words {
                                    id: caption
                                    text: nav.modelData
                                    color: tab.selected ? Theme.accentText : Theme.text
                                    font.weight: Font.Medium
                                    Layout.fillWidth: true
                                }
                            }
                            background: Rectangle {
                                radius: Theme.radiusSmall
                                color: tab.selected ? Theme.selection : tab.hovered ? Theme.containerHigh : "transparent"
                                border.color: tab.visualFocus ? Theme.accentText : "transparent"
                            }
                        }
                    }
                }
                Words { visible: backend.watching; text: "Watching runtime labels"; color: Theme.success; size: 12 }
                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.outlineVariant }
                RowLayout {
                    Layout.margins: 10
                    spacing: 9
                    Rectangle { width: 8; height: 8; radius: 4; color: backend.ready && backend.mode === "enforcing" ? Theme.success : Theme.warning }
                    Words { text: backend.ready ? backend.mode : "Unavailable"; font.capitalization: Font.Capitalize; size: 13 }
                    Item { Layout.fillWidth: true }
                    Words { text: "0.0.1"; size: 12; subtle: true }
                }
            }
        }
        ColumnLayout {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.margins: root.width < 1020 ? 22 : 34
            spacing: 18
            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Words { text: root.pages[root.page]; size: 28 }
                    Words { text: root.subheads[root.page]; subtle: true; Layout.fillWidth: true }
                }
                Btn { visible: root.page <= 2; text: backend.busy ? "Working…" : root.page === 2 ? "Check again" : "Refresh"; enabled: !backend.busy; onClicked: root.refresh() }
            }
            Words { text: root.notice; visible: text.length > 0; color: Theme.accentText }
            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: root.page === 5 ? 3 : root.inOptions ? 5 : root.page
                enabled: !backend.busy && (backend.ready || root.inOptions)
                Overview { host: root }
                Booleans { host: root }
                Session { id: sessionPage; host: root }
                Tools { host: root }
                Login { host: root }
                OptionsPage {}
            }
            Panel {
                visible: root.showOutput && backend.report.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(root.height * 0.32, log.contentHeight + 76)
                border.color: Theme.error
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    RowLayout {
                        Words { text: "Action unsuccessful"; color: Theme.error; Layout.fillWidth: true }
                        Btn { text: "Dismiss"; flatStyle: true; implicitHeight: 26; onClicked: root.showOutput = false }
                    }
                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        TextArea {
                            id: log
                            text: backend.report
                            textFormat: TextEdit.PlainText
                            wrapMode: TextEdit.Wrap
                            font.family: "monospace"
                            font.pixelSize: 12
                            readOnly: true
                            selectByMouse: true
                            background: null
                        }
                    }
                }
            }
        }
    }

    Popup {
        id: reviewBox
        property string summary
        anchors.centerIn: Overlay.overlay
        width: 510
        height: body.implicitHeight + 52
        modal: true
        focus: true
        padding: 26
        closePolicy: Popup.CloseOnEscape
        onClosed: backend.cancel()
        background: Panel { border.color: Theme.outline }
        Overlay.modal: Rectangle { color: Theme.scrim }
        contentItem: ColumnLayout {
            id: body
            spacing: 18
            Words { text: "Review change"; size: 21 }
            Words { text: reviewBox.summary; Layout.fillWidth: true; lineHeight: 1.25 }
            Words { visible: root.page === 1; text: backend.command; Layout.fillWidth: true; font.family: "monospace"; size: 12; subtle: true }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                Btn { text: "Cancel"; onClicked: reviewBox.close() }
                Btn {
                    objectName: "approveChange"
                    primary: true
                    text: backend.privileged ? "Authorize and apply" : "Apply change"
                    onClicked: { backend.approve(); reviewBox.close() }
                }
            }
        }
    }
}
