import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Small spaced figures under the bars ("6.6 / 30.6 GB"), right-aligned, elided if narrow.
QQC2.Label {
    font.letterSpacing: 0.3
    font.weight: Font.Medium
    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.82
    opacity: 0.6
    horizontalAlignment: Text.AlignRight
    elide: Text.ElideLeft
}
