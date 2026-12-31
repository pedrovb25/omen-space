import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Perfiles de juegos": falcond's profiles (Nobara's game-mode daemon). Shows the one in use,
// the installed ones, and creates, edits and deletes the user's, which falcond reloads itself.
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing

    property var info: ({ installed: true, running: true, writable: true, status: {}, profiles: [] })
    property string _last: ""
    readonly property string active: info.status.active || ""
    readonly property var queued: info.status.queued || []
    readonly property var shown: {
        const q = search.text.trim().toLowerCase()
        return q ? info.profiles.filter(p => p.file.toLowerCase().includes(q) || p.name.toLowerCase().includes(q)) : info.profiles
    }

    // Small text files, read only while this page is on screen.
    function reload() {
        const text = app.falcondState()
        if (text === _last) return
        _last = text
        info = JSON.parse(text)
    }
    Component.onCompleted: {
        reload()
        // Test helper: a screenshot path containing "dialog" captures the editor ("dialogedit":
        // with a system profile).
        if (app.screenshotPath().indexOf("dialog") >= 0) {
            if (app.screenshotPath().indexOf("dialogedit") >= 0) editor.edit(info.profiles.find(p => p.scx_sched !== "none") || info.profiles[0])
            else editor.create()
            app.captureItem = editor.contentItem
        }
    }
    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: page.app.currentPage === "appprof" && page.app.visible && page.app.visibility !== Window.Minimized
        onTriggered: page.reload()
    }

    function describe(p) {
        const parts = [p.name === "Proton" ? app.t("gp_proton_sub") : p.name]
        if (p.performance_mode !== false) parts.push(app.t("mode_performance"))
        if (p.scx_sched && p.scx_sched !== "none") parts.push(app.t("gp_sched") + ": " + p.scx_sched)
        return parts.join("  ·  ")
    }
    function errorText(e) {
        const known = ["name", "chars", "exists", "permission"]
        return known.includes(e) ? app.t("gp_err_" + e) : e
    }

    component Pill: Rectangle {
        property string text
        property color tint: Kirigami.Theme.disabledTextColor
        implicitWidth: pillLabel.implicitWidth + Kirigami.Units.largeSpacing * 2
        implicitHeight: pillLabel.implicitHeight + Kirigami.Units.smallSpacing * 2
        radius: height / 2
        color: Qt.alpha(tint, 0.15)
        QQC2.Label {
            id: pillLabel
            anchors.centerIn: parent
            text: parent.text
            color: parent.tint
            font.weight: Font.DemiBold
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.88
        }
    }

    Item { implicitHeight: Kirigami.Units.largeSpacing }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        PageHeader { title: page.app.t("nav_game_profiles"); description: page.app.t("gp_desc") }

        // In use now.
        Card {
            Layout.fillWidth: true
            ColumnLayout {
                width: parent.width
                spacing: Kirigami.Units.largeSpacing
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.gridUnit
                    Kirigami.Icon {
                        source: "input-gamepad-symbolic"
                        isMask: true
                        color: page.active ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor
                        opacity: page.active ? 1 : 0.6
                        Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                        Layout.preferredHeight: Layout.preferredWidth
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Kirigami.Heading {
                            text: page.active || page.app.t("gp_none_active")
                            level: 3
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        QQC2.Label {
                            text: !page.info.installed ? page.app.t("gp_not_installed")
                                : !page.info.running ? page.app.t("gp_stopped")
                                : !page.active ? page.app.t("gp_none_active_sub")
                                : page.info.status.performance ? page.app.t("gp_active_perf") : page.app.t("gp_active_sub")
                            color: Kirigami.Theme.disabledTextColor
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }
                    Pill {
                        text: page.active ? page.app.t("gp_in_use") : page.info.running ? page.app.t("gp_waiting") : page.app.t("gp_off")
                        tint: page.active ? Kirigami.Theme.positiveTextColor
                            : page.info.running ? Kirigami.Theme.disabledTextColor : Kirigami.Theme.neutralTextColor
                    }
                }
                QQC2.Label {
                    visible: page.queued.length > 0
                    text: page.app.t("gp_queued") + ": " + page.queued.join(", ")
                    color: Kirigami.Theme.disabledTextColor
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: page.info.installed && !page.info.writable
            type: Kirigami.MessageType.Warning
            text: page.app.t("gp_err_permission")
        }

        // Installed profiles.
        ColumnLayout {
            Layout.fillWidth: true
            visible: page.info.installed
            spacing: Kirigami.Units.largeSpacing
            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Heading {
                    text: page.app.t("gp_installed") + "  (" + page.info.profiles.length + ")"
                    level: 4
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                Kirigami.SearchField {
                    id: search
                    placeholderText: page.app.t("gp_search")
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 12
                }
                QQC2.Button {
                    text: page.app.t("gp_new")
                    icon.name: "list-add-symbolic"
                    enabled: page.info.writable
                    onClicked: editor.create()
                }
            }
            Card {
                Layout.fillWidth: true
                ColumnLayout {
                    width: parent.width
                    spacing: 0
                    QQC2.Label {
                        visible: page.shown.length === 0
                        text: page.app.t("gp_no_match")
                        color: Kirigami.Theme.disabledTextColor
                        Layout.alignment: Qt.AlignHCenter
                    }
                    Repeater {
                        model: page.shown
                        ActionRow {
                            id: entry
                            required property var modelData
                            required property int index
                            readonly property bool inUse: page.active !== "" && page.active.toLowerCase() === modelData.name.toLowerCase()
                            showSeparator: index > 0
                            iconName: "input-gamepad-symbolic"
                            title: modelData.file
                            subtitle: page.describe(modelData)
                            onClicked: editor.edit(modelData)
                            Pill {
                                visible: entry.inUse
                                text: page.app.t("gp_in_use")
                                tint: Kirigami.Theme.positiveTextColor
                            }
                            Pill {
                                text: !entry.modelData.user ? page.app.t("gp_system")
                                    : entry.modelData.replaces ? page.app.t("gp_modified") : page.app.t("gp_yours")
                                tint: entry.modelData.user ? Kirigami.Theme.highlightColor : Kirigami.Theme.disabledTextColor
                            }
                            QQC2.ToolButton {
                                // Keeps its place on system rows so the badges stay aligned.
                                opacity: entry.modelData.user ? 1 : 0
                                enabled: entry.modelData.user && page.info.writable
                                icon.name: entry.modelData.replaces ? "edit-undo-symbolic" : "user-trash-symbolic"
                                QQC2.ToolTip.text: entry.modelData.replaces ? page.app.t("gp_restore") : page.app.t("delete")
                                QQC2.ToolTip.visible: hovered
                                Accessible.name: QQC2.ToolTip.text
                                onClicked: removeDialog.ask(entry.modelData)
                            }
                            QQC2.ToolButton {
                                enabled: page.info.writable
                                icon.name: "document-edit-symbolic"
                                QQC2.ToolTip.text: page.app.t("gp_edit")
                                QQC2.ToolTip.visible: hovered
                                Accessible.name: QQC2.ToolTip.text
                                onClicked: editor.edit(entry.modelData)
                            }
                        }
                    }
                }
            }
            QQC2.Label {
                text: page.app.t("gp_note")
                opacity: 0.6
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.85
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }

    // Delete a profile of the user's, or drop the changes made to a system one.
    Kirigami.PromptDialog {
        id: removeDialog
        property var target: ({})
        function ask(p) { target = p; failure.visible = false; open() }
        title: target.replaces ? page.app.t("gp_restore") : page.app.t("gp_delete_title")
        subtitle: (target.replaces ? page.app.t("gp_restore_msg") : page.app.t("gp_delete_msg")).replace("{}", target.file || "")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action { text: page.app.t("btn_cancel"); onTriggered: removeDialog.close() },
            Kirigami.Action {
                text: removeDialog.target.replaces ? page.app.t("gp_restore") : page.app.t("delete")
                icon.name: removeDialog.target.replaces ? "edit-undo-symbolic" : "user-trash-symbolic"
                onTriggered: {
                    const e = page.app.falcondDelete(removeDialog.target.file)
                    removeDialog.close()
                    page.reload()
                    if (e) { failure.text = page.errorText(e); failure.visible = true }
                }
            }
        ]
    }
    Kirigami.InlineMessage {
        id: failure
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        type: Kirigami.MessageType.Error
        showCloseButton: true
    }

    // New profile / edit profile.
    Kirigami.Dialog {
        id: editor
        property var base: ({})
        readonly property bool creating: !base.file
        // The executable is what ties a changed system profile to the original.
        readonly property bool fixedName: !creating && (!base.user || base.replaces === true)
        readonly property var scheds: ["none"].concat(page.info.status.schedulers || [])
        readonly property var modes: ["default", "gaming", "power", "latency", "server"]
        readonly property var caches: ["none", "cache", "freq"]

        function load(p) {
            base = p
            nameField.text = p.name || ""
            perf.checked = p.performance_mode !== false
            idle.checked = p.idle_inhibit === true
            dmem.checked = p.dmem_protect === true
            split.checked = p.disable_split_lock === true
            sched.model = scheds.map((s, i) => i === 0 ? page.app.t("gp_sched_none") : s)
            sched.currentIndex = Math.max(0, scheds.indexOf(p.scx_sched || "none"))
            schedMode.currentIndex = Math.max(0, modes.indexOf(p.scx_sched_props || "default"))
            vcache.currentIndex = Math.max(0, caches.indexOf(p.vcache_mode || "none"))
            startField.text = p.start_script || ""
            stopField.text = p.stop_script || ""
            problem.text = ""
            open()
        }
        // A game's own profile replaces the general Proton one, so start from its settings.
        function create() {
            const proton = page.info.profiles.find(p => p.name === "Proton")
            load(Object.assign({ performance_mode: true }, proton || {}, { name: "", file: "", user: false, replaces: false, start_script: "", stop_script: "" }))
            nameField.forceActiveFocus()
        }
        function edit(p) { if (page.info.writable) load(p) }
        function save() {
            const p = Object.assign({}, base, {
                file: base.file || "",
                name: nameField.text.trim(),
                performance_mode: perf.checked,
                idle_inhibit: idle.checked,
                dmem_protect: dmem.checked,
                disable_split_lock: split.checked,
                scx_sched: scheds[sched.currentIndex],
                scx_sched_props: sched.currentIndex > 0 ? modes[schedMode.currentIndex] : "",
                vcache_mode: caches[vcache.currentIndex],
                start_script: startField.text.trim(),
                stop_script: stopField.text.trim()
            })
            const e = page.app.falcondSave(p)
            if (e) { problem.text = page.errorText(e); return }
            close()
            page.reload()
        }

        title: creating ? page.app.t("gp_new") : page.app.t("gp_edit") + ": " + base.file
        padding: Kirigami.Units.gridUnit
        preferredWidth: Kirigami.Units.gridUnit * 32
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action { text: page.app.t("btn_cancel"); icon.name: "dialog-cancel-symbolic"; onTriggered: editor.close() },
            Kirigami.Action {
                text: page.app.t("save")
                icon.name: "document-save-symbolic"
                enabled: nameField.text.trim() !== ""
                onTriggered: editor.save()
            }
        ]

        ColumnLayout {
            spacing: 0
            Kirigami.InlineMessage {
                id: problem
                Layout.fillWidth: true
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                visible: text !== ""
                type: Kirigami.MessageType.Error
            }
            QQC2.Label { text: page.app.t("gp_exe"); font.weight: Font.Medium }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing
                QQC2.TextField {
                    id: nameField
                    placeholderText: page.app.t("gp_exe_hint")
                    readOnly: editor.fixedName
                    opacity: readOnly ? 0.7 : 1
                    Layout.fillWidth: true
                }
                QQC2.Button {
                    visible: !editor.fixedName
                    text: page.app.t("gp_running")
                    icon.name: "input-gamepad-symbolic"
                    onClicked: { gamesMenu.games = page.app.runningGames(); gamesMenu.popup(this, 0, height) }
                    QQC2.Menu {
                        id: gamesMenu
                        property var games: []
                        QQC2.MenuItem { visible: gamesMenu.games.length === 0; height: visible ? implicitHeight : 0; enabled: false; text: page.app.t("gp_running_none") }
                        Instantiator {
                            model: gamesMenu.games
                            delegate: QQC2.MenuItem { required property string modelData; text: modelData; onTriggered: nameField.text = modelData }
                            onObjectAdded: (index, object) => gamesMenu.addItem(object)
                            onObjectRemoved: (index, object) => gamesMenu.removeItem(object)
                        }
                    }
                }
            }
            QQC2.Label {
                text: editor.fixedName ? page.app.t("gp_fixed_name") : page.app.t("gp_exe_sub")
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing
            }
            SwitchRow { id: perf; title: page.app.t("gp_perf"); subtitle: page.app.t("gp_perf_sub") }
            SwitchRow { id: idle; title: page.app.t("gp_idle"); subtitle: page.app.t("gp_idle_sub") }
            SwitchRow { id: dmem; title: page.app.t("gp_dmem"); subtitle: page.app.t("gp_dmem_sub") }
            SwitchRow { id: split; title: page.app.t("gp_split"); subtitle: page.app.t("gp_split_sub") }
            ComboRow {
                id: sched
                title: page.app.t("gp_sched")
                subtitle: page.app.t("gp_sched_sub")
                onActivated: index => currentIndex = index
            }
            ComboRow {
                id: schedMode
                visible: sched.currentIndex > 0
                title: page.app.t("gp_sched_mode")
                model: ["default", "gaming", "power", "latency", "server"].map(m => page.app.t("gp_mode_" + m))
            }
            ComboRow {
                id: vcache
                visible: page.info.vcache === true    // only Ryzen X3D has it
                title: "3D V-Cache"
                model: [page.app.t("gp_sched_none"), "cache", "freq"]
            }
            Kirigami.Separator { Layout.fillWidth: true; opacity: 0.6 }
            QQC2.Label { text: page.app.t("gp_start"); font.weight: Font.Medium; Layout.topMargin: Kirigami.Units.largeSpacing }
            QQC2.TextField { id: startField; placeholderText: page.app.t("gp_optional"); Layout.fillWidth: true; Layout.topMargin: Kirigami.Units.smallSpacing }
            QQC2.Label { text: page.app.t("gp_stop"); font.weight: Font.Medium; Layout.topMargin: Kirigami.Units.largeSpacing }
            QQC2.TextField { id: stopField; placeholderText: page.app.t("gp_optional"); Layout.fillWidth: true; Layout.topMargin: Kirigami.Units.smallSpacing }
        }
    }
}
