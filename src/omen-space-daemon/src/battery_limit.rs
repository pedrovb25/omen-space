//! Battery charge limit through HP WMI 0x2B (`hp-wmi/battery_charge_mode`).
//!
//! The firmware has no charge threshold, only a charge state, so the limit is built here:
//! at or above the limit the charger is switched to `inhibit`, and it goes back to `auto`
//! once the battery drops `RESUME_GAP` points below. On shutdown the battery is left on
//! `hold` (no charging while off) only if it already reached the limit; below it, the
//! laptop charges normally while off.
//!
//! "Charge to 100 % once" ignores the limit until the battery is full, then the limit
//! applies again.
//!
//! Event driven: it re-evaluates on UPower's PropertiesChanged signals (battery percentage,
//! charger plugged/unplugged) and when the settings change. Nothing is polled.

use futures::StreamExt;
use log::{info, warn};
use std::path::Path;
use std::sync::OnceLock;
use tokio::sync::watch;
use zbus::{Connection, MatchRule, MessageStream};

const MODE_PATH: &str = "/sys/devices/platform/hp-wmi/battery_charge_mode";
/// Charging resumes this many points below the limit (limit 80 % -> resumes at 55 %).
pub const RESUME_GAP: u32 = 25;
/// 100 % means no limit.
pub const NO_LIMIT: u32 = 100;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Settings {
    pub limit: u32,
    /// Charge to 100 % this time; cleared when the battery is full.
    pub full_once: bool,
}

static SETTINGS: OnceLock<watch::Sender<Settings>> = OnceLock::new();
/// Daemon's named bus connection, used to emit BatteryLimitChanged.
static SIGNAL_CONN: OnceLock<Connection> = OnceLock::new();

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Auto,
    Inhibit,
    Hold,
}

impl Mode {
    fn as_str(self) -> &'static str {
        match self {
            Mode::Auto => "auto",
            Mode::Inhibit => "inhibit",
            Mode::Hold => "hold",
        }
    }
}

pub fn supported() -> bool {
    Path::new(MODE_PATH).exists()
}

/// Valid limit: 50..=100 (100 = off). 0 (missing in an old config) also means off.
pub fn sanitize(limit: u32) -> u32 {
    if limit == 0 { NO_LIMIT } else { limit.clamp(50, NO_LIMIT) }
}

/// What the charger should do. `None` keeps the current state (inside the hysteresis band,
/// or on battery, where the charge state does not matter).
pub fn decide(limit: u32, capacity: u32, on_ac: bool, current: Mode, full_once: bool) -> Option<Mode> {
    let want = if limit >= NO_LIMIT || full_once {
        Mode::Auto
    } else if !on_ac {
        return None;
    } else if capacity >= limit {
        Mode::Inhibit
    } else if capacity + RESUME_GAP <= limit {
        Mode::Auto
    } else if current == Mode::Hold {
        // Left over from shutdown: hold is meant for power-off; while running use inhibit.
        Mode::Inhibit
    } else {
        return None;
    };
    (want != current).then_some(want)
}

/// Charge state for power-off: hold only if the battery already reached the limit.
pub fn shutdown_mode(limit: u32, capacity: u32, full_once: bool) -> Mode {
    if limit < NO_LIMIT && !full_once && capacity >= limit { Mode::Hold } else { Mode::Auto }
}

fn read_mode() -> Mode {
    match std::fs::read_to_string(MODE_PATH).map(|s| s.trim().to_string()).as_deref() {
        Ok("inhibit") | Ok("inhibit_variant") => Mode::Inhibit,
        Ok("hold") => Mode::Hold,
        _ => Mode::Auto,
    }
}

fn write_mode(mode: Mode) -> bool {
    match std::fs::write(MODE_PATH, mode.as_str()) {
        Ok(()) => true,
        Err(e) => {
            warn!("Battery limit: could not set charge mode '{}': {}", mode.as_str(), e);
            false
        }
    }
}

struct Battery {
    capacity: u32,
    on_ac: bool,
    full: bool,
}

