import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Energía avanzada": voltage offsets (Intel) or Curve Optimizer (AMD), power limits and
// the TCC / Tctl temperature limit, same order and rules as the GTK page.
ColumnLayout {
    id: page
    required property var app
    // Shown as the second tab of Rendimiento: no own title or outer margins.
    property bool embedded: false
    spacing: Kirigami.Units.largeSpacing

    // State read from the daemon.
    property bool isAmd: false
    property bool voltageLocked: false
    property bool tccLocked: false
    property int tjMax: 100
    property string ryzenWarning: ""
    property bool loaded: false
    // Hidden until the daemon answered (or is not there), so the Intel texts never flash on AMD.
    opacity: loaded || !app.daemonOnline ? 1 : 0
    // What the daemon has now; Apply only sends what changed.
    property int loadedCore: 0
    property int loadedCache: 0
    property int loadedTcc: 0
    property int loadedPl1: 0
    property int loadedPl2: 0
    property real defPl1: 45
    property real defPl2: 95
    property string pl1Sub: app.t("pl1_sub")
    property string pl2Sub: app.t("pl2_sub")
    property string tccSub: app.t("tcc_sub")

    readonly property string cpu: app.specs.cpu_spec || ""
    // Intel 12th-14th gen H/P/U and Core Ultra are voltage-locked by hardware.
    function cpuLocked(c) {
        const n = c.split("·")[0].toUpperCase()
        if (n.includes("AMD") || !n.includes("INTEL")) return false
        if (/[- ](12|13|14)/.test(n)) {
            if (n.includes("HK") || n.includes("HX")) return false
            if (n.includes("H") || n.includes("P") || n.includes("U")) return true
        }
        return n.includes("ULTRA")
    }

    function load() {
        const up = cpu.toUpperCase()
        if (["HX", "I9", "ULTRA 9", "ULTRA 7", "RYZEN 9"].some(k => up.includes(k))) {
            defPl1 = 80; defPl2 = 140
            pl1Row.value = 80; pl2Row.value = 140
        } else {
            pl1Row.value = 45; pl2Row.value = 95
        }
        app.callJson("Undervolt", "GetState", [], function(ok, st) {
            if (!ok || !st) { loaded = true; return }
            isAmd = st.is_amd === true || up.includes("AMD")
            voltageLocked = cpuLocked(cpu) || st.voltage_locked === true
            ryzenWarning = st.warning || ""
            tjMax = st.tj_max || 100
            tccLocked = st.tcc_locked === true
            const off = st.offsets || {}
            const core = off.core != null ? off.core : (st.core || 0)
            const cache = off.cache != null ? off.cache : (st.cache || 0)
            coreRow.value = core; loadedCore = core
            cacheRow.value = cache; loadedCache = cache
            const tcc = st.hw_tcc_offset != null ? st.hw_tcc_offset : (st.tcc_offset || 0)
            tccRow.value = tcc; loadedTcc = tcc
            if (tccLocked) {
                const target = tjMax - tcc
                const saved = st.saved_tcc_offset
                tccSub = "TjMax: " + tjMax + "°C · Hardware TCC offset is locked at " + tcc
                       + "°C by firmware (effective target: " + target + "°C"
                       + (saved != null && saved !== tcc ? "; saved config: " + saved + "°C" : "") + ")."
            } else if (tjMax !== 100) {
                tccSub = app.t("tcc_sub") + " (TjMax: " + tjMax + "°C)"
            }
            loadLimits()
        })
    }
    function loadLimits() {
        app.callJson("Power", "GetPowerProfile", [], function(ok, st) {
            if (!ok || !st) { loaded = true; return }
            const amd = st.is_amd === true
            const custom = st.pl_enabled === true
            if (st.boot_pl1_w != null) { defPl1 = st.boot_pl1_w; pl1Sub = app.t("pl1_sub") + " (Boot default: " + Math.round(st.boot_pl1_w) + " W)" }
            if (st.boot_pl2_w != null) { defPl2 = st.boot_pl2_w; pl2Sub = app.t("pl2_sub") + " (Boot default: " + Math.round(st.boot_pl2_w) + " W)" }
            if (!amd) {
                if (st.pl1_w != null) pl1Row.value = st.pl1_w
                if (st.pl2_w != null) pl2Row.value = st.pl2_w
            }
            loadedPl1 = Math.round(pl1Row.value)
            loadedPl2 = Math.round(pl2Row.value)
            if (!amd) { loaded = true; return }
            // AMD: the firmware's live limits for the current profile, read once per visit.
            app.callJson("Power", "GetAmdPowerLimits", [], function(ok2, l) {
                loaded = true
                if (!ok2 || !l || l.spl_w == null || l.sppt_w == null || l.fppt_w == null) {
                    // Only when the live limits really cannot be read, so the text never flickers.
                    pl1Sub = pl2Sub = app.t(custom ? "amd_pl_custom" : "amd_pl_firmware")
                    return
                }
                const src = app.t(custom ? "amd_pl_custom" : "amd_pl_live")
                pl1Sub = src + ": STAPM " + Math.round(l.spl_w) + " W · PPT slow " + Math.round(l.sppt_w) + " W"
                pl2Sub = src + ": PPT fast " + Math.round(l.fppt_w) + " W"
                pl1Row.value = Math.min(l.spl_w, l.sppt_w)
                pl2Row.value = l.fppt_w
                amdPl1 = Math.round(Math.min(l.spl_w, l.sppt_w))
                amdPl2 = Math.round(l.fppt_w)
                loadedPl1 = Math.round(pl1Row.value)
                loadedPl2 = Math.round(pl2Row.value)
            })
        })
    }
    property int amdPl1: -1
    property int amdPl2: -1
    Component.onCompleted: load()
    // AMD limits change with the power profile: read them again on each visit.
    onVisibleChanged: if (visible && loaded && isAmd) loadLimits()

    function apply() {
        const core = Math.round(coreRow.value), cache = Math.round(cacheRow.value)
        const pl1 = Math.round(pl1Row.value), pl2 = Math.round(pl2Row.value)
        const tcc = Math.round(tccRow.value)
        if (!voltageLocked && (core !== loadedCore || cache !== loadedCache)) {
            app.call("Undervolt", "SetOffset", [["s", "core"], ["i", core]], function(ok1, r1) {
                app.call("Undervolt", "SetOffset", [["s", "cache"], ["i", cache]], function(ok2, r2) {
                    if (ok1 && ok2 && r1[0] === "OK" && r2[0] === "OK") {
                        loadedCore = core; loadedCache = cache
                    } else {
                        applyFailed = true
                    }
                })
            })
        }
        // Unchanged limits would switch on "custom" limits and pin them at every start.
        if (!isAmd && (pl1 !== loadedPl1 || pl2 !== loadedPl2)) {
            app.call("Power", "SetPowerLimits", [["b", true], ["i", pl1], ["i", pl2]])
            loadedPl1 = pl1; loadedPl2 = pl2
        }
        if (!tccLocked && tcc !== loadedTcc) {
            app.call("Undervolt", "SetTccOffset", [["i", tcc]])
            loadedTcc = tcc
        }
    }
    function reset() {
        pl1Row.value = defPl1; pl2Row.value = defPl2
        app.call("Power", "SetPowerLimits", [["b", false], ["i", Math.round(defPl1)], ["i", Math.round(defPl2)]])
        loadedPl1 = Math.round(pl1Row.value); loadedPl2 = Math.round(pl2Row.value)
        if (!voltageLocked) {
            coreRow.value = 0; cacheRow.value = 0
            if (loadedCore !== 0 || loadedCache !== 0) {
                app.call("Undervolt", "SetOffset", [["s", "core"], ["i", 0]])
                app.call("Undervolt", "SetOffset", [["s", "cache"], ["i", 0]])
                loadedCore = 0; loadedCache = 0
            }
        }
        if (!tccLocked) {
            tccRow.value = 0
            if (loadedTcc !== 0) { app.call("Undervolt", "SetTccOffset", [["i", 0]]); loadedTcc = 0 }
        }
    }
    property bool applyFailed: false

    // Banner text and badge, as the GTK page picks them.
    readonly property string bannerTitle: isAmd ? "AMD Curve Optimizer & PBO"
        : (voltageLocked && loaded) ? app.t("uv_unsupported_title") : app.t("uv_lock_title")
    readonly property string bannerText: isAmd ? (ryzenWarning || app.t("amd_ryzenadj_ok_desc"))
        : (voltageLocked && loaded) ? app.t("uv_unsupported_desc").replace("{}", cpu) : app.t("uv_lock_desc")
    readonly property string badgeText: applyFailed ? app.t("msr_protected")
        : isAmd ? (ryzenWarning ? "RyzenAdj Missing" : "RyzenAdj OK")
        : !loaded ? app.t("msr_protected") : voltageLocked ? "Locked" : "MSR OK"
    readonly property color badgeColor: applyFailed || !loaded ? Kirigami.Theme.neutralTextColor
        : isAmd ? (ryzenWarning ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.positiveTextColor)
        : voltageLocked ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.positiveTextColor

    Item { implicitHeight: Kirigami.Units.largeSpacing; visible: !page.embedded }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: page.embedded ? 0 : Kirigami.Units.gridUnit
        Layout.rightMargin: page.embedded ? 0 : Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            Kirigami.Heading {
                visible: !page.embedded
                text: page.app.t("title_undervolt")
                level: 1
                font.weight: Font.DemiBold
                Layout.topMargin: Kirigami.Units.smallSpacing
            }
            QQC2.Label {
                text: page.app.t("uv_desc")
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        // Protection / status banner.
        Card {
            Layout.fillWidth: true
            RowLayout {
                width: parent.width
                spacing: Kirigami.Units.largeSpacing
                IconBadge {
                    visible: page.isAmd
                    source: page.app.asset("cpu.svg")
                    tint: page.badgeColor
                    size: Kirigami.Units.gridUnit * 2.2
                }
                Rectangle {
                    visible: !page.isAmd
                    readonly property real size: Kirigami.Units.gridUnit * 2.2
                    implicitWidth: size; implicitHeight: size
                    radius: size * 0.3
                    color: Qt.alpha(page.badgeColor, 0.14)
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: parent.size * 0.55; height: width
                        source: "dialog-warning-symbolic"
                        isMask: true
                        color: page.badgeColor
                    }
                }
                ColumnLayout {
                    spacing: 2
                    Layout.fillWidth: true
                    QQC2.Label { text: page.bannerTitle; font.weight: Font.DemiBold; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                    QQC2.Label {
                        text: page.bannerText
                        color: Kirigami.Theme.disabledTextColor
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
                Rectangle {
                    implicitWidth: badge.implicitWidth + Kirigami.Units.largeSpacing * 2
                    implicitHeight: badge.implicitHeight + Kirigami.Units.smallSpacing * 2
                    radius: height / 2
                    color: Qt.alpha(page.badgeColor, 0.15)
                    QQC2.Label {
                        id: badge
                        anchors.centerIn: parent
                        text: page.badgeText
                        color: page.badgeColor
                        font.weight: Font.DemiBold
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.85
                    }
                }
            }
        }

        SettingsGroup {
            title: page.isAmd ? page.app.t("amd_co_group") : page.app.t("voltage_offsets_group")
            description: page.isAmd ? page.app.t("amd_co_desc") : page.app.t("voltage_offsets_desc")
            enabled: !page.voltageLocked
            SliderRow {
                id: coreRow
                showSeparator: false
                title: page.isAmd ? page.app.t("amd_co_title") : page.app.t("core_offset_title")
                subtitle: page.isAmd ? (page.voltageLocked ? page.app.t("amd_co_unsupported") : page.app.t("amd_co_sub"))
                                     : page.app.t("core_offset_sub")
                from: page.isAmd ? -30 : -150
                to: page.isAmd ? 30 : 0
                stepSize: page.isAmd ? 1 : 5
                valueText: Math.round(value) + (page.isAmd ? "" : " mV")
            }
            SliderRow {
                id: cacheRow
                visible: !page.isAmd
                title: page.app.t("cache_offset_title")
                subtitle: page.app.t("cache_offset_sub")
                from: -150; to: 0; stepSize: 5
                valueText: Math.round(value) + " mV"
            }
        }

        SettingsGroup {
            title: page.isAmd ? page.app.t("amd_pl_title") : page.app.t("power_limits_title")
            description: page.isAmd ? page.app.t("amd_pl_desc") : page.app.t("power_limits_desc")
            SliderRow {
                id: pl1Row
                showSeparator: false
                title: page.isAmd ? page.app.t("amd_pl1_label") : page.app.t("pl1_label")
                subtitle: page.pl1Sub
                from: 25; to: 160; stepSize: 1
                // AMD limits are shown for information only: the firmware resets them per profile.
                showSlider: !page.isAmd
                valueText: page.isAmd ? (page.amdPl1 >= 0 ? page.amdPl1 + " W" : "—") : Math.round(value) + " W"
            }
            SliderRow {
                id: pl2Row
                title: page.isAmd ? page.app.t("amd_pl2_label") : page.app.t("pl2_label")
                subtitle: page.pl2Sub
                from: 45; to: 200; stepSize: 1
                showSlider: !page.isAmd
                valueText: page.isAmd ? (page.amdPl2 >= 0 ? page.amdPl2 + " W" : "—") : Math.round(value) + " W"
            }
            SliderRow {
                id: tccRow
                title: page.isAmd ? page.app.t("amd_tcc_label") : page.app.t("tcc_label")
                subtitle: page.tccSub
                from: 0; to: 15; stepSize: 1
                enabled: !page.tccLocked
                valueText: (page.tjMax - Math.round(value)) + "°C (" + page.app.t("tcc_offset_str") + ": "
                           + Math.round(value) + "°C" + (page.tccLocked ? " · Locked" : "") + ")"
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Kirigami.Units.largeSpacing
            QQC2.Button {
                text: page.app.t("reset_defaults")
                icon.name: "edit-undo"
                onClicked: page.reset()
            }
            QQC2.Button {
                text: page.app.t("apply_save")
                icon.name: "dialog-ok-apply"
                highlighted: true
                onClicked: page.apply()
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit; visible: !page.embedded }
}
