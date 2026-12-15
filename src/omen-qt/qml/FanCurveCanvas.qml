import QtQuick
import org.kde.kirigami as Kirigami

// Square fan-curve graph (40-100 °C against 0-100 %): grid, axis labels, filled curve and
// control points that drag up and down, drawn like the GTK editor.
Canvas {
    id: cv
    property var points: []          // [[temp, speed], ...]
    property color lineColor: "#FF4066"
    signal edited()
    implicitWidth: 320
    implicitHeight: 320
    readonly property real pad: 36
    readonly property real aw: width - 2 * pad
    readonly property real ah: height - 2 * pad
    function toX(t) { return pad + (t - 40) / 60 * aw }
    function toY(s) { return pad + (1 - s / 100) * ah }
    onPointsChanged: requestPaint()
    onLineColorChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        const grey = Kirigami.Theme.textColor
        ctx.lineWidth = 0.5
        ctx.strokeStyle = Qt.alpha(grey, 0.15)
        for (let i = 1; i <= 4; i++) {
            const x = pad + aw * i / 4, y = pad + ah * i / 4
            ctx.beginPath(); ctx.moveTo(x, pad); ctx.lineTo(x, pad + ah); ctx.stroke()
            ctx.beginPath(); ctx.moveTo(pad, y); ctx.lineTo(pad + aw, y); ctx.stroke()
        }
        ctx.strokeStyle = Qt.alpha(grey, 0.3)
        ctx.lineWidth = 1
        ctx.strokeRect(pad, pad, aw, ah)

        ctx.fillStyle = Qt.alpha(grey, 0.55)
        ctx.font = "9px sans-serif"
        ;[40, 55, 70, 85, 100].forEach((t, i) => ctx.fillText(t + "°C", pad + aw * i / 4 - 8, pad + ah + 14))
        ctx.textAlign = "right"
        ;["100%", "75%", "50%", "25%", "0%"].forEach((p, i) => ctx.fillText(p, pad - 3, pad + ah * i / 4 + 3))
        ctx.textAlign = "left"
        ctx.save()
        ctx.translate(10, pad + ah / 2)
        ctx.rotate(-Math.PI / 2)
        ctx.fillText("FAN %", -22, 0)
        ctx.restore()
        ctx.fillText("TEMP °C", pad + aw / 2 - 22, pad + ah + 26)

        const pts = points
        if (!pts || !pts.length) return
        ctx.beginPath()
        ctx.moveTo(toX(pts[0][0]), pad + ah)
        for (const p of pts) ctx.lineTo(toX(p[0]), toY(p[1]))
        ctx.lineTo(toX(pts[pts.length - 1][0]), pad + ah)
        ctx.closePath()
        ctx.fillStyle = Qt.alpha(lineColor, 0.10)
        ctx.fill()

        ctx.beginPath()
        ctx.moveTo(toX(pts[0][0]), toY(pts[0][1]))
        for (const p of pts) ctx.lineTo(toX(p[0]), toY(p[1]))
        ctx.strokeStyle = lineColor
        ctx.lineWidth = 2.5
        ctx.stroke()

        for (const p of pts) {
            const x = toX(p[0]), y = toY(p[1])
            ctx.beginPath(); ctx.arc(x, y, 5.5, 0, 2 * Math.PI)
            ctx.fillStyle = lineColor; ctx.fill()
            ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.75); ctx.lineWidth = 1; ctx.stroke()
            ctx.fillStyle = Qt.alpha(lineColor, 0.85)
            ctx.font = "8.5px sans-serif"
            ctx.fillText(Math.round(p[1]) + "%", x + 8, y - 5)
        }
    }

    MouseArea {
        anchors.fill: parent
        property int dragging: -1
        cursorShape: dragging >= 0 ? Qt.ClosedHandCursor : Qt.ArrowCursor
        onPressed: mouse => {
            dragging = -1
            for (let i = 0; i < cv.points.length; i++) {
                const dx = cv.toX(cv.points[i][0]) - mouse.x, dy = cv.toY(cv.points[i][1]) - mouse.y
                if (Math.sqrt(dx * dx + dy * dy) < 14) { dragging = i; return }
            }
        }
        onPositionChanged: mouse => {
            if (dragging < 0) return
            const y = Math.min(Math.max(mouse.y, cv.pad), cv.pad + cv.ah)
            const pts = cv.points.map(p => [p[0], p[1]])
            pts[dragging][1] = Math.min(100, Math.max(0, (1 - (y - cv.pad) / cv.ah) * 100))
            cv.points = pts
            cv.edited()
        }
        onReleased: dragging = -1
    }
}
