import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Monitor del sistema": watt graphs, the CPU/GPU/device row, then total power,
// current modes and battery, in the same places as the GTK window.
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing
    readonly property var s: app.stats
    readonly property var bat: s ? s.battery : null

    // Graph scale from the hardware names, as the GTK window does.
    readonly property real cpuMax: {
        const c = (app.specs.cpu_spec || "").toLowerCase()
        if (c.includes("i9") || c.includes("hx")) return 157
        if (c.includes("i7")) return 115
        if (c.includes("ryzen 9") || c.includes("ryzen 7")) return 85
        return 65
    }
    readonly property real gpuMax: {
        const g = (app.specs.gpu_spec || "").toLowerCase()
        if (g.includes("4090") || g.includes("4080")) return 175
        if (g.includes("4070")) return 140
        if (g.includes("4060")) return 120
        if (g.includes("3080") || g.includes("3070")) return 140
        if (g.includes("3060")) return 115
        if (g.includes("radeon")) return 120
        return 80
    }

    function modeName() {
        const p = app.powerProfile.toLowerCase()
        if (p === "performance") return app.t("mode_performance")
        if (p === "power-saver" || p === "quiet" || p === "eco") return app.t("mode_eco")
        return app.t("mode_balanced")
    }
    function fanName() {
        switch (app.fanMode.toLowerCase()) {
        case "max": return app.t("fan_max")
        case "quiet": return app.t("fan_quiet")
        case "manual": case "custom": return app.t("fan_custom")
        case "ec": return "EC"
        default: return app.t("fan_auto")
        }
    }
    function batStatus() {
        if (!bat) return ""
        switch (bat.status) {
        case "charging": return app.t("bat_charging")
        case "discharging": return app.t("bat_discharging")
        case "not_charging": return app.t("bat_not_charging")
        case "full": return app.t("bat_full")
        default: return "…"
        }
    }

    Item { implicitHeight: Kirigami.Units.largeSpacing }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.largeSpacing

        Kirigami.Heading {
            text: page.app.t("title_monitoring")
            level: 1
            font.weight: Font.DemiBold
            Layout.topMargin: Kirigami.Units.smallSpacing
        }
        QQC2.Label {
            text: page.app.t("monitoring_desc")
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            Layout.bottomMargin: Kirigami.Units.smallSpacing
        }

        // The laptop and its parts (was on Rendimiento before the 2.9.0 layout).
        SpecCard {
            app: page.app
            showLimit: false
            Layout.fillWidth: true
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            uniformCellSizes: true
            WattGraphCard {
                Layout.fillWidth: true
                title: page.app.sentence(page.app.t("cpu_wattage"))
                iconSource: page.app.asset("cpu.svg")
                lineColor: "#E03355"
                maxWatt: page.cpuMax
                history: page.app.cpuWattHist
                throttled: page.app.cpuThrottled
            }
            WattGraphCard {
                Layout.fillWidth: true
                title: page.app.sentence(page.app.t("gpu_wattage"))
                iconSource: page.app.asset("gpu.svg")
                lineColor: "#0099EE"
                maxWatt: page.gpuMax
                history: page.app.gpuWattHist
                throttled: page.app.gpuThrottled
            }
        }

        LiveRow {
            app: page.app
            Layout.fillWidth: true
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            uniformCellSizes: true

            // Total system power.
            Card {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ColumnLayout {
                    width: parent.width
                    height: parent.height
                    CardHeader {
                        iconSource: page.app.asset("performance.svg")
                        tint: "#E03355"
                        text: page.app.sentence(page.app.t("total_system_power"))
                    }
                    QQC2.Label {
                        text: page.s ? page.s.total_pwr.toFixed(1) + " W" : "──.─ W"
                        font.weight: Font.Medium
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 2.4
                        font.features: { "tnum": 1 }
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillHeight: true
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }

            // Current modes, straight from the daemon's signals.
            Card {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ColumnLayout {
                    width: parent.width
                    spacing: Kirigami.Units.largeSpacing
                    CardHeader {
                        iconSource: page.app.symbolic("omen-performance-symbolic.svg", Kirigami.Theme.highlightColor)
                        tint: Kirigami.Theme.highlightColor
                        text: page.app.sentence(page.app.t("system_modes"))
                    }
                    InfoRow { label: page.app.sentence(page.app.t("mon_mode")); value: page.modeName() }
                    InfoRow { label: page.app.t("fan_fmt"); value: page.fanName() }
                }
            }

            // Battery health.
            Card {
                visible: !!page.app.specs.battery_spec
                Layout.fillWidth: true
                Layout.fillHeight: true
                ColumnLayout {
                    width: parent.width
                    spacing: Kirigami.Units.largeSpacing
                    RowLayout {
                        Layout.fillWidth: true
                        CardHeader {
                            iconName: "battery-full-symbolic"
                            tint: "#2EC27E"
                            text: page.app.sentence(page.app.t("mon_battery"))
                            Layout.fillWidth: true
                        }
                        QQC2.Label {
                            text: page.batStatus()
                            color: Kirigami.Theme.disabledTextColor
                        }
                    }
                    QQC2.Label {
                        text: page.bat ? page.bat.charge_pct + "%" : "──%"
                        font.weight: Font.Medium
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 2.4
                        Layout.alignment: Qt.AlignHCenter
                    }
                    InfoRow {
                        label: page.app.t("battery_health")
                        value: !page.bat || page.bat.health_pct == null ? "──"
                             : page.bat.health_pct.toFixed(0) + "%"
                               + (page.bat.energy_full_wh != null && page.bat.energy_design_wh != null
                                  ? " · " + page.bat.energy_full_wh.toFixed(1) + " / " + page.bat.energy_design_wh.toFixed(1) + " Wh" : "")
                    }
                    InfoRow {
                        label: page.app.t("bat_cycles")
                        value: page.bat && page.bat.cycle_count != null ? String(page.bat.cycle_count) : "──"
                    }
                    InfoRow {
                        label: page.app.t("bat_power")
                        value: !page.bat ? "──"
                             : (page.bat.power_w > 0 ? page.bat.power_w.toFixed(1) : "0.0") + " W"
                               + (page.bat.voltage_v != null ? " · " + page.bat.voltage_v.toFixed(1) + " V" : "")
                    }
                }
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }
}
