import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Batería" (2.9.0 layout): live battery card with health, cycles, power, time left and a
// 30-day health chart, then the charge limit (our 50-95 % limit through HP WMI 0x2B,
// resuming 25 points lower, and "charge to 100 % this time").
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing

    readonly property var bat: app.stats ? app.stats.battery : null
    readonly property var limits: [50, 55, 60, 65, 70, 75, 80, 85, 90, 95]
    readonly property int resumeGap: 25
    readonly property bool limitOn: app.chargeLimit < 100
    property int chosenLimit: app.chargeLimit < 100 ? app.chargeLimit : 80

    function limitIndex(l) {
        for (let i = 0; i < limits.length; i++) if (limits[i] >= l) return i
        return limits.length - 1
    }
    function setLimit(l) {
        app.chargeLimit = l
        if (l >= 100) app.fullChargeOnce = false
        app.call("Platform", "SetBatteryCare", [["u", l]])
    }
    function statusColor() {
        if (!bat) return Kirigami.Theme.disabledTextColor
        if (bat.status === "discharging") return Kirigami.Theme.neutralTextColor
        return Kirigami.Theme.positiveTextColor
    }

    component Stat: ColumnLayout {
        property string label
        property string value
        spacing: 3
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        QQC2.Label { text: parent.label; opacity: 0.65; font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9 }
        QQC2.Label { text: parent.value; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
    }

    Item { implicitHeight: Kirigami.Units.largeSpacing }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        PageHeader { title: page.app.t("nav_battery"); description: page.app.t("battery_page_desc") }

        Card {
            Layout.fillWidth: true
            ColumnLayout {
                width: parent.width
                spacing: Kirigami.Units.largeSpacing

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing
                    Kirigami.Icon {
                        source: !page.bat ? "battery-missing-symbolic"
                              : page.bat.status === "charging" ? "battery-good-charging-symbolic" : "battery-good-symbolic"
                        implicitWidth: Kirigami.Units.iconSizes.smallMedium
                        implicitHeight: implicitWidth
                    }
                    QQC2.Label {
                        text: page.app.t("nav_battery")
                        font.weight: Font.DemiBold
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
                        Layout.fillWidth: true
                    }
                    Rectangle {
                        visible: !!page.bat
                        implicitWidth: st.implicitWidth + Kirigami.Units.largeSpacing * 2
                        implicitHeight: st.implicitHeight + Kirigami.Units.smallSpacing * 2
                        radius: height / 2
                        color: Qt.alpha(page.statusColor(), 0.15)
                        QQC2.Label {
                            id: st
                            anchors.centerIn: parent
                            text: page.app.batteryStatusText(page.bat)
                            color: page.statusColor()
                            font.weight: Font.DemiBold
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.88
                        }
                    }
                    QQC2.Label {
                        visible: !!page.bat && page.bat.energy_now_wh != null && page.bat.energy_full_wh != null
                        text: page.bat ? (page.bat.energy_now_wh || 0).toFixed(1) + " / " + (page.bat.energy_full_wh || 0).toFixed(1) + " Wh" : ""
                        opacity: 0.7
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                    }
                    QQC2.Label {
                        text: page.bat ? page.bat.charge_pct + "%" : "—"
                        font.weight: Font.Bold
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.9
                    }
                }

                Bar {
                    value: page.bat ? page.bat.charge_pct / 100 : 0
                    barColor: page.bat && page.bat.charge_pct < 20 ? "#E03355" : "#2EC27E"
                    implicitHeight: 6
                    radius: 3
                    Layout.fillWidth: true
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.smallSpacing
                    spacing: Kirigami.Units.gridUnit
                    Stat {
                        label: page.app.t("bat_health_title")
                        value: !page.bat || page.bat.health_pct == null ? "—"
                               : page.bat.health_pct.toFixed(1) + "%"
                                 + (page.bat.energy_full_wh != null && page.bat.energy_design_wh != null
                                    ? " (" + page.bat.energy_full_wh.toFixed(1) + " / " + page.bat.energy_design_wh.toFixed(1) + " Wh)" : "")
                    }
                    Stat {
                        label: page.app.t("bat_cycles")
                        value: page.bat && page.bat.cycle_count != null ? String(page.bat.cycle_count) : "—"
                    }
                    Stat {
                        label: page.app.t("bat_power_voltage")
                        value: !page.bat ? "—" : page.bat.power_w.toFixed(1) + " W"
                               + (page.bat.voltage_v != null ? " · " + page.bat.voltage_v.toFixed(2) + " V" : "")
                    }
                    Stat {
                        label: page.bat && page.bat.status === "charging" ? page.app.t("bat_time_to_full") : page.app.t("bat_time_remaining")
                        value: page.app.minutesText(page.app.batteryMinutes(page.bat))
                    }
                }

                Kirigami.Separator { Layout.fillWidth: true; opacity: 0.6 }

                RowLayout {
                    Layout.fillWidth: true
                    QQC2.Label { text: page.app.t("bat_power_source"); opacity: 0.65; Layout.fillWidth: true }
                    QQC2.Label {
                        text: !page.bat ? "—" : page.bat.ac_online ? page.app.t("bat_ac") : page.app.t("bat_on_battery")
                        font.weight: Font.DemiBold
                    }
                }

                // Health over the last 30 days, from the readings this window saves once a day.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    QQC2.Label {
                        text: page.app.t("bat_history_30")
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                    }
                    Canvas {
                        id: chart
                        Layout.fillWidth: true
                        Layout.preferredHeight: Kirigami.Units.gridUnit * 5
                        readonly property var points: page.app.batteryHistory
                        readonly property color line: Qt.alpha(Kirigami.Theme.textColor, 0.12)
                        readonly property color text: Qt.alpha(Kirigami.Theme.textColor, 0.6)
                        onPointsChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.reset()
                            const left = 44, bottom = height - 18, top = 6
                            const now = new Date()
                            const day = 86400000
                            const start = new Date(now.getTime() - 29 * day)
                            const vals = points.filter(p => new Date(p.d) >= new Date(start.toDateString()))
                            const lo = Math.min(70, Math.floor(Math.min.apply(null, vals.map(p => p.h).concat([100])) / 10) * 10)
                            const y = v => bottom - (v - lo) / (100 - lo) * (bottom - top)
                            const x = t => left + (t - start.getTime()) / (29 * day) * (width - left - 4)
                            ctx.font = "11px sans-serif"
                            ctx.fillStyle = text
                            ctx.strokeStyle = line
                            ctx.lineWidth = 1
                            for (const v of [100, lo]) {
                                ctx.beginPath(); ctx.moveTo(left, y(v)); ctx.lineTo(width - 4, y(v)); ctx.stroke()
                                ctx.fillText(v + "%", 0, y(v) + 4)
                            }
                            const iso = d => d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0")
                            ctx.fillText(iso(start), left, height - 2)
                            const endLabel = iso(now)
                            ctx.fillText(endLabel, width - 4 - ctx.measureText(endLabel).width, height - 2)
                            if (!vals.length) return
                            ctx.strokeStyle = "#2EC27E"
                            ctx.fillStyle = "#2EC27E"
                            ctx.lineWidth = 2
                            ctx.beginPath()
                            vals.forEach((p, i) => {
                                const px = x(new Date(p.d).getTime()), py = y(p.h)
                                if (i === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py)
                            })
                            ctx.stroke()
                            for (const p of vals) {
                                ctx.beginPath(); ctx.arc(x(new Date(p.d).getTime()), y(p.h), 3, 0, 2 * Math.PI); ctx.fill()
                            }
                        }
                    }
                    QQC2.Label {
                        visible: page.app.batteryHistory.length < 2
                        text: page.app.t("bat_history_hint")
                        opacity: 0.6
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.82
                    }
                }
            }
        }

        // Charge limit: heading with the current state on the right, then the rows.
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing
            RowLayout {
                Layout.fillWidth: true
                Kirigami.Heading {
                    text: page.app.t("battery_limit_title")
                    level: 4
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                Rectangle {
                    implicitWidth: lim.implicitWidth + Kirigami.Units.largeSpacing * 2
                    implicitHeight: lim.implicitHeight + Kirigami.Units.smallSpacing * 2
                    radius: height / 2
                    color: page.limitOn ? Qt.alpha(Kirigami.Theme.positiveTextColor, 0.15) : Qt.alpha(Kirigami.Theme.textColor, 0.06)
                    border.width: page.limitOn ? 0 : 1
                    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
                    QQC2.Label {
                        id: lim
                        anchors.centerIn: parent
                        text: page.limitOn ? page.app.chargeLimit + " %" : page.app.t("bat_limit_badge_off")
                        color: page.limitOn ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor
                        font.weight: Font.DemiBold
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.88
                    }
                }
            }
            Card {
                Layout.fillWidth: true
                padding: Kirigami.Units.largeSpacing * 2
                ColumnLayout {
                    width: parent.width
                    spacing: 0
                    SwitchRow {
                        id: limitSwitch
                        showSeparator: false
                        iconName: "battery-good-symbolic"
                        title: page.app.t("bat_limit_enable")
                        subtitle: !page.app.chargeLimitSupported ? page.app.t("battery_care_unsupported")
                                  : page.app.t("bat_limit_enable_sub") + (page.app.specs.battery_spec ? " (" + page.app.specs.battery_spec + ")" : "")
                        enabled: page.app.chargeLimitSupported
                        checked: page.limitOn
                        onToggled: on => {
                            page.setLimit(on ? page.chosenLimit : 100)
                            limitSwitch.checked = Qt.binding(() => page.limitOn)
                        }
                    }
                    ComboRow {
                        iconName: "media-playback-stop-symbolic"
                        title: page.app.t("bat_stop_at")
                        subtitle: page.app.t("bat_stop_at_sub")
                        enabled: page.limitOn && !page.app.fullChargeOnce
                        model: page.limits.map(l => l + " %")
                        currentIndex: page.limitIndex(page.chosenLimit)
                        onActivated: index => { page.chosenLimit = page.limits[index]; page.setLimit(page.limits[index]) }
                    }
                    ValueRow {
                        iconName: "media-playback-start-symbolic"
                        enabled: page.limitOn
                        title: page.app.t("bat_resume_at")
                        subtitle: page.app.t("bat_resume_at_sub").replace("{n}", page.resumeGap)
                        value: Math.max(0, page.chosenLimit - page.resumeGap) + " %"
                    }
                    SwitchRow {
                        id: onceSwitch
                        visible: page.app.fullChargeOnceSupported
                        iconName: "go-top-symbolic"
                        enabled: page.limitOn
                        title: page.app.t("battery_full_once")
                        subtitle: page.app.fullChargeOnce ? page.app.t("battery_full_once_active") : page.app.t("bat_full_once_sub")
                        checked: page.app.fullChargeOnce
                        onToggled: on => {
                            page.app.fullChargeOnce = on
                            page.app.call("Platform", "SetBatteryFullChargeOnce", [["b", on]])
                            onceSwitch.checked = Qt.binding(() => page.app.fullChargeOnce)
                        }
                    }
                }
            }
            QQC2.Label {
                visible: page.limitOn
                text: page.app.t("bat_hold_note")
                opacity: 0.6
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.85
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }
}
