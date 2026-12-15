import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Setting row: title and subtitle on the left, slider and its value on the right.
ColumnLayout {
    id: row
    property string title
    property string subtitle
    property alias from: slider.from
    property alias to: slider.to
    property real stepSize: 1
    property alias value: slider.value
    property string valueText
    property bool showSlider: true
    property bool showSeparator: true
    signal moved()
    spacing: 0
    Layout.fillWidth: true

    Kirigami.Separator { visible: row.showSeparator; Layout.fillWidth: true; opacity: 0.6 }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.largeSpacing
        Layout.bottomMargin: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.gridUnit
        ColumnLayout {
            spacing: 2
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            QQC2.Label {
                text: row.title
                font.weight: Font.Medium
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
            QQC2.Label {
                text: row.subtitle
                visible: text !== ""
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }
        QQC2.Slider {
            id: slider
            visible: row.showSlider
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            onMoved: {
                const snapped = Math.round(value / row.stepSize) * row.stepSize
                if (snapped !== value) value = snapped
                row.moved()
            }
        }
        QQC2.Label {
            text: row.valueText
            font.weight: Font.Medium
            font.features: { "tnum": 1 }
            horizontalAlignment: Text.AlignRight
            Layout.minimumWidth: Kirigami.Units.gridUnit * 4
        }
    }
}
