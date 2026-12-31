//! OMEN Space window for KDE: Qt Quick + Kirigami front end over the daemon's D-Bus API.

mod backend;
mod dbus;
mod falcond;
mod session;
// Same dictionary as the GTK window (tr / en / es), shared until that window is retired.
#[allow(dead_code)]
#[path = "../../omen-gui/src/i18n.rs"]
mod i18n;

use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QQuickStyle, QString, QUrl};
// QApplication (widgets), not QGuiApplication: the Breeze style for Qt Quick
// (qqc2-desktop-style) draws with QStyle and needs it, or Kirigami falls back to plain colours.
use cxx_qt_lib_extras::QApplication;

/// Interface zoom from Ajustes ("ui_scale" in settings.json, shared with the GTK window),
/// applied as Qt's scale factor when the window starts.
fn apply_ui_scale() {
    if std::env::var_os("QT_SCALE_FACTOR").is_some() {
        return;
    }
    let Ok(home) = std::env::var("HOME") else { return };
    let scale = std::fs::read_to_string(format!("{home}/.config/omenspace/settings.json"))
        .ok()
        .and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok())
        .and_then(|j| j.get("ui_scale").and_then(|v| v.as_f64()));
    if let Some(s) = scale {
        if (s - 1.0).abs() > 0.001 && (0.8..=2.0).contains(&s) {
            // Still single-threaded here, before Qt or any worker thread starts.
            std::env::set_var("QT_SCALE_FACTOR", format!("{s}"));
        }
    }
}

/// Starts the tray icon if it is not running, as the GTK window does on open and close.
fn ensure_tray_running() {
    let running = std::process::Command::new("pgrep")
        .args(["-x", "omen-tray"])
        .output()
        .map(|o| o.status.success() && !o.stdout.is_empty())
        .unwrap_or(false);
    if running {
        return;
    }
    let sibling = std::env::current_exe().ok().and_then(|p| p.parent().map(|d| d.join("omen-tray")));
    let candidates = sibling
        .into_iter()
        .filter(|p| p.exists())
        .chain([std::path::PathBuf::from("omen-tray"), std::path::PathBuf::from("/usr/bin/omen-tray")]);
    for exe in candidates {
        let spawned = std::process::Command::new(&exe)
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .spawn();
        if let Ok(mut child) = spawned {
            // Reap it so a dead tray never lingers as a zombie that pgrep still matches.
            std::thread::spawn(move || {
                let _ = child.wait();
            });
            return;
        }
    }
}

fn main() {
    let test_capture = std::env::var_os("OMEN_QT_SCREENSHOT").is_some();
    // One window at a time; a second launch only brings the first to the front.
    if !test_capture && !session::claim() {
        return;
    }
    i18n::init();
    apply_ui_scale();
    if !test_capture {
        ensure_tray_running();
    }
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
    if !test_capture {
        ensure_tray_running();
    }
}
