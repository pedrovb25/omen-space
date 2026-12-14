import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Sections not ported yet: they keep working in the GTK window.
Item {
    id: page
    required property var app
    implicitHeight: Kirigami.Units.gridUnit * 30

    Kirigami.PlaceholderMessage {
        anchors.centerIn: parent
        width: parent.width - Kirigami.Units.gridUnit * 4
        icon.name: "view-pim-tasks"
        text: "Esta sección aún no está en la versión para KDE"
        explanation: "De momento sigue disponible en la ventana anterior."
        helpfulAction: Kirigami.Action {
            icon.name: "window-new"
            text: "Abrir la ventana anterior"
            onTriggered: page.app.openLegacy()
        }
    }
}
