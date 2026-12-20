import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Device card: laptop picture, model, specs and, optionally, the charge limit on the right.
Card {
    id: card
    required property var app
    property bool showLimit: true
    readonly property var s: app.specs || {}

    function rows() {
        const r = [["CPU", s.cpu_spec], ["GPU", s.gpu_spec], ["RAM", s.ram_spec]]
        if (s.battery_spec) r.push([app.t("mon_battery"), s.battery_spec])
        for (const d of app.driveBlocks(s)) r.push([d.title, d.spec])
        r.push(["OS", s.os_spec])
        return r
    }

    RowLayout {
        width: parent.width
        spacing: Kirigami.Units.gridUnit

        Image {
            source: card.app.asset((card.s.product_name || "").toLowerCase().includes("omen") || !card.s.product_name
                                   ? "omen_laptop.png" : "victus_laptop.png")
            sourceSize.width: Kirigami.Units.gridUnit * 5
            fillMode: Image.PreserveAspectFit
            Layout.preferredWidth: Kirigami.Units.gridUnit * 5
            Layout.alignment: Qt.AlignVCenter
        }

        ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter

            Kirigami.Heading {
                text: card.s.product_name || "…"
                level: 2
                font.weight: Font.DemiBold
                Layout.bottomMargin: Kirigami.Units.smallSpacing
            }
            GridLayout {
                columns: 2
                columnSpacing: Kirigami.Units.gridUnit
                rowSpacing: 2
                Repeater {
                    model: card.rows()
                    delegate: SectionLabel {
                        required property var modelData
                        required property int index
                        text: modelData[0]
                        Layout.row: index
                        Layout.column: 0
                    }
                }
                Repeater {
                    model: card.rows()
                    delegate: QQC2.Label {
                        required property var modelData
                        required property int index
                        text: modelData[1] || "…"
                        Layout.row: index
                        Layout.column: 1
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        elide: Text.ElideRight
                    }
                }
            }
        }

        BatteryLimitBox {
            visible: card.showLimit && card.app.chargeLimitSupported
            app: card.app
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
        }
    }
}
