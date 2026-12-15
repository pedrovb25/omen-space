import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import org.kde.kirigami as Kirigami

// Round colour swatch; click opens the same palette as the GTK window plus a custom colour.
QQC2.AbstractButton {
    id: btn
    property color color: "#0099ED"
    property string label: ""
    property real size: Kirigami.Units.gridUnit * 1.8
    signal picked(string hex)
    readonly property var swatches: ["#FF0000", "#00FF00", "#0000FF", "#800080", "#40E0D0", "#FFC0CB", "#FFFFFF"]
    function hexOf(c) {
        const h = v => ("0" + Math.round(v * 255).toString(16)).slice(-2).toUpperCase()
        return "#" + h(c.r) + h(c.g) + h(c.b)
    }

    implicitWidth: label ? Math.max(size, labelText.implicitWidth + Kirigami.Units.gridUnit) : size
    implicitHeight: size
    hoverEnabled: true
    onClicked: popup.open()

    background: Rectangle {
        radius: btn.label ? Kirigami.Units.cornerRadius * 1.5 : height / 2
        color: btn.color
        border.width: btn.hovered ? 2 : 1
        border.color: btn.hovered ? Kirigami.Theme.highlightColor : Qt.rgba(1, 1, 1, 0.35)
    }
    contentItem: QQC2.Label {
        id: labelText
        visible: btn.label !== ""
        text: btn.label
        font.weight: Font.DemiBold
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.85
        color: (btn.color.r * 0.299 + btn.color.g * 0.587 + btn.color.b * 0.114) > 0.6 ? "black" : "white"
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    QQC2.Popup {
        id: popup
        y: btn.height + Kirigami.Units.smallSpacing
        padding: Kirigami.Units.largeSpacing
        RowLayout {
            spacing: Kirigami.Units.smallSpacing
            Repeater {
                model: btn.swatches
                QQC2.AbstractButton {
                    required property string modelData
                    implicitWidth: Kirigami.Units.gridUnit * 1.4
                    implicitHeight: implicitWidth
                    hoverEnabled: true
                    background: Rectangle {
                        radius: width / 2
                        color: parent.modelData
                        border.width: parent.hovered ? 2 : 1
                        border.color: parent.hovered ? Kirigami.Theme.highlightColor : Qt.rgba(1, 1, 1, 0.35)
                    }
                    onClicked: { popup.close(); btn.picked(modelData) }
                }
            }
            Kirigami.Separator { Layout.fillHeight: true }
            QQC2.ToolButton {
                icon.name: "color-picker"
                onClicked: { popup.close(); dialog.selectedColor = btn.color; dialog.open() }
            }
        }
    }
    ColorDialog {
        id: dialog
        onAccepted: btn.picked(btn.hexOf(selectedColor))
    }
}
