import QtQuick
import org.kde.kirigami as Kirigami

// Group title in sentence case ("Modos de rendimiento"), as KDE apps write them.
Kirigami.Heading {
    property string upperText
    level: 4
    font.weight: Font.DemiBold
    text: {
        const keep = ["CPU", "GPU", "RAM", "NVME", "EC", "RGB", "BIOS"]
        const s = upperText.split(" ").map(w => keep.includes(w.toUpperCase()) ? w.toUpperCase() : w.toLowerCase()).join(" ")
        return s.charAt(0).toUpperCase() + s.slice(1)
    }
}
