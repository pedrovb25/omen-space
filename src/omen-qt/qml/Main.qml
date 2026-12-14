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
    property string powerProfile: "balanced"
    property string fanMode: "auto"
    property int chargeLimit: 100
    property bool fullChargeOnce: false
    readonly property bool daemonOnline: backend.daemonOnline
    readonly property string boardName: backend.boardName()
    readonly property bool chargeLimitSupported: backend.chargeLimitSupported()
    readonly property bool fullChargeOnceSupported: backend.fullChargeOnceSupported()

    Backend { id: backend }

    Timer {
        interval: 3500
        running: backend.screenshotPath() !== ""
        onTriggered: {
            console.warn("OMEN page height", pageLoader.item ? pageLoader.item.implicitHeight : -1)
            mainPage.grabToImage(function(r) {
            r.saveToFile(backend.screenshotPath())
            Qt.quit()
        })
        }
    }

    function t(key) { return backend.tr(key) }
    function asset(name) { return backend.assetUrl(name) }
    function symbolic(name, color) { return backend.symbolicUrl(name, color.toString()) }
    function openLegacy() { backend.openLegacy() }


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
        callJson("SysMon", "GetHardwareSpecs", [], function(ok, v) { if (ok && v) root.specs = v })
        call("Power", "GetPowerProfile", [], function(ok, r) { if (ok) root.powerProfile = r[0] })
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
        function onReply(id, ok, json) {
            const cb = root._pending[id]
            delete root._pending[id]
            if (cb) cb(ok, JSON.parse(json))
        }
        function onDaemonSignal(iface, member, args) {
            const a = JSON.parse(args)
            if (member === "TelemetryUpdated") {
                try { root.stats = JSON.parse(a[0]) } catch (e) {}
            } else if (member === "FanModeChanged") {
                root.fanMode = a[0]
            } else if (member === "BatteryLimitChanged") {
                root.chargeLimit = a[0]
                root.fullChargeOnce = a[1]
            }
        }
        function onPowerProfileChanged(profile) { root.powerProfile = profile }
        function onDaemonOnlineChanged() { if (backend.daemonOnline) root.refreshAll() }
    }

    // Live stats only while the window is on screen.
    onVisibilityChanged: function(v) { backend.setTelemetryWanted(v !== Window.Hidden && v !== Window.Minimized) }
    Component.onCompleted: {
        refreshAll()
        backend.setTelemetryWanted(true)
    }

    // ── Layout: sidebar + pages ────────────────────────────────────────
    readonly property var pages: [
        { key: "performance", icon: "omen-performance-symbolic.svg", title: t("nav_performance") },
        { key: "undervolt",   icon: "omen-power-symbolic.svg",       title: t("nav_undervolt") },
        { key: "mux",         icon: "omen-gpu-symbolic.svg",         title: t("nav_mux") },
        { key: "monitoring",  icon: "omen-monitor-symbolic.svg",     title: t("nav_monitoring") },
        { key: "rgb",         icon: "omen-lighting-symbolic.svg",    title: t("nav_lighting") },
        { key: "appprof",     icon: "omen-profiles-symbolic.svg",    title: t("nav_app_profiles") },
        { key: "updater",     icon: "omen-updater-symbolic.svg",     title: t("nav_updater") }
    ]
    property string currentPage: "performance"
    property bool sidebarCollapsed: false

    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.None

    pageStack.initialPage: Kirigami.Page {
        id: mainPage
        padding: 0
        globalToolBarStyle: Kirigami.ApplicationHeaderStyle.None

        RowLayout {
            anchors.fill: parent
            spacing: 0

            Sidebar {
                Layout.fillHeight: true
                app: root
            }

            Kirigami.Separator { Layout.fillHeight: true }

            QQC2.ScrollView {
                id: scroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff

                Loader {
                    id: pageLoader
                    width: scroll.availableWidth
                    sourceComponent: root.currentPage === "performance" ? performancePage : placeholderPage
                }
            }
        }
    }

    Component {
        id: performancePage
        PerformancePage { app: root }
    }
    Component {
        id: placeholderPage
        PlaceholderPage { app: root }
    }
}