fn battery_state() -> Option<Battery> {
    let mut bat: Option<Battery> = None;
    let mut mains = false;
    for entry in std::fs::read_dir("/sys/class/power_supply").ok()?.flatten() {
        let p = entry.path();
        let kind = std::fs::read_to_string(p.join("type")).unwrap_or_default();
        match kind.trim() {
            "Battery" if bat.is_none() => {
                let capacity: u32 = std::fs::read_to_string(p.join("capacity")).ok()?.trim().parse().ok()?;
                let status = std::fs::read_to_string(p.join("status")).unwrap_or_default();
                let status = status.trim();
                bat = Some(Battery {
                    capacity,
                    on_ac: matches!(status, "Charging" | "Not charging" | "Full"),
                    full: status == "Full" || capacity >= 100,
                });
            }
            "Mains" => {
                if std::fs::read_to_string(p.join("online")).map(|s| s.trim() == "1").unwrap_or(false) {
                    mains = true;
                }
            }
            _ => {}
        }
    }
    let mut bat = bat?;
    bat.on_ac |= mains;
    Some(bat)
}

/// Applies the settings. Returns the new charger state and whether "charge to 100 % once"
/// is finished (battery full).
fn evaluate(s: Settings, current: Mode) -> (Mode, bool) {
    let Some(bat) = battery_state() else { return (current, false) };
    let finished = s.full_once && bat.full;
    let full_once = s.full_once && !finished;
    let mut mode = current;
    if let Some(want) = decide(s.limit, bat.capacity, bat.on_ac, current, full_once) {
        if write_mode(want) {
            info!("Battery limit {}%: battery at {}%, charger -> {}", s.limit, bat.capacity, want.as_str());
            mode = want;
        }
    }
    (mode, finished)
}

/// Sysfs and WMI calls block: run them off the async workers.
async fn evaluate_blocking(s: Settings, current: Mode) -> (Mode, bool) {
    tokio::task::spawn_blocking(move || evaluate(s, current))
        .await
        .unwrap_or((current, false))
}

/// Re-evaluates and, if the full charge finished, clears it and tells the clients.
async fn apply(rx: &mut watch::Receiver<Settings>, current: Mode) -> Mode {
    let s = *rx.borrow_and_update();
    let (mode, finished) = evaluate_blocking(s, current).await;
    if finished {
        if let Some(tx) = SETTINGS.get() {
            tx.send_modify(|s| s.full_once = false);
            info!("Battery limit: full charge done, back to the {}% limit", s.limit);
            emit_changed().await;
        }
    }
    mode
}

/// Starts the limiter with the saved limit. Does nothing if the driver lacks the attribute.
pub fn start(initial_limit: u32) {
    if !supported() {
        return;
    }
    let (tx, mut rx) = watch::channel(Settings { limit: sanitize(initial_limit), full_once: false });
    if SETTINGS.set(tx).is_err() {
        return;
    }
    tokio::spawn(async move {
        let mut current = tokio::task::spawn_blocking(read_mode).await.unwrap_or(Mode::Auto);
        loop {
            let stream = async {
                let conn = Connection::system().await.ok()?;
                let rule = MatchRule::builder()
                    .msg_type(zbus::message::Type::Signal)
                    .sender("org.freedesktop.UPower").ok()?
                    .interface("org.freedesktop.DBus.Properties").ok()?
                    .member("PropertiesChanged").ok()?
                    .path_namespace("/org/freedesktop/UPower/devices").ok()?
                    .build();
                let stream = MessageStream::for_match_rule(rule, &conn, None).await.ok()?;
                Some((conn, stream))
            }
            .await;

            current = apply(&mut rx, current).await;

            let Some((_conn, mut stream)) = stream else {
                // No system bus / UPower yet: still follow setting changes, retry the signals later.
                tokio::select! {
                    _ = rx.changed() => {}
                    _ = tokio::time::sleep(std::time::Duration::from_secs(30)) => {}
                }
                continue;
            };

            loop {
                tokio::select! {
                    msg = stream.next() => {
                        if msg.is_none() { break; }
                    }
                    changed = rx.changed() => {
                        if changed.is_err() { return; }
                    }
                }
                current = apply(&mut rx, current).await;
            }
        }
    });
}

