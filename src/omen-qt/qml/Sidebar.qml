import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Left navigation: the same sections and order as the GTK window, Settings at the bottom,
// and a button to fold it down to icons.
Rectangle {
    id: sidebar
    required property var app

    // Same colour as the title bar.
    Kirigami.Theme.colorSet: Kirigami.Theme.Header
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor
    implicitWidth: app.sidebarCollapsed ? Kirigami.Units.gridUnit * 3.5 : Kirigami.Units.gridUnit * 13.5

    Behavior on implicitWidth { NumberAnimation { duration: Kirigami.Units.shortDuration } }

    component NavItem: QQC2.ItemDelegate {
        id: item
        required property string key
        required property string iconFile
        required property string label
        Layout.fillWidth: true
        highlighted: sidebar.app.currentPage === key
        onClicked: sidebar.app.currentPage = key
        QQC2.ToolTip.text: label
        QQC2.ToolTip.visible: sidebar.app.sidebarCollapsed && hovered
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
        topPadding: Kirigami.Units.mediumSpacing + 2
        bottomPadding: Kirigami.Units.mediumSpacing + 2
        leftPadding: Kirigami.Units.largeSpacing
        background: Rectangle {
            radius: Kirigami.Units.cornerRadius * 2
            color: item.highlighted ? Qt.alpha(Kirigami.Theme.highlightColor, 0.16)
                 : item.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.06) : "transparent"
            Rectangle {
                visible: item.highlighted
                width: 3
                radius: 1.5
                height: parent.height * 0.5
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                color: Kirigami.Theme.highlightColor
            }
        }
        contentItem: RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Icon {
                source: sidebar.app.symbolic(item.iconFile,
                        item.highlighted ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor)
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
            }
            QQC2.Label {
                text: item.label
                visible: !sidebar.app.sidebarCollapsed
                elide: Text.ElideRight
                Layout.fillWidth: true
                color: Kirigami.Theme.textColor
                font.weight: item.highlighted ? Font.DemiBold : Font.Normal
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        QQC2.ToolButton {
            icon.name: sidebar.app.sidebarCollapsed ? "sidebar-expand-left" : "sidebar-collapse-left"
            onClicked: sidebar.app.sidebarCollapsed = !sidebar.app.sidebarCollapsed
            QQC2.ToolTip.text: sidebar.app.sidebarCollapsed ? "Mostrar barra lateral" : "Ocultar barra lateral"
            QQC2.ToolTip.visible: hovered
            Layout.bottomMargin: Kirigami.Units.smallSpacing
        }

        Repeater {
            model: sidebar.app.pages
            delegate: NavItem {
                required property var modelData
                key: modelData.key
                iconFile: modelData.icon
                label: modelData.title
            }
        }

        Item { Layout.fillHeight: true }

        NavItem {
            key: "settings"
            iconFile: "omen-settings-symbolic.svg"
            label: sidebar.app.t("nav_settings")
        }
    }
}
