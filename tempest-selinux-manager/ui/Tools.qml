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
    readonly property bool watchAvailable: host.info.tools === 1 && host.info.watchService === 1
    readonly property string activeState: backend.watchService.active || ""
    readonly property string startup: backend.watchService.startup || ""
    readonly property bool running: activeState === "active"
    readonly property bool stable: running || activeState === "inactive" || activeState === "failed"
    property string watchError: ""
    function refreshWatch() {
        if (visible && host.page === 3 && watchAvailable) host.request("watch", "", "status")
    }
    property string result: ""
    property bool failed: false
    onScopeChanged: result = ""
    onRunnerChanged: result = ""
    onVisibleChanged: { result = ""; contentItem.contentY = 0; refreshWatch() }
    onSyncChanged: { result = ""; refreshWatch() }
    Connections {
        target: backend
        function onResult(action, success) {
            if (action === "watch") {
                view.watchError = success ? "" : backend.report
                return
            }
            if (!view.visible || (action !== "labels" && action !== "sync" && action !== "syncApplied")) return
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
            visible: !view.sync
            Layout.fillWidth: true
            implicitHeight: watcher.implicitHeight + 44
            ColumnLayout {
                id: watcher
                anchors.fill: parent
                anchors.margins: 22
                spacing: 12
                RowLayout {
                    Words { text: "Background monitoring"; size: 19; Layout.fillWidth: true }
                    Btn {
                        objectName: "refreshWatch"
                        visible: view.watchAvailable
                        text: "Refresh"
                        onClicked: view.refreshWatch()
                    }
                }
                Words {
                    Layout.fillWidth: true
                    subtle: true
                    text: !view.watchAvailable ? "Update the TEMPEST utilities to manage monitoring." :
                          "Repair labels in standard Steam and Wine folders as files change, even after you close TEMPEST. Custom folders are only used for manual scans."
                }
                GridLayout {
                    columns: 3
                    columnSpacing: 20
                    rowSpacing: 8
                    visible: view.watchAvailable && !!view.activeState
                    Layout.fillWidth: true
                    Words { text: "Current session"; Layout.fillWidth: true }
                    Words {
                        text: view.running ? "Running" : view.activeState === "failed" ? "Failed" :
                              view.activeState === "inactive" ? "Stopped" : "Changing…"
                        color: view.running ? Theme.success : view.activeState === "failed" ? Theme.error : Theme.text
                    }
                    Btn {
                        objectName: "toggleWatch"
                        text: view.running ? "Stop" : "Start"
                        Layout.preferredWidth: 96
                        enabled: view.stable && (view.running || view.supported)
                        onClicked: view.host.request("watch", "", view.running ? "stop" : "start")
                    }
                    Words { text: "Start at login"; Layout.fillWidth: true }
                    Words {
                        text: view.startup === "enabled" ? "Enabled" : view.startup === "enabled-runtime" ? "Temporary" : "Disabled"
                        color: view.startup === "enabled" ? Theme.success : Theme.text
                    }
                    Btn {
                        objectName: "toggleWatchLogin"
                        text: view.startup === "enabled" ? "Disable" : "Enable"
                        Layout.preferredWidth: 96
                        enabled: view.stable && (view.startup === "enabled" || view.supported)
                        onClicked: view.host.request("watch", "", view.startup === "enabled" ? "disable" : "enable")
                    }
                }
                Words {
                    Layout.fillWidth: true
                    visible: view.watchAvailable && (!!view.watchError || view.activeState === "failed" || !view.stable)
                    text: view.watchError ? view.watchError :
                          view.activeState === "failed" ? "Monitoring failed. Check that the TEMPEST policy is running and your user services are unconfined." :
                          backend.busy ? "Checking monitoring…" : "Refresh to check the latest status."
                    color: view.watchError || view.activeState === "failed" ? Theme.warning : Theme.textMuted
                }
            }
        }
    }
}
