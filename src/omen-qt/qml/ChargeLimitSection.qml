import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Charge limit block (heading with the current state, then the rows), used on the Batería
// page and at the bottom of Rendimiento > General. Our 50-95 % limit through HP WMI 0x2B,
// resuming 25 points lower, plus "charge to 100 % this time".
ColumnLayout {
    id: section
    required property var app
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
    // Both copies (Batería and Rendimiento) follow a limit chosen in the other one.
    Connections {
        target: section.app
        function onChargeLimitChanged() { if (section.app.chargeLimit < 100) section.chosenLimit = section.app.chargeLimit }
    }

    Layout.fillWidth: true
    spacing: Kirigami.Units.smallSpacing
    RowLayout {
        Layout.fillWidth: true
        Kirigami.Heading {
            text: section.app.t("battery_limit_title")
            level: 4
            font.weight: Font.DemiBold
            Layout.fillWidth: true
        }
        Rectangle {
            implicitWidth: lim.implicitWidth + Kirigami.Units.largeSpacing * 2
            implicitHeight: lim.implicitHeight + Kirigami.Units.smallSpacing * 2
            radius: height / 2
            color: section.limitOn ? Qt.alpha(Kirigami.Theme.positiveTextColor, 0.15) : Qt.alpha(Kirigami.Theme.textColor, 0.06)
            border.width: section.limitOn ? 0 : 1
            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
            QQC2.Label {
                id: lim
                anchors.centerIn: parent
                text: section.limitOn ? section.app.chargeLimit + " %" : section.app.t("bat_limit_badge_off")
                color: section.limitOn ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor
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
                title: section.app.t("bat_limit_enable")
                subtitle: !section.app.chargeLimitSupported ? section.app.t("battery_care_unsupported")
                          : section.app.t("bat_limit_enable_sub") + (section.app.specs.battery_spec ? " (" + section.app.specs.battery_spec + ")" : "")
                enabled: section.app.chargeLimitSupported
                checked: section.limitOn
                onToggled: on => {
                    section.setLimit(on ? section.chosenLimit : 100)
                    limitSwitch.checked = Qt.binding(() => section.limitOn)
                }
            }
            ComboRow {
                iconName: "media-playback-stop-symbolic"
                title: section.app.t("bat_stop_at")
                subtitle: section.app.t("bat_stop_at_sub")
                enabled: section.limitOn && !section.app.fullChargeOnce
                model: section.limits.map(l => l + " %")
                currentIndex: section.limitIndex(section.chosenLimit)
                onActivated: index => { section.chosenLimit = section.limits[index]; section.setLimit(section.limits[index]) }
            }
            ValueRow {
                iconName: "media-playback-start-symbolic"
                enabled: section.limitOn
                title: section.app.t("bat_resume_at")
                subtitle: section.app.t("bat_resume_at_sub").replace("{n}", section.resumeGap)
                value: Math.max(0, section.chosenLimit - section.resumeGap) + " %"
            }
            SwitchRow {
                id: onceSwitch
                visible: section.app.fullChargeOnceSupported
                iconName: "go-top-symbolic"
                enabled: section.limitOn
                title: section.app.t("battery_full_once")
                subtitle: section.app.fullChargeOnce ? section.app.t("battery_full_once_active") : section.app.t("bat_full_once_sub")
                checked: section.app.fullChargeOnce
                onToggled: on => {
                    section.app.fullChargeOnce = on
                    section.app.call("Platform", "SetBatteryFullChargeOnce", [["b", on]])
                    onceSwitch.checked = Qt.binding(() => section.app.fullChargeOnce)
                }
            }
        }
    }
    QQC2.Label {
        visible: section.limitOn
        text: section.app.t("bat_hold_note")
        opacity: 0.6
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.85
    }
}
