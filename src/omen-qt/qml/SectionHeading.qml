import QtQuick
import org.kde.kirigami as Kirigami

// Group title in sentence case ("Modos de rendimiento"), as KDE apps write them.
Kirigami.Heading {
    property string upperText
    level: 4
    font.weight: Font.DemiBold
    text: upperText.length ? upperText.charAt(0) + upperText.slice(1).toLowerCase() : ""
}
