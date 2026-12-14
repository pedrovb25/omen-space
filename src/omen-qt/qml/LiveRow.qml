import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// CPU, GPU and device cards side by side (Rendimiento and Monitor pages).
RowLayout {
    id: row
    required property var app
    spacing: Kirigami.Units.largeSpacing
    uniformCellSizes: true
    readonly property var s: app.stats

    MonitorCard {
        app: row.app
        Layout.fillWidth: true
        Layout.fillHeight: true
        iconSource: row.app.asset("cpu.svg")
        title: "CPU"
        barColor: "#E03355"
        temp: row.s ? row.app.cpuAvg + "°C" : "──°C"
        tempValue: row.s ? row.app.cpuAvg : 0
        load: row.s ? row.s.cpu_load : 0
        power: row.s ? row.s.cpu_pwr.toFixed(1) + "W" : "──W"
        fan: row.s ? (row.s.fan1_rpm > 0 ? row.s.fan1_rpm : row.s.fan_rpm) + " " + row.app.t("mon_rpm") : "── RPM"
    }
    MonitorCard {
        app: row.app
        Layout.fillWidth: true
        Layout.fillHeight: true
        iconSource: row.app.asset("gpu.svg")
        title: "GPU"
        barColor: "#0099EE"
        temp: row.s && row.s.gpu_temp > 0 && row.app.gpuAvg > 0 ? row.app.gpuAvg + "°C" : "--"
        tempValue: row.app.gpuAvg
        load: row.s ? row.s.gpu_load : 0
        power: !row.s ? "──W" : row.s.gpu_pwr <= -1.5 ? "Idle"
             : row.s.gpu_pwr < 0 ? row.app.t("gpu_asleep") : row.s.gpu_pwr.toFixed(1) + "W"
        fan: row.s ? (row.s.fan2_rpm > 0 ? row.s.fan2_rpm : row.s.fan_rpm) + " " + row.app.t("mon_rpm") : "── RPM"
    }
    DeviceCard {
        app: row.app
        Layout.fillWidth: true
        Layout.fillHeight: true
    }
}
