import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Small dim caption for field names ("CPU", "TEMP", "RAM").
QQC2.Label {
    font.capitalization: Font.AllUppercase
    font.letterSpacing: 1.2
    font.weight: Font.Medium
    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.78
    color: Kirigami.Theme.disabledTextColor
}
