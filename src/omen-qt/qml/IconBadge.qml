import QtQuick
import org.kde.kirigami as Kirigami

// Icon on a soft rounded tile, tinted with `tint` (the accent when selected).
Rectangle {
    property url source
    property color tint: Kirigami.Theme.textColor
    property real size: Kirigami.Units.iconSizes.huge * 0.75
    implicitWidth: size
    implicitHeight: size
    radius: size * 0.3
    color: Qt.alpha(tint, 0.12)
    Kirigami.Icon {
        anchors.centerIn: parent
        source: parent.source
        width: parent.size * 0.56
        height: width
    }
}
