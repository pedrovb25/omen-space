import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Rendimiento, laid out like the 2.9.0 window: title with the laptop model and the
// "General | Energía avanzada" tabs; General has the performance and fan modes, presets
// and the custom curve. The live strip sits under the page (TelemetryDock in Main).
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing

    function setPower(p) {
        app.powerProfile = p
        app.call("Power", "SetPowerProfile", [["s", p]])
    }
    function setFan(m) {
        activePreset = ""
        app.fanMode = m
        app.call("Fan", "SetFanMode", [["s", m]])
    }

    // Custom curve and saved presets (~/.config/omenspace/fan_presets.json, shared with GTK).
    property bool curveOpen: false
    property string activePreset: ""
    property var presets: []
    function loadPresets() {
        const text = app.readConfigFile("fan_presets.json")
        if (text === "") {
            presets = [{ name: "Quiet", points: [[40, 0], [55, 15], [70, 35], [85, 60], [100, 100]] }]
            return
        }
        try { const p = JSON.parse(text); presets = Array.isArray(p) ? p : [] } catch (e) { presets = [] }
    }
    function savePresets(list) {
        presets = list
        app.writeConfigFile("fan_presets.json", JSON.stringify(list, null, 2))
    }
    function sendCurve(points) {
        app.call("Fan", "SaveCustomCurve", [["s", JSON.stringify(points.map(p => [p[0], Math.round(p[1] * 10) / 10]))]])
    }
    function choosePreset(p) {
        curve.cpuPoints = p.points
        sendCurve(p.points)
        app.fanMode = "custom"
        app.call("Fan", "SetFanMode", [["s", "custom"]])
        activePreset = p.name
    }
    // Test helper: a screenshot path containing "curve" shows the curve card (no daemon call).
    Timer {
        interval: 2500
        running: page.app.screenshotPath().indexOf("curve") >= 0
        onTriggered: { page.app.fanMode = "custom"; page.curveOpen = true }
    }
    Component.onCompleted: {
        loadPresets()
        // Show the daemon's saved curve.
        app.callJson("Fan", "GetFanInfo", [], function(ok, info) {
            if (!ok || !info || !info.custom_curve) return
            try {
                const pts = JSON.parse(info.custom_curve)
                if (Array.isArray(pts) && pts.length) curve.cpuPoints = pts
            } catch (e) {}
        })
    }
    readonly property string power: {
        const p = app.powerProfile.toLowerCase()
        if (p === "performance") return "performance"
        if (p === "power-saver" || p === "quiet" || p === "eco") return "power-saver"
        return "balanced"
    }
    readonly property string fan: {
        const f = app.fanMode.toLowerCase()
        if (f === "manual") return "custom"
        return ["max", "quiet", "custom", "ec"].includes(f) ? f : "auto"
    }

    Item { implicitHeight: Kirigami.Units.largeSpacing }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.largeSpacing

        // Title with the laptop model, tabs on the right (2.9.0 layout).
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.gridUnit
            ColumnLayout {
                spacing: Kirigami.Units.smallSpacing
                Layout.fillWidth: true
                Kirigami.Heading {
                    text: page.app.t("title_performance")
                    level: 1
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true      // lets the column take the row's spare width
                }
                Rectangle {
                    visible: !!page.app.specs.product_name
                    implicitWidth: modelChip.implicitWidth + Kirigami.Units.largeSpacing * 2
                    implicitHeight: modelChip.implicitHeight + Kirigami.Units.smallSpacing * 2
                    radius: Kirigami.Units.cornerRadius * 1.5
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.05)
                    border.width: 1
                    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
                    RowLayout {
                        id: modelChip
                        anchors.centerIn: parent
                        spacing: Kirigami.Units.smallSpacing
                        Kirigami.Icon { source: "computer-laptop-symbolic"; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                        QQC2.Label {
                            text: page.app.specs.product_name || ""
                            font.weight: Font.DemiBold
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                        }
                    }
                }
            }
            SegmentedTabs {
                model: [page.app.t("tab_general"), page.app.t("nav_undervolt")]
                currentIndex: page.app.perfTab
                onActivated: index => page.app.perfTab = index
                Layout.alignment: Qt.AlignTop
            }
        }
    }

    ColumnLayout {
        visible: page.app.perfTab === 0
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.largeSpacing

        ColumnLayout {
            spacing: 2
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            SectionHeading { upperText: page.app.t("perf_modes_cat") }
            QQC2.Label {
                text: page.app.t("system_profiles_desc")
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }
        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            ModeCard {
                iconSource: page.app.asset("eco.svg")
                title: page.app.t("mode_eco"); subtitle: page.app.t("mode_eco_sub")
                selected: page.power === "power-saver"
                onClicked: page.setPower("power-saver")
            }
            ModeCard {
                iconSource: page.app.asset("balanced.svg")
                title: page.app.t("mode_balanced"); subtitle: page.app.t("mode_balanced_sub")
                selected: page.power === "balanced"
                onClicked: page.setPower("balanced")
            }
            ModeCard {
                iconSource: page.app.asset("performance.svg")
                title: page.app.t("mode_performance"); subtitle: page.app.t("mode_performance_sub")
                selected: page.power === "performance"
                onClicked: page.setPower("performance")
            }
        }

        RowLayout {
            Layout.topMargin: Kirigami.Units.smallSpacing
            SectionHeading { upperText: page.app.t("fan_modes_cat"); Layout.fillWidth: true }
            QQC2.Button {
                icon.name: "list-add-symbolic"
                text: page.app.t("new_preset")
                onClicked: presetEditor.create()
            }
            QQC2.ToolButton {
                icon.name: "view-more-symbolic"
                text: page.fan === "ec" ? "EC" : ""
                display: page.fan === "ec" ? QQC2.AbstractButton.TextBesideIcon : QQC2.AbstractButton.IconOnly
                QQC2.ToolTip.text: page.app.t("fan_more_options")
                QQC2.ToolTip.visible: hovered
                onClicked: ecMenu.open()
                QQC2.Popup {
                    id: ecMenu
                    y: parent.height
                    x: parent.width - width
                    width: Kirigami.Units.gridUnit * 16
                    contentItem: ColumnLayout {
                        QQC2.Button {
                            icon.name: "preferences-system-symbolic"
                            text: page.app.t("ec_delegate")
                            checkable: true
                            checked: page.fan === "ec"
                            QQC2.ToolTip.text: page.app.t("ec_delegate_tooltip")
                            QQC2.ToolTip.visible: hovered
                            onClicked: { page.setFan("ec"); ecMenu.close() }
                            Layout.fillWidth: true
                        }
                        QQC2.Label {
                            visible: page.app.boardName.toUpperCase() === "8C75"
                            text: page.app.t("ec_board_warning")
                            wrapMode: Text.WordWrap
                            opacity: 0.7
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.82
                            Layout.fillWidth: true
                        }
                    }
                }
            }
        }
        GridLayout {
            columns: 4
            columnSpacing: Kirigami.Units.largeSpacing
            rowSpacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            uniformCellWidths: true
            ModeCard {
                compact: true
                iconSource: page.app.asset("eco.svg")
                title: page.app.t("fan_quiet"); subtitle: page.app.t("fan_quiet_sub")
                selected: page.fan === "quiet"
                onClicked: page.setFan("quiet")
                QQC2.ToolTip.text: page.app.t("fan_quiet_tooltip"); QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
            ModeCard {
                compact: true
                iconSource: page.app.asset("balanced.svg")
                title: page.app.t("fan_auto"); subtitle: page.app.t("fan_auto_sub")
                selected: page.fan === "auto"
                onClicked: page.setFan("auto")
                QQC2.ToolTip.text: page.app.t("fan_auto_tooltip"); QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
            ModeCard {
                compact: true
                iconSource: page.app.asset("performance.svg")
                title: page.app.t("fan_max"); subtitle: page.app.t("fan_max_sub")
                selected: page.fan === "max"
                onClicked: page.setFan("max")
                QQC2.ToolTip.text: page.app.t("fan_max_tooltip"); QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
            ModeCard {
                compact: true
                iconSource: page.app.asset("custom.svg")
                title: page.app.t("fan_custom"); subtitle: page.app.t("fan_custom_sub")
                selected: page.fan === "custom" && page.activePreset === ""
                onClicked: { if (page.fan !== "custom" || page.activePreset !== "") page.setFan("custom"); page.curveOpen = true }
                QQC2.ToolTip.text: page.app.t("fan_custom_tooltip"); QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
            Repeater {
                model: page.presets
                ModeCard {
                    id: presetCard
                    required property var modelData
                    compact: true
                    iconSource: page.app.asset("custom.svg")
                    title: modelData.name
                    subtitle: page.app.t("preset_sub")
                    selected: page.fan === "custom" && page.activePreset === modelData.name
                    onClicked: page.choosePreset(modelData)
                    Row {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Kirigami.Units.smallSpacing
                        opacity: presetCard.hovered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
                        QQC2.ToolButton {
                            icon.name: "document-edit-symbolic"
                            onClicked: presetEditor.edit(presetCard.modelData)
                        }
                        QQC2.ToolButton {
                            icon.name: "user-trash-symbolic"
                            icon.color: Kirigami.Theme.negativeTextColor
                            onClicked: page.savePresets(page.presets.filter(x => x.name !== presetCard.modelData.name))
                        }
                    }
                }
            }
        }

        FanCurveCard {
            id: curve
            app: page.app
            Layout.fillWidth: true
            visible: page.curveOpen && page.fan === "custom" && page.activePreset === ""
            onApplied: page.curveOpen = false
            onPresetSaved: (name, points) => {
                const list = page.presets.filter(x => x.name !== name)
                const at = page.presets.findIndex(x => x.name === name)
                const entry = { name: name, points: points }
                if (at >= 0) { const l = page.presets.slice(); l[at] = entry; page.savePresets(l) }
                else page.savePresets(list.concat([entry]))
            }
            onPresetDeleted: name => page.savePresets(page.presets.filter(x => x.name !== name))
        }

        ChargeLimitSection {
            app: page.app
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.largeSpacing
        }

    }

    UndervoltPage {
        app: page.app
        embedded: true
        visible: page.app.perfTab === 1
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }

    // Preset curve editor (pencil on a preset card).
    Kirigami.Dialog {
        id: presetEditor
        title: presetEditor.creating ? page.app.t("new_preset") : page.app.t("custom_curve_title")
        padding: Kirigami.Units.gridUnit
        property string name
        property bool creating: false
        function edit(p) { creating = false; name = p.name; editCanvas.points = p.points; open() }
        function create() {
            creating = true
            name = ""
            nameField.text = ""
            editCanvas.points = curve.cpuPoints
            open()
        }
        customFooterActions: [
            Kirigami.Action {
                text: page.app.t("delete")
                icon.name: "user-trash-symbolic"
                visible: !presetEditor.creating
                onTriggered: { page.savePresets(page.presets.filter(x => x.name !== presetEditor.name)); presetEditor.close() }
            },
            Kirigami.Action {
                text: page.app.t("save")
                icon.name: "document-save-symbolic"
                enabled: !presetEditor.creating || nameField.text.trim() !== ""
                onTriggered: {
                    if (presetEditor.creating) {
                        const n = nameField.text.trim()
                        page.savePresets(page.presets.filter(x => x.name !== n).concat([{ name: n, points: editCanvas.points }]))
                        presetEditor.close()
                        return
                    }
                    const l = page.presets.map(x => x.name === presetEditor.name ? { name: x.name, points: editCanvas.points } : x)
                    page.savePresets(l)
                    if (page.activePreset === presetEditor.name && page.fan === "custom") {
                        curve.cpuPoints = editCanvas.points
                        page.sendCurve(editCanvas.points)
                    }
                    presetEditor.close()
                }
            }
        ]
        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            QQC2.Label { visible: !presetEditor.creating; text: page.app.t("editing_preset").replace("{}", presetEditor.name); font.weight: Font.DemiBold }
            QQC2.TextField {
                id: nameField
                visible: presetEditor.creating
                placeholderText: page.app.t("preset_name")
                Layout.fillWidth: true
            }
            QQC2.Label { text: page.app.t("custom_curve_hint") + ". " + page.app.t("curve_both_fans"); color: Kirigami.Theme.disabledTextColor; wrapMode: Text.WordWrap; Layout.maximumWidth: 360 }
            FanCurveCanvas {
                id: editCanvas
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 320
                Layout.preferredHeight: 320
            }
        }
    }
}
