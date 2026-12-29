import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: view
    objectName: "loginPage"
    required property var host
    readonly property var saved: backend.profile
    readonly property bool loaded: !!saved.login
    readonly property bool supported: host.info.tools === 1 && host.info.store === "tempest" && host.localItems.length > 0
    readonly property bool trial: loaded && saved.pending !== "none" && saved.pending !== "other"
    readonly property string current: (host.info.context || "").split(":")[0]
    readonly property bool unchanged: !!saved.mapping && saved.mapping.user === choice + "_u" &&
                                      saved.mapping.range === (choice === "user" ? "s0" : "s0-s0:c0.c1023")
    property string choice: ""
    property bool permanent: false
    property string message: ""
    property bool error: false
    function title(user) {
        return user === "user_u" ? "Confined" : user === "unconfined_u" ? "Unconfined" :
               user === "tempest_podman_u" ? "Custom confined profile" : "Other or unavailable"
    }
    function mapping(row) {
        return row ? title(row.user) : "Inherited from the system"
    }
    function send(action, preview=false) {
        host.request(action, "", trial ? saved.pending : choice, !trial && repair.checked, preview)
    }
    Connections {
        target: backend
        function onResult(action, success) {
            if (!view.visible || action === "overview") return
            view.error = !success
            if (!success) {
                view.message = backend.report
                return
            }
            view.message = ({
                inspect: "",
                profilePreview: "Login checks passed. Test your keyboard, mouse and administrator access after signing in.",
                permanent: "Saved permanently. Sign in with fresh user services to use the profile. No confirmation is needed.",
                rollback: "Previous profile restored. Sign in again with fresh user services.",
                confirm: "Trial confirmed. Your profile will stay in place."
            })[action] || ""
            if (action !== "profilePreview") {
                view.choice = ""
                view.permanent = false
                repair.checked = false
            }
        }
    }
    contentWidth: availableWidth
    clip: true
    ColumnLayout {
        width: view.availableWidth
        spacing: 16
        Panel {
            Layout.fillWidth: true
            implicitHeight: account.implicitHeight + 44
            ColumnLayout {
                id: account
                anchors.fill: parent
                anchors.margins: 22
                spacing: 10
                RowLayout {
                    Glyph { kind: 4; ink: Theme.accentText }
                    Words { text: backend.login || "Unknown account"; size: 20; Layout.fillWidth: true }
                    Btn {
                        text: view.loaded ? "Reload profile" : "Load saved profile"
                        primary: !view.loaded
                        enabled: view.supported && !!backend.login
                        onClicked: view.send("inspect")
                    }
                }
                RowLayout {
                    Words { text: "This session"; subtle: true; Layout.preferredWidth: 140 }
                    Words { text: view.title(view.current); Layout.fillWidth: true }
                }
                RowLayout {
                    Words { text: "Next login"; subtle: true; Layout.preferredWidth: 140 }
                    Words { text: view.loaded ? view.mapping(view.saved.mapping) : "Not checked"; Layout.fillWidth: true }
                }
                Words {
                    visible: !view.loaded || view.saved.pending === "other"
                    Layout.fillWidth: true
                    color: view.supported && !view.loaded ? Theme.textMuted : Theme.warning
                    text: !view.supported ? "Install matching TEMPEST utilities and policy to change profiles." :
                          view.loaded ? "Another account has an active trial. Reload after it ends." :
                          "Authorize a check of your saved profile and any active trial before making changes."
                }
            }
        }
        Words {
            visible: !!view.message
            text: view.message
            color: view.error ? Theme.error : Theme.success
            Layout.fillWidth: true
        }
        Panel {
            visible: view.trial
            Layout.fillWidth: true
            implicitHeight: recovery.implicitHeight + 44
            border.color: Theme.warning
            ColumnLayout {
                id: recovery
                anchors.fill: parent
                anchors.margins: 22
                spacing: 14
                Words { text: "Trial pending"; size: 19; color: Theme.warning }
                Words {
                    Layout.fillWidth: true
                    text: "Automatic rollback is scheduled 15 minutes after activation or boot. Test a fresh login and confirm while it works. Saving permanently skips the session check and cancels recovery."
                }
                Words { text: "Previous profile   ·   " + view.mapping(view.saved.previous); subtle: true }
                RowLayout {
                    Btn { text: "Confirm trial"; primary: true; onClicked: view.send("confirm") }
                    Btn { text: "Roll back"; onClicked: view.send("rollback") }
                    Btn { visible: view.saved.pending !== "podman"; text: "Save permanently"; onClicked: view.send("permanent") }
                }
            }
        }
        Panel {
            visible: view.loaded && view.saved.pending === "none"
            Layout.fillWidth: true
            implicitHeight: editor.implicitHeight + 44
            ColumnLayout {
                id: editor
                anchors.fill: parent
                anchors.margins: 22
                spacing: 14
                Words { text: "Choose your next login"; size: 19 }
                RowLayout {
                    spacing: 12
                    Repeater {
                        model: ["unconfined", "user"]
                        Button {
                            id: card
                            objectName: modelData + "Choice"
                            required property string modelData
                            readonly property bool confined: modelData === "user"
                            readonly property bool selected: view.choice === modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 105
                            Accessible.name: label.text
                            Accessible.checked: selected
                            onClicked: { view.choice = modelData; view.message = "" }
                            background: Panel {
                                color: card.selected ? Theme.selection : card.hovered ? Theme.containerHighest : Theme.containerHigh
                                border.color: card.selected || card.visualFocus ? Theme.accentText : Theme.outline
                                radius: Theme.radiusSmall
                            }
                            contentItem: ColumnLayout {
                                spacing: 6
                                Item { Layout.fillHeight: true }
                                RowLayout {
                                    Layout.leftMargin: 10
                                    Words { id: label; text: card.confined ? "Confined" : "Unconfined"; size: 17; Layout.fillWidth: true }
                                    Words { text: card.selected ? "✓" : ""; color: Theme.accentText; Layout.rightMargin: 10 }
                                }
                                Words {
                                    Layout.leftMargin: 10
                                    Layout.rightMargin: 10
                                    Layout.fillWidth: true
                                    subtle: !card.selected
                                    size: 13
                                    text: card.confined ? "Experimental. Desktop input and administrator commands may fail." :
                                          "Broader access for desktop apps and everyday use."
                                }
                                Item { Layout.fillHeight: true }
                            }
                        }
                    }
                }
                RowLayout {
                    Btn { text: "15-minute trial"; primary: !view.permanent; onClicked: view.permanent = false }
                    Btn { objectName: "permanentMode"; text: "Permanent"; primary: view.permanent; onClicked: view.permanent = true }
                }
                Words {
                    Layout.fillWidth: true
                    color: view.permanent && !view.unchanged ? Theme.warning : Theme.textMuted
                    text: view.unchanged ? "This profile is already saved for your next login." : view.permanent ? "No automatic rollback. Keep a separate administrator signed in to switch back." :
                          "Sign in again and confirm within 15 minutes or your previous profile will be restored."
                }
                CheckBox { id: repair; text: "Also repair system labels (persists after rollback)" }
                RowLayout {
                    enabled: !!view.choice && !view.unchanged
                    Btn { text: "Check readiness"; onClicked: view.send(view.permanent ? "permanent" : "set", true) }
                    Btn { objectName: "saveProfile"; text: view.permanent ? "Save permanently" : "Start trial"; primary: true; onClicked: view.send(view.permanent ? "permanent" : "set") }
                }
            }
        }
    }
}
