import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Live strip fixed to the bottom of Rendimiento (2.9.0 layout): CPU, GPU and memory /
// drives / battery in three equal parts. A powered-off dGPU reads "Apagada".
Rectangle {
    id: dock
    required property var app
    readonly property var s: app.stats
    readonly property var bat: s ? s.battery : null
    readonly property bool gpuOff: !!s && s.gpu_pwr < 0 && s.gpu_pwr > -1.5

    Kirigami.Theme.colorSet: Kirigami.Theme.Window
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor
    implicitHeight: row.implicitHeight + Kirigami.Units.gridUnit * 1.6

    Kirigami.Separator { anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top }

    component Stat: ColumnLayout {
        property string label
        property string value
        spacing: 2
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        QQC2.Label { text: parent.label; opacity: 0.6; font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.85 }
        QQC2.Label { text: parent.value; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
    }

    component Chip: ColumnLayout {
        id: chip
        property url iconSource
        property string title
        property string big
        property real load: 0
        property color barColor
        property string power
        property string fan
        spacing: Kirigami.Units.largeSpacing
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            Kirigami.Icon { source: chip.iconSource; implicitWidth: Kirigami.Units.iconSizes.smallMedium; implicitHeight: implicitWidth }
            QQC2.Label { text: chip.title; font.weight: Font.DemiBold; Layout.fillWidth: true }
            QQC2.Label {
                text: chip.big
                font.weight: Font.DemiBold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.75
            }
        }
        Bar { value: chip.load / 100; barColor: chip.barColor; implicitHeight: 5; radius: 2.5; Layout.fillWidth: true }
        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing
            Stat { label: dock.app.t("dock_load"); value: Math.round(chip.load) + "%" }
            Stat { label: dock.app.t("dock_power"); value: chip.power }
            Stat { label: dock.app.t("dock_fan"); value: chip.fan }
        }
    }

    component Usage: ColumnLayout {
        id: use
        property string title
        property string value
        property real frac: 0
        property color barColor
        spacing: 4
        Layout.fillWidth: true
        RowLayout {
            Layout.fillWidth: true
            QQC2.Label { text: use.title; opacity: 0.7; font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9 }
            QQC2.Label {
                text: use.value
                font.weight: Font.DemiBold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
                Layout.fillWidth: true
            }
        }
        Bar { value: use.frac; barColor: use.barColor; implicitHeight: 4; Layout.fillWidth: true }
    }

    RowLayout {
        id: row
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Kirigami.Units.gridUnit * 1.4
        anchors.rightMargin: Kirigami.Units.gridUnit * 1.4
        spacing: Kirigami.Units.gridUnit * 1.2

        Chip {
            iconSource: dock.app.asset("cpu.svg")
            title: "CPU"
            big: dock.s ? dock.app.cpuAvg + "°C" : "──"
            load: dock.s ? dock.s.cpu_load : 0
            barColor: "#E03355"
            power: dock.s ? dock.s.cpu_pwr.toFixed(1) + " W" : "──"
            fan: dock.s ? (dock.s.fan1_rpm > 0 ? dock.s.fan1_rpm : dock.s.fan_rpm) + " RPM" : "──"
        }
        Kirigami.Separator { Layout.fillHeight: true }
        Chip {
            iconSource: dock.app.asset("gpu.svg")
            title: "GPU"
            big: !dock.s ? "──" : dock.gpuOff ? dock.app.t("gpu_asleep")
                 : dock.s.gpu_temp > 0 && dock.app.gpuAvg > 0 ? dock.app.gpuAvg + "°C" : "Idle"
            load: dock.s ? dock.s.gpu_load : 0
            barColor: "#0099EE"
            power: !dock.s ? "──" : dock.gpuOff ? dock.app.t("gpu_asleep")
                   : dock.s.gpu_pwr < 0 ? "Idle" : dock.s.gpu_pwr.toFixed(1) + " W"
            fan: dock.s ? (dock.s.fan2_rpm > 0 ? dock.s.fan2_rpm : dock.s.fan_rpm) + " RPM" : "──"
        }
        Kirigami.Separator { Layout.fillHeight: true }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            spacing: Kirigami.Units.largeSpacing
            Usage {
                title: dock.app.sentence(dock.app.t("mon_ram"))
                value: dock.s ? dock.s.ram_used_gb.toFixed(1) + " / " + dock.s.ram_total_gb.toFixed(1) + " GB" : "──"
                frac: dock.s ? dock.s.ram_frac : 0
                barColor: "#8833EE"
            }
            Repeater {
                model: dock.app.driveBlocks(dock.app.specs || {})
                Usage {
                    required property var modelData
                    readonly property var u: dock.app.driveUsage(
                        dock.s && dock.s.drives ? dock.s.drives.find(d => d.name === modelData.name) : null)
                    title: modelData.title
                    value: u[0]
                    frac: u[1]
                    barColor: "#EE7700"
                }
            }
            Usage {
                visible: !!dock.bat
                title: dock.app.sentence(dock.app.t("mon_battery"))
                value: dock.bat ? dock.bat.charge_pct + "% · " + dock.app.batteryStatusText(dock.bat)
                                  + (dock.bat.health_pct != null ? " · " + dock.bat.health_pct.toFixed(0) + "%" : "") : ""
                frac: dock.bat ? dock.bat.charge_pct / 100 : 0
                barColor: dock.bat && dock.bat.charge_pct < 20 ? "#E03355" : "#2EC27E"
            }
        }
    }
}
