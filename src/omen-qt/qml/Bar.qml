import QtQuick
import org.kde.kirigami as Kirigami

// Thin usage bar with a fixed colour (CPU red, GPU blue, RAM purple, drives orange...).
Rectangle {
    property real value: 0
    property color barColor: Kirigami.Theme.highlightColor
    implicitHeight: 4
    radius: 2
    color: Qt.alpha(Kirigami.Theme.textColor, 0.08)
    Rectangle {
        width: parent.width * Math.max(0, Math.min(1, parent.value))
        height: parent.height
        radius: parent.radius
        color: parent.barColor
        Behavior on width { NumberAnimation { duration: Kirigami.Units.longDuration } }
    }
}
