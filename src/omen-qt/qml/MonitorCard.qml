import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// CPU or GPU card: temperature, load bar, power and fan speed.
Card {
    id: card
    required property var app
    property url iconSource
    property string title
    property string temp: "──°C"
    property real load: 0
    property string power: "──W"
    property string fan: "── RPM"
    property color barColor
    property int tempValue: 0
    // Neutral below 70 °C, warning colour from 80, negative from 90.
    readonly property color tempColor: tempValue >= 90 ? Kirigami.Theme.negativeTextColor
                                     : tempValue >= 80 ? Kirigami.Theme.neutralTextColor
                                     : Kirigami.Theme.textColor

    ColumnLayout {
        width: parent.width
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            IconBadge {
                source: card.iconSource
                tint: card.barColor
                size: Kirigami.Units.gridUnit * 1.7
            }
            QQC2.Label {
                text: card.title
                font.weight: Font.DemiBold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
                Layout.fillWidth: true
            }
            QQC2.Label {
                text: card.temp
                font.weight: Font.DemiBold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 2.1
                color: card.tempColor
            }
        }

        ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Layout.fillWidth: true
            RowLayout {
                SectionLabel { text: card.app.t("mon_temp"); Layout.fillWidth: true }
                SectionLabel { text: card.app.t("mon_load") }
            }
            Bar { value: card.load; barColor: card.barColor; implicitHeight: 6; radius: 3; Layout.fillWidth: true }
            CaptionLabel {
                text: Math.round(card.load * 100) + "%"
                Layout.fillWidth: true
            }
        }

        Kirigami.Separator { Layout.fillWidth: true }

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                SectionLabel { text: card.app.t("mon_sys_pwr"); horizontalAlignment: Text.AlignHCenter; Layout.fillWidth: true }
                QQC2.Label {
                    text: card.power
                    font.weight: Font.Medium
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.45
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                SectionLabel { text: card.app.t("mon_fan"); horizontalAlignment: Text.AlignHCenter; Layout.fillWidth: true }
                QQC2.Label {
                    text: card.fan
                    font.weight: Font.Medium
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.45
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true
                }
            }
        }
    }
}
