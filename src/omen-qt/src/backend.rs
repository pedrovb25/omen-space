//! Bridge between QML and the system bus.
//!
//! QML calls daemon methods with `call(id, iface, method, argsJson)` and gets the answer in
//! `reply(id, ok, json)`. Every signal the daemon emits arrives as
//! `daemonSignal(iface, member, argsJson)`, and power-profiles-daemon changes as
//! `powerProfileChanged(profile)`. Nothing is polled: the only timer is the 4 s
//! KeepTelemetry ping while the window is visible, which the daemon needs to keep sending
//! live stats.

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qproperty(bool, daemon_online, cxx_name = "daemonOnline")]
        type Backend = super::BackendRust;

        /// Calls org.hp.omen.<iface>.<method> on /org/hp/omen/<iface>. `args` is a JSON array
        /// of [type, value] pairs, type being one of s, b, u, i, d (e.g. [["u", 80]]).
        #[qinvokable]
        fn call(self: &Backend, id: i32, iface: &QString, method: &QString, args: &QString);

        /// Keeps the daemon's telemetry stream alive while the window is shown.
        #[qinvokable]
        #[cxx_name = "setTelemetryWanted"]
        fn set_telemetry_wanted(self: &Backend, wanted: bool);

        /// Translated text for a key of the shared OMEN Space dictionary.
        #[qinvokable]
        fn tr(self: &Backend, key: &QString) -> QString;

        /// file:// URL of an image shipped in /usr/share/omen-space/assets.
        #[qinvokable]
        #[cxx_name = "assetUrl"]
        fn asset_url(self: &Backend, name: &QString) -> QString;

        /// file:// URL of a symbolic SVG from the assets, recoloured to `color` (#rrggbb).
        #[qinvokable]
        #[cxx_name = "symbolicUrl"]
        fn symbolic_url(self: &Backend, name: &QString, color: &QString) -> QString;

        /// DMI board name, e.g. "8C75".
        #[qinvokable]
        #[cxx_name = "boardName"]
        fn board_name(self: &Backend) -> QString;

        /// True if this laptop exposes a battery charge limit (kernel threshold or hp-wmi).
        #[qinvokable]
        #[cxx_name = "chargeLimitSupported"]
        fn charge_limit_supported(self: &Backend) -> bool;

        /// True if "charge to 100 % once" is available (hp-wmi WMI 0x2B limiter).
        #[qinvokable]
        #[cxx_name = "fullChargeOnceSupported"]
        fn full_charge_once_supported(self: &Backend) -> bool;

        /// OMEN_QT_SCREENSHOT: save a picture of the window there and quit (for checking the
        /// layout without showing it).
        #[qinvokable]
        #[cxx_name = "screenshotPath"]
        fn screenshot_path(self: &Backend) -> QString;

        /// NVIDIA driver version from /proc, "Unknown" without the driver.
        #[qinvokable]
        #[cxx_name = "nvidiaDriver"]
        fn nvidia_driver(self: &Backend) -> QString;

        /// ~/.config/omenspace/settings.json as text ("{}" when missing), shared with the GTK window.
        #[qinvokable]
        #[cxx_name = "settingsJson"]
        fn settings_json(self: &Backend) -> QString;

        /// Restarts the computer (after a GPU mode change).
        #[qinvokable]
        fn reboot(self: &Backend);

        /// Page to open first (OMEN_QT_PAGE), for screenshots; empty means Rendimiento.
        #[qinvokable]
        #[cxx_name = "startPage"]
        fn start_page(self: &Backend) -> QString;

        /// Opens the GTK window for the sections not ported yet.
        #[qinvokable]
        #[cxx_name = "openLegacy"]
        fn open_legacy(self: &Backend);

        #[qsignal]
        fn reply(self: Pin<&mut Backend>, id: i32, ok: bool, json: QString);

        #[qsignal]
        #[cxx_name = "daemonSignal"]
        fn daemon_signal(self: Pin<&mut Backend>, iface: QString, member: QString, args: QString);

        #[qsignal]
        #[cxx_name = "powerProfileChanged"]
        fn power_profile_changed(self: Pin<&mut Backend>, profile: QString);
    }

    impl cxx_qt::Threading for Backend {}
    impl cxx_qt::Initialize for Backend {}
}

use crate::dbus::{self, Cmd};
use core::pin::Pin;
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use std::collections::HashMap;
use std::sync::Mutex;
use tokio::sync::mpsc::UnboundedSender;

#[derive(Default)]
pub struct BackendRust {
    daemon_online: bool,
    tx: Option<UnboundedSender<Cmd>>,
}

impl cxx_qt::Initialize for qobject::Backend {
    fn initialize(mut self: Pin<&mut Self>) {
        let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
        self.as_mut().rust_mut().tx = Some(tx);
        dbus::spawn_worker(self.qt_thread(), rx);
    }
}

static TR_KEYS: Mutex<Option<HashMap<String, &'static str>>> = Mutex::new(None);

