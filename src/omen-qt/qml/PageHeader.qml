import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Page title and description, the same on every section.
ColumnLayout {
    property string title
    property string description
    spacing: Kirigami.Units.largeSpacing
    Layout.fillWidth: true
    Kirigami.Heading {
        text: parent.title
        level: 1
        font.weight: Font.DemiBold
        Layout.topMargin: Kirigami.Units.smallSpacing
    }
    QQC2.Label {
        text: parent.description
        visible: text !== ""
        color: Kirigami.Theme.disabledTextColor
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
}
