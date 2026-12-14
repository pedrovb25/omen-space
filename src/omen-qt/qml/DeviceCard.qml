import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Device status": RAM, every drive and the battery, with live usage.
Card {
    id: card
    required property var app
    readonly property var st: app.stats
    readonly property var bat: st ? st.battery : null

    function batteryStatus() {
        if (!bat) return ""
        const w = bat.power_w > 0 ? bat.power_w.toFixed(1) : null
        switch (bat.status) {
        case "charging": return app.t("bat_charging") + (w ? " (+" + w + "W)" : "")
        case "discharging": return app.t("bat_discharging") + (w ? " (-" + w + "W)" : "")
        case "not_charging": return app.t("bat_not_charging")
        case "full": return app.t("bat_full")
        default: return "..."
        }
    }
    function batteryValue() {
        if (!bat) return ""
        if (bat.energy_now_wh != null && bat.energy_full_wh != null) {
            let s = bat.energy_now_wh.toFixed(1) + " / " + bat.energy_full_wh.toFixed(1) + " Wh"
            if (bat.health_pct != null) s += " · " + bat.health_pct.toFixed(0) + "% " + app.t("battery_health")
            return s
        }
        return bat.charge_pct + "%"
    }

    component UsageRow: ColumnLayout {
        id: ur
        property string title
        property string spec
        property real value: 0
        property color barColor
        property string caption
        spacing: Kirigami.Units.smallSpacing
        Layout.fillWidth: true
        RowLayout {
            Layout.fillWidth: true
            SectionLabel { text: ur.title }
            QQC2.Label {
                text: ur.spec
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignRight
                opacity: 0.75
                Layout.preferredWidth: 0
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.82
                Layout.fillWidth: true
            }
        }
        Bar { value: ur.value; barColor: ur.barColor; implicitHeight: 6; radius: 3; Layout.fillWidth: true }
        CaptionLabel { text: ur.caption; Layout.fillWidth: true; Layout.preferredWidth: 0 }
    }

    ColumnLayout {
        width: parent.width
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            IconBadge {
                source: card.app.asset("device.svg")
                tint: Kirigami.Theme.highlightColor
                size: Kirigami.Units.gridUnit * 1.7
            }
            QQC2.Label {
                text: card.app.t("device_status")
                font.weight: Font.DemiBold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
            }
        }

        UsageRow {
            title: card.app.t("mon_ram")
            spec: card.app.specs.ram_spec || ""
            value: card.st ? card.st.ram_frac : 0
            barColor: "#8833EE"
            caption: card.st ? card.st.ram_used_gb.toFixed(1) + " / " + card.st.ram_total_gb.toFixed(1) + " GB"
                             : "─.─ / ─.─ GB"
        }

        Repeater {
            model: card.app.driveBlocks(card.app.specs || {})
            delegate: ColumnLayout {
                id: driveRow
                required property var modelData
                readonly property var use: card.app.driveUsage(
                    card.st && card.st.drives ? card.st.drives.find(u => u.name === modelData.name) : null)
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Separator { Layout.fillWidth: true }
                UsageRow {
                    title: driveRow.modelData.title
                    spec: driveRow.modelData.cardSpec
                    value: driveRow.use[1]
                    barColor: "#EE7700"
                    caption: driveRow.use[0]
                }
            }
        }

        Kirigami.Separator { Layout.fillWidth: true; visible: card.bat !== null && card.bat !== undefined }
        UsageRow {
            visible: card.bat !== null && card.bat !== undefined
            title: card.app.t("mon_battery")
            spec: card.bat ? card.bat.charge_pct + "% · " + card.batteryStatus() : ""
            value: card.bat ? card.bat.charge_pct / 100 : 0
            barColor: card.bat && card.bat.charge_pct < 20 ? "#E03355" : "#2EC27E"
            caption: card.batteryValue()
        }
    }
}
