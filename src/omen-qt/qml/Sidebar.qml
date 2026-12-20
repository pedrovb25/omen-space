import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Left navigation laid out like the 2.9.0 window: brand header with the fold button,
// sections grouped under CONTROL / MONITOREO / SISTEMA, Ajustes at the bottom. Folded,
// it becomes a narrow rail of centred icons.
Rectangle {
    id: sidebar
    required property var app
    readonly property bool folded: app.sidebarCollapsed

    // Same colour as the title bar.
    Kirigami.Theme.colorSet: Kirigami.Theme.Header
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor
    implicitWidth: folded ? Kirigami.Units.gridUnit * 3.6 : Kirigami.Units.gridUnit * 13.5
    clip: true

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
        QQC2.ToolTip.visible: sidebar.folded && hovered
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
        topPadding: Kirigami.Units.mediumSpacing + 2
        bottomPadding: Kirigami.Units.mediumSpacing + 2
        leftPadding: sidebar.folded ? 0 : Kirigami.Units.largeSpacing
        rightPadding: sidebar.folded ? 0 : Kirigami.Units.smallSpacing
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
        contentItem: Item {
            implicitHeight: Math.max(icon.height, text.implicitHeight)
            Kirigami.Icon {
                id: icon
                readonly property color tint: item.highlighted ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
                // Our own SVGs are recoloured by the backend; theme icons are drawn as masks.
                source: item.iconFile.endsWith(".svg") ? sidebar.app.symbolic(item.iconFile, tint) : item.iconFile
                isMask: !item.iconFile.endsWith(".svg")
                color: tint
                width: Kirigami.Units.iconSizes.smallMedium
                height: width
                anchors.verticalCenter: parent.verticalCenter
                x: sidebar.folded ? (parent.width - width) / 2 : 0
            }
            QQC2.Label {
                id: text
                text: item.label
                visible: !sidebar.folded
                elide: Text.ElideRight
                anchors.left: icon.right
                anchors.leftMargin: Kirigami.Units.largeSpacing
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                color: Kirigami.Theme.textColor
                font.weight: item.highlighted ? Font.DemiBold : Font.Normal
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.smallSpacing + 2
        spacing: 2

        // Brand header: logo + name, fold button on the right (centred alone when folded).
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Kirigami.Units.gridUnit * 2.6
            spacing: Kirigami.Units.largeSpacing
            Image {
                visible: !sidebar.folded
                source: sidebar.app.asset("omenspace.png")
                sourceSize.width: Kirigami.Units.iconSizes.smallMedium * 2
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                Layout.leftMargin: Kirigami.Units.largeSpacing
                fillMode: Image.PreserveAspectFit
                smooth: true
            }
            QQC2.Label {
                visible: !sidebar.folded
                text: "OMEN SPACE"
                font.weight: Font.Bold
                font.letterSpacing: 0.8
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
            QQC2.ToolButton {
                icon.name: sidebar.folded ? "sidebar-expand-left" : "sidebar-collapse-left"
                onClicked: sidebar.app.sidebarCollapsed = !sidebar.app.sidebarCollapsed
                QQC2.ToolTip.text: sidebar.folded ? "Mostrar barra lateral" : "Ocultar barra lateral"
                QQC2.ToolTip.visible: hovered
                Layout.alignment: sidebar.folded ? Qt.AlignHCenter : Qt.AlignRight
                Layout.fillWidth: sidebar.folded
            }
        }
        Kirigami.Separator { Layout.fillWidth: true; opacity: 0.6; Layout.bottomMargin: Kirigami.Units.smallSpacing }

        Repeater {
            model: sidebar.app.pages
            delegate: ColumnLayout {
                id: entry
                required property var modelData
                required property int index
                readonly property bool firstOfSection: index === 0 || sidebar.app.pages[index - 1].section !== modelData.section
                Layout.fillWidth: true
                spacing: 2
                // Between sections: a thin line and, unfolded, the section name.
                Kirigami.Separator {
                    visible: entry.firstOfSection && entry.index > 0
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.smallSpacing
                    Layout.bottomMargin: sidebar.folded ? Kirigami.Units.smallSpacing : 0
                    opacity: 0.6
                }
                QQC2.Label {
                    visible: entry.firstOfSection && !sidebar.folded
                    text: sidebar.app.t(entry.modelData.section)
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.bottomMargin: 2
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.78
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1
                    opacity: 0.55
                }
                NavItem {
                    key: entry.modelData.key
                    iconFile: entry.modelData.icon
                    label: entry.modelData.title
                }
            }
        }

        Item { Layout.fillHeight: true }

        Kirigami.Separator { Layout.fillWidth: true; opacity: 0.6; Layout.bottomMargin: Kirigami.Units.smallSpacing }
        NavItem {
            key: "settings"
            iconFile: "omen-settings-symbolic.svg"
            label: sidebar.app.t("nav_settings")
        }
    }
}
