import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// GPU mode card: icon, title, mode name and a short description; selected like ModeCard.
QQC2.AbstractButton {
    id: card
    property url iconSource
    property string title
    property string subtitle
    property string description
    property bool selected: false
    readonly property color accent: Kirigami.Theme.highlightColor

    hoverEnabled: true
    Layout.fillWidth: true
    implicitHeight: body.implicitHeight + Kirigami.Units.gridUnit * 2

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

    contentItem: Item {
        // Small accent dot marks the active mode, in the corner as on the mode cards.
        Rectangle {
            visible: card.selected
            width: 8; height: 8; radius: 4
            color: card.accent
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Kirigami.Units.largeSpacing
            z: 1
        }
        ColumnLayout {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Kirigami.Units.gridUnit
            spacing: Kirigami.Units.largeSpacing
            RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Layout.fillWidth: true
                IconBadge {
                    source: card.iconSource
                    tint: card.selected ? card.accent : Kirigami.Theme.textColor
                    size: Kirigami.Units.gridUnit * 2.5
                }
                ColumnLayout {
                    spacing: 1
                    Layout.fillWidth: true
                    QQC2.Label {
                        text: card.title
                        font.weight: Font.DemiBold
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                    }
                    QQC2.Label {
                        text: card.subtitle
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.88
                        color: Kirigami.Theme.disabledTextColor
                    }
                }
            }
            QQC2.Label {
                text: card.description
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }
    }
}
