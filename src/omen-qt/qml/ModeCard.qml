import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Selectable card (performance, fan and MUX modes). Selected: accent tint and accent outline,
// so a bright accent colour does not turn into a solid block.
QQC2.AbstractButton {
    id: card
    property url iconSource
    property string title
    property string subtitle
    property bool selected: false
    property bool compact: false
    readonly property color accent: Kirigami.Theme.highlightColor

    hoverEnabled: true
    implicitHeight: compact ? Kirigami.Units.gridUnit * 3.3 : Kirigami.Units.gridUnit * 5
    Layout.fillWidth: true

    background: Kirigami.ShadowedRectangle {
        Kirigami.Theme.colorSet: Kirigami.Theme.View
        Kirigami.Theme.inherit: false
        radius: Kirigami.Units.cornerRadius * 3
        color: card.selected ? Qt.tint(Kirigami.Theme.backgroundColor, Qt.alpha(card.accent, 0.16))
             : card.hovered ? Qt.tint(Kirigami.Theme.backgroundColor, Qt.alpha(Kirigami.Theme.textColor, 0.05))
             : Kirigami.Theme.backgroundColor
        border.width: card.selected ? 2 : 1
        border.color: card.selected ? card.accent
                    : card.hovered ? Qt.alpha(card.accent, 0.45)
                    : Qt.alpha(Kirigami.Theme.textColor, 0.06)
        shadow.size: card.selected ? Kirigami.Units.gridUnit : Kirigami.Units.gridUnit * 0.6
        shadow.yOffset: 2
        shadow.color: card.selected ? Qt.alpha(card.accent, 0.18) : Qt.rgba(0, 0, 0, 0.22)
        Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
    }

    // Large cards (2.9.0 style): the description moves to a tooltip.
    QQC2.ToolTip.text: !compact ? subtitle : ""
    QQC2.ToolTip.visible: !compact && hovered && subtitle !== ""
    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay

    contentItem: Item {
        // Compact (fan modes): icon tile, title and subtitle in a row.
        RowLayout {
            visible: card.compact
            anchors.left: parent.left
            anchors.leftMargin: Kirigami.Units.gridUnit
            anchors.right: parent.right
            anchors.rightMargin: Kirigami.Units.largeSpacing
            anchors.verticalCenter: parent.verticalCenter
            spacing: Kirigami.Units.largeSpacing
            IconBadge {
                source: card.iconSource
                tint: card.selected ? card.accent : Kirigami.Theme.textColor
                size: Kirigami.Units.gridUnit * 1.9
            }
            ColumnLayout {
                spacing: 1
                Layout.fillWidth: true
                QQC2.Label {
                    text: card.title
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                QQC2.Label {
                    text: card.subtitle
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.88
                    color: Kirigami.Theme.disabledTextColor
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }
        }
        // Large (performance / MUX modes): centred icon with the title below.
        ColumnLayout {
            visible: !card.compact
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing + 2
            Kirigami.Icon {
                source: card.iconSource
                Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                Layout.preferredHeight: Layout.preferredWidth
                Layout.alignment: Qt.AlignHCenter
                scale: card.hovered && !card.selected ? 1.08 : 1
                Behavior on scale { NumberAnimation { duration: Kirigami.Units.shortDuration } }
            }
            QQC2.Label {
                text: card.title
                font.weight: Font.DemiBold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
                Layout.alignment: Qt.AlignHCenter
            }
        }
        // Radio mark in the corner of large cards.
        Rectangle {
            visible: !card.compact
            width: 14; height: 14; radius: 7
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Kirigami.Units.largeSpacing
            color: card.selected ? card.accent : "transparent"
            border.width: card.selected ? 0 : 1.5
            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.35)
            Rectangle {
                visible: card.selected
                anchors.centerIn: parent
                width: 6; height: 6; radius: 3
                color: Kirigami.Theme.backgroundColor
            }
        }
    }
}