/// Called once the daemon owns org.hp.omen, so changes can be signalled to the GUI.
pub fn set_signal_conn(conn: Connection) {
    let _ = SIGNAL_CONN.set(conn);
}

pub fn settings() -> Option<Settings> {
    SETTINGS.get().map(|tx| *tx.borrow())
}

async fn emit_changed() {
    let (Some(conn), Some(s)) = (SIGNAL_CONN.get(), settings()) else { return };
    if let Ok(ctxt) = zbus::SignalContext::new(conn, "/org/hp/omen/Platform") {
        let _ = crate::platform::PlatformService::battery_limit_changed(&ctxt, s.limit, s.full_once).await;
    }
}

/// New limit from D-Bus. Returns false if this laptop has no WMI charge control.
pub async fn set_limit(limit: u32) -> bool {
    let Some(tx) = SETTINGS.get() else { return false };
    let limit = sanitize(limit);
    tx.send_modify(|s| {
        s.limit = limit;
        if limit >= NO_LIMIT {
            s.full_once = false;
        }
    });
    emit_changed().await;
    true
}

/// "Charge to 100 % once" on or off. Returns false if there is no WMI charge control.
pub async fn set_full_once(enable: bool) -> bool {
    let Some(tx) = SETTINGS.get() else { return false };
    tx.send_modify(|s| s.full_once = enable && s.limit < NO_LIMIT);
    emit_changed().await;
    true
}

/// Called on daemon shutdown (also on system power-off).
pub fn on_shutdown() {
    let Some(s) = settings() else { return };
    if s.limit >= NO_LIMIT {
        return;
    }
    let capacity = battery_state().map(|b| b.capacity).unwrap_or(0);
    let mode = shutdown_mode(s.limit, capacity, s.full_once);
    if write_mode(mode) {
        info!("Battery limit {}%: shutting down at {}%, charger -> {}", s.limit, capacity, mode.as_str());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn limit_with_hysteresis() {
        // No limit: always back to auto.
        assert_eq!(decide(100, 90, true, Mode::Inhibit, false), Some(Mode::Auto));
        assert_eq!(decide(100, 90, true, Mode::Auto, false), None);
        // Reaching the limit stops charging.
        assert_eq!(decide(80, 80, true, Mode::Auto, false), Some(Mode::Inhibit));
        assert_eq!(decide(80, 85, true, Mode::Auto, false), Some(Mode::Inhibit));
        // Inside the band nothing changes.
        assert_eq!(decide(80, 60, true, Mode::Inhibit, false), None);
        assert_eq!(decide(80, 60, true, Mode::Auto, false), None);
        // 25 points below, charging resumes.
        assert_eq!(decide(80, 55, true, Mode::Inhibit, false), Some(Mode::Auto));
        assert_eq!(decide(85, 60, true, Mode::Inhibit, false), Some(Mode::Auto));
        // On battery nothing is written.
        assert_eq!(decide(80, 90, false, Mode::Auto, false), None);
        // Hold left from shutdown becomes inhibit while running.
        assert_eq!(decide(80, 78, true, Mode::Hold, false), Some(Mode::Inhibit));
    }

    #[test]
    fn full_charge_once_ignores_the_limit() {
        assert_eq!(decide(80, 85, true, Mode::Inhibit, true), Some(Mode::Auto));
        assert_eq!(decide(80, 85, true, Mode::Auto, true), None);
        assert_eq!(shutdown_mode(80, 90, true), Mode::Auto);
    }

    #[test]
    fn shutdown_holds_only_at_the_limit() {
        assert_eq!(shutdown_mode(80, 80, false), Mode::Hold);
        assert_eq!(shutdown_mode(80, 92, false), Mode::Hold);
        assert_eq!(shutdown_mode(80, 79, false), Mode::Auto);
        assert_eq!(shutdown_mode(100, 100, false), Mode::Auto);
    }

    #[test]
    fn sanitize_limits() {
        assert_eq!(sanitize(0), 100);
        assert_eq!(sanitize(30), 50);
        assert_eq!(sanitize(80), 80);
        assert_eq!(sanitize(100), 100);
        assert_eq!(sanitize(120), 100);
    }
}
