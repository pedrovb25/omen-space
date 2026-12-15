import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Title/subtitle row with a switch on the right; `toggled(on)` only on user action.
ColumnLayout {
    id: row
    property string title
    property string subtitle
    property alias checked: sw.checked
    property bool showSeparator: true
    signal toggled(bool on)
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
            QQC2.Label { text: row.title; font.weight: Font.Medium; wrapMode: Text.WordWrap; Layout.fillWidth: true }
            QQC2.Label {
                text: row.subtitle
                visible: text !== ""
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }
        QQC2.Switch { id: sw; onToggled: row.toggled(checked) }
    }
}
