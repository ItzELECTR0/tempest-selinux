import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: view
    required property var host
    readonly property bool supported: host.localItems.length > 0 && host.info.store === "tempest" && host.info.tools === 1
    readonly property bool sync: host.page === 5
    property string scope: "all"
    readonly property bool custom: scope === "all" || scope === "wine"
    readonly property string runner: custom && advanced.checked ? path.text.trim() : ""
    property string result: ""
    property bool failed: false
    onScopeChanged: result = ""
    onRunnerChanged: result = ""
    onVisibleChanged: { result = ""; contentItem.contentY = 0 }
    onSyncChanged: result = ""
    Connections {
        target: backend
        function onResult(action, success) {
            if (!view.visible || (action !== "labels" && action !== "sync" && action !== "syncApplied" && action !== "watch")) return
            view.failed = !success
            view.result = backend.report
        }
    }
    contentWidth: availableWidth
    clip: true
    ColumnLayout {
        width: view.availableWidth
        spacing: 16
        Words {
            visible: !view.supported
            text: "Install matching TEMPEST utilities and make sure the TEMPEST policy is configured and running."
            color: Theme.warning
            Layout.fillWidth: true
        }
        Panel {
            Layout.fillWidth: true
            implicitHeight: form.implicitHeight + 44
            ColumnLayout {
                id: form
                anchors.fill: parent
                anchors.margins: 22
                spacing: 16
                enabled: view.supported
                Words { text: view.sync ? "Reload the installed policy" : "What would you like to check?"; size: 19 }
                RowLayout {
                    visible: !view.sync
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
                Words {
                    Layout.fillWidth: true
                    subtle: true
                    text: view.sync ? "Use this after a policy update if settings are missing. Sync repairs system labels and reloads the packaged rules. Local overrides keep their priority." :
                          view.scope === "nvidia" ? "Check graphics device labels. Repair requires administrator approval." :
                          "Check for missing or incorrect game file labels. Close launchers before repairing files."
                }
                Words {
                    visible: view.sync
                    Layout.fillWidth: true
                    color: Theme.warning
                    text: "Temporary settings may reset. Finish any login trial before syncing."
                }
                CheckBox {
                    id: advanced
                    visible: !view.sync && view.custom
                    text: "Check only a specific Wine runner"
                }
                Field {
                    id: path
                    visible: advanced.visible && advanced.checked
                    Layout.fillWidth: true
                    placeholderText: "Full path to the Wine runner folder"
                    Accessible.name: placeholderText
                }
                RowLayout {
                    enabled: !path.visible || view.runner.startsWith("/")
                    Btn {
                        objectName: "checkTool"
                        text: view.sync ? "Preview sync" : "Check labels"
                        primary: true
                        onClicked: view.sync ? view.host.request("sync", "", "", false, true) :
                                              view.host.request("labels", view.runner, view.scope, false, true)
                    }
                    Btn {
                        text: view.sync ? "Sync policy" : "Repair labels"
                        onClicked: view.sync ? view.host.request("sync") : view.host.request("labels", view.runner, view.scope)
                    }
                }
                Words {
                    Layout.fillWidth: true
                    visible: !!view.result
                    text: view.result
                    color: view.failed ? Theme.error : Theme.accentText
                }
            }
        }
        Panel {
            visible: !view.sync && (view.scope === "all" || backend.watching)
            Layout.fillWidth: true
            implicitHeight: watcher.implicitHeight + 44
            ColumnLayout {
                id: watcher
                anchors.fill: parent
                anchors.margins: 22
                spacing: 12
                RowLayout {
                    Words { text: "Automatic repairs"; size: 18; Layout.fillWidth: true }
                    Btn {
                        text: backend.watching ? "Stop monitoring" : "Start monitoring"
                        enabled: backend.watching || (view.supported && (!path.visible || view.runner.startsWith("/")))
                        onClicked: backend.watching ? backend.stopWatcher() : view.host.request("watch", view.runner, "all")
                    }
                }
                Words {
                    Layout.fillWidth: true
                    subtle: true
                    text: "Repair labels after updates while this window is open. This leaves any separate desktop watcher running."
                }
                Words {
                    visible: backend.watching || !!backend.watchReport
                    text: backend.watching ? "Monitoring for updates" : backend.watchReport
                    color: backend.watching ? Theme.success : Theme.text
                    Layout.fillWidth: true
                }
            }
        }
    }
}
