import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// "Centro de actualizaciones": latest upstream release (fetched once, on the first visit),
// driver status, firmware versions and an fwupd check, as in the GTK page.
ColumnLayout {
    id: page
    required property var app
    // Shown as the "Actualizaciones" tab of Ajustes: no status header or outer margins.
    property bool embedded: false
    spacing: Kirigami.Units.largeSpacing

    readonly property string releasesUrl: "https://github.com/omenspace/omen-space/releases"
    readonly property string latestApi: "https://api.github.com/repos/omenspace/omen-space/releases/latest"
    property string tag: "…"
    property bool tagFailed: false
    property bool fetched: false
    readonly property bool dkmsLoaded: app.pathExists("/sys/module/hp_wmi") && app.pathExists("/sys/module/hp_omen_extra")

    onVisibleChanged: if (visible && !fetched) fetchTag()
    function fetchTag() {
        fetched = true
        app.runCommand("curl", ["--proto", "=https", "--tlsv1.2", "-sSL", "--connect-timeout", "8", "--max-time", "15",
                                "-H", "User-Agent: OmenSpace-GUI-Updater", latestApi], function(code, out) {
            let t = ""
            if (code === 0) { try { t = JSON.parse(out).tag_name || "" } catch (e) {} }
            tag = t || "—"
            tagFailed = !t
        })
    }

    Item { implicitHeight: Kirigami.Units.largeSpacing; visible: !page.embedded }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: page.embedded ? 0 : Kirigami.Units.gridUnit
        Layout.rightMargin: page.embedded ? 0 : Kirigami.Units.gridUnit
        spacing: Kirigami.Units.gridUnit

        QQC2.Label {
            visible: page.embedded
            text: page.app.t("updates_tab_desc")
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
        // Status-page style header, as the GTK page has.
        ColumnLayout {
            visible: !page.embedded
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.gridUnit
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Icon {
                source: "system-software-update-symbolic"
                Layout.preferredWidth: Kirigami.Units.iconSizes.huge
                Layout.preferredHeight: Layout.preferredWidth
                Layout.alignment: Qt.AlignHCenter
                opacity: 0.6
            }
            Kirigami.Heading {
                text: page.app.t("title_updater")
                level: 1
                font.weight: Font.DemiBold
                Layout.alignment: Qt.AlignHCenter
            }
            QQC2.Label {
                text: page.app.t("updater_desc")
                color: Kirigami.Theme.disabledTextColor
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        SettingsGroup {
            title: "OmenSpace"
            ActionRow {
                showSeparator: false
                iconName: "system-software-update-symbolic"
                title: page.app.t("upstream_latest_title")
                subtitle: page.app.t("upstream_latest_sub")
                onClicked: Qt.openUrlExternally(page.releasesUrl)
                Rectangle {
                    implicitWidth: tagLabel.implicitWidth + Kirigami.Units.largeSpacing * 2
                    implicitHeight: tagLabel.implicitHeight + Kirigami.Units.smallSpacing * 2
                    radius: height / 2
                    color: Qt.alpha(Kirigami.Theme.highlightColor, 0.18)
                    QQC2.Label { id: tagLabel; anchors.centerIn: parent; text: page.tag; font.weight: Font.DemiBold }
                    QQC2.ToolTip.text: page.app.t("upstream_fetch_failed")
                    QQC2.ToolTip.visible: page.tagFailed && tagHover.hovered
                    HoverHandler { id: tagHover }
                }
                QQC2.ToolButton {
                    icon.name: "internet-web-browser-symbolic"
                    QQC2.ToolTip.text: page.app.t("upstream_open_releases"); QQC2.ToolTip.visible: hovered
                    onClicked: Qt.openUrlExternally(page.releasesUrl)
                }
            }
        }

        SettingsGroup {
            title: page.app.t("firmware_group")
            description: page.app.t("firmware_desc")
            ActionRow {
                showSeparator: false
                hoverEnabled: false
                iconName: page.dkmsLoaded ? "object-select-symbolic" : "dialog-warning-symbolic"
                title: page.app.t("updater_dkms_driver")
                subtitle: page.dkmsLoaded ? page.app.t("updater_dkms_loaded") : page.app.t("updater_dkms_missing")
            }
            Repeater {
                model: [["computer-symbolic", "HP BIOS", "bios_version"],
                        ["cpu", "HP EC Firmware", "ec_version"],
                        ["monitor-symbolic", "NVIDIA vBIOS", "vbios_version"]]
                ActionRow {
                    required property var modelData
                    hoverEnabled: false
                    iconName: modelData[0]
                    title: modelData[1]
                    subtitle: page.app.specs[modelData[2]] || "—"
                }
            }
            ActionRow {
                hoverEnabled: false
                iconName: "system-software-update-symbolic"
                title: page.app.t("scan_fwupd")
                subtitle: page.app.t("scan_fwupd_sub")
                QQC2.Button {
                    text: page.app.t("scan_fwupd")
                    highlighted: true
                    onClicked: fwDialog.start()
                }
            }
        }
    }
    Item { implicitHeight: Kirigami.Units.gridUnit; visible: !page.embedded }

    Kirigami.PromptDialog {
        id: fwDialog
        title: page.app.t("scan_fwupd")
        property bool busy: false
        standardButtons: busy ? Kirigami.Dialog.Cancel : Kirigami.Dialog.Ok
        function start() {
            busy = true
            subtitle = page.app.t("checking_updates_body")
            open()
            page.app.runCommand("fwupdmgr", ["refresh"], function(rc) {
                if (rc === -127) { busy = false; subtitle = page.app.t("fwupdmgr_missing"); return }
                page.app.runCommand("fwupdmgr", ["get-updates", "--no-unreported-check"], function(code, out, err) {
                    busy = false
                    if (code === -127) { subtitle = page.app.t("fwupdmgr_missing"); return }
                    const o = out.trim(), e = err.trim()
                    const none = code === 2 || o.toLowerCase().includes("no updates") || e.toLowerCase().includes("no updates") || (code === 0 && o === "")
                    subtitle = none || code !== 0 ? page.app.t("no_updates") : o
                })
            })
        }
        QQC2.BusyIndicator { visible: fwDialog.busy; running: visible; Layout.alignment: Qt.AlignHCenter }
    }
}
