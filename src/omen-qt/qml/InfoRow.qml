import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Name ........ value" line with a hairline above, used in the Monitor cards.
ColumnLayout {
    id: info
    property string label
    property string value
    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true
    Kirigami.Separator { Layout.fillWidth: true; opacity: 0.6 }
    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing
        QQC2.Label {
            text: info.label
            color: Kirigami.Theme.disabledTextColor
        }
        QQC2.Label {
            text: info.value
            font.weight: Font.Medium
            elide: Text.ElideLeft
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
            Layout.preferredWidth: 0
        }
    }
}
