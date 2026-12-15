use cxx_qt_build::{CxxQtBuilder, QmlModule};

fn main() {
    CxxQtBuilder::new_qml_module(
        QmlModule::new("org.hp.omenspace").qml_files([
            "qml/Main.qml",
            "qml/Sidebar.qml",
            "qml/PlaceholderPage.qml",
            "qml/PerformancePage.qml",
            "qml/Card.qml",
            "qml/SectionLabel.qml",
            "qml/CaptionLabel.qml",
            "qml/SectionHeading.qml",
            "qml/IconBadge.qml",
            "qml/LiveRow.qml",
            "qml/WattGraphCard.qml",
            "qml/InfoRow.qml",
            "qml/CardHeader.qml",
            "qml/MonitorPage.qml",
            "qml/SliderRow.qml",
            "qml/SettingsGroup.qml",
            "qml/UndervoltPage.qml",
            "qml/MuxCard.qml",
            "qml/ValueRow.qml",
            "qml/MuxPage.qml",
            "qml/Bar.qml",
            "qml/ModeCard.qml",
            "qml/BatteryLimitBox.qml",
            "qml/SpecCard.qml",
            "qml/MonitorCard.qml",
            "qml/DeviceCard.qml",
        ]),
    )
    .qt_module("Network")
    .qt_module("Widgets")
    .files(["src/backend.rs"])
    .build();
}
