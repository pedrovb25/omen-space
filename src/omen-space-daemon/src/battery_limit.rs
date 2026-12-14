//! Battery charge limit through HP WMI 0x2B (`hp-wmi/battery_charge_mode`).
//!
//! The firmware has no charge threshold, only a charge state, so the limit is built here:
//! at or above the limit the charger is switched to `inhibit`, and it goes back to `auto`
//! once the battery drops `RESUME_GAP` points below. On shutdown the battery is left on
//! `hold` (no charging while off) only if it already reached the limit; below it, the
//! laptop charges normally while off.
//!
//! Event driven: it re-evaluates on UPower's PropertiesChanged signals (battery percentage,
//! charger plugged/unplugged) and when the limit changes. Nothing is polled.

use futures::StreamExt;
use log::{info, warn};
use std::path::Path;
use std::sync::OnceLock;
use tokio::sync::watch;
use zbus::{Connection, MatchRule, MessageStream};

const MODE_PATH: &str = "/sys/devices/platform/hp-wmi/battery_charge_mode";
/// Charging resumes this many points below the limit, so it does not toggle at every percent.
pub const RESUME_GAP: u32 = 5;
/// 100 % means no limit.
pub const NO_LIMIT: u32 = 100;

static LIMIT: OnceLock<watch::Sender<u32>> = OnceLock::new();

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
pub fn decide(limit: u32, capacity: u32, on_ac: bool, current: Mode) -> Option<Mode> {
    let want = if limit >= NO_LIMIT {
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
pub fn shutdown_mode(limit: u32, capacity: u32) -> Mode {
    if limit < NO_LIMIT && capacity >= limit { Mode::Hold } else { Mode::Auto }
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

/// (capacity %, charger connected).
fn battery_state() -> Option<(u32, bool)> {
    let mut capacity = None;
    let mut on_ac = false;
    for entry in std::fs::read_dir("/sys/class/power_supply").ok()?.flatten() {
        let p = entry.path();
        let kind = std::fs::read_to_string(p.join("type")).unwrap_or_default();
        match kind.trim() {
            "Battery" if capacity.is_none() => {
                capacity = std::fs::read_to_string(p.join("capacity")).ok()?.trim().parse().ok();
                let status = std::fs::read_to_string(p.join("status")).unwrap_or_default();
                if matches!(status.trim(), "Charging" | "Not charging" | "Full") {
                    on_ac = true;
                }
            }
            "Mains" => {
                if std::fs::read_to_string(p.join("online")).map(|s| s.trim() == "1").unwrap_or(false) {
                    on_ac = true;
                }
            }
            _ => {}
        }
    }
    Some((capacity?, on_ac))
}

fn evaluate(limit: u32, current: &mut Mode) {
    let Some((capacity, on_ac)) = battery_state() else { return };
    if let Some(mode) = decide(limit, capacity, on_ac, *current) {
        if write_mode(mode) {
            info!("Battery limit {}%: battery at {}%, charger -> {}", limit, capacity, mode.as_str());
            *current = mode;
        }
    }
}

/// Sysfs and WMI calls block: run them off the async workers.
async fn evaluate_blocking(limit: u32, current: Mode) -> Mode {
    tokio::task::spawn_blocking(move || {
        let mut c = current;
        evaluate(limit, &mut c);
        c
    })
    .await
    .unwrap_or(current)
}

/// Starts the limiter with the saved limit. Does nothing if the driver lacks the attribute.
pub fn start(initial_limit: u32) {
    if !supported() {
        return;
    }
    let (tx, mut rx) = watch::channel(sanitize(initial_limit));
    if LIMIT.set(tx).is_err() {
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

            let limit = *rx.borrow_and_update();
            current = evaluate_blocking(limit, current).await;

            let Some((_conn, mut stream)) = stream else {
                // No system bus / UPower yet: still follow limit changes, retry the signals later.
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
                let limit = *rx.borrow_and_update();
                current = evaluate_blocking(limit, current).await;
            }
        }
    });
}

/// New limit from D-Bus. Returns false if this laptop has no WMI charge control.
pub fn set_limit(limit: u32) -> bool {
    match LIMIT.get() {
        Some(tx) => {
            tx.send_replace(sanitize(limit));
            true
        }
        None => false,
    }
}

/// Called on daemon shutdown (also on system power-off).
pub fn on_shutdown() {
    let Some(tx) = LIMIT.get() else { return };
    let limit = *tx.borrow();
    if limit >= NO_LIMIT {
        return;
    }
    let capacity = battery_state().map(|(c, _)| c).unwrap_or(0);
    let mode = shutdown_mode(limit, capacity);
    if write_mode(mode) {
        info!("Battery limit {}%: shutting down at {}%, charger -> {}", limit, capacity, mode.as_str());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn limit_with_hysteresis() {
        // No limit: always back to auto.
        assert_eq!(decide(100, 90, true, Mode::Inhibit), Some(Mode::Auto));
        assert_eq!(decide(100, 90, true, Mode::Auto), None);
        // Reaching the limit stops charging.
        assert_eq!(decide(80, 80, true, Mode::Auto), Some(Mode::Inhibit));
        assert_eq!(decide(80, 85, true, Mode::Auto), Some(Mode::Inhibit));
        // Inside the band nothing changes.
        assert_eq!(decide(80, 77, true, Mode::Inhibit), None);
        assert_eq!(decide(80, 77, true, Mode::Auto), None);
        // 5 points below, charging resumes.
        assert_eq!(decide(80, 75, true, Mode::Inhibit), Some(Mode::Auto));
        // On battery nothing is written.
        assert_eq!(decide(80, 90, false, Mode::Auto), None);
        // Hold left from shutdown becomes inhibit while running.
        assert_eq!(decide(80, 78, true, Mode::Hold), Some(Mode::Inhibit));
    }

    #[test]
    fn shutdown_holds_only_at_the_limit() {
        assert_eq!(shutdown_mode(80, 80), Mode::Hold);
        assert_eq!(shutdown_mode(80, 92), Mode::Hold);
        assert_eq!(shutdown_mode(80, 79), Mode::Auto);
        assert_eq!(shutdown_mode(100, 100), Mode::Auto);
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
