import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: view
    required property var host
    readonly property var checks: backend.session
    readonly property bool complete: !!checks.profile && !backend.busy
    readonly property bool compatible: host.info.tools === 1
    property string problem: ""
    readonly property var rows: [
        ["Desktop", complete ? "ok" : "", checks.profile === "user" ? "Confined" :
            checks.profile === "unconfined" ? "Unconfined" : "Custom confined profile", ""],
        ["User services", checks.manager, "Match this login", checks.manager === "WrongManagerContext" ?
            "Services have a different profile. Save your work and restart to refresh them." :
            "Couldn’t check your user services. Sign in again and retry."],
        ["App communication", checks.bus, "Message bus available", checks.bus === "StaleSessionUser" ?
            "The message bus still uses a different profile. Sign in again with fresh user services." :
            "Couldn’t reach the message bus. Sign in again and retry."],
        ["Audio service", checks.audio, "Matches this login", checks.audio === "InactiveUnit" ?
            "Inactive. Try playing audio and check again." : "Check the audio service after signing in again."],
        ["NVIDIA devices", checks.graphics, "Labels verified", "Check NVIDIA under File labels."],
        ["Compatibility", checks.settings, "Checks passed", checks.profile === "unconfined" ?
            "Check just-in-time compilation and asynchronous I/O under Booleans." : "Check the tools for your custom profile."]
    ]
    readonly property bool issues: complete && rows.some(row => row[1] !== "skip" && row[1] !== "ok")
    function check() {
        problem = ""
        if (compatible) host.request("session")
    }
    onVisibleChanged: if (visible && backend.ready) check()
    Connections {
        target: backend
        function onResult(action, success) {
            if (action === "session" && !success && !view.checks.profile) view.problem = backend.report
        }
    }
    contentWidth: availableWidth
    clip: true
    ColumnLayout {
        width: view.availableWidth
        spacing: 16
        Panel {
            Layout.fillWidth: true
            implicitHeight: summary.implicitHeight + 44
            ColumnLayout {
                id: summary
                anchors.fill: parent
                anchors.margins: 22
                spacing: 8
                Words {
                    Layout.fillWidth: true
                    size: 20
                    text: !view.compatible ? "Update the TEMPEST utilities to check this session" :
                          view.problem || (backend.busy ? "Checking your session…" : view.issues ?
                          "Some checks need attention" : "Session checks passed")
                    color: view.problem || view.issues || !view.compatible ? Theme.warning : Theme.text
                }
                Words {
                    Layout.fillWidth: true
                    subtle: true
                    text: "These checks use your running desktop. Test input, audio playback and administrator access separately."
                }
            }
        }
        Panel {
            visible: view.complete
            Layout.fillWidth: true
            implicitHeight: list.implicitHeight + 20
            ColumnLayout {
                id: list
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 22
                anchors.topMargin: 10
                anchors.bottomMargin: 10
                spacing: 0
                Repeater {
                    model: view.rows
                    ColumnLayout {
                        id: entry
                        required property var modelData
                        required property int index
                        readonly property bool good: modelData[1] === "ok"
                        visible: modelData[1] !== "skip"
                        spacing: 0
                        Rectangle { visible: entry.index > 0; Layout.fillWidth: true; height: 1; color: Theme.outlineVariant }
                        RowLayout {
                            Layout.minimumHeight: 55
                            spacing: 14
                            Rectangle { width: 9; height: 9; radius: 5; color: entry.good ? Theme.success : Theme.warning }
                            Words { text: entry.modelData[0]; Layout.preferredWidth: 175; font.weight: Font.Medium }
                            Words {
                                Layout.fillWidth: true
                                Layout.topMargin: 12
                                Layout.bottomMargin: 12
                                text: entry.modelData[entry.good ? 2 : 3]
                                color: entry.good ? Theme.textMuted : Theme.warning
                            }
                        }
                    }
                }
            }
        }
        RowLayout {
            Btn { text: "My login"; onClicked: view.host.page = 4 }
            Btn { visible: view.complete && view.checks.graphics === "NvidiaLabelMismatch"; text: "File labels"; onClicked: view.host.page = 3 }
        }
    }
}
