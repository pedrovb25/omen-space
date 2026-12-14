import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Charge limit inside the device card: switch, 50-95 % selector, when charging resumes
// and "charge to 100 % this time". The daemon owns the state; BatteryLimitChanged keeps
// this box (and any other window) in step.
Rectangle {
    id: box
    required property var app
    readonly property var limits: [50, 55, 60, 65, 70, 75, 80, 85, 90, 95]
    readonly property int resumeGap: 25
    readonly property bool on: app.chargeLimit < 100
    readonly property bool once: app.fullChargeOnce

    function indexOf(limit) {
        const l = limit >= 100 ? 80 : limit
        for (let i = 0; i < limits.length; i++) if (limits[i] >= l) return i
        return limits.length - 1
    }
    function setLimit(l) {
        app.chargeLimit = l
        if (l >= 100) app.fullChargeOnce = false
        app.call("Platform", "SetBatteryCare", [["u", l]])
    }
    function hint() {
        if (!on) return app.t("battery_limit_off")
        if (once) return app.t("battery_full_once_active")
        return app.t("battery_limit_range").replace("{l}", app.chargeLimit)
                                           .replace("{r}", Math.max(0, app.chargeLimit - resumeGap))
    }

    radius: Kirigami.Units.cornerRadius * 2.5
    color: Qt.alpha(Kirigami.Theme.textColor, 0.045)
    border.width: 0
    implicitWidth: col.implicitWidth + Kirigami.Units.largeSpacing * 2
    implicitHeight: col.implicitHeight + Kirigami.Units.largeSpacing * 2

    ColumnLayout {
        id: col
        anchors.centerIn: parent
        spacing: Kirigami.Units.smallSpacing + 2

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            SectionLabel {
                text: box.app.t("battery_limit_title")
                Layout.fillWidth: true
            }
            QQC2.Switch {
                checked: box.on
                onToggled: box.setLimit(checked ? box.limits[combo.currentIndex] : 100)
            }
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            QQC2.ComboBox {
                id: combo
                enabled: box.on && !box.once
                model: box.limits.map(l => l + " %")
                currentIndex: box.indexOf(box.app.chargeLimit)
                onActivated: index => box.setLimit(box.limits[index])
            }
            QQC2.Label {
                text: box.hint()
                wrapMode: Text.WordWrap
                Layout.maximumWidth: Kirigami.Units.gridUnit * 9
                opacity: 0.7
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.82
            }
        }

        QQC2.Button {
            Layout.fillWidth: true
            visible: box.on && box.app.fullChargeOnceSupported
            highlighted: box.once
            text: box.once ? box.app.t("battery_full_once_cancel") : box.app.t("battery_full_once")
            onClicked: {
                const enable = !box.once
                box.app.fullChargeOnce = enable
                box.app.call("Platform", "SetBatteryFullChargeOnce", [["b", enable]])
            }
        }
    }
}
