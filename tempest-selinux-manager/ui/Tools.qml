import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: view
    required property var host
    property int page: host.page
    property bool supported: host.localItems.length > 0 && host.info.store === "tempest"
    property string sessionProfile: (host.info.context || "").startsWith("unconfined_u:") ? "unconfined" :
                                    (host.info.context || "").startsWith("tempest_podman_u:") ? "podman" : "user"
    property string loginProfile: "user"
    readonly property string profile: page === 2 ? sessionProfile : loginProfile
    onPageChanged: contentItem.contentY = 0
    property string scope: "all"
    property bool custom: scope === "all" || scope === "wine"
    property string runner: custom ? path.text.trim() : ""
    contentWidth: availableWidth
    clip: true
    ColumnLayout {
        width: view.availableWidth
        spacing: 16
        Words {
            visible: !view.supported && view.page !== 2
            text: "This tool requires a running TEMPEST policy and the matching configured store."
            color: Theme.warning
            Layout.fillWidth: true
        }
        Panel {
            Layout.fillWidth: true
            implicitHeight: form.implicitHeight + 48
            ColumnLayout {
                id: form
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 24
                spacing: 16
                enabled: view.supported || view.page === 2
                Words { text: ["", "", "Expected session", "Repair scope", "New login profile", "Packaged policy"][view.page]; size: 19 }
                RowLayout {
                    visible: view.page === 2 || view.page === 4
                    Repeater {
                        model: ["unconfined", "user", "podman"]
                        Btn {
                            required property string modelData
                            text: modelData === "podman" ? "Podman" : modelData === "user" ? "Confined" : "Unconfined"
                            primary: view.profile === modelData
                            onClicked: {
                                if (view.page === 2) view.sessionProfile = modelData
                                else view.loginProfile = modelData
                            }
                        }
                    }
                }
                Words {
                    visible: view.page === 2 || view.page === 4
                    Layout.fillWidth: true
                    text: view.profile === "user" ? "user_t   /   Confined desktop with a single sensitivity level." :
                          view.profile === "podman" ? "user_t   /   Confined desktop with container categories." :
                          "unconfined_t   /   Broad compatibility for desktop applications."
                    subtle: true
                }
                Btn { visible: view.page === 2; text: "Check current session"; onClicked: view.host.request("session", "", view.profile) }
                RowLayout {
                    visible: view.page === 3
                    Repeater {
                        model: ["all","steam","wine","nvidia"]
                        Btn {
                            required property string modelData
                            text: modelData === "all" ? "Steam + Wine" : modelData === "nvidia" ? "NVIDIA" : modelData === "steam" ? "Steam" : "Wine"
                            primary: view.scope === modelData
                            onClicked: view.scope = modelData
                        }
                    }
                }
                Field {
                    id: path
                    visible: view.page === 3 && view.custom
                    Layout.fillWidth: true
                    placeholderText: "Optional absolute path to a Wine runner"
                    Accessible.name: placeholderText
                }
                Words {
                    visible: view.page === 3
                    Layout.fillWidth: true
                    subtle: true
                    text: view.scope === "nvidia" ? "Inspect device nodes before authorizing a system repair." :
                          "Close launchers before repairing files. A custom path limits Wine checks to that runner."
                }
                RowLayout {
                    visible: view.page === 3
                    Btn { text: "Preview labels"; onClicked: view.host.request("labels", view.runner, view.scope, false, true) }
                    Btn { text: "Repair labels"; onClicked: view.host.request("labels", view.runner, view.scope) }
                }
                Field {
                    id: login
                    Layout.fillWidth: true
                    visible: view.page === 4
                    placeholderText: "Linux login name"
                    Accessible.name: placeholderText
                }
                CheckBox { id: repair; visible: view.page === 4; text: "Repair system labels during the trial" }
                RowLayout {
                    visible: view.page === 4
                    enabled: login.text.trim() !== ""
                    Btn { text: "Preview"; onClicked: view.host.request("set", login.text.trim(), view.profile, repair.checked, true) }
                    Btn { text: "Start trial"; onClicked: view.host.request("set", login.text.trim(), view.profile, repair.checked) }
                    Btn { text: "Confirm"; onClicked: view.host.request("confirm", login.text.trim()) }
                    Btn { text: "Roll back"; onClicked: view.host.request("rollback", login.text.trim()) }
                }
                Words {
                    visible: view.page === 5
                    Layout.fillWidth: true
                    text: "Check the store and configuration labels, then import the packaged modules and reload the policy. Local overrides keep their priority. A pending profile trial blocks sync."
                    subtle: true
                }
                RowLayout {
                    visible: view.page === 5
                    Btn { text: "Preview sync"; onClicked: view.host.request("sync", "", "", false, true) }
                    Btn { text: "Sync policy"; onClicked: view.host.request("sync") }
                }
            }
        }
        Panel {
            visible: view.page === 2 || view.page === 4 || (view.page === 3 && (view.scope === "all" || backend.watching))
            Layout.fillWidth: true
            implicitHeight: secondary.implicitHeight + 48
            ColumnLayout {
                id: secondary
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 24
                spacing: 14
                Words { text: view.page === 2 ? "Current session" : view.page === 4 ? "Trial recovery" : "Runtime watcher"; size: 18 }
                Words {
                    visible: view.page === 2
                    text: view.host.info.context || "Unavailable"
                    Layout.fillWidth: true
                    font.family: "monospace"
                    color: Theme.accentText
                }
                Words {
                    Layout.fillWidth: true
                    subtle: true
                    text: view.page === 2 ? "A new login mapping applies to future sessions. If the context looks stale, sign in again with a fresh user manager." :
                          view.page === 4 ? "Keep another administrator signed in. Trials roll back after 15 minutes without confirmation. Restart the session and user manager to see a changed mapping." :
                          "Watch Steam and Wine for updates while this window is open. An existing desktop watcher runs independently."
                }
                RowLayout {
                    visible: view.page === 4
                    enabled: view.supported
                    Btn { text: "List mappings"; onClicked: view.host.request("list") }
                    Btn { text: "Trial status"; onClicked: view.host.request("status") }
                }
                Words {
                    visible: view.page === 3 && backend.watchReport.length > 0
                    text: backend.watchReport
                    size: 12
                    font.family: "monospace"
                    Layout.fillWidth: true
                }
                Btn {
                    visible: view.page === 3
                    text: backend.watching ? "Stop watcher" : "Start watcher"
                    enabled: backend.watching || (view.supported && view.scope === "all")
                    onClicked: backend.watching ? backend.stopWatcher() : view.host.request("watch", view.runner, "all")
                }
            }
        }
    }
}
