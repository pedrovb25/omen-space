import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Titled group of setting rows on a card (like an Adwaita preferences group).
ColumnLayout {
    id: group
    property string title
    property string description
    default property alias rows: body.data
    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    Kirigami.Heading {
        text: group.title
        level: 4
        font.weight: Font.DemiBold
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
    }
    QQC2.Label {
        text: group.description
        visible: text !== ""
        color: Kirigami.Theme.disabledTextColor
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
        Layout.bottomMargin: Kirigami.Units.smallSpacing
    }
    Card {
        Layout.fillWidth: true
        padding: Kirigami.Units.largeSpacing * 2
        ColumnLayout {
            id: body
            width: parent.width
            spacing: 0
        }
    }
}
