import QtQuick
import org.kde.kirigami as Kirigami

// Panel for every card: theme "view" colour, soft shadow, generous rounded corners.
Kirigami.ShadowedRectangle {
    default property alias content: inner.data
    property real padding: Kirigami.Units.largeSpacing * 2
    Kirigami.Theme.colorSet: Kirigami.Theme.View
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor
    radius: Kirigami.Units.cornerRadius * 3
    border.width: 1
    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.06)
    shadow.size: Kirigami.Units.gridUnit * 0.8
    shadow.yOffset: 2
    shadow.color: Qt.rgba(0, 0, 0, 0.25)
    implicitHeight: (inner.children.length > 0 ? inner.children[0].implicitHeight : 0) + padding * 2
    Item {
        id: inner
        anchors.fill: parent
        anchors.margins: parent.padding
    }
}
