import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Ajustes", laid out like the 2.9.0 window: General | Actualizaciones | Diagnóstico tabs.
// General: appearance and language, behaviour, hardware, maintenance, daemon and about.
// The charge limit moved to the Batería page. Values live in ~/.config/omenspace/settings.json
// (shared with the GTK window) or in the daemon.
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing

    property int themeIndex: 0
    function plain(s) { return s.replace(/&amp;/g, "&") }

    Component.onCompleted: {
        const st = app.userSettings()
        zoneRow.currentIndex = st.zone_override || 0
        themeIndex = st.appearance_mode || 0
        scaleSpin.value = Math.round((st.ui_scale || 1.0) * 100)
        langRow.currentIndex = app.language()
        autostartRow.checked = st.autostart !== undefined ? st.autostart : true
        startupRow.currentIndex = st.startup_profile || 0
        thermalAlertsRow.checked = st.thermal_alerts !== undefined ? st.thermal_alerts : true
        thermalProtRow.checked = st.thermal_protection !== undefined ? st.thermal_protection : true
        // The daemon is the truth for thermal protection.
        app.callJson("Fan", "GetFanInfo", [], function(ok, info) {
            if (ok && info && info.thermal_protection_enabled !== undefined)
                thermalProtRow.checked = info.thermal_protection_enabled
        })
    }

    Item { implicitHeight: Kirigami.Units.largeSpacing }

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit
        PageHeader { title: page.app.t("title_settings"); description: page.app.t("settings_desc") }
        SegmentedTabs {
            model: [page.app.t("tab_general"), page.app.t("tab_updates"), page.app.t("tab_diagnostics")]
            currentIndex: page.app.settingsTab
            onActivated: index => page.app.settingsTab = index
            Layout.alignment: Qt.AlignTop
        }
    }

    // ── General ──────────────────────────────────────────────────────────
    ColumnLayout {
        visible: page.app.settingsTab === 0
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        SettingsGroup {
            title: page.app.t("appearance_and_lang")
            // Theme as a pill switcher (saved only: the Qt window follows the KDE colours).
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.largeSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.gridUnit
                Kirigami.Icon {
                    source: "weather-clear-night-symbolic"
                    isMask: true
                    color: Kirigami.Theme.textColor
                    opacity: 0.85
                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                    Layout.preferredHeight: Layout.preferredWidth
                    Layout.rightMargin: -Kirigami.Units.smallSpacing
                }
                ColumnLayout {
                    spacing: 2
                    Layout.fillWidth: true
                    QQC2.Label { text: page.app.t("appearance_mode"); font.weight: Font.Medium; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                    QQC2.Label {
                        text: page.app.t("appearance_mode_sub")
                        color: Kirigami.Theme.disabledTextColor
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
                SegmentedTabs {
                    model: [page.app.t("theme_auto"), page.app.t("theme_light"), page.app.t("theme_dark")]
                    currentIndex: page.themeIndex
                    onActivated: index => { page.themeIndex = index; page.app.setSettingsKey("appearance_mode", index) }
                }
            }
            ColumnLayout {
                spacing: 0
                Layout.fillWidth: true
                Kirigami.Separator { Layout.fillWidth: true; opacity: 0.6 }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    Layout.bottomMargin: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.gridUnit
                    Kirigami.Icon {
                        source: "zoom-in-symbolic"
                        isMask: true
                        color: Kirigami.Theme.textColor
                        opacity: 0.85
                        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                        Layout.preferredHeight: Layout.preferredWidth
                        Layout.rightMargin: -Kirigami.Units.smallSpacing
                    }
                    ColumnLayout {
                        spacing: 2
                        Layout.fillWidth: true
                        QQC2.Label { text: page.app.t("ui_scale"); font.weight: Font.Medium; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                        QQC2.Label {
                            text: page.app.t("ui_scale_sub")
                            color: Kirigami.Theme.disabledTextColor
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }
                    QQC2.SpinBox {
                        id: scaleSpin
                        from: 80; to: 200; stepSize: 10
                        textFromValue: (v) => v + " %"
                        valueFromText: (t) => parseInt(t)
                        // Saved now, applied the next time the window opens.
                        onValueModified: page.app.setSettingsKey("ui_scale", value / 100)
                    }
                }
            }
            ComboRow {
                id: langRow
                iconName: "preferences-desktop-locale-symbolic"
                title: page.app.t("language_row_title")
                subtitle: page.app.t("language_row_sub")
                model: page.app.languageNames()
                onActivated: index => page.app.setLanguage(index)
            }
        }

        SettingsGroup {
            title: page.app.t("perf_behavior")
            SwitchRow {
                id: autostartRow
                showSeparator: false
                iconName: "media-playback-start-symbolic"
                title: page.app.t("autostart")
                subtitle: page.app.t("autostart_sub")
                onToggled: on => page.app.setSettingsKey("autostart", on)
            }
            ComboRow {
                id: startupRow
                iconName: "speedometer"
                title: page.app.t("startup_profile")
                subtitle: page.app.t("startup_profile_sub")
                model: [page.app.t("last_used"), page.app.t("mode_eco"), page.app.t("mode_balanced"), page.app.t("mode_performance")]
                onActivated: index => page.app.setSettingsKey("startup_profile", index)
            }
            SwitchRow {
                id: thermalAlertsRow
                iconName: "notifications-symbolic"
                title: page.app.t("thermal_alerts")
                subtitle: page.app.t("thermal_alerts_sub")
                onToggled: on => page.app.setSettingsKey("thermal_alerts", on)
            }
            SwitchRow {
                id: thermalProtRow
                iconName: "temperature-warm-symbolic"
                title: page.app.t("thermal_prot_title")
                subtitle: page.app.t("thermal_prot_sub")
                onToggled: on => {
                    page.app.setSettingsKey("thermal_protection", on)
                    page.app.call("Fan", "SetThermalProtection", [["b", on]])
                }
            }
        }

        SettingsGroup {
            title: page.app.t("hw_config_group")
            ComboRow {
                id: zoneRow
                showSeparator: false
                iconName: "input-keyboard-virtual-symbolic"
                title: page.app.t("zone_override")
                subtitle: page.app.t("zone_override_sub")
                model: [page.app.t("auto_detect_recommended"), page.app.t("zone_4zone"), page.app.t("zone_single"),
                        page.app.t("zone_perkey"), page.app.t("zone_desktop")]
                onActivated: index => page.app.setSettingsKey("zone_override", index)
            }
        }

        SettingsGroup {
            title: page.app.t("maintenance_group")
            ActionRow {
                showSeparator: false
                iconName: "weather-storm-symbolic"
                title: page.app.t("fan_cleaning_title")
                subtitle: page.app.t("fan_cleaning_sub")
                onClicked: reportDialog.run(page.app.t("fan_cleaning_title"), page.app.t("fan_cleaning_msg"),
                                            "Platform", "RunFanCleaning", false, "")
            }
        }

        SettingsGroup {
            title: page.app.t("daemon_group")
            ValueRow {
                showSeparator: false
                iconName: "network-connect-symbolic"
                title: page.app.t("daemon_status")
                subtitle: page.app.t("daemon_status_sub")
                value: page.app.daemonOnline ? page.app.t("connected") : page.app.t("disconnected")
                badgeColor: page.app.daemonOnline ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.neutralTextColor
            }
        }

        SettingsGroup {
            title: page.app.t("about_group")
            Repeater {
                model: [["help-about-symbolic", page.app.t("version"), "v" + page.app.appVersion()],
                        ["computer-laptop-symbolic", page.app.t("device"), page.app.specs.product_name || "—"],
                        ["cpu", "CPU", page.app.specs.cpu_spec || "—"],
                        ["monitor-symbolic", "GPU", page.app.specs.gpu_spec || "—"],
                        ["media-flash-symbolic", "RAM", page.app.specs.ram_spec || "—"],
                        ["utilities-terminal-symbolic", page.app.t("kernel"), "Linux " + (page.app.specs.kernel_version || "")],
                        ["network-wired-symbolic", page.app.t("daemon_socket"), "D-Bus: org.hp.omen (System Bus)"]]
                ValueRow {
                    required property var modelData
                    required property int index
                    showSeparator: index > 0
                    iconName: modelData[0]
                    title: modelData[1]
                    value: modelData[2]
                }
            }
        }
    }

    // ── Actualizaciones ──────────────────────────────────────────────────
    UpdaterPage {
        app: page.app
        embedded: true
        visible: page.app.settingsTab === 1
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
    }

    // ── Diagnóstico ──────────────────────────────────────────────────────
    ColumnLayout {
        visible: page.app.settingsTab === 2
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        SettingsGroup {
            title: page.plain(page.app.t("troubleshooting_group"))
            description: page.app.t("troubleshooting_desc")
            ActionRow {
                showSeparator: false
                chevron: true
                iconName: "input-keyboard-virtual-symbolic"
                title: page.app.t("rgb_issue_title")
                subtitle: page.app.t("rgb_issue_sub")
                onClicked: reportDialog.run(page.app.t("gen_rgb_issue"), page.app.t("wait_hw_footprint"),
                                            "SysMon", "GenerateRgbIssue", true, "")
            }
            ActionRow {
                chevron: true
                iconName: "document-properties-symbolic"
                title: page.app.t("diag_report_title")
                subtitle: page.app.t("diag_report_sub")
                onClicked: reportDialog.run(page.app.t("diag_scan_running"), page.app.t("scan_wmi_endpoints"),
                                            "SysMon", "GenerateDiagnosticReport", true, "Diagnostic Report")
            }
            ActionRow {
                chevron: true
                iconName: "tools-report-bug-symbolic"
                title: page.plain(page.app.t("triage_title"))
                subtitle: page.app.t("triage_sub")
                onClicked: reportDialog.run(page.app.t("triage_running"), page.app.t("triage_running_body"),
                                            "Platform", "GenerateTriageBundle", true, "Hardware Triage Report")
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }

    // Long-running daemon action with a spinner, then its text (reports in a scrollable box).
    Kirigami.Dialog {
        id: reportDialog
        property bool busy: false
        property bool isReport: false
        property string body
        property string report
        property string issueTitle
        padding: Kirigami.Units.gridUnit
        preferredWidth: isReport && report ? Kirigami.Units.gridUnit * 34 : Kirigami.Units.gridUnit * 24
        standardButtons: busy ? Kirigami.Dialog.NoButton : Kirigami.Dialog.Close
        customFooterActions: [
            Kirigami.Action {
                text: page.app.t("btn_create_gh_issue")
                visible: !reportDialog.busy && reportDialog.issueTitle !== "" && reportDialog.report !== ""
                icon.name: "internet-web-browser-symbolic"
                onTriggered: {
                    Qt.openUrlExternally("https://github.com/yunusemreyl/omen-space/issues/new?title="
                        + encodeURIComponent(reportDialog.issueTitle) + "&body=" + encodeURIComponent(reportDialog.report))
                    reportDialog.close()
                }
            }
        ]
        function run(heading, waitText, iface, method, isReport, issueTitle) {
            title = heading
            body = waitText
            report = ""
            this.isReport = isReport
            this.issueTitle = issueTitle
            busy = true
            open()
            page.app.call(iface, method, [], function(ok, res) {
                busy = false
                const text = ok && res.length ? String(res[0]) : String(res && res.length ? res[0] : "")
                if (!ok) {
                    title = page.app.t("error_generic")
                    body = page.app.t("error_generic") + ": " + text
                } else if (isReport) {
                    title = method === "GenerateRgbIssue" ? page.app.t("rgb_issue_ready") : page.app.t("diag_report_ready")
                    body = method === "GenerateRgbIssue" ? page.app.t("copy_report_gh") : page.app.t("diag_report_body")
                    report = text
                } else {
                    title = "Complete"
                    body = text
                }
            })
        }
        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            QQC2.Label { text: reportDialog.body; wrapMode: Text.WordWrap; Layout.fillWidth: true }
            QQC2.BusyIndicator { visible: reportDialog.busy; running: visible; Layout.alignment: Qt.AlignHCenter }
            QQC2.ScrollView {
                visible: reportDialog.report !== ""
                Layout.fillWidth: true
                Layout.preferredHeight: Kirigami.Units.gridUnit * 18
                QQC2.TextArea {
                    text: reportDialog.report
                    readOnly: true
                    wrapMode: TextEdit.Wrap
                    font.family: "monospace"
                    selectByMouse: true
                }
            }
        }
    }
}
