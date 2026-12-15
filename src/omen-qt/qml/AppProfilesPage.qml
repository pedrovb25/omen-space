import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Gestor de perfiles": per-application power and fan profiles, as in the GTK page.
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing

    property var profiles: []
    property bool loaded: false
    opacity: loaded || !app.daemonOnline ? 1 : 0

    function reload() {
        app.callJson("AppProfiles", "GetProfiles", [], function(ok, list) {
            loaded = true
            profiles = ok && Array.isArray(list) ? list : []
        })
    }
    Component.onCompleted: {
        const st = app.userSettings()
        enableRow.checked = st.app_profiles_enabled !== undefined ? st.app_profiles_enabled : true
        reload()
    }
    function iconFor(name) {
        if (["cyberpunk2077", "cs2", "dota2", "eldenring", "witcher3", "steam"].includes(name)) return "applications-games-symbolic"
        if (name === "code") return "document-edit-symbolic"
        if (name === "firefox") return "internet-web-browser-symbolic"
        if (name === "spotify") return "applications-multimedia-symbolic"
        if (name === "blender") return "applications-graphics-symbolic"
        return "application-x-executable"
    }

    Item { implicitHeight: Kirigami.Units.largeSpacing }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        PageHeader { title: page.app.t("title_app_profiles"); description: page.app.t("app_profiles_desc") }

        Card {
            Layout.fillWidth: true
            padding: Kirigami.Units.largeSpacing * 2
            SwitchRow {
                id: enableRow
                width: parent.width
                showSeparator: false
                title: page.app.t("enable_profiles")
                subtitle: page.app.t("enable_profiles_sub")
                onToggled: on => {
                    page.app.setSettingsKey("app_profiles_enabled", on)
                    page.app.call("Power", "SetAppProfilesEnabled", [["b", on]])
                }
            }
        }

        SettingsGroup {
            title: page.app.t("defined_profiles")
            description: page.app.t("defined_profiles_desc")
            QQC2.Label {
                visible: page.profiles.length === 0
                text: "—"
                color: Kirigami.Theme.disabledTextColor
                Layout.alignment: Qt.AlignHCenter
            }
            Repeater {
                model: page.profiles
                ActionRow {
                    required property var modelData
                    required property int index
                    showSeparator: index > 0
                    hoverEnabled: false
                    iconName: page.iconFor(modelData.process_name)
                    title: modelData.process_name
                    subtitle: page.app.t("profile_fmt") + ": " + modelData.power_profile + "  ·  "
                              + page.app.t("fan_fmt") + ": " + modelData.fan_mode
                    Rectangle {
                        readonly property color c: modelData.power_profile === "Performance" ? Kirigami.Theme.neutralTextColor
                                                 : modelData.power_profile === "Eco" ? Kirigami.Theme.positiveTextColor
                                                 : Kirigami.Theme.disabledTextColor
                        implicitWidth: pb.implicitWidth + Kirigami.Units.largeSpacing * 2
                        implicitHeight: pb.implicitHeight + Kirigami.Units.smallSpacing * 2
                        radius: height / 2
                        color: Qt.alpha(c, 0.15)
                        QQC2.Label { id: pb; anchors.centerIn: parent; text: modelData.power_profile; color: parent.c; font.weight: Font.DemiBold }
                    }
                    QQC2.ToolButton {
                        icon.name: "user-trash-symbolic"
                        icon.color: Kirigami.Theme.negativeTextColor
                        QQC2.ToolTip.text: page.app.t("btn_delete") !== "btn_delete" ? page.app.t("btn_delete") : ""
                        onClicked: page.app.call("AppProfiles", "RemoveProfile", [["s", modelData.process_name]], function() { page.reload() })
                    }
                }
            }
        }

        Card {
            Layout.fillWidth: true
            padding: Kirigami.Units.largeSpacing * 2
            ActionRow {
                width: parent.width
                showSeparator: false
                iconName: "list-add-symbolic"
                title: page.app.t("add_profile")
                subtitle: page.app.t("add_profile_sub")
                chevron: true
                onClicked: addDialog.open()
            }
        }

        SettingsGroup {
            title: page.app.t("detect_method")
            ComboRow {
                showSeparator: false
                title: page.app.t("window_detect")
                subtitle: page.app.t("window_detect_sub")
                model: [page.app.t("proc_name"), page.app.t("wm_class"), page.app.t("app_id_wayland")]
                currentIndex: 2
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }

    // Add-profile dialog.
    Kirigami.Dialog {
        id: addDialog
        title: page.app.t("add_profile")
        padding: Kirigami.Units.gridUnit
        preferredWidth: Kirigami.Units.gridUnit * 24
        standardButtons: Kirigami.Dialog.Cancel | Kirigami.Dialog.Apply
        onOpened: { procField.text = ""; powerBox.currentIndex = 1; fanBox.currentIndex = 0; procField.forceActiveFocus() }
        onApplied: {
            const proc = procField.text.trim()
            if (proc !== "") {
                page.app.call("AppProfiles", "AddProfile",
                    [["s", proc], ["s", ["Eco", "Balanced", "Performance"][powerBox.currentIndex]], ["s", ["Auto", "Max", "Custom"][fanBox.currentIndex]]],
                    function() { page.reload() })
            }
            close()
        }
        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            RowLayout {
                Layout.fillWidth: true
                QQC2.TextField { id: procField; placeholderText: "Process Name (e.g. firefox)"; Layout.fillWidth: true }
                QQC2.Button {
                    icon.name: "system-search-symbolic"
                    QQC2.ToolTip.text: page.app.t("browse_apps"); QQC2.ToolTip.visible: hovered
                    onClicked: pickDialog.open()
                }
            }
            GridLayout {
                columns: 2
                columnSpacing: Kirigami.Units.largeSpacing
                Layout.fillWidth: true
                QQC2.Label { text: page.app.t("profile_fmt") }
                QQC2.ComboBox { id: powerBox; model: ["Eco", "Balanced", "Performance"]; Layout.fillWidth: true }
                QQC2.Label { text: page.app.t("fan_fmt") }
                QQC2.ComboBox { id: fanBox; model: ["Auto", "Max", "Custom"]; Layout.fillWidth: true }
            }
        }
    }

    // Application picker: installed apps, searchable; picks the executable name.
    Kirigami.Dialog {
        id: pickDialog
        title: page.app.t("select_app")
        padding: 0
        preferredWidth: Kirigami.Units.gridUnit * 30
        preferredHeight: Kirigami.Units.gridUnit * 26
        standardButtons: Kirigami.Dialog.Cancel
        property var apps: []
        onOpened: { if (!apps.length) apps = page.app.desktopApps(); search.text = ""; search.forceActiveFocus() }
        ColumnLayout {
            spacing: 0
            Kirigami.SearchField {
                id: search
                placeholderText: page.app.t("search_apps")
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
            }
            QQC2.ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ListView {
                    clip: true
                    model: {
                        const q = search.text.toLowerCase()
                        return q ? pickDialog.apps.filter(a => a.name.toLowerCase().includes(q) || a.bin.toLowerCase().includes(q)) : pickDialog.apps
                    }
                    delegate: QQC2.ItemDelegate {
                        required property var modelData
                        width: ListView.view.width
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.largeSpacing
                            Kirigami.Icon {
                                source: modelData.icon || "application-x-executable"
                                fallback: "application-x-executable"
                                Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                                Layout.preferredHeight: Layout.preferredWidth
                            }
                            ColumnLayout {
                                spacing: 0
                                Layout.fillWidth: true
                                QQC2.Label { text: modelData.name; elide: Text.ElideRight; Layout.fillWidth: true }
                                QQC2.Label { text: modelData.bin; color: Kirigami.Theme.disabledTextColor; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                        }
                        onClicked: { procField.text = modelData.bin; pickDialog.close() }
                    }
                }
            }
        }
    }
}
