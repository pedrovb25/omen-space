import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Ajustes": hardware, appearance and language, daemon, performance behaviour, fan cleaning,
// diagnostics and about, in the same order as the GTK page. Values live in
// ~/.config/omenspace/settings.json (shared with the GTK window) or in the daemon.
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing

    readonly property var limits: [50, 55, 60, 65, 70, 75, 80, 85, 90, 95]
    function limitIndex(l) {
        const v = l >= 100 ? 80 : l
        for (let i = 0; i < limits.length; i++) if (limits[i] >= v) return i
        return limits.length - 1
    }
    function plain(s) { return s.replace(/&amp;/g, "&") }

    Component.onCompleted: {
        const st = app.userSettings()
        zoneRow.currentIndex = st.zone_override || 0
        lightbarRow.checked = st.lightbar_enabled !== undefined ? st.lightbar_enabled : true
        appearanceRow.currentIndex = st.appearance_mode || 0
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

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        PageHeader { title: page.app.t("title_settings"); description: page.app.t("settings_desc") }

        SettingsGroup {
            title: page.app.t("hw_config_group")
            ComboRow {
                id: zoneRow
                showSeparator: false
                title: page.app.t("zone_override")
                subtitle: page.app.t("zone_override_sub")
                model: [page.app.t("auto_detect_recommended"), page.app.t("zone_4zone"), page.app.t("zone_single"),
                        page.app.t("zone_perkey"), page.app.t("zone_desktop")]
                onActivated: index => page.app.setSettingsKey("zone_override", index)
            }
            SwitchRow {
                id: lightbarRow
                title: page.app.t("lightbar_wmi_toggle")
                subtitle: page.app.t("lightbar_wmi_toggle_sub")
                onToggled: on => page.app.setSettingsKey("lightbar_enabled", on)
            }
        }

        SettingsGroup {
            title: page.app.t("appearance_and_lang")
            ComboRow {
                id: appearanceRow
                showSeparator: false
                title: page.app.t("appearance_mode")
                subtitle: page.app.t("appearance_mode_sub")
                model: [page.app.t("theme_auto"), page.app.t("theme_light"), page.app.t("theme_dark")]
                onActivated: index => page.app.setSettingsKey("appearance_mode", index)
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
                title: page.app.t("language_row_title")
                subtitle: page.app.t("language_row_sub")
                model: page.app.languageNames()
                onActivated: index => page.app.setLanguage(index)
            }
        }

        SettingsGroup {
            title: page.app.t("daemon_group")
            ValueRow {
                showSeparator: false
                title: page.app.t("daemon_status")
                subtitle: page.app.t("daemon_status_sub")
                value: page.app.daemonOnline ? page.app.t("connected") : page.app.t("disconnected")
                badgeColor: page.app.daemonOnline ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.neutralTextColor
            }
            SwitchRow {
                id: autostartRow
                title: page.app.t("autostart")
                subtitle: page.app.t("autostart_sub")
                onToggled: on => page.app.setSettingsKey("autostart", on)
            }
        }

        SettingsGroup {
            title: page.app.t("perf_behavior")
            ComboRow {
                id: startupRow
                showSeparator: false
                title: page.app.t("startup_profile")
                subtitle: page.app.t("startup_profile_sub")
                model: [page.app.t("last_used"), page.app.t("mode_eco"), page.app.t("mode_balanced"), page.app.t("mode_performance")]
                onActivated: index => page.app.setSettingsKey("startup_profile", index)
            }
            SwitchRow {
                id: batteryRow
                title: page.app.t("battery_care")
                subtitle: !page.app.chargeLimitSupported ? page.app.t("battery_care_unsupported")
                          : page.app.specs.battery_spec ? page.app.t("battery_care_sub") + " (" + page.app.specs.battery_spec + ")"
                          : page.app.t("battery_care_sub")
                enabled: page.app.chargeLimitSupported
                checked: page.app.chargeLimitSupported && page.app.chargeLimit < 100
                onToggled: on => {
                    page.app.setSettingsKey("battery_care", on)
                    const l = on ? page.limits[limitRow.currentIndex] : 100
                    page.app.chargeLimit = l
                    if (l >= 100) page.app.fullChargeOnce = false
                    page.app.call("Platform", "SetBatteryCare", [["u", l]])
                }
            }
            ComboRow {
                id: limitRow
                visible: page.app.chargeLimitSupported && page.app.chargeLimit < 100
                title: page.app.t("battery_limit_title")
                model: page.limits.map(l => l + " %")
                currentIndex: page.limitIndex(page.app.chargeLimit)
                onActivated: index => {
                    page.app.chargeLimit = page.limits[index]
                    page.app.call("Platform", "SetBatteryCare", [["u", page.limits[index]]])
                }
            }
            SwitchRow {
                id: thermalAlertsRow
                title: page.app.t("thermal_alerts")
                subtitle: page.app.t("thermal_alerts_sub")
                onToggled: on => page.app.setSettingsKey("thermal_alerts", on)
            }
            SwitchRow {
                id: thermalProtRow
                title: page.app.t("thermal_prot_title")
                subtitle: page.app.t("thermal_prot_sub")
                onToggled: on => {
                    page.app.setSettingsKey("thermal_protection", on)
                    page.app.call("Fan", "SetThermalProtection", [["b", on]])
                }
            }
        }

        SettingsGroup {
            title: page.app.t("fan_control_group")
            ActionRow {
                showSeparator: false
                title: page.app.t("fan_cleaning_title")
                subtitle: page.app.t("fan_cleaning_sub")
                Kirigami.Icon { source: "weather-storm-symbolic"; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                onClicked: reportDialog.run(page.app.t("fan_cleaning_title"), page.app.t("fan_cleaning_msg"),
                                            "Platform", "RunFanCleaning", false, "")
            }
        }

        SettingsGroup {
            title: page.plain(page.app.t("troubleshooting_group"))
            description: page.app.t("troubleshooting_desc")
            ActionRow {
                showSeparator: false
                chevron: true
                title: page.app.t("rgb_issue_title")
                subtitle: page.app.t("rgb_issue_sub")
                onClicked: reportDialog.run(page.app.t("gen_rgb_issue"), page.app.t("wait_hw_footprint"),
                                            "SysMon", "GenerateRgbIssue", true, "")
            }
            ActionRow {
                chevron: true
                title: page.app.t("diag_report_title")
                subtitle: page.app.t("diag_report_sub")
                onClicked: reportDialog.run(page.app.t("diag_scan_running"), page.app.t("scan_wmi_endpoints"),
                                            "SysMon", "GenerateDiagnosticReport", true, "Diagnostic Report")
            }
            ActionRow {
                chevron: true
                title: page.plain(page.app.t("triage_title"))
                subtitle: page.app.t("triage_sub")
                onClicked: reportDialog.run(page.app.t("triage_running"), page.app.t("triage_running_body"),
                                            "Platform", "GenerateTriageBundle", true, "Hardware Triage Report")
            }
        }

        SettingsGroup {
            title: page.app.t("about_group")
            Repeater {
                model: [[page.app.t("version"), "v" + page.app.appVersion()],
                        [page.app.t("device"), page.app.specs.product_name || "—"],
                        [page.app.t("kernel"), "Linux " + (page.app.specs.kernel_version || "")],
                        [page.app.t("daemon_socket"), "D-Bus: org.hp.omen (System Bus)"]]
                ValueRow {
                    required property var modelData
                    required property int index
                    showSeparator: index > 0
                    title: modelData[0]
                    value: modelData[1]
                }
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
