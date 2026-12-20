mod evdev_monitor;
mod ec;
mod fan;
mod config;
mod sysmon;
mod power;
mod rgb;
mod mux;
mod platform;
mod battery_limit;
mod undervolt;
mod capabilities;
mod ryzen;
mod wmi_diagnostics;
mod notifier;
mod fan_cleaning;
mod conflict_detector;
mod acpi_diagnostics;
mod hid_wizard;
mod bios_checker;
mod auto_updater;
mod game_automation;
mod power_automation;
pub mod desktop_rgb;
mod hotkey_monitor;

#[cfg(test)]
mod tests;

use log::info;
use std::error::Error;
use zbus::connection::Builder;

// Two workers are plenty for the daemon's small tasks (blocking work uses spawn_blocking);
// one worker per core only multiplied idle wakeups.
#[tokio::main(flavor = "multi_thread", worker_threads = 2)]
async fn main() -> Result<(), Box<dyn Error>> {
    // Only the hotkey monitor is promoted to info: its "Detected Hotkey" line is the
    // first thing to check when Shift+F2 / the Omen key does nothing. Everything else
    // keeps the quiet default; RUST_LOG still overrides this.
    env_logger::Builder::from_env(
        env_logger::Env::default().default_filter_or("warn,omen_space_daemon::hotkey_monitor=info"),
    )
    .init();
    info!("Starting omen-space-daemon v{}", env!("CARGO_PKG_VERSION"));
    


    // Run startup conflict detection check
    let conflicts = conflict_detector::ConflictDetector::check_conflicts();
    if conflicts.has_conflicts {
        info!("Conflict Check: {}", conflicts.warning_message);
    }

    // Ensure hp_wmi is loaded if not already present so HP WMI hotkeys and sysfs nodes exist
    if !std::path::Path::new("/sys/devices/platform/hp-wmi").exists() {
        let _ = std::process::Command::new("modprobe").arg("hp_wmi").output();
        // Give sysfs up to 2 s to show the device so services don't probe too early
        // (replaces the fixed "sleep 2" the unit used to run before every start).
        for _ in 0..20 {
            if std::path::Path::new("/sys/devices/platform/hp-wmi").exists() {
                break;
            }
            tokio::time::sleep(tokio::time::Duration::from_millis(100)).await;
        }
    }

    // No background application update check: it only runs when asked (CheckAppUpdate).

    let game_auto = game_automation::GameAutomationService::new();
    game_auto.start_monitor();

    let power_auto = power_automation::PowerAutomationService::new();
    power_auto.start_monitor();

    let fan_service = fan::FanService::new().await?;
    let sysmon_service = sysmon::SysMonInterface::new();
    let power_service = power::PowerService::new().await?;
    let rgb_service = rgb::RgbService::new().await?;
    let mux_service = mux::MuxService::new().await?;
    let platform_service = platform::PlatformService::new().await?;
    let undervolt_service = undervolt::UndervoltService::new().await?;
    let ryzen_service = ryzen::RyzenService::new().await?;

    macro_rules! with_services {
        ($builder:expr) => {
            $builder
                .name("org.hp.omen")?
                .serve_at("/org/hp/omen/Fan", fan_service.clone())?
                .serve_at("/org/hp/omen/SysMon", sysmon_service.clone())?
                .serve_at("/org/hp/omen/Power", power_service.clone())?
                .serve_at("/org/hp/omen/Rgb", rgb_service.clone())?
                .serve_at("/org/hp/omen/Mux", mux_service.clone())?
                .serve_at("/org/hp/omen/Platform", platform_service.clone())?
                .serve_at("/org/hp/omen/Undervolt", undervolt_service.clone())?
                .serve_at("/org/hp/omen/Ryzen", ryzen_service.clone())?
                .serve_at("/org/hp/omen/AppProfiles", game_auto.clone())?
        };
    }

    // At boot the system bus may not take the name on the first try: retry for ~5 s
    // instead of failing (from upstream v2.9.0).
    let mut sys_conn = None;
    let mut last_err = None;
    for attempt in 1..=10 {
        match with_services!(Builder::system()?).build().await {
            Ok(c) => {
                sys_conn = Some(c);
                break;
            }
            Err(e) => {
                if attempt < 10 {
                    log::warn!("System bus registration attempt {attempt}/10 failed ({e}); retrying in 500 ms");
                    tokio::time::sleep(tokio::time::Duration::from_millis(500)).await;
                }
                last_err = Some(e);
            }
        }
    }

    let _conn = match sys_conn {
        Some(c) => c,
        None => {
            let e = last_err.expect("the retry loop runs at least once");
            // Under systemd a session bus makes no sense: fail so the unit restarts us.
            let under_systemd = std::env::var_os("INVOCATION_ID").is_some();
            if !under_systemd && std::env::var_os("DBUS_SESSION_BUS_ADDRESS").is_some() {
                info!("System bus registration failed ({}), falling back to session bus...", e);
                with_services!(Builder::session()?).build().await?
            } else {
                return Err(e.into());
            }
        }
    };

    battery_limit::set_signal_conn(_conn.clone());

    // Start zero-overhead hotkey monitor
    hotkey_monitor::HotkeyMonitor::start(_conn.clone());

    info!("omen-space-daemon successfully registered all microservices & WMI diagnostic engines on D-Bus.");

    let iface_ref = _conn.object_server().interface::<_, sysmon::SysMonInterface>("/org/hp/omen/SysMon").await?;
    let signal_ctx = iface_ref.signal_context().clone();
    
    let fan_ref = _conn.object_server().interface::<_, fan::FanService>("/org/hp/omen/Fan").await?;
    fan_service.set_signal_ctx(fan_ref.signal_context().clone());
    tokio::spawn(async move {
        loop {
            tokio::time::sleep(tokio::time::Duration::from_secs(3)).await;
            // Nobody is showing live stats: don't read battery/drives/sensors for nothing.
            if !sysmon::telemetry_wanted() {
                continue;
            }
            let stats = tokio::task::spawn_blocking(sysmon::fetch_system_stats).await.unwrap_or_default();
            let json = serde_json::to_string(&stats).unwrap_or_else(|_| "{}".to_string());
            let _ = sysmon::SysMonInterface::telemetry_updated(&signal_ctx, &json).await;
        }
    });

    // Run until systemd stops us (SIGTERM) or Ctrl+C, then release host fan requests to the EC.
    let mut sigterm = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    tokio::select! {
        _ = sigterm.recv() => {}
        _ = tokio::signal::ctrl_c() => {}
    }
    info!("Shutdown signal received.");
    fan_service.release_ec_fan_level().await;
    // Leave the charger in the right state for power-off (hold only at the limit).
    let _ = tokio::task::spawn_blocking(battery_limit::on_shutdown).await;

    // Exit right away: returning would drop the runtime, which waits for blocking reads that
    // never finish (e.g. the uleds keyboard-backlight listener) until systemd kills us after
    // TimeoutStopSec, delaying every shutdown and restart.
    std::process::exit(0);
}

