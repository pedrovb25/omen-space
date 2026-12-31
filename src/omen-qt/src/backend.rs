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

        /// The tray asked the window to close (org.gtk.Actions "close-window").
        #[qsignal]
        #[cxx_name = "closeRequested"]
        fn close_requested(self: Pin<&mut Backend>);

        /// Another launch asked this window to come to the front.
        #[qsignal]
        #[cxx_name = "raiseRequested"]
        fn raise_requested(self: Pin<&mut Backend>);

        /// Result of `runCommand`.
        #[qsignal]
        #[cxx_name = "commandFinished"]
        fn command_finished(self: Pin<&mut Backend>, id: i32, code: i32, stdout: QString, stderr: QString);

        /// Sets one key of ~/.config/omenspace/settings.json (value given as JSON), keeping the rest.
        #[qinvokable]
        #[cxx_name = "setSettingsKey"]
        fn set_settings_key(self: &Backend, key: &QString, value_json: &QString);

        /// Installed desktop applications as a JSON list of {name, bin, icon}, sorted by name.
        /// Text of ~/.config/omenspace/<name> ("" if missing); name is a bare file name.
        #[qinvokable]
        #[cxx_name = "readConfigFile"]
        fn read_config_file(self: &Backend, name: &QString) -> QString;

        #[qinvokable]
        #[cxx_name = "writeConfigFile"]
        fn write_config_file(self: &Backend, name: &QString, text: &QString);

        #[qinvokable]
        #[cxx_name = "desktopApps"]
        fn desktop_apps(self: &Backend) -> QString;

        /// Runs a program off the GUI thread (args as a JSON array of strings); answers with
        /// commandFinished(id, ...). Used for curl and fwupdmgr, as the GTK window does.
        #[qinvokable]
        #[cxx_name = "runCommand"]
        fn run_command(self: &Backend, id: i32, program: &QString, args_json: &QString);

        #[qinvokable]
        #[cxx_name = "pathExists"]
        fn path_exists(self: &Backend, path: &QString) -> bool;

        /// Language choice: 0 auto, 1 tr, 2 en, 3 es (shared with the GTK window).
        #[qinvokable]
        fn language(self: &Backend) -> i32;

        #[qinvokable]
        #[cxx_name = "setLanguage"]
        fn set_language(self: &Backend, index: i32);

        #[qinvokable]
        #[cxx_name = "languageNames"]
        fn language_names(self: &Backend) -> QString;

        /// falcond's state and profiles as JSON (see falcond.rs).
        #[qinvokable]
        #[cxx_name = "falcondState"]
        fn falcond_state(self: &Backend) -> QString;

        /// Saves a user profile (JSON); returns "" or an error key.
        #[qinvokable]
        #[cxx_name = "falcondSave"]
        fn falcond_save(self: &Backend, profile_json: &QString) -> QString;

        #[qinvokable]
        #[cxx_name = "falcondDelete"]
        fn falcond_delete(self: &Backend, file: &QString) -> QString;

        /// Executables of the games open now, as a JSON list.
        #[qinvokable]
        #[cxx_name = "runningGames"]
        fn running_games(self: &Backend) -> QString;

        #[qinvokable]
        #[cxx_name = "appVersion"]
        fn app_version(self: &Backend) -> QString;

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
        crate::session::set_qt(self.qt_thread());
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

    pub fn set_settings_key(&self, key: &QString, value_json: &QString) {
        let Ok(home) = std::env::var("HOME") else { return };
        let dir = format!("{home}/.config/omenspace");
        let _ = std::fs::create_dir_all(&dir);
        let path = format!("{dir}/settings.json");
        let mut json: serde_json::Value = std::fs::read_to_string(&path)
            .ok()
            .and_then(|t| serde_json::from_str(&t).ok())
            .unwrap_or_else(|| serde_json::json!({}));
        let Ok(value) = serde_json::from_str::<serde_json::Value>(&value_json.to_string()) else { return };
        if !json.is_object() {
            json = serde_json::json!({});
        }
        json[key.to_string()] = value;
        if let Ok(text) = serde_json::to_string_pretty(&json) {
            let _ = std::fs::write(&path, text);
        }
    }

    pub fn read_config_file(&self, name: &QString) -> QString {
        config_file(&name.to_string())
            .and_then(|p| std::fs::read_to_string(p).ok())
            .map(|t| QString::from(&t))
            .unwrap_or_default()
    }

    pub fn write_config_file(&self, name: &QString, text: &QString) {
        if let Some(p) = config_file(&name.to_string()) {
            if let Some(dir) = p.parent() {
                let _ = std::fs::create_dir_all(dir);
            }
            let _ = std::fs::write(p, text.to_string());
        }
    }

    pub fn desktop_apps(&self) -> QString {
        QString::from(&serde_json::to_string(&scan_desktop_apps()).unwrap_or_else(|_| "[]".into()))
    }

    pub fn run_command(&self, id: i32, program: &QString, args_json: &QString) {
        let program = program.to_string();
        let args: Vec<String> = serde_json::from_str(&args_json.to_string()).unwrap_or_default();
        let qt = self.qt_thread();
        std::thread::spawn(move || {
            let (code, out, err) = match std::process::Command::new(&program).args(&args).output() {
                Ok(o) => (
                    o.status.code().unwrap_or(-1),
                    String::from_utf8_lossy(&o.stdout).into_owned(),
                    String::from_utf8_lossy(&o.stderr).into_owned(),
                ),
                Err(e) => (-127, String::new(), e.to_string()),
            };
            let _ = qt.queue(move |obj| {
                obj.command_finished(id, code, QString::from(&out), QString::from(&err));
            });
        });
    }

    pub fn path_exists(&self, path: &QString) -> bool {
        std::path::Path::new(&path.to_string()).exists()
    }

    pub fn language(&self) -> i32 {
        crate::i18n::get_selected_language().to_index() as i32
    }

    pub fn set_language(&self, index: i32) {
        crate::i18n::set_language(crate::i18n::Language::from_index(index.max(0) as u32));
    }

    pub fn language_names(&self) -> QString {
        use crate::i18n::Language;
        let names: Vec<&str> = [Language::Auto, Language::Tr, Language::En, Language::Es]
            .iter()
            .map(|l| l.display_name())
            .collect();
        QString::from(&serde_json::to_string(&names).unwrap_or_default())
    }

    pub fn falcond_state(&self) -> QString {
        QString::from(&crate::falcond::state().to_string())
    }

    pub fn falcond_save(&self, profile_json: &QString) -> QString {
        let profile = serde_json::from_str(&profile_json.to_string()).unwrap_or_default();
        QString::from(&crate::falcond::save(&profile).err().unwrap_or_default())
    }

    pub fn falcond_delete(&self, file: &QString) -> QString {
        QString::from(&crate::falcond::delete(&file.to_string()).err().unwrap_or_default())
    }

    pub fn running_games(&self) -> QString {
        QString::from(&serde_json::json!(crate::falcond::running_games()).to_string())
    }

    pub fn app_version(&self) -> QString {
        QString::from(env!("CARGO_PKG_VERSION"))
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

/// Visible .desktop applications from the usual XDG locations (system, user, Flatpak),
/// with the executable's file name as the process name, like the GTK app picker.
fn scan_desktop_apps() -> Vec<serde_json::Value> {
    let home = std::env::var("HOME").unwrap_or_default();
    let dirs = [
        "/usr/share/applications".to_string(),
        "/usr/local/share/applications".to_string(),
        "/var/lib/flatpak/exports/share/applications".to_string(),
        format!("{home}/.local/share/applications"),
        format!("{home}/.local/share/flatpak/exports/share/applications"),
    ];
    let lang = std::env::var("LANG").unwrap_or_default();
    let lang_short = lang.split(['_', '.']).next().unwrap_or("").to_string();
    let mut seen = std::collections::HashSet::new();
    let mut apps = Vec::new();
    for dir in dirs {
        let Ok(entries) = std::fs::read_dir(&dir) else { continue };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|e| e.to_str()) != Some("desktop") {
                continue;
            }
            let Ok(text) = std::fs::read_to_string(&path) else { continue };
            let (mut name, mut local_name, mut exec, mut icon) = (None, None, None, String::new());
            let (mut hidden, mut is_app, mut in_entry) = (false, false, false);
            for line in text.lines() {
                let line = line.trim();
                if line.starts_with('[') {
                    in_entry = line == "[Desktop Entry]";
                    continue;
                }
                if !in_entry {
                    continue;
                }
                let Some((k, v)) = line.split_once('=') else { continue };
                match k.trim() {
                    "Name" => name = Some(v.trim().to_string()),
                    k if !lang_short.is_empty() && k == format!("Name[{lang_short}]") => local_name = Some(v.trim().to_string()),
                    "Exec" => exec = Some(v.trim().to_string()),
                    "Icon" => icon = v.trim().to_string(),
                    "NoDisplay" | "Hidden" => hidden |= v.trim() == "true",
                    "Type" => is_app = v.trim() == "Application",
                    _ => {}
                }
            }
            let (Some(name), Some(exec)) = (local_name.or(name), exec) else { continue };
            if hidden || !is_app {
                continue;
            }
            // Skip env assignments and wrappers like "env FOO=1 prog" or "flatpak run ...".
            let mut parts = exec.split_whitespace().filter(|p| !p.contains('=') && *p != "env");
            let first = parts.next().unwrap_or("");
            let bin = if first.ends_with("flatpak") {
                exec.split_whitespace().find(|p| p.contains('.') && !p.starts_with('-')).unwrap_or(first).to_string()
            } else {
                std::path::Path::new(first).file_name().map(|f| f.to_string_lossy().into_owned()).unwrap_or_default()
            };
            if bin.is_empty() || !seen.insert(name.clone()) {
                continue;
            }
            apps.push(serde_json::json!({ "name": name, "bin": bin, "icon": icon }));
        }
    }
    apps.sort_by_key(|a| a["name"].as_str().unwrap_or("").to_lowercase());
    apps
}

/// ~/.config/omenspace/<name>, only for plain file names (no paths).
fn config_file(name: &str) -> Option<std::path::PathBuf> {
    if name.is_empty() || name.contains('/') || name.starts_with('.') {
        return None;
    }
    let home = std::env::var("HOME").ok()?;
    Some(std::path::PathBuf::from(home).join(".config/omenspace").join(name))
}
