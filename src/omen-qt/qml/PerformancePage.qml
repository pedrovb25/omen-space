import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// First page: device card, performance modes, fan modes and live CPU/GPU/device cards,
// laid out like the GTK window.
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

    SpecCard {
        app: page.app
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.topMargin: Kirigami.Units.smallSpacing
            Kirigami.Heading {
                text: page.app.t("title_performance")
                level: 1
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }
            Rectangle {
                implicitWidth: chip.implicitWidth + Kirigami.Units.largeSpacing * 2
                implicitHeight: chip.implicitHeight + Kirigami.Units.smallSpacing * 2
                radius: height / 2
                color: Qt.alpha(Kirigami.Theme.textColor, 0.05)
                border.width: 1
                border.color: Qt.alpha(Kirigami.Theme.textColor, 0.1)
                RowLayout {
                    id: chip
                    anchors.centerIn: parent
                    spacing: Kirigami.Units.smallSpacing
                    Rectangle {
                        width: 8; height: 8; radius: 4
                        color: page.app.daemonOnline ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
                    }
                    QQC2.Label { text: page.app.t("daemon_label") }
                }
            }
        }
        QQC2.Label {
            text: page.app.t("system_profiles_desc")
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        SectionHeading { upperText: page.app.t("perf_modes_cat") }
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

        LiveRow {
            app: page.app
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }

    // Preset curve editor (pencil on a preset card).
    Kirigami.Dialog {
        id: presetEditor
        title: page.app.t("custom_curve_title")
        padding: Kirigami.Units.gridUnit
        property string name
        function edit(p) { name = p.name; editCanvas.points = p.points; open() }
        customFooterActions: [
            Kirigami.Action {
                text: page.app.t("delete")
                icon.name: "user-trash-symbolic"
                onTriggered: { page.savePresets(page.presets.filter(x => x.name !== presetEditor.name)); presetEditor.close() }
            },
            Kirigami.Action {
                text: page.app.t("save")
                icon.name: "document-save-symbolic"
                onTriggered: {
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
            QQC2.Label { text: page.app.t("editing_preset").replace("{}", presetEditor.name); font.weight: Font.DemiBold }
            QQC2.Label { text: page.app.t("custom_curve_hint"); color: Kirigami.Theme.disabledTextColor; wrapMode: Text.WordWrap; Layout.maximumWidth: 360 }
            FanCurveCanvas {
                id: editCanvas
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 320
                Layout.preferredHeight: 320
            }
        }
    }
}
