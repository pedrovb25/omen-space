import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Title/subtitle row with a drop-down on the right; `activated(index)` only on user action.
ColumnLayout {
    id: row
    property string title
    property string subtitle
    property string iconName       // optional leading icon (2.9.0 rows)
    property alias model: combo.model
    property alias currentIndex: combo.currentIndex
    property bool showSeparator: true
    signal activated(int index)
    spacing: 0
    Layout.fillWidth: true
    Kirigami.Separator { visible: row.showSeparator; Layout.fillWidth: true; opacity: 0.6 }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.largeSpacing
        Layout.bottomMargin: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.gridUnit
        Kirigami.Icon {
            visible: row.iconName !== ""
            source: row.iconName
            isMask: true                 // one colour, like the 2.9.0 rows
            color: Kirigami.Theme.textColor
            opacity: row.enabled ? 0.85 : 0.4
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Layout.preferredWidth
            Layout.rightMargin: -Kirigami.Units.smallSpacing
        }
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
        QQC2.ComboBox {
            id: combo
            Layout.preferredWidth: Math.max(implicitWidth, Kirigami.Units.gridUnit * 12)
            Layout.maximumWidth: Kirigami.Units.gridUnit * 20
            onActivated: index => row.activated(index)
        }
    }
}
