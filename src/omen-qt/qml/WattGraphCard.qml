import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Last 60 s of CPU or GPU watts as a filled line; the line turns amber while throttling.
Card {
    id: card
    property string title
    property url iconSource
    property color lineColor
    property real maxWatt: 100
    property var history: []
    property bool throttled: false
    readonly property color warnColor: "#F2C40F"
    onHistoryChanged: canvas.requestPaint()

    ColumnLayout {
        width: parent.width
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            IconBadge {
                source: card.iconSource
                tint: card.lineColor
                size: Kirigami.Units.gridUnit * 1.7
            }
            QQC2.Label {
                text: card.title
                font.weight: Font.DemiBold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
                Layout.fillWidth: true
            }
            Rectangle {
                visible: card.throttled
                implicitWidth: warn.implicitWidth + Kirigami.Units.largeSpacing * 2
                implicitHeight: warn.implicitHeight + Kirigami.Units.smallSpacing * 2
                radius: height / 2
                color: Qt.alpha(card.warnColor, 0.15)
                QQC2.Label {
                    id: warn
                    anchors.centerIn: parent
                    text: "⚠ THROTTLE"
                    font.weight: Font.DemiBold
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.82
                    color: card.warnColor
                }
            }
            QQC2.Label {
                readonly property var last: card.history.length ? card.history[card.history.length - 1] : null
                text: last ? last[0].toFixed(1) + " W" : "── W"
                font.weight: Font.Medium
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.25
                font.features: { "tnum": 1 }
                color: last && last[1] ? card.warnColor : Kirigami.Theme.textColor
            }
        }

        Canvas {
            id: canvas
            Layout.fillWidth: true
            implicitHeight: Kirigami.Units.gridUnit * 5
            onWidthChanged: requestPaint()
            readonly property color gridColor: Qt.alpha(Kirigami.Theme.textColor, 0.07)
            readonly property color scaleColor: Kirigami.Theme.disabledTextColor

            onPaint: {
                const ctx = getContext("2d")
                const w = width, h = height
                ctx.reset()
                // Grid at 25/50/75 %.
                ctx.strokeStyle = gridColor
                ctx.lineWidth = 1
                for (const p of [0.25, 0.5, 0.75]) {
                    const y = Math.round(h * (1 - p)) + 0.5
                    ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(w, y); ctx.stroke()
                }
                ctx.fillStyle = scaleColor
                ctx.font = Math.round(Kirigami.Theme.defaultFont.pixelSize * 0.8) + "px sans-serif"
                ctx.fillText(Math.round(card.maxWatt) + " W", 2, 11)

                // Always 60 slots, newest on the right; missing history reads as zero.
                const n = 60
                const hist = card.history
                const pad = n - hist.length
                const val = i => i < pad ? 0 : hist[i - pad][0]
                const thr = i => i >= pad && hist[i - pad][1]
                const step = w / (n - 1)
                const y = v => h - 2 - Math.max(0, Math.min(1, v / card.maxWatt)) * (h - 4)

                const grad = ctx.createLinearGradient(0, 0, 0, h)
                grad.addColorStop(0, Qt.alpha(card.lineColor, 0.30))
                grad.addColorStop(1, Qt.alpha(card.lineColor, 0.0))
                ctx.beginPath()
                ctx.moveTo(0, h)
                for (let i = 0; i < n; i++) ctx.lineTo(i * step, y(val(i)))
                ctx.lineTo(w, h)
                ctx.closePath()
                ctx.fillStyle = grad
                ctx.fill()

                ctx.lineWidth = 2
                ctx.lineJoin = "round"
                ctx.lineCap = "round"
                for (let i = 1; i < n; i++) {
                    ctx.beginPath()
                    ctx.moveTo((i - 1) * step, y(val(i - 1)))
                    ctx.lineTo(i * step, y(val(i)))
                    ctx.strokeStyle = thr(i) ? card.warnColor : card.lineColor
                    ctx.stroke()
                }
                // Dot at the newest value.
                ctx.beginPath()
                ctx.arc(w - 3, y(val(n - 1)), 3, 0, 2 * Math.PI)
                ctx.fillStyle = thr(n - 1) ? card.warnColor : card.lineColor
                ctx.fill()
            }
        }
    }
}
