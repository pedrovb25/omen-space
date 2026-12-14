//! OMEN Space window for KDE: Qt Quick + Kirigami front end over the daemon's D-Bus API.

mod backend;
mod dbus;
// Same dictionary as the GTK window (tr / en / es), shared until that window is retired.
#[allow(dead_code)]
#[path = "../../omen-gui/src/i18n.rs"]
mod i18n;

use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QQuickStyle, QString, QUrl};
// QApplication (widgets), not QGuiApplication: the Breeze style for Qt Quick
// (qqc2-desktop-style) draws with QStyle and needs it, or Kirigami falls back to plain colours.
use cxx_qt_lib_extras::QApplication;

fn main() {
    i18n::init();
    // Breeze look for Qt Quick Controls unless the user picked another style.
    if std::env::var_os("QT_QUICK_CONTROLS_STYLE").is_none() {
        QQuickStyle::set_style(&QString::from("org.kde.desktop"));
    }
    let mut app = QApplication::new();
    if let Some(mut a) = app.as_mut() {
        a.as_mut().set_application_name(&QString::from("omenspace"));
        a.as_mut().set_organization_name(&QString::from("omenspace"));
    }
    QGuiApplication::set_desktop_file_name(&QString::from("org.hp.OmenSpace"));

    let mut engine = QQmlApplicationEngine::new();
    if let Some(engine) = engine.as_mut() {
        engine.load(&QUrl::from("qrc:/qt/qml/org/hp/omenspace/qml/Main.qml"));
    }
    if let Some(app) = app.as_mut() {
        app.exec();
    }
}
