import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Clickable row with an optional leading icon, title, subtitle and a trailing item.
QQC2.ItemDelegate {
    id: row
    property string title
    property string subtitle
    property string iconName
    property url iconSource
    property bool showSeparator: true
    property bool chevron: false
    default property alias trailing: trail.data
    Layout.fillWidth: true
    leftPadding: 0; rightPadding: 0
    topPadding: Kirigami.Units.largeSpacing + (showSeparator ? 1 : 0)
    bottomPadding: Kirigami.Units.largeSpacing
    background: Item {
        Kirigami.Separator { visible: row.showSeparator; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; opacity: 0.6 }
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: row.showSeparator ? 1 : 0
            radius: Kirigami.Units.cornerRadius
            color: row.hovered && row.hoverEnabled ? Qt.alpha(Kirigami.Theme.textColor, 0.05) : "transparent"
        }
    }
    contentItem: RowLayout {
        spacing: Kirigami.Units.largeSpacing
        Kirigami.Icon {
            visible: row.iconName !== "" || row.iconSource.toString() !== ""
            source: row.iconName || row.iconSource
            // Theme icons in one colour, like the 2.9.0 rows; picture assets keep theirs.
            isMask: row.iconName !== ""
            color: Kirigami.Theme.textColor
            opacity: 0.85
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Layout.preferredWidth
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
        RowLayout { id: trail; spacing: Kirigami.Units.largeSpacing }
        Kirigami.Icon {
            visible: row.chevron
            source: "go-next-symbolic"
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Layout.preferredWidth
        }
    }
}
