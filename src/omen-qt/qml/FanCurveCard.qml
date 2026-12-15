import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Custom fan curve card under the fan modes (shown when Personalizado is picked): CPU/GPU
// switch, the draggable graph, and preset name / save / delete / apply, as in GTK.
Card {
    id: card
    required property var app
    property var cpuPoints: [[40, 20], [55, 35], [70, 60], [85, 82], [100, 100]]
    property var gpuPoints: [[40, 15], [55, 30], [70, 55], [85, 78], [100, 100]]
    property bool showGpu: false
    signal applied()
    signal presetSaved(string name, var points)
    signal presetDeleted(string name)

    ColumnLayout {
        width: parent.width
        spacing: Kirigami.Units.largeSpacing
        RowLayout {
            Layout.fillWidth: true
            Kirigami.Heading {
                text: card.app.t("custom_curve_title")
                level: 4
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }
            RowLayout {
                spacing: 0
                QQC2.Button { text: card.app.t("cpu"); checkable: true; checked: !card.showGpu; onClicked: card.showGpu = false; flat: !checked }
                QQC2.Button { text: card.app.t("gpu"); checkable: true; checked: card.showGpu; onClicked: card.showGpu = true; flat: !checked }
            }
        }
        QQC2.Label {
            text: card.app.t("custom_curve_hint")
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
        FanCurveCanvas {
            id: canvas
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 320
            Layout.preferredHeight: 320
            points: card.showGpu ? card.gpuPoints : card.cpuPoints
            lineColor: card.showGpu ? Qt.rgba(0.2, 0.8, 1.0, 1) : Qt.rgba(1.0, 0.25, 0.4, 1)
            onEdited: { if (card.showGpu) card.gpuPoints = points; else card.cpuPoints = points }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.largeSpacing
            QQC2.TextField { id: nameField; placeholderText: card.app.t("preset_name"); Layout.fillWidth: true }
            QQC2.Button {
                text: card.app.t("save_preset")
                onClicked: {
                    const n = nameField.text.trim()
                    if (!n) return
                    card.presetSaved(n, card.cpuPoints)
                    nameField.text = ""
                }
            }
            QQC2.Button {
                text: card.app.t("delete_preset")
                icon.name: "edit-delete-symbolic"
                icon.color: Kirigami.Theme.negativeTextColor
                onClicked: {
                    const n = nameField.text.trim()
                    if (!n) return
                    card.presetDeleted(n)
                    nameField.text = ""
                }
            }
            QQC2.Button {
                text: card.app.t("apply")
                highlighted: true
                // The daemon takes one curve; like the GTK window, the CPU curve is applied.
                onClicked: {
                    card.app.call("Fan", "SaveCustomCurve", [["s", JSON.stringify(card.cpuPoints.map(p => [p[0], Math.round(p[1] * 10) / 10]))]])
                    card.applied()
                }
            }
        }
    }
}
