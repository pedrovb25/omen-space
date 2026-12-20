import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Pill switcher in a page header ("General | Energía avanzada"), like the 2.9.0 window.
Rectangle {
    id: tabs
    property var model: []
    property int currentIndex: 0
    signal activated(int index)

    radius: height / 2
    color: Qt.alpha(Kirigami.Theme.textColor, 0.06)
    border.width: 1
    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.08)
    implicitWidth: row.implicitWidth + 8
    implicitHeight: row.implicitHeight + 8

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 2
        Repeater {
            model: tabs.model
            QQC2.AbstractButton {
                id: tab
                required property string modelData
                required property int index
                readonly property bool current: tabs.currentIndex === index
                hoverEnabled: true
                implicitWidth: label.implicitWidth + Kirigami.Units.gridUnit * 1.6
                implicitHeight: label.implicitHeight + Kirigami.Units.largeSpacing * 1.4
                onClicked: tabs.activated(index)   // the page owns currentIndex (bound to its state)
                background: Rectangle {
                    radius: height / 2
                    color: tab.current ? Qt.alpha(Kirigami.Theme.textColor, 0.12)
                         : tab.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.05) : "transparent"
                    Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                }
                contentItem: QQC2.Label {
                    id: label
                    text: tab.modelData
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.weight: tab.current ? Font.DemiBold : Font.Medium
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.92
                    opacity: tab.current ? 1 : 0.75
                }
            }
        }
    }
}
