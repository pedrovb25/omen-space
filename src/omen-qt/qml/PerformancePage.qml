import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// First page: device card, performance modes, fan modes and live CPU/GPU/device cards,
// laid out like the GTK window.
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing

    // 5-sample moving average of temperatures, as the GTK window does.
    property var cpuTemps: []
    property var gpuTemps: []
    property int cpuAvg: 0
    property int gpuAvg: 0
    Connections {
        target: page.app
        function onStatsChanged() {
            const s = page.app.stats
            if (!s) return
            let c = page.cpuTemps.concat([s.cpu_temp]).slice(-5)
            page.cpuTemps = c
            page.cpuAvg = Math.round(c.reduce((a, b) => a + b, 0) / c.length)
            if (s.gpu_temp > 0) {
                let g = page.gpuTemps.concat([s.gpu_temp]).slice(-5)
                page.gpuTemps = g
                page.gpuAvg = Math.round(g.reduce((a, b) => a + b, 0) / g.length)
            } else {
                page.gpuTemps = []
                page.gpuAvg = 0
            }
        }
    }

    function setPower(p) {
        app.powerProfile = p
        app.call("Power", "SetPowerProfile", [["s", p]])
    }
    function setFan(m) {
        app.fanMode = m
        app.call("Fan", "SetFanMode", [["s", m]])
    }
    readonly property string power: {
        const p = app.powerProfile.toLowerCase()
        if (p === "performance") return "performance"
        if (p === "power-saver" || p === "quiet" || p === "eco") return "power-saver"
        return "balanced"
    }
    readonly property string fan: {
        const f = app.fanMode.toLowerCase()
        if (f === "manual") return "custom"
        return ["max", "quiet", "custom", "ec"].includes(f) ? f : "auto"
    }

    Item { implicitHeight: Kirigami.Units.largeSpacing }

    SpecCard {
        app: page.app
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.topMargin: Kirigami.Units.smallSpacing
            Kirigami.Heading {
                text: page.app.t("title_performance")
                level: 1
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }
            Rectangle {
                implicitWidth: chip.implicitWidth + Kirigami.Units.largeSpacing * 2
                implicitHeight: chip.implicitHeight + Kirigami.Units.smallSpacing * 2
                radius: height / 2
                color: Qt.alpha(Kirigami.Theme.textColor, 0.05)
                border.width: 1
                border.color: Qt.alpha(Kirigami.Theme.textColor, 0.1)
                RowLayout {
                    id: chip
                    anchors.centerIn: parent
                    spacing: Kirigami.Units.smallSpacing
                    Rectangle {
                        width: 8; height: 8; radius: 4
                        color: page.app.daemonOnline ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
                    }
                    QQC2.Label { text: page.app.t("daemon_label") }
                }
            }
        }
        QQC2.Label {
            text: page.app.t("system_profiles_desc")
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        SectionHeading { upperText: page.app.t("perf_modes_cat") }
        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            ModeCard {
                iconSource: page.app.asset("eco.svg")
                title: page.app.t("mode_eco"); subtitle: page.app.t("mode_eco_sub")
                selected: page.power === "power-saver"
                onClicked: page.setPower("power-saver")
            }
            ModeCard {
                iconSource: page.app.asset("balanced.svg")
                title: page.app.t("mode_balanced"); subtitle: page.app.t("mode_balanced_sub")
                selected: page.power === "balanced"
                onClicked: page.setPower("balanced")
            }
            ModeCard {
                iconSource: page.app.asset("performance.svg")
                title: page.app.t("mode_performance"); subtitle: page.app.t("mode_performance_sub")
                selected: page.power === "performance"
                onClicked: page.setPower("performance")
            }
        }

        RowLayout {
            Layout.topMargin: Kirigami.Units.smallSpacing
            SectionHeading { upperText: page.app.t("fan_modes_cat"); Layout.fillWidth: true }
            QQC2.ToolButton {
                icon.name: "view-more-symbolic"
                text: page.fan === "ec" ? "EC" : ""
                display: page.fan === "ec" ? QQC2.AbstractButton.TextBesideIcon : QQC2.AbstractButton.IconOnly
                QQC2.ToolTip.text: page.app.t("fan_more_options")
                QQC2.ToolTip.visible: hovered
                onClicked: ecMenu.open()
                QQC2.Popup {
                    id: ecMenu
                    y: parent.height
                    x: parent.width - width
                    width: Kirigami.Units.gridUnit * 16
                    contentItem: ColumnLayout {
                        QQC2.Button {
                            icon.name: "preferences-system-symbolic"
                            text: page.app.t("ec_delegate")
                            checkable: true
                            checked: page.fan === "ec"
                            QQC2.ToolTip.text: page.app.t("ec_delegate_tooltip")
                            QQC2.ToolTip.visible: hovered
                            onClicked: { page.setFan("ec"); ecMenu.close() }
                            Layout.fillWidth: true
                        }
                        QQC2.Label {
                            visible: page.app.boardName.toUpperCase() === "8C75"
                            text: page.app.t("ec_board_warning")
                            wrapMode: Text.WordWrap
                            opacity: 0.7
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.82
                            Layout.fillWidth: true
                        }
                    }
                }
            }
        }
        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            ModeCard {
                compact: true
                iconSource: page.app.asset("eco.svg")
                title: page.app.t("fan_quiet"); subtitle: page.app.t("fan_quiet_sub")
                selected: page.fan === "quiet"
                onClicked: page.setFan("quiet")
                QQC2.ToolTip.text: page.app.t("fan_quiet_tooltip"); QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
            ModeCard {
                compact: true
                iconSource: page.app.asset("balanced.svg")
                title: page.app.t("fan_auto"); subtitle: page.app.t("fan_auto_sub")
                selected: page.fan === "auto"
                onClicked: page.setFan("auto")
                QQC2.ToolTip.text: page.app.t("fan_auto_tooltip"); QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
            ModeCard {
                compact: true
                iconSource: page.app.asset("performance.svg")
                title: page.app.t("fan_max"); subtitle: page.app.t("fan_max_sub")
                selected: page.fan === "max"
                onClicked: page.setFan("max")
                QQC2.ToolTip.text: page.app.t("fan_max_tooltip"); QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
            ModeCard {
                compact: true
                iconSource: page.app.asset("custom.svg")
                title: page.app.t("fan_custom"); subtitle: page.app.t("fan_custom_sub")
                selected: page.fan === "custom"
                onClicked: page.setFan("custom")
                QQC2.ToolTip.text: page.app.t("fan_custom_tooltip"); QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            uniformCellSizes: true

            MonitorCard {
                app: page.app
                Layout.fillWidth: true
                Layout.fillHeight: true
                iconSource: page.app.asset("cpu.svg")
                title: "CPU"
                barColor: "#E03355"
                readonly property var s: page.app.stats
                temp: s ? page.cpuAvg + "°C" : "──°C"
                tempValue: s ? page.cpuAvg : 0
                load: s ? s.cpu_load : 0
                power: s ? s.cpu_pwr.toFixed(1) + "W" : "──W"
                fan: s ? (s.fan1_rpm > 0 ? s.fan1_rpm : s.fan_rpm) + " " + page.app.t("mon_rpm") : "── RPM"
            }
            MonitorCard {
                app: page.app
                Layout.fillWidth: true
                Layout.fillHeight: true
                iconSource: page.app.asset("gpu.svg")
                title: "GPU"
                barColor: "#0099EE"
                readonly property var s: page.app.stats
                temp: s && s.gpu_temp > 0 && page.gpuAvg > 0 ? page.gpuAvg + "°C" : "--"
                tempValue: page.gpuAvg
                load: s ? s.gpu_load : 0
                power: !s ? "──W" : s.gpu_pwr <= -1.5 ? "Idle" : s.gpu_pwr < 0 ? page.app.t("gpu_asleep") : s.gpu_pwr.toFixed(1) + "W"
                fan: s ? (s.fan2_rpm > 0 ? s.fan2_rpm : s.fan_rpm) + " " + page.app.t("mon_rpm") : "── RPM"
            }
            DeviceCard {
                app: page.app
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }
}
