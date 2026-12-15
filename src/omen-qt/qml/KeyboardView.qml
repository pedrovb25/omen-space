import QtQuick
import org.kde.kirigami as Kirigami

// Keyboard drawing with live effect preview; paint keys by clicking or dragging over them.
// Geometry, zones and preview maths follow the GTK window's keyboard widget.
Item {
    id: kb
    property var keyColors: ({})          // key name -> "#RRGGBB"
    property string selMode: "zone"       // off | key | zone | all
    property string effect: "static"
    property real speed: 50
    property bool animate: true           // false while hidden
    signal painted(var names, bool done)  // done = mouse released

    readonly property real unit: 38
    readonly property real gap: 3.5
    readonly property real keyH: 34
    readonly property var layoutDef: [
        [["Esc",1],["",.5],["F1",1],["F2",1],["F3",1],["F4",1],["",.5],["F5",1],["F6",1],["F7",1],["F8",1],["",.5],["F9",1],["F10",1],["F11",1],["F12",1],["",.5],["Del",1],["Omen",1],["Calc",1],["Power",1]],
        [["~",1],["1",1],["2",1],["3",1],["4",1],["5",1],["6",1],["7",1],["8",1],["9",1],["0",1],["-",1],["=",1],["Backspace",2],["Num",1],["/",1],["*",1],["-_num",1]],
        [["Tab",1.5],["Q",1],["W",1],["E",1],["R",1],["T",1],["Y",1],["U",1],["I",1],["O",1],["P",1],["[",1],["]",1],["\\",1.5],["7_num",1],["8_num",1],["9_num",1],["+",1]],
        [["Caps",1.75],["A",1],["S",1],["D",1],["F",1],["G",1],["H",1],["J",1],["K",1],["L",1],[";",1],["'",1],["Enter",2.25],["4_num",1],["5_num",1],["6_num",1],["",1]],
        [["Shift",2.25],["Z",1],["X",1],["C",1],["V",1],["B",1],["N",1],["M",1],[",",1],[".",1],["/",1],["Shift_R",1.75],["Up",1],["1_num",1],["2_num",1],["3_num",1],["Ent",1]],
        [["Ctrl",1.25],["Fn",1.25],["Win",1.25],["Alt",1.25],["Space",5.5],["Alt_R",1.25],["Menu",1.25],["Left",1],["Down",1],["Right",1],["0_num",1],["._num",1],["",1]]
    ]
    readonly property var keys: {
        const out = []
        let y = 0
        for (const row of layoutDef) {
            let x = 0
            for (const [name, mult] of row) {
                const w = unit * mult
                if (name !== "") {
                    const disp = name.endsWith("_R") ? name.slice(0, -2) : name.endsWith("_num") ? name.slice(0, -4) : name
                    const h = (name === "+" || name === "Ent") ? keyH * 2 + gap : keyH
                    out.push({ name: name, display: disp, x: x, y: y, w: w - gap, h: h })
                }
                x += w
            }
            y += keyH + gap
        }
        return out
    }
    readonly property real contentW: 19 * unit
    readonly property real contentH: 6 * (keyH + gap)
    readonly property real scale: Math.min(width / contentW, 1.35)
    implicitHeight: contentH * Math.min(width / contentW, 1.35)

    function zoneFor(n) {
        if (["W","A","S","D"].includes(n)) return 4
        if (["Esc","F1","F2","F3","F4","~","1","2","3","4","Tab","Q","E","R","Caps","F","Shift","Z","X","C","V","Ctrl","Fn","Win"].includes(n)) return 1
        if (["F5","F6","F7","F8","5","6","7","8","T","Y","U","I","G","H","J","K","B","N","M",",","Alt","Space"].includes(n)) return 2
        return 3
    }
    function hit(px, py) {
        const x = (px - originX) / scale, y = py / scale
        for (const k of keys) if (x >= k.x && x <= k.x + k.w && y >= k.y && y <= k.y + k.h) return k
        return null
    }
    readonly property real originX: (width - contentW * scale) / 2
    function expand(names) {
        if (selMode === "zone") {
            const zones = names.map(zoneFor)
            return keys.filter(k => zones.includes(zoneFor(k.name))).map(k => k.name)
        }
        return names
    }

    property string hovered: ""
    property real t: 0
    onKeyColorsChanged: canvas.requestPaint()
    onHoveredChanged: canvas.requestPaint()
    onEffectChanged: canvas.requestPaint()
    onSelModeChanged: canvas.requestPaint()

    // Preview animation runs only for moving effects while the page is on screen.
    Timer {
        interval: 33
        repeat: true
        running: kb.animate && kb.effect !== "static" && kb.effect !== "per_key_custom"
        onTriggered: { kb.t = Date.now() / 1000; canvas.requestPaint() }
    }

    function hue(h) {
        // HSL with s=1, l=0.5 -> plain RGB wheel.
        h = ((h % 360) + 360) % 360
        const x = 1 - Math.abs((h / 60) % 2 - 1)
        const t = [[1,x,0],[x,1,0],[0,1,x],[0,x,1],[x,0,1],[1,0,x]][Math.floor(h / 60) % 6]
        return Qt.rgba(t[0], t[1], t[2], 1)
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.save()
            ctx.translate(kb.originX, 0)
            ctx.scale(kb.scale, kb.scale)
            const font = Math.round(11) + "px sans-serif"
            ctx.font = font
            ctx.textAlign = "center"
            ctx.textBaseline = "middle"
            const hovZone = kb.hovered && kb.selMode === "zone" ? kb.zoneFor(kb.hovered) : -1
            for (const k of kb.keys) {
                let c = Qt.color(kb.keyColors[k.name] || "#141418")
                const s = kb.speed, t = kb.t
                if (kb.effect === "breathing") {
                    const f = Math.abs(Math.sin(t * s * 0.05)) * 0.8 + 0.2
                    c = Qt.rgba(c.r * f, c.g * f, c.b * f, 1)
                } else if (kb.effect === "cycle") {
                    c = kb.hue(t * s * 2)
                } else if (kb.effect === "blinking") {
                    if (Math.sin(t * s * 0.1) < 0) c = Qt.rgba(c.r * 0.15, c.g * 0.15, c.b * 0.15, 1)
                } else if (kb.effect === "wave") {
                    c = kb.hue(t * s * 4 + k.x / 10 * 8)
                } else if (kb.effect === "wave_rainbow") {
                    c = kb.hue(t * s * 4 - k.x / 10 * 8)
                }
                const hov = kb.selMode !== "off" && (kb.hovered === k.name || (hovZone > 0 && kb.zoneFor(k.name) === hovZone))
                ctx.beginPath()
                ctx.roundedRect(k.x, k.y, k.w, k.h, 5, 5)
                ctx.fillStyle = c
                ctx.fill()
                ctx.lineWidth = hov ? 2 : 1
                ctx.strokeStyle = hov ? Qt.rgba(1, 1, 1, 0.85) : Qt.rgba(1, 1, 1, 0.12)
                ctx.stroke()
                const lum = c.r * 0.299 + c.g * 0.587 + c.b * 0.114
                ctx.fillStyle = lum > 0.5 ? "#000000" : "#E6E6E6"
                ctx.fillText(k.display, k.x + k.w / 2, k.y + k.h / 2)
            }
            ctx.restore()
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        enabled: kb.selMode !== "off"
        cursorShape: Qt.PointingHandCursor
        property point start
        property var dragged: []
        function rectHits(a, b) {
            const s = kb.scale, ox = kb.originX
            const x1 = (Math.min(a.x, b.x) - ox) / s, x2 = (Math.max(a.x, b.x) - ox) / s
            const y1 = Math.min(a.y, b.y) / s, y2 = Math.max(a.y, b.y) / s
            return kb.keys.filter(k => !(k.x + k.w < x1 || k.x > x2 || k.y + k.h < y1 || k.y > y2)).map(k => k.name)
        }
        onPositionChanged: mouse => {
            const k = kb.hit(mouse.x, mouse.y)
            kb.hovered = k ? k.name : ""
            if (!pressed || kb.selMode === "all") return
            const names = kb.expand(rectHits(start, Qt.point(mouse.x, mouse.y)))
            const fresh = names.filter(n => !dragged.includes(n))
            if (fresh.length) { dragged = dragged.concat(fresh); kb.painted(fresh, false) }
        }
        onExited: kb.hovered = ""
        onPressed: mouse => {
            start = Qt.point(mouse.x, mouse.y)
            dragged = []
            if (kb.selMode === "all") { kb.painted(kb.keys.map(k => k.name), true); return }
            const k = kb.hit(mouse.x, mouse.y)
            if (k) { dragged = kb.expand([k.name]); kb.painted(dragged, false) }
        }
        onReleased: {
            if (kb.selMode !== "all" && dragged.length) kb.painted(dragged, true)
            dragged = []
        }
    }
}
