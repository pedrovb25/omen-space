import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Card title with a theme icon on a tinted tile.
RowLayout {
    property url iconSource
    // Theme icon name instead of a file; drawn as a mask in `tint`.
    property string iconName
    property color tint: Kirigami.Theme.textColor
    property string text
    spacing: Kirigami.Units.largeSpacing
    Rectangle {
        readonly property real size: Kirigami.Units.gridUnit * 1.7
        implicitWidth: size
        implicitHeight: size
        radius: size * 0.3
        color: Qt.alpha(parent.tint, 0.14)
        Kirigami.Icon {
            anchors.centerIn: parent
            source: parent.parent.iconName || parent.parent.iconSource
            isMask: parent.parent.iconName !== ""
            color: parent.parent.tint
            width: parent.size * 0.56
            height: width
        }
    }
    QQC2.Label {
        text: parent.text
        font.weight: Font.DemiBold
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
        Layout.fillWidth: true
        elide: Text.ElideRight
    }
}