impl qobject::Backend {
    fn send(&self, cmd: Cmd) {
        if let Some(tx) = &self.rust().tx {
            let _ = tx.send(cmd);
        }
    }

    pub fn call(&self, id: i32, iface: &QString, method: &QString, args: &QString) {
        self.send(Cmd::Call {
            id,
            iface: iface.to_string(),
            method: method.to_string(),
            args: args.to_string(),
        });
    }

    pub fn set_telemetry_wanted(&self, wanted: bool) {
        self.send(Cmd::Telemetry(wanted));
    }

    pub fn tr(&self, key: &QString) -> QString {
        // i18n::t wants &'static str keys; QML keys are a small fixed set, so keep one
        // leaked copy of each.
        let key = key.to_string();
        let mut guard = TR_KEYS.lock().unwrap_or_else(|e| e.into_inner());
        let map = guard.get_or_insert_with(HashMap::new);
        let k: &'static str = match map.get(&key) {
            Some(k) => k,
            None => {
                let leaked: &'static str = Box::leak(key.clone().into_boxed_str());
                map.insert(key, leaked);
                leaked
            }
        };
        QString::from(crate::i18n::t(k))
    }

    pub fn asset_url(&self, name: &QString) -> QString {
        let name = name.to_string();
        let system = format!("/usr/share/omen-space/assets/{name}");
        let path = if std::path::Path::new(&system).exists() {
            system
        } else {
            // Running from the source tree.
            format!("{}/../omen-gui/assets/{name}", env!("CARGO_MANIFEST_DIR"))
        };
        QString::from(&format!("file://{path}"))
    }

    pub fn screenshot_path(&self) -> QString {
        QString::from(&std::env::var("OMEN_QT_SCREENSHOT").unwrap_or_default())
    }

    pub fn nvidia_driver(&self) -> QString {
        let version = std::fs::read_to_string("/proc/driver/nvidia/version")
            .ok()
            .and_then(|text| {
                let line = text.lines().find(|l| l.contains("NVRM version:"))?.to_string();
                line.split_whitespace()
                    .find(|p| p.contains('.') && p.starts_with(|c: char| c.is_ascii_digit()))
                    .map(|v| format!("{v} (NVIDIA Open Kernel)"))
            })
            .unwrap_or_else(|| "Unknown".to_string());
        QString::from(&version)
    }

    pub fn settings_json(&self) -> QString {
        let text = std::env::var("HOME")
            .ok()
            .and_then(|home| std::fs::read_to_string(format!("{home}/.config/omenspace/settings.json")).ok())
            .unwrap_or_else(|| "{}".to_string());
        QString::from(&text)
    }

    pub fn reboot(&self) {
        let _ = std::process::Command::new("systemctl").arg("reboot").spawn();
    }

    pub fn start_page(&self) -> QString {
        QString::from(&std::env::var("OMEN_QT_PAGE").unwrap_or_default())
    }

    pub fn open_legacy(&self) {
        let _ = std::process::Command::new("omen-gui").spawn();
    }

    pub fn symbolic_url(&self, name: &QString, color: &QString) -> QString {
        let (name, color) = (name.to_string(), color.to_string());
        let src = self.asset_url(&QString::from(&name)).to_string();
        let src = src.trim_start_matches("file://").to_string();
        let hex: String = color.chars().filter(|c| c.is_ascii_hexdigit()).collect();
        let hex = if hex.len() >= 6 { hex[hex.len() - 6..].to_string() } else { "ffffff".into() };
        let dir = std::env::var("HOME").map(|h| format!("{h}/.cache/omenspace/icons")).unwrap_or_default();
        let out = format!("{dir}/{}-{hex}.svg", name.trim_end_matches(".svg"));
        if !std::path::Path::new(&out).exists() {
            if let Ok(svg) = std::fs::read_to_string(&src) {
                let _ = std::fs::create_dir_all(&dir);
                let recoloured = svg
                    .replace("#222222", &format!("#{hex}"))
                    .replace("#2e3436", &format!("#{hex}"))
                    .replace("#000000", &format!("#{hex}"));
                let _ = std::fs::write(&out, recoloured);
            }
        }
        QString::from(&format!("file://{out}"))
    }

    pub fn board_name(&self) -> QString {
        let b = std::fs::read_to_string("/sys/class/dmi/id/board_name").unwrap_or_default();
        QString::from(b.trim())
    }

    pub fn charge_limit_supported(&self) -> bool {
        self.full_charge_once_supported()
            || std::fs::read_dir("/sys/class/power_supply")
                .map(|entries| {
                    entries.flatten().any(|e| {
                        e.file_name().to_string_lossy().starts_with("BAT")
                            && e.path().join("charge_control_end_threshold").exists()
                    })
                })
                .unwrap_or(false)
    }

    pub fn full_charge_once_supported(&self) -> bool {
        std::path::Path::new("/sys/devices/platform/hp-wmi/battery_charge_mode").exists()
    }
}
