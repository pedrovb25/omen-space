import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Information row: title and subtitle on the left, a value (optionally as a badge) on the right.
ColumnLayout {
    id: row
    property string title
    property string subtitle
    property string iconName       // optional leading icon (2.9.0 rows)
    property string value
    property color badgeColor: "transparent"
    readonly property bool badge: badgeColor.a > 0
    property bool showSeparator: true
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
        Rectangle {
            visible: row.badge
            implicitWidth: badgeLabel.implicitWidth + Kirigami.Units.largeSpacing * 2
            implicitHeight: badgeLabel.implicitHeight + Kirigami.Units.smallSpacing * 2
            radius: height / 2
            color: Qt.alpha(row.badgeColor, 0.15)
            QQC2.Label {
                id: badgeLabel
                anchors.centerIn: parent
                text: row.value
                color: row.badgeColor
                font.weight: Font.DemiBold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
            }
        }
        QQC2.Label {
            visible: !row.badge
            text: row.value
            color: Kirigami.Theme.disabledTextColor
            horizontalAlignment: Text.AlignRight
        }
    }
}
