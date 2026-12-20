import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "MUX Switch": GPU MUX mode cards (2.9.0 style: centred icon, title, details on hover), the restart notice and GPU / display details,
// laid out like the GTK page. Follows the daemon's GpuModeChanged signal.
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing

    property bool loaded: false
    property string confirmed: "hybrid"      // mode the firmware booted with
    property string selected: "hybrid"       // mode chosen (may wait for a restart)
    property string routing: ""
    property var supported: ["hybrid", "discrete", "advanced"]
    readonly property bool pending: selected !== confirmed
    property string backend_driver: ""
    opacity: loaded || !app.daemonOnline ? 1 : 0

    readonly property string gpuName: (app.specs.gpu_spec || "NVIDIA GPU").split("  ·  ")[0]
    readonly property bool amdCpu: /ryzen|amd/i.test(app.specs.cpu_spec || "")
    readonly property string igpuName: amdCpu ? "AMD Radeon Graphics" : "Intel Integrated Graphics"

    function load() {
        app.callJson("Mux", "GetGpuInfo", [], function(ok, info) {
            loaded = true
            if (!ok || !info) return
            if (Array.isArray(info.supported_modes)) supported = info.supported_modes
            confirmed = info.mode || "hybrid"
            selected = info.pending_mode || confirmed
            routing = info.routing_mode || ""
        })
    }
    Component.onCompleted: { backend_driver = app.nvidiaDriver(); load() }
    Connections {
        target: page.app
        function onDaemonSignalReceived(member, args) {
            if (member === "GpuModeChanged") page.load()
        }
    }

    function choose(mode) {
        if (mode === selected) return
        selected = mode
        app.call("Mux", "SetGpuMode", [["s", mode]])
    }

    function modeLabel(m, isPending) {
        if (m === "discrete") return isPending ? "Discrete (dGPU · Pending Reboot)" : "Discrete (dGPU)"
        if (m === "advanced") return isPending ? "Advanced Optimus (Pending Reboot)" : "Advanced Optimus (Dynamic)"
        if (m === "integrated") return "Integrated (iGPU)"
        return isPending ? "Hybrid (MSHybrid · Pending Reboot)" : "Hybrid (MSHybrid)"
    }
    readonly property bool discreteRouting: routing === "discrete"

    Item { implicitHeight: Kirigami.Units.largeSpacing }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            Kirigami.Heading {
                text: page.app.t("title_mux")
                level: 1
                font.weight: Font.DemiBold
                Layout.topMargin: Kirigami.Units.smallSpacing
            }
            QQC2.Label {
                text: page.app.t("mux_desc")
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            uniformCellSizes: true
            ModeCard {
                Layout.fillHeight: true
                iconSource: page.app.asset("balanced.svg")
                title: page.app.t("hybrid_title")
                subtitle: page.app.t("hybrid_mode") + " · " + page.app.t("hybrid_desc")
                selected: page.selected !== "discrete" && page.selected !== "advanced"
                onClicked: page.choose("hybrid")
            }
            ModeCard {
                Layout.fillHeight: true
                iconSource: page.app.asset("performance.svg")
                title: page.app.t("discrete_title")
                subtitle: page.app.t("discrete_mode") + " · " + page.app.t("discrete_desc")
                selected: page.selected === "discrete"
                onClicked: page.choose("discrete")
            }
            ModeCard {
                // Hidden when the firmware rejects it, as in the GTK page.
                visible: page.supported.includes("advanced")
                Layout.fillHeight: true
                iconSource: page.app.symbolic("omen-gpu-symbolic.svg", Kirigami.Theme.textColor)
                title: page.app.t("advanced_title")
                subtitle: page.app.t("advanced_mode") + " · " + page.app.t("advanced_desc")
                selected: page.selected === "advanced"
                onClicked: page.choose("advanced")
            }
        }

        // Restart notice while a new mode waits for the next boot.
        Card {
            visible: page.pending
            Layout.fillWidth: true
            RowLayout {
                width: parent.width
                spacing: Kirigami.Units.largeSpacing
                Rectangle {
                    readonly property real size: Kirigami.Units.gridUnit * 2.2
                    implicitWidth: size; implicitHeight: size
                    radius: size * 0.3
                    color: Qt.alpha(Kirigami.Theme.neutralTextColor, 0.14)
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: parent.size * 0.55; height: width
                        source: "dialog-warning-symbolic"
                        isMask: true
                        color: Kirigami.Theme.neutralTextColor
                    }
                }
                ColumnLayout {
                    spacing: 2
                    Layout.fillWidth: true
                    QQC2.Label { text: page.app.t("restart_required"); font.weight: Font.DemiBold }
                    QQC2.Label {
                        text: page.app.t("restart_desc")
                        color: Kirigami.Theme.disabledTextColor
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
                QQC2.Button {
                    text: page.app.t("restart_now")
                    icon.name: "system-reboot"
                    highlighted: true
                    onClicked: page.app.reboot()
                }
            }
        }

        SettingsGroup {
            title: page.app.t("gpu_details_group")
            ValueRow {
                showSeparator: false
                title: page.app.t("mux_fw_mode_row")
                subtitle: page.app.t("mux_fw_mode_sub")
                value: page.pending ? page.modeLabel(page.selected, true) : page.modeLabel(page.confirmed, false)
                badgeColor: page.pending || page.confirmed === "discrete" ? Kirigami.Theme.neutralTextColor
                                                                         : Kirigami.Theme.positiveTextColor
            }
            ValueRow {
                title: page.app.t("disp_out_row")
                subtitle: page.app.t("disp_out_sub")
                value: page.discreteRouting ? "eDP-1 → " + page.gpuName + " (Discrete)"
                                            : "eDP-1 → " + page.igpuName + " (Hybrid)"
                badgeColor: page.discreteRouting ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.positiveTextColor
            }
            ValueRow {
                title: page.app.t("active_gpu")
                subtitle: page.app.t("dgpu_sub")
                value: page.app.specs.gpu_spec || "—"
            }
            ValueRow {
                title: page.app.t("driver_ver")
                subtitle: page.app.t("driver_sub")
                value: page.backend_driver
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }
}
