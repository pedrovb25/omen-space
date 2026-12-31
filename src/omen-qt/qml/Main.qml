import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.hp.omenspace

Kirigami.ApplicationWindow {
    id: root
    width: 1150
    height: 848
    minimumWidth: 900
    minimumHeight: 600
    title: "OMEN Space"
    visible: true

    // ── Shared state, fed by the daemon ────────────────────────────────
    property var specs: ({})
    property var stats: null
    // 5-sample temperature averages and 60 s of watts (value, throttled), like the GTK window.
    property var _cpuTemps: []
    property var _gpuTemps: []
    property int cpuAvg: 0
    property int gpuAvg: 0
    property var cpuWattHist: []
    property var gpuWattHist: []
    property bool cpuThrottled: false
    property bool gpuThrottled: false
    property int _lastThrottle: 0
    // "VATIOS CPU" -> "Vatios CPU": KDE writes titles in sentence case.
    function sentence(text) {
        const keep = ["CPU", "GPU", "RAM", "NVME", "SSD", "HDD", "EC", "RGB", "BIOS", "OMEN"]
        const words = String(text).split(" ").map(w => keep.includes(w.toUpperCase()) ? w.toUpperCase() : w.toLowerCase())
        const s = words.join(" ")
        return s.charAt(0).toUpperCase() + s.slice(1)
    }
    function ingestStats(s) {
        const c = _cpuTemps.concat([s.cpu_temp]).slice(-5)
        _cpuTemps = c
        cpuAvg = Math.round(c.reduce((a, b) => a + b, 0) / c.length)
        if (s.gpu_temp > 0) {
            const g = _gpuTemps.concat([s.gpu_temp]).slice(-5)
            _gpuTemps = g
            gpuAvg = Math.round(g.reduce((a, b) => a + b, 0) / g.length)
        } else {
            _gpuTemps = []
            gpuAvg = 0
        }
        cpuThrottled = (s.cpu_throttle_count > _lastThrottle && _lastThrottle > 0) || s.cpu_temp >= 95
        gpuThrottled = s.gpu_temp >= 87 || (s.gpu_load > 0.9 && s.gpu_pwr >= 0 && s.gpu_pwr < 20)
        _lastThrottle = s.cpu_throttle_count
        cpuWattHist = cpuWattHist.concat([[s.cpu_pwr, cpuThrottled]]).slice(-60)
        gpuWattHist = gpuWattHist.concat([[Math.max(0, s.gpu_pwr), gpuThrottled]]).slice(-60)
        ingestBattery(s.battery)
        stats = s
    }

    // ── Battery: smoothed draw for time estimates, and one health reading a day ──
    property real batteryAvgW: 0
    property string _batteryState: ""
    property var batteryHistory: []          // [{ d: "YYYY-MM-DD", h: 76.3 }], oldest first
    property bool _historyLoaded: false
    function ingestBattery(b) {
        if (!b) return
        // ~30 s moving average of the power draw; restarts when the state changes.
        const state = b.status + (b.ac_online ? "+ac" : "")
        if (state !== _batteryState || b.power_w <= 0 || batteryAvgW <= 0) batteryAvgW = b.power_w
        else batteryAvgW = batteryAvgW * 0.9 + b.power_w * 0.1
        _batteryState = state
        if (b.health_pct == null) return
        if (!_historyLoaded) {
            _historyLoaded = true
            try { const h = JSON.parse(readConfigFile("battery_health.json") || "[]"); batteryHistory = Array.isArray(h) ? h : [] }
            catch (e) { batteryHistory = [] }
        }
        const now = new Date()
        const today = now.getFullYear() + "-" + String(now.getMonth() + 1).padStart(2, "0") + "-" + String(now.getDate()).padStart(2, "0")
        if (batteryHistory.length && batteryHistory[batteryHistory.length - 1].d === today) return
        if (screenshotPath() !== "") return      // test captures never write files
        const cutoff = new Date(now.getTime() - 60 * 86400000)
        const kept = batteryHistory.filter(e => new Date(e.d) >= cutoff)
        batteryHistory = kept.concat([{ d: today, h: Math.round(b.health_pct * 10) / 10 }])
        writeConfigFile("battery_health.json", JSON.stringify(batteryHistory))
    }
    function batteryStatusText(b) {
        if (!b) return ""
        switch (b.status) {
        case "charging": return t("bat_charging")
        case "discharging": return t("bat_discharging")
        case "not_charging": return t("bat_not_charging")
        case "full": return t("bat_full")
        default: return "…"
        }
    }
    // Minutes to empty (discharging) or to the charge limit / 100 % (charging); -1 if none.
    function batteryMinutes(b) {
        if (!b || batteryAvgW < 0.5 || b.energy_now_wh == null || b.energy_full_wh == null) return -1
        if (b.status === "discharging") return Math.round(b.energy_now_wh / batteryAvgW * 60)
        if (b.status === "charging") {
            const target = b.energy_full_wh * Math.min(100, chargeLimit) / 100
            return target > b.energy_now_wh ? Math.round((target - b.energy_now_wh) / batteryAvgW * 60) : -1
        }
        return -1
    }
    function minutesText(m) {
        if (m < 0) return "—"
        const h = Math.floor(m / 60)
        return h > 0 ? h + " h " + String(m % 60).padStart(2, "0") + " min" : m + " min"
    }
    property string powerProfile: "balanced"
    property string fanMode: "auto"
    property int chargeLimit: 100
    property bool fullChargeOnce: false
    readonly property bool daemonOnline: backend.daemonOnline
    readonly property string boardName: backend.boardName()
    readonly property bool chargeLimitSupported: backend.chargeLimitSupported()
    readonly property bool fullChargeOnceSupported: backend.fullChargeOnceSupported()

    // Screenshot helper: a page can ask for one of its dialogs to be captured instead.
    property Item captureItem: null

    Backend { id: backend }

    Timer {
        interval: 3500
        running: backend.screenshotPath() !== ""
        onTriggered: {
            console.warn("OMEN page height", root.currentPageItem ? root.currentPageItem.implicitHeight : -1)
            // Test helper: a screenshot path containing "bottom" captures the end of the page.
            if (backend.screenshotPath().indexOf("bottom") >= 0) {
                const sv = pageStackLayout.children[pageStackLayout.currentIndex]
                const f = sv ? sv.contentItem : null
                if (f && f.contentHeight !== undefined) f.contentY = Math.max(0, f.contentHeight - f.height)
            }
            (root.captureItem || mainPage).grabToImage(function(r) {
            r.saveToFile(backend.screenshotPath())
            Qt.quit()
        })
        }
    }

    // Bumped when the language changes so every t() binding re-evaluates.
    property int langRev: 0
    function t(key) { langRev; return backend.tr(key) }
    function setLanguage(index) { backend.setLanguage(index); langRev++ }
    function language() { return backend.language() }
    function languageNames() { return JSON.parse(backend.languageNames()) }
    signal userSettingsChanged()
    function setSettingsKey(key, value) { backend.setSettingsKey(key, JSON.stringify(value)); userSettingsChanged() }
    function desktopApps() { try { return JSON.parse(backend.desktopApps()) } catch (e) { return [] } }
    function pathExists(p) { return backend.pathExists(p) }
    function screenshotPath() { return backend.screenshotPath() }
    function readConfigFile(n) { return backend.readConfigFile(n) }
    function writeConfigFile(n, text) { backend.writeConfigFile(n, text) }
    function appVersion() { return backend.appVersion() }
    function falcondState() { return backend.falcondState() }
    function falcondSave(profile) { return backend.falcondSave(JSON.stringify(profile)) }
    function falcondDelete(file) { return backend.falcondDelete(file) }
    function runningGames() { return JSON.parse(backend.runningGames()) }
    property var _cmdPending: ({})
    property int _cmdNext: 1
    // Runs a program in the background; cb(code, stdout, stderr).
    function runCommand(program, args, cb) {
        const id = _cmdNext++
        _cmdPending[id] = cb
        backend.runCommand(id, program, JSON.stringify(args))
    }
    function asset(name) { return backend.assetUrl(name) }
    function symbolic(name, color) { return backend.symbolicUrl(name, color.toString()) }
    function openLegacy() { backend.openLegacy() }
    function nvidiaDriver() { return backend.nvidiaDriver() }
    function reboot() { backend.reboot() }
    function userSettings() { try { return JSON.parse(backend.settingsJson()) } catch (e) { return {} } }
    // Every daemon signal, for pages that listen to their own (e.g. GpuModeChanged).
    signal daemonSignalReceived(string member, var args)


    // Same drive naming as the GTK window: "NVMe 1" / "NVMe 2" when several share a kind.
    readonly property var _driveLabels:  ({ nvme: "NVMe", ssd: "SSD", hdd: "HDD", emmc: "eMMC" })

    function driveLabel(kind) { return _driveLabels[kind] || "DRIVE" }

    function gb(bytes) { return bytes / 1e9 }

    function driveBlocks(specs) {
        const drives = specs.drives || []
        if (drives.length === 0)
            return [{ name: "", title: t("mon_disk"), spec: specs.ssd_spec || "", cardSpec: specs.ssd_spec || "" }]
        return drives.map(function(d, i) {
            const same = drives.filter(o => o.kind === d.kind).length
            const nth = drives.slice(0, i + 1).filter(o => o.kind === d.kind).length
            const title = same > 1 ? driveLabel(d.kind) + " " + nth : driveLabel(d.kind)
            const cap = gb(d.size_bytes).toFixed(0) + " GB"
            return {
                name: d.name,
                title: title,
                spec: d.model ? d.model + "  ·  " + cap : cap,
                cardSpec: d.model ? d.model : cap
            }
        })
    }

    // [caption, fraction] for one drive's latest usage sample.
    function driveUsage(u) {
        if (!u) return ["─.─ / ─.─ GB", 0]
        if (u.total_bytes > 0)
            return [gb(u.used_bytes).toFixed(0) + " / " + gb(u.total_bytes).toFixed(0) + " GB",
                    Math.min(1, u.used_bytes / u.total_bytes)]
        if (u.mounts && u.mounts.length) return [u.mounts.join(", "), 0]
        return [t("mon_disk_unmounted"), 0]
    }

    // call("Fan", "SetFanMode", [["s", "auto"]], function(ok, result) {...})
    property var _pending: ({})
    property int _nextId: 1
    function call(iface, method, args, cb) {
        const id = _nextId++
        if (cb) _pending[id] = cb
        backend.call(id, iface, method, JSON.stringify(args || []))
    }
    // Most daemon methods return one string, often JSON itself.
    function callJson(iface, method, args, cb) {
        call(iface, method, args, function(ok, res) {
            let v = null
            if (ok && res.length > 0) {
                try { v = JSON.parse(res[0]) } catch (e) { v = res[0] }
            }
            cb(ok, v)
        })
    }

    function refreshAll() {
        callJson("SysMon", "GetHardwareSpecs", [], function(ok, v) { if (ok && v) root.specs = v; root.firstDataIn = true })
        call("Power", "GetPowerProfile", [], function(ok, r) {
            if (!ok) return
            // The daemon answers with its JSON state; the active profile is in "active".
            try { root.powerProfile = JSON.parse(r[0]).active || "balanced" } catch (e) { root.powerProfile = r[0] }
        })
        call("Fan", "GetFanMode", [], function(ok, r) { if (ok) root.fanMode = r[0] })
        callJson("Platform", "GetState", [], function(ok, v) {
            if (ok && v) {
                root.chargeLimit = v.battery_charge_limit !== undefined ? v.battery_charge_limit : 100
                root.fullChargeOnce = !!v.battery_full_charge_once
            }
        })
    }

    Connections {
        target: backend
        function onCloseRequested() { root.close() }
        function onRaiseRequested() {
            root.show()
            root.raise()
            root.requestActivate()
        }
        function onCommandFinished(id, code, out, err) {
            const cb = root._cmdPending[id]
            delete root._cmdPending[id]
            if (cb) cb(code, out, err)
        }
        function onReply(id, ok, json) {
            const cb = root._pending[id]
            delete root._pending[id]
            if (cb) cb(ok, JSON.parse(json))
        }
        function onDaemonSignal(iface, member, args) {
            const a = JSON.parse(args)
            root.daemonSignalReceived(member, a)
            if (member === "TelemetryUpdated") {
                try { root.ingestStats(JSON.parse(a[0])) } catch (e) {}
            } else if (member === "FanModeChanged") {
                root.fanMode = a[0]
            } else if (member === "BatteryLimitChanged") {
                root.chargeLimit = a[0]
                root.fullChargeOnce = a[1]
            }
        }
        function onPowerProfileChanged(profile) { root.powerProfile = profile }
        function onDaemonOnlineChanged() {
            if (backend.daemonOnline) { offlineDialog.close(); root.refreshAll() }
            else root.daemonOffline()
        }
    }

    // Live stats only while the window is on screen.
    onVisibilityChanged: function(v) { backend.setTelemetryWanted(v !== Window.Hidden && v !== Window.Minimized) }
    Component.onCompleted: {
        openPage(backend.startPage() || "performance")
        // Test helper: a screenshot path containing "fold" shows the folded sidebar.
        if (backend.screenshotPath().indexOf("fold") >= 0) sidebarCollapsed = true
        refreshAll()
        backend.setTelemetryWanted(true)
    }

    // "Daemon offline" prompt: one for the whole window, closed by itself when the daemon is back.
    function daemonOffline() {
        if (!backend.daemonOnline && backend.screenshotPath() === "" && !offlineDialog.visible) offlineDialog.open()
    }
    // The bus watcher only reports changes, so check once shortly after start.
    Timer { interval: 2500; running: true; onTriggered: root.daemonOffline() }
    Kirigami.PromptDialog {
        id: offlineDialog
        title: root.t("daemon_offline_title")
        subtitle: root.t("daemon_offline_msg")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: root.t("btn_cancel")
                onTriggered: offlineDialog.close()
            },
            Kirigami.Action {
                text: root.t("btn_restart")
                icon.name: "view-refresh-symbolic"
                onTriggered: {
                    offlineDialog.close()
                    root.runCommand("pkexec", ["systemctl", "restart", "omen-space-daemon"], function(code) {
                        if (code === -127) root.runCommand("systemctl", ["restart", "omen-space-daemon"], function() {})
                    })
                }
            }
        ]
    }

    // ── Layout: sidebar + pages ────────────────────────────────────────
    readonly property var pages: [
        { key: "performance", section: "nav_section_control", icon: "omen-performance-symbolic.svg", title: t("nav_performance") },
        { key: "battery",     section: "nav_section_control", icon: "battery-good-symbolic",         title: t("nav_battery") },
        { key: "rgb",         section: "nav_section_control", icon: "omen-lighting-symbolic.svg",    title: t("nav_lighting") },
        { key: "mux",         section: "nav_section_control", icon: "omen-gpu-symbolic.svg",         title: t("nav_mux") },
        { key: "monitoring",  section: "nav_section_monitor", icon: "omen-monitor-symbolic.svg",     title: t("nav_monitoring") },
        { key: "appprof",     section: "nav_section_system",  icon: "omen-profiles-symbolic.svg",    title: t("nav_game_profiles") }
    ]
    // Tabs inside a page: Rendimiento (General | Energía avanzada), Ajustes (General | Actualizaciones | Diagnóstico).
    property int perfTab: 0
    property int settingsTab: 0
    // Older page names (start page, tests) now live in a tab.
    function openPage(key) {
        if (key === "undervolt") { perfTab = 1; key = "performance" }
        else if (key === "updater") { settingsTab = 1; key = "settings" }
        else if (key === "diagnostics") { settingsTab = 2; key = "settings" }
        currentPage = pageKeys.includes(key) ? key : "performance"
    }
    property string currentPage: "performance"
    property bool sidebarCollapsed: false

    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.None

    pageStack.initialPage: Kirigami.Page {
        id: mainPage
        padding: 0
        globalToolBarStyle: Kirigami.ApplicationHeaderStyle.None
        // Same colour KDE paints the title bar with (Header colour set).
        background: Rectangle {
            Kirigami.Theme.colorSet: Kirigami.Theme.Header
            Kirigami.Theme.inherit: false
            color: Kirigami.Theme.backgroundColor
        }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            Sidebar {
                Layout.fillHeight: true
                app: root
            }

            Kirigami.Separator { Layout.fillHeight: true }

            // Every section is built once at startup and stays alive, each in its own scroll
            // area; switching only shows another one, so cards never re-lay out in view.
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0
                StackLayout {
                    id: pageStackLayout
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: Math.max(0, root.pageKeys.indexOf(root.currentPage))
                    opacity: root.firstDataIn ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }

                    Repeater {
                        model: root.pageKeys
                        QQC2.ScrollView {
                            id: scroll
                            required property string modelData
                            contentWidth: availableWidth
                            QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff
                            Loader {
                                width: scroll.availableWidth
                                sourceComponent: root.pageComponent(scroll.modelData)
                            }
                        }
                    }
                }

                // Live strip under Rendimiento, fixed while the page scrolls (2.9.0 layout).
                TelemetryDock {
                    app: root
                    visible: root.currentPage === "performance" && root.perfTab === 0
                    opacity: root.firstDataIn ? 1 : 0
                    Layout.fillWidth: true
                }
            }
        }
    }

    // Content stays hidden until the hardware specs are in (or the daemon is missing), so the
    // window never shows half-filled cards settling into place at startup.
    property bool firstDataIn: false
    Timer { interval: 1500; running: !root.firstDataIn; onTriggered: root.firstDataIn = true }
    readonly property var pageKeys: ["performance", "battery", "rgb", "mux", "monitoring", "appprof", "settings"]
    function pageComponent(key) {
        switch (key) {
        case "performance": return performancePage
        case "monitoring": return monitorPage
        case "battery": return batteryPage
        case "mux": return muxPage
        case "rgb": return rgbPage
        case "appprof": return gameProfilesPage
        case "settings": return settingsPage
        default: return placeholderPage
        }
    }
    // The page on screen, for the screenshot helper.
    readonly property Item currentPageItem: {
        const sv = pageStackLayout.children[pageStackLayout.currentIndex]
        return sv && sv.contentChildren && sv.contentChildren.length ? sv.contentChildren[0].item : null
    }

    Component {
        id: performancePage
        PerformancePage { app: root }
    }
    Component {
        id: monitorPage
        MonitorPage { app: root }
    }
    Component {
        id: batteryPage
        BatteryPage { app: root }
    }
    Component {
        id: muxPage
        MuxPage { app: root }
    }
    Component {
        id: rgbPage
        RgbPage { app: root }
    }
    Component {
        id: gameProfilesPage
        GameProfilesPage { app: root }
    }
    Component {
        id: settingsPage
        SettingsPage { app: root }
    }
    Component {
        id: placeholderPage
        PlaceholderPage { app: root }
    }
}
