import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "RGB Studio": keyboard effects and colours (1-zone and 4-zone keyboards) and the lightbar
// group, laid out like the GTK page.
ColumnLayout {
    id: page
    required property var app
    spacing: Kirigami.Units.largeSpacing

    property bool loaded: false
    opacity: loaded || !app.daemonOnline ? 1 : 0

    // Keyboard layout: Ajustes can force one (zone_override), otherwise OMEN = 4 zones.
    property int zones: 4
    property var zoneColors: ["#0099ED", "#0099ED", "#0099ED", "#0099ED"]
    property var lightbar: ["#E03454", "#0099EE", "#0099EE", "#E03454"]
    property var keyColors: ({})
    property string paint: "#0099ED"
    property string effect: "static"
    property real speed: 50
    property real brightness: 100
    property bool lightbarHw: false
    // Ajustes > "Lightbar UI"; ignored without a lightbar so the reason stays visible.
    property bool lightbarPref: true
    // 2.9.0 dropped the "show lightbar" setting: the groups are always there, greyed out
    // without lightbar hardware.
    readonly property bool lightbarShown: true

    readonly property var effects: zones === 1
        ? [["static", "effect_static"], ["breathing", "effect_breathing"], ["cycle", "effect_cycle"]]
        : [["static", "effect_static"], ["breathing", "effect_breathing"], ["blinking", "effect_blinking"],
           ["cycle", "effect_cycle"], ["wave", "effect_wave_custom"], ["wave_rainbow", "effect_wave_rainbow"]]

    function colorKeys() {
        const m = {}
        for (const k of kbView.keys) m[k.name] = zones === 1 ? zoneColors[0] : zoneColors[kbView.zoneFor(k.name) - 1]
        keyColors = m
    }
    function hex(s) { return s.startsWith("#") ? s.toUpperCase() : "#" + s.toUpperCase() }

    function load() {
        const st = app.userSettings()
        const product = (app.specs.product_name || "").toLowerCase()
        zones = st.zone_override === 2 ? 1 : 4
        lightbarHw = /desktop|transcend|max/.test(product)
        lightbarPref = st.lightbar_enabled !== undefined ? st.lightbar_enabled : true
        app.callJson("Rgb", "GetState", [], function(ok, s) {
            loaded = true
            if (!ok || !s) { colorKeys(); return }
            if (Array.isArray(s.colors)) {
                const c = s.colors.map(hex)
                zoneColors = c.slice(0, 4)
                if (c.length >= 8) lightbar = c.slice(4, 8)
            }
            if (s.mode) effect = s.mode
            if (s.speed != null) speed = s.speed
            if (s.brightness != null) brightness = s.brightness
            colorKeys()
        })
    }
    Component.onCompleted: load()
    Connections {
        target: page.app
        function onUserSettingsChanged() {
            const st = page.app.userSettings()
            page.lightbarPref = st.lightbar_enabled !== undefined ? st.lightbar_enabled : true
            const z = st.zone_override === 2 ? 1 : 4
            if (z !== page.zones) { page.zones = z; page.colorKeys() }
        }
    }

    function setEffect(m) {
        effect = m
        app.call("Rgb", "SetMode", [["s", m], ["i", Math.round(speed)]])
    }
    // Paint the given keys; on 4-zone keyboards that means their whole zones.
    function onPainted(names, done) {
        const m = Object.assign({}, keyColors)
        const touched = []
        for (const n of names) {
            m[n] = paint
            const z = zones === 1 ? 1 : kbView.zoneFor(n)
            if (!touched.includes(z)) touched.push(z)
        }
        keyColors = m
        const zc = zoneColors.slice()
        for (const z of touched) zc[z - 1] = paint
        zoneColors = zc
        if (!done) return
        if (zones === 1) app.call("Rgb", "SetColor", [["i", 8], ["s", paint]])
        else for (const z of touched) app.call("Rgb", "SetColor", [["i", z - 1], ["s", paint]])
    }
    function resetDefaults() {
        const def = zones === 1 ? ["#FFFFFF", "#FFFFFF", "#FFFFFF", "#FFFFFF"] : ["#FF0055", "#9900FF", "#0066FF", "#00FFAA"]
        zoneColors = def
        colorKeys()
        if (zones === 1) app.call("Rgb", "SetColor", [["i", 8], ["s", def[0]]])
        else def.forEach((c, i) => app.call("Rgb", "SetColor", [["i", i], ["s", c]]))
        setEffect("static")
    }

    Item { implicitHeight: Kirigami.Units.largeSpacing }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.gridUnit
        Layout.rightMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            Kirigami.Heading {
                text: page.app.t("title_lighting")
                level: 1
                font.weight: Font.DemiBold
                Layout.topMargin: Kirigami.Units.smallSpacing
            }
            QQC2.Label {
                text: page.app.t("lighting_desc")
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        // Keyboard.
        Card {
            Layout.fillWidth: true
            ColumnLayout {
                width: parent.width
                spacing: Kirigami.Units.largeSpacing

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing
                    QQC2.Label { text: "Select:"; color: Kirigami.Theme.disabledTextColor }
                    Row {
                        spacing: 0
                        Repeater {
                            model: [["off", "Off"], ["key", "Key"], ["zone", "Zone"], ["all", "All"]]
                            QQC2.Button {
                                required property var modelData
                                text: modelData[1]
                                checkable: true
                                // Single keys only exist on per-key keyboards.
                                enabled: modelData[0] !== "key"
                                checked: kbView.selMode === modelData[0]
                                onClicked: kbView.selMode = modelData[0]
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    QQC2.Label { text: "Effect:"; color: Kirigami.Theme.disabledTextColor }
                    QQC2.ComboBox {
                        model: page.effects.map(e => page.app.t(e[1]))
                        currentIndex: Math.max(0, page.effects.findIndex(e => e[0] === page.effect))
                        onActivated: index => page.setEffect(page.effects[index][0])
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 13
                    }
                }

                KeyboardView {
                    id: kbView
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.smallSpacing
                    keyColors: page.keyColors
                    effect: page.effect
                    speed: page.speed
                    animate: page.visible && page.Window.window && page.Window.window.visible
                    onPainted: (names, done) => page.onPainted(names, done)
                }

                QQC2.Label {
                    text: page.app.t("rgb_paint_hint")
                    color: Kirigami.Theme.disabledTextColor
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Kirigami.Units.gridUnit
                    RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        QQC2.Label { text: "Color:"; color: Kirigami.Theme.disabledTextColor }
                        ColorButton {
                            color: page.paint
                            onPicked: hex => page.paint = hex
                        }
                        QQC2.Button {
                            text: page.app.t("kb_reset_default")
                            icon.name: "edit-undo"
                            onClicked: page.resetDefaults()
                        }
                    }
                    Kirigami.Separator { Layout.fillHeight: true }
                    GridLayout {
                        columns: 3
                        columnSpacing: Kirigami.Units.largeSpacing
                        rowSpacing: Kirigami.Units.smallSpacing
                        QQC2.Label { text: page.app.t("kb_effect_speed") }
                        QQC2.Slider {
                            from: 0; to: 100
                            value: page.speed
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 9
                            onMoved: { page.speed = Math.round(value); page.app.call("Rgb", "SetMode", [["s", page.effect], ["i", page.speed]]) }
                        }
                        QQC2.Label { text: Math.round(page.speed); font.features: { "tnum": 1 }; Layout.minimumWidth: Kirigami.Units.gridUnit * 1.5 }
                        QQC2.Label { text: page.app.t("kb_brightness") }
                        QQC2.Slider {
                            from: 0; to: 100
                            value: page.brightness
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 9
                            onMoved: {
                                page.brightness = Math.round(value)
                                page.app.call("Rgb", "SetGlobal", [["b", page.brightness > 0], ["i", page.brightness], ["s", "ltr"]])
                            }
                        }
                        QQC2.Label { text: Math.round(page.brightness); font.features: { "tnum": 1 } }
                    }
                }
            }
        }

        // Lightbar: shown greyed out with the reason on laptops without one, as in GTK.
        SettingsGroup {
            title: page.app.t("lightbar_group")
            visible: page.lightbarShown
            description: page.lightbarHw ? page.app.t("lightbar_desc") : page.app.t("lightbar_unsupported")
            enabled: page.lightbarHw
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                RowLayout {
                    Layout.fillWidth: true
                    Layout.bottomMargin: Kirigami.Units.largeSpacing
                    ColumnLayout {
                        spacing: 2
                        Layout.fillWidth: true
                        QQC2.Label { text: page.app.t("lightbar_enable"); font.weight: Font.Medium }
                        QQC2.Label {
                            text: page.app.t("lightbar_enable_sub")
                            color: Kirigami.Theme.disabledTextColor
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                        }
                    }
                    QQC2.Switch { id: lbEnable; checked: true }
                }
                ColumnLayout {
                    visible: lbEnable.checked
                    Layout.fillWidth: true
                    spacing: 0
                    Kirigami.Separator { Layout.fillWidth: true; opacity: 0.6 }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Kirigami.Units.largeSpacing
                        Layout.bottomMargin: Kirigami.Units.largeSpacing
                        QQC2.Label { text: page.app.t("lightbar_effect"); font.weight: Font.Medium; Layout.fillWidth: true }
                        QQC2.ComboBox {
                            id: lbEffect
                            readonly property var modes: ["static", "wave", "breathing", "cycle"]
                            model: [page.app.t("effect_static"), page.app.t("effect_wave"), page.app.t("effect_breathing"), page.app.t("effect_cycle")]
                            onActivated: index => page.app.call("Rgb", "SetMode", [["s", modes[index]], ["i", Math.round(lbSpeed.value)]])
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 13
                        }
                    }
                    SliderRow {
                        id: lbSpeed
                        title: page.app.t("kb_effect_speed")
                        from: 0; to: 100; value: 50
                        valueText: Math.round(value)
                        onMoved: page.app.call("Rgb", "SetMode", [["s", lbEffect.modes[lbEffect.currentIndex]], ["i", Math.round(value)]])
                    }
                    SliderRow {
                        title: page.app.t("lightbar_brightness")
                        from: 0; to: 100; value: 80
                        valueText: Math.round(value)
                        onMoved: page.app.call("Rgb", "SetGlobal", [["b", value > 0], ["i", Math.round(value)], ["s", "ltr"]])
                    }
                }
            }
        }

        SettingsGroup {
            visible: lbEnable.checked && page.lightbarShown
            title: page.app.t("lightbar_segments")
            enabled: page.lightbarHw
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing
                RowLayout {
                    Layout.fillWidth: true
                    QQC2.Label { text: page.app.t("lightbar_title"); font.weight: Font.Medium; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                    ColorButton {
                        label: page.app.t("lightbar_sync_btn")
                        color: Kirigami.Theme.alternateBackgroundColor
                        size: Kirigami.Units.gridUnit * 1.8
                        onPicked: hex => {
                            page.lightbar = [hex, hex, hex, hex]
                            for (let i = 0; i < 4; i++) page.app.call("Rgb", "SetColor", [["i", 4 + i], ["s", hex]])
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing
                    uniformCellSizes: true
                    Repeater {
                        model: 4
                        ColorButton {
                            required property int index
                            Layout.fillWidth: true
                            size: Kirigami.Units.gridUnit * 2.6
                            label: page.app.t("lb_seg_" + (index + 1))
                            color: page.lightbar[index]
                            onPicked: hex => {
                                const l = page.lightbar.slice(); l[index] = hex; page.lightbar = l
                                page.app.call("Rgb", "SetColor", [["i", 4 + index], ["s", hex]])
                            }
                        }
                    }
                }
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit }
}
