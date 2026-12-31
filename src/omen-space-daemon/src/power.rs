#![allow(dead_code)]
#![allow(unused_imports)]
/// Power management service - matches Python power_service.py feature-for-feature.
///
/// D-Bus interface: com.yyl.hpmanager.power  (backward compat) +
///                  org.hp.omen.Power          (new canonical name)
///
/// Methods exposed:
///   SetPowerProfile(profile: s) -> resp: s
///   GetPowerProfile()           -> j: s  (JSON)
///   SetPowerLimits(enabled: b, pl1: i, pl2: i) -> resp: s
///   SetUndervolt(mv: i)         -> resp: s
///   SetTccOffset(val: i)        -> resp: s
///   SetAppProfilesEnabled(enabled: b) -> resp: s
///   SetAppProfiles(profiles_json: s)  -> resp: s
///   Ping()                      -> resp: s
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;
use tokio::sync::Mutex;
use zbus::interface;
use log::{info, warn};

// ── Sysfs helpers ──────────────────────────────────────────────────────────────

fn sysfs_exists(path: &str) -> bool {
    Path::new(path).exists()
}

async fn sysfs_write_async(path: &str, value: &str) -> bool {
    tokio::fs::write(path, value.as_bytes()).await.is_ok()
}

async fn sysfs_read_async(path: &str) -> Option<String> {
    tokio::fs::read_to_string(path).await.ok().map(|s| s.trim().to_string())
}

/// Serialises GPU TGP/PPAB writes, so a profile sync cannot cut short the cTGP re-arm.
static GPU_SYNC_LOCK: Mutex<()> = Mutex::const_new(());

/// How long cTGP stays off while it is re-armed on AC attach (upstream #486: a manual
/// 2-3 s toggle brought the NVIDIA limit back from ~30 W to the AC value).
const GPU_CTGP_REARM_DELAY: std::time::Duration = std::time::Duration::from_secs(2);

/// (cTGP, Dynamic Boost) wanted for a power profile.
fn gpu_power_targets(profile: &str) -> (bool, bool) {
    match profile {
        "performance" => (true, true),
        "balanced" => (false, true),
        _ => (false, false),
    }
}

/// Base directory of the hp-wmi GPU power attributes.
fn gpu_power_base() -> &'static str {
    if sysfs_exists("/sys/devices/platform/hp-wmi") {
        "/sys/devices/platform/hp-wmi"
    } else {
        "/sys/devices/platform/hp-omen"
    }
}

// ── ACPI health guard ──────────────────────────────────────────────────────────
/// Returns `true` if ACPI platform_profile sysfs responds within the timeout.
/// If ACPI is stuck (AE_AML_LOOP_TIMEOUT / AE_AML_BUFFER_LIMIT storm), the
/// read either hangs or returns an I/O error — in that case we must NOT send
/// further WMI commands or we make the freeze worse.
async fn acpi_is_healthy() -> bool {
    let paths = [
        "/sys/firmware/acpi/platform_profile",
        "/sys/devices/platform/hp-wmi/platform_profile",
        "/sys/devices/platform/hp-wmi/platform-profile",
    ];
    for p in paths {
        if !Path::new(p).exists() { continue; }
        // Wrap the read in a short timeout so a frozen ACPI doesn't block us.
        let result = tokio::time::timeout(
            tokio::time::Duration::from_millis(500),
            tokio::fs::read_to_string(p),
        ).await;
        return matches!(result, Ok(Ok(_)));
    }
    // No platform_profile node — not an ACPI-driven board, assume healthy.
    true
}

// ── Config persistence ────────────────────────────────────────────────────────

const CONFIG_PATH: &str = "/etc/omen-space/power.json";

#[derive(Serialize, Deserialize, Debug, Clone)]
struct PowerConfig {
    power_profile: String,
    app_profiles_enabled: bool,
    app_profiles: HashMap<String, serde_json::Value>,
    undervolt_mv: i32,
    tcc_offset: i32,
    pl1_w: u32,
    pl2_w: u32,
    pl_enabled: bool,
    gpu_w: u32,
}

impl Default for PowerConfig {
    fn default() -> Self {
        Self {
            power_profile: "balanced".to_string(),
            app_profiles_enabled: false,
            app_profiles: HashMap::new(),
            undervolt_mv: 0,
            tcc_offset: 0,
            pl1_w: 45,
            pl2_w: 80,
            pl_enabled: false,
            gpu_w: 0,
        }
    }
}

impl PowerConfig {
    fn load() -> Self {
        if let Ok(data) = std::fs::read_to_string(CONFIG_PATH) {
            serde_json::from_str(&data).unwrap_or_default()
        } else {
            Self::default()
        }
    }

    fn save(&self) {
        if let Some(dir) = Path::new(CONFIG_PATH).parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        if let Ok(json) = serde_json::to_string_pretty(self) {
            let _ = std::fs::write(CONFIG_PATH, json);
        }
    }
}

// ── Service state ─────────────────────────────────────────────────────────────

struct AppState {
    active_app: Option<String>,
    pre_app_state: Option<(String, String)>,
    /// Timestamp of last profile switch triggered by app-profile automation.
    /// Used to throttle rapid WMI commands that cause ACPI buffer overflows
    /// on Strix Point hardware (issue #282).
    last_profile_switch: Option<std::time::Instant>,
}

#[derive(Clone)]
pub struct PowerService {
    config: Arc<Mutex<PowerConfig>>,
    app_state: Arc<Mutex<AppState>>,
    boot_pl1_w: u32,
    boot_pl2_w: u32,
}

impl PowerService {
    async fn read_current_rapl_limits() -> (Option<u32>, Option<u32>) {
        let p1 = sysfs_read_async("/sys/class/powercap/intel-rapl/intel-rapl:0/constraint_0_power_limit_uw")
            .await
            .and_then(|v| v.parse::<u64>().ok())
            .map(|uw| (uw / 1_000_000) as u32)
            .filter(|&w| (5..=250).contains(&w));
        let p2 = sysfs_read_async("/sys/class/powercap/intel-rapl/intel-rapl:0/constraint_1_power_limit_uw")
            .await
            .and_then(|v| v.parse::<u64>().ok())
            .map(|uw| (uw / 1_000_000) as u32)
            .filter(|&w| (5..=250).contains(&w));
        (p1, p2)
    }

    /// AMD has no RAPL constraints to read back. The current STAPM/PPT limits are not read
    /// either: `ryzenadj -i` needs the PM table (ryzen_smu or relaxed /dev/mem, both missing
    /// on stock Fedora kernels) and polling it sends SMU commands concurrently with the
    /// kernel's own SMU users, which is unsafe.
    /// Parses amd-pmf's `current_power_limits` ("spl:65000 fppt:65000 sppt:60000 ...", mW)
    /// into whole watts (spl, sppt, fppt).
    fn parse_amd_pmf_limits(text: &str) -> Option<(u32, u32, u32)> {
        let get = |key: &str| -> Option<u32> {
            text.split_whitespace()
                .filter_map(|tok| tok.split_once(':'))
                .find(|(k, _)| *k == key)
                .and_then(|(_, v)| v.parse::<u32>().ok())
                .map(|mw| (mw + 500) / 1000)
                .filter(|w| (5..=250).contains(w))
        };
        Some((get("spl")?, get("sppt")?, get("fppt")?))
    }

    fn is_amd_cpu() -> bool {
        std::fs::read_to_string("/proc/cpuinfo")
            .map(|s| s.contains("AuthenticAMD"))
            .unwrap_or(false)
    }

    async fn load_or_capture_boot_rapl_baseline() -> (u32, u32) {
        const BASELINE_PATH: &str = "/run/omen-space/rapl_baseline.json";
        let boot_id = std::fs::read_to_string("/proc/sys/kernel/random/boot_id")
            .unwrap_or_default()
            .trim()
            .to_string();

        if !boot_id.is_empty() {
            if let Ok(raw) = std::fs::read_to_string(BASELINE_PATH) {
                if let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw) {
                    if val.get("boot_id").and_then(|v| v.as_str()) == Some(boot_id.as_str()) {
                        let p1 = val.get("boot_pl1_w").and_then(|v| v.as_u64()).map(|v| v as u32);
                        let p2 = val.get("boot_pl2_w").and_then(|v| v.as_u64()).map(|v| v as u32);
                        if let (Some(pl1), Some(pl2)) = (p1, p2) {
                            if (5..=250).contains(&pl1) && (5..=250).contains(&pl2) {
                                return (pl1, pl2.max(pl1));
                            }
                        }
                    }
                }
            }
        }

        let (hw_pl1, hw_pl2) = Self::read_current_rapl_limits().await;
        let boot_pl1_w = hw_pl1.unwrap_or(45);
        let boot_pl2_w = hw_pl2.unwrap_or(115).max(boot_pl1_w);

        if !boot_id.is_empty() {
            let _ = std::fs::create_dir_all("/run/omen-space");
            let payload = serde_json::json!({
                "boot_id": boot_id,
                "boot_pl1_w": boot_pl1_w,
                "boot_pl2_w": boot_pl2_w,
            });
            let _ = std::fs::write(BASELINE_PATH, payload.to_string());
        }

        (boot_pl1_w, boot_pl2_w)
    }

    pub async fn new() -> Result<Self, Box<dyn std::error::Error>> {
        let mut config = PowerConfig::load();
        // Detect real hardware profile on start
        config.power_profile = Self::detect_current_profile().await;

        // Capture firmware/boot RAPL PL1 & PL2 BEFORE applying any saved overrides (#311, #338)
        let (boot_pl1_w, boot_pl2_w) = Self::load_or_capture_boot_rapl_baseline().await;
        if !config.pl_enabled {
            config.pl1_w = boot_pl1_w;
            config.pl2_w = boot_pl2_w;
        }

        let app_state = Arc::new(Mutex::new(AppState {
            active_app: None,
            pre_app_state: None,
            last_profile_switch: None,
        }));

        let svc = Self {
            config: Arc::new(Mutex::new(config)),
            app_state: app_state.clone(),
            boot_pl1_w,
            boot_pl2_w,
        };

        // Re-apply saved limits on startup (mirrors Python _apply_power_tuning)
        svc.apply_startup_tuning().await;

        let config_clone = svc.config.clone();
        tokio::spawn(async move {
            Self::app_monitor_loop(config_clone, app_state).await;
        });

        let config_clone = svc.config.clone();
        tokio::spawn(async move {
            Self::follow_desktop_profile(config_clone).await;
        });

        let config_clone = svc.config.clone();
        tokio::spawn(async move {
            Self::follow_ac_attach(config_clone).await;
        });

        Ok(svc)
    }

    async fn apply_startup_tuning(&self) {
        let cfg = self.config.lock().await.clone();
        if cfg.pl_enabled {
            drop(cfg);
            // Apply power limits — re-read config inside helper
            let cfg2 = self.config.lock().await.clone();
            Self::apply_rapl_limits(cfg2.pl1_w, cfg2.pl2_w).await;
        }
    }

    // ── App Monitor Loop ───────────────────────────────────────────────────────
    
    async fn app_monitor_loop(config: Arc<Mutex<PowerConfig>>, app_state: Arc<Mutex<AppState>>) {
        let conn_res = zbus::Connection::system().await;
        if let Err(e) = &conn_res {
            warn!("app_monitor_loop failed to get zbus connection: {}", e);
        }
        let conn = conn_res.ok();

        loop {
            tokio::time::sleep(tokio::time::Duration::from_secs(3)).await;

            let (app_profiles_enabled, app_profiles, current_profile) = {
                let g = config.lock().await;
                (g.app_profiles_enabled, g.app_profiles.clone(), g.power_profile.clone())
            };

            let mut active_app = None;
            
            if app_profiles_enabled && !app_profiles.is_empty() {
                let profiles_map = app_profiles.clone();
                active_app = tokio::task::spawn_blocking(move || {
                    if let Ok(entries) = std::fs::read_dir("/proc") {
                        for entry in entries.filter_map(Result::ok) {
                            let name = entry.file_name().to_string_lossy().into_owned();
                            if !name.chars().all(|c| c.is_ascii_digit()) { continue; }
                            
                            if let Ok(env_data) = std::fs::read(entry.path().join("environ")) {
                                let mut has_steam = false;
                                let mut steam_id = String::new();
                                let mut has_lutris = false;
                                let mut lutris_id = String::new();
                                let mut has_flatpak = false;
                                let mut flatpak_id = String::new();

                                for item in env_data.split(|&b| b == 0) {
                                    let s = String::from_utf8_lossy(item);
                                    if s.starts_with("STEAM_COMPAT_APP_ID=") || s.starts_with("SteamAppId=") {
                                        has_steam = true;
                                        steam_id = s.split('=').nth(1).unwrap_or("").to_string();
                                    } else if s.starts_with("LUTRIS_GAME_UUID=") || s.starts_with("LUTRIS_GAME_SLUG=") {
                                        has_lutris = true;
                                        lutris_id = s.split('=').nth(1).unwrap_or("").to_string();
                                    } else if s.starts_with("FLATPAK_ID=") {
                                        has_flatpak = true;
                                        flatpak_id = s.split('=').nth(1).unwrap_or("").to_string();
                                    }
                                }
                                
                                let mut detected_id = None;
                                if has_steam && !steam_id.is_empty() {
                                    detected_id = Some(format!("steam_{}", steam_id));
                                } else if has_lutris && !lutris_id.is_empty() {
                                    detected_id = Some(format!("lutris_{}", lutris_id));
                                } else if has_flatpak && !flatpak_id.is_empty() {
                                    detected_id = Some(format!("flatpak_{}", flatpak_id));
                                }
                                
                                if let Some(id) = detected_id {
                                    if profiles_map.contains_key(&id) {
                                        return Some(id);
                                    }
                                }
                            }
                        }
                    }
                    None
                }).await.unwrap_or(None);
            }

            let mut st = app_state.lock().await;

            if !app_profiles_enabled || app_profiles.is_empty() {
                if st.active_app.is_some() {
                    Self::restore_pre_app_state(&mut st, &config, conn.as_ref()).await;
                }
                continue;
            }

            if let Some(app) = active_app {
                if st.active_app.as_deref() != Some(&app) {
                    info!("App Profiles: Detected game launch: {}", app);

                    // ── Throttle guard (fix #282) ─────────────────────────────
                    // Rapid WMI profile switches cause AE_AML_BUFFER_LIMIT storms
                    // on Strix Point / Hawk Point OMEN systems.  Enforce a 30 s
                    // cooldown between automation-triggered profile changes.
                    const PROFILE_SWITCH_COOLDOWN: std::time::Duration =
                        std::time::Duration::from_secs(30);
                    let cooldown_ok = st.last_profile_switch
                        .map(|t| t.elapsed() >= PROFILE_SWITCH_COOLDOWN)
                        .unwrap_or(true);

                    if !cooldown_ok {
                        warn!("App Profiles: profile switch throttled (cooldown active), skipping WMI call for '{}'", app);
                        // Still record active app so we don't loop.
                        st.active_app = Some(app.clone());
                    } else {
                    // ── ACPI health check (fix #282) ──────────────────────────
                    // Do NOT send WMI commands if ACPI is already in a broken
                    // state — this prevents cascading AE_AML_LOOP_TIMEOUT /
                    // amdgpu SMU freeze.
                    if !acpi_is_healthy().await {
                        warn!("App Profiles: ACPI platform_profile unresponsive — skipping WMI commands to avoid freeze (issue #282)");
                        st.active_app = Some(app.clone());
                    } else {

                    // Save pre-app state
                    if st.pre_app_state.is_none() {
                        let current_fan = if let Some(c) = conn.as_ref() {
                            if let Ok(reply) = c.call_method(Some("org.hp.omen"), "/org/hp/omen/Fan", Some("org.hp.omen.Fan"), "GetFanMode", &()).await {
                                let body: String = reply.body().deserialize().unwrap_or_else(|_| "auto".to_string());
                                body
                            } else { "auto".to_string() }
                        } else { "auto".to_string() };
                        st.pre_app_state = Some((current_profile, current_fan));
                    }

                    st.active_app = Some(app.clone());
                    st.last_profile_switch = Some(std::time::Instant::now());

                    // Apply app profile
                    if let Some(prof) = app_profiles.get(&app) {
                        let p_prof = prof["power_profile"].as_str().unwrap_or("performance");
                        let p_fan = prof["fan_mode"].as_str().unwrap_or("auto");

                        let mut cfg = config.lock().await;
                        cfg.power_profile = p_prof.to_string();
                        cfg.save();
                        drop(cfg);

                        Self::sync_omen_profile(p_prof).await;
                        Self::sync_gpu_power(p_prof).await;

                        if let Some(c) = conn.as_ref() {
                            let _ = c.call_method(Some("org.hp.omen"), "/org/hp/omen/Fan", Some("org.hp.omen.Fan"), "SetFanMode", &p_fan).await;
                        }
                    }

                    } // end acpi_is_healthy
                    } // end cooldown_ok
                }
            } else {
                if st.active_app.is_some() {
                    info!("App Profiles: Game closed. Restoring previous state.");
                    Self::restore_pre_app_state(&mut st, &config, conn.as_ref()).await;
                }
            }
        }
    }

    async fn restore_pre_app_state(st: &mut tokio::sync::MutexGuard<'_, AppState>, config: &Arc<Mutex<PowerConfig>>, conn: Option<&zbus::Connection>) {
        if let Some((p_prof, p_fan)) = st.pre_app_state.take() {
            let mut cfg = config.lock().await;
            cfg.power_profile = p_prof.clone();
            cfg.save();
            drop(cfg);
            
            Self::sync_omen_profile(&p_prof).await;
            Self::sync_gpu_power(&p_prof).await;
            
            if let Some(c) = conn {
                let _ = c.call_method(Some("org.hp.omen"), "/org/hp/omen/Fan", Some("org.hp.omen.Fan"), "SetFanMode", &p_fan).await;
            }
        }
        st.active_app = None;
    }

    // ── Profile detection ──────────────────────────────────────────────────────

    fn has_custom_power_manager() -> bool {
        std::path::Path::new("/usr/bin/tlp").exists() ||
        std::path::Path::new("/usr/sbin/tlp").exists() ||
        std::path::Path::new("/usr/bin/auto-cpufreq").exists()
    }

    // ── PPD two-way sync (fix #283) ────────────────────────────────────────────
    /// Notify power-profiles-daemon of the new profile so desktop environments
    /// (GNOME, KDE, Noctalia, etc.) that subscribe to PPD stay in sync.
    ///
    /// We try two paths in order:
    ///   1. `powerprofilesctl set <profile>` — standard CLI
    ///   2. D-Bus call to `net.hadess.PowerProfiles` — avoids PATH issues on
    ///      NixOS sandboxed systemd units where `powerprofilesctl` may not be
    ///      in PATH even if PPD is running.
    ///
    /// The whole call is wrapped in a 3 s timeout; if PPD is not installed or
    /// not responding the function returns silently so the rest of the profile
    /// switch is not blocked.
    async fn sync_ppd(profile: &str) {
        // Map omen-space profile names to the PPD profile IDs.
        let ppd_profile = match profile {
            "performance" => "performance",
            "power-saver" => "power-saver",
            _             => "balanced",
        };

        // 1. Try powerprofilesctl CLI (works on most distros).
        let cli_result = tokio::time::timeout(
            tokio::time::Duration::from_secs(3),
            tokio::process::Command::new("powerprofilesctl")
                .args(["set", ppd_profile])
                .output(),
        ).await;
        match cli_result {
            Ok(Ok(out)) if out.status.success() => {
                info!("[PPD sync] powerprofilesctl set '{}' OK", ppd_profile);
                return;
            }
            Ok(Ok(out)) => {
                warn!(
                    "[PPD sync] powerprofilesctl set '{}' failed (exit {}): {}",
                    ppd_profile,
                    out.status,
                    String::from_utf8_lossy(&out.stderr).trim()
                );
            }
            _ => {
                // Not installed or timed out — fall through to D-Bus path.
            }
        }

        // 2. Fallback: D-Bus call to net.hadess.PowerProfiles.
        // This works even when powerprofilesctl is not in PATH (NixOS, etc.)
        // as long as the PPD daemon is running.
        if let Ok(conn) = zbus::Connection::system().await {
            let result = tokio::time::timeout(
                tokio::time::Duration::from_secs(3),
                conn.call_method(
                    Some("net.hadess.PowerProfiles"),
                    "/net/hadess/PowerProfiles",
                    Some("org.freedesktop.DBus.Properties"),
                    "Set",
                    &(
                        "net.hadess.PowerProfiles",
                        "ActiveProfile",
                        zbus::zvariant::Value::from(ppd_profile),
                    ),
                ),
            ).await;
            match result {
                Ok(Ok(_)) => info!("[PPD sync] D-Bus ActiveProfile set to '{}' OK", ppd_profile),
                Ok(Err(e)) => warn!("[PPD sync] D-Bus call failed: {}", e),
                Err(_)     => warn!("[PPD sync] D-Bus call to net.hadess.PowerProfiles timed out"),
            }
        }
    }

    async fn detect_current_profile() -> String {
        // 1. Prefer direct kernel hardware state (platform_profile / thermal_profile)
        // so placeholder power-profiles-daemon states never mask the real OMEN mode (#293, #297).
        let platform_paths = [
            "/sys/firmware/acpi/platform_profile",
            "/sys/class/platform-profile/platform-profile-0/profile",
            "/sys/devices/platform/hp-wmi/platform_profile",
            "/sys/devices/platform/hp-wmi/platform-profile",
        ];
        for p in platform_paths {
            if let Some(raw) = sysfs_read_async(p).await {
                return Self::normalize_profile(&raw);
            }
        }
        // Fallback: thermal_profile (both naming styles)
        for p in [
            "/sys/devices/platform/hp-wmi/thermal_profile",
            "/sys/devices/platform/hp-wmi/thermal-profile",
            "/sys/devices/platform/hp-omen/thermal_profile",
            "/sys/devices/platform/hp-omen/thermal-profile",
        ] {
            if let Some(raw) = sysfs_read_async(p).await {
                if raw.trim() == "1" { return "performance".to_string(); }
                return "balanced".to_string();
            }
        }

        if !Self::has_custom_power_manager() {
            // 2. Try system76-power if installed
            if let Ok(out) = tokio::process::Command::new("system76-power").arg("profile").output().await {
                if out.status.success() {
                    let stdout = String::from_utf8_lossy(&out.stdout).trim().to_lowercase();
                    if stdout.contains("performance") { return "performance".to_string(); }
                    if stdout.contains("battery") { return "power-saver".to_string(); }
                    if stdout.contains("balanced") { return "balanced".to_string(); }
                }
            }

            // 3. Try powerprofilesctl if installed
            if let Ok(out) = tokio::process::Command::new("powerprofilesctl").arg("get").output().await {
                if out.status.success() {
                    let stdout = String::from_utf8_lossy(&out.stdout).trim().to_lowercase();
                    return Self::normalize_profile(&stdout);
                }
            }
        }

        "balanced".to_string()
    }

    async fn get_available_profiles() -> Vec<String> {
        // All known platform_profile paths — underscore and hyphen variants
        let paths = [
            "/sys/firmware/acpi/platform_profile",
            "/sys/devices/platform/hp-wmi/platform_profile",
            "/sys/devices/platform/hp-wmi/platform-profile",
        ];
        for p in paths {
            if !sysfs_exists(p) { continue; }
            // Try _choices suffix (underscore) then -choices (hyphen)
            for choices_suffix in ["_choices", "-choices"] {
                let choices_path = format!("{}{}", p, choices_suffix);
                if let Some(choices_raw) = sysfs_read_async(&choices_path).await {
                    let choices: Vec<String> = choices_raw
                        .split_whitespace()
                        .map(|s| s.trim_matches(|c| c == '[' || c == ']').to_lowercase())
                        .map(|s| Self::normalize_profile(&s))
                        .collect();
                    if !choices.is_empty() {
                        let mut unique = Vec::new();
                        for c in choices {
                            if !unique.contains(&c) {
                                unique.push(c);
                            }
                        }
                        return unique;
                    }
                }
            }
        }

        // Fallback to standard 3 profiles if WMI choices are missing
        vec!["power-saver".to_string(), "balanced".to_string(), "performance".to_string()]
    }

    fn normalize_profile(raw: &str) -> String {
        match raw.to_lowercase().as_str() {
            "performance" | "custom" => "performance".to_string(),
            "low-power" | "quiet" | "cool" | "power-saver" => "power-saver".to_string(),
            _ => "balanced".to_string(),
        }
    }

    // ── Desktop profile follow ─────────────────────────────────────────────────

    /// Follows power-profiles-daemon's ActiveProfile, which the desktop changes on its own
    /// (KDE's profile menu, or Eco/Balanced on AC unplug/plug), and applies it as if it had been
    /// picked in OMEN Space: saved profile and GPU TGP/PPAB. Sleeps on PropertiesChanged; only
    /// retries (every 30 s) while power-profiles-daemon is unreachable.
    async fn follow_desktop_profile(config: Arc<Mutex<PowerConfig>>) {
        use futures::StreamExt;
        let iface = "net.hadess.PowerProfiles";
        loop {
            if let Ok(conn) = zbus::Connection::system().await {
                let proxy = zbus::fdo::PropertiesProxy::builder(&conn)
                    .destination(iface)
                    .and_then(|b| b.path("/net/hadess/PowerProfiles"));
                if let Ok(proxy) = match proxy { Ok(b) => b.build().await, Err(e) => Err(e) } {
                    if let Ok(mut stream) = proxy.receive_properties_changed().await {
                        let name = zbus::names::InterfaceName::from_static_str_unchecked(iface);
                        if let Ok(v) = proxy.get(name, "ActiveProfile").await {
                            if let Ok(p) = <String>::try_from(v) {
                                Self::adopt_desktop_profile(&config, &p).await;
                            }
                        }
                        while let Some(signal) = stream.next().await {
                            let Ok(args) = signal.args() else { continue };
                            if args.interface_name() != iface {
                                continue;
                            }
                            if let Some(v) = args.changed_properties().get("ActiveProfile") {
                                if let Ok(p) = <&str>::try_from(v) {
                                    let p = p.to_string();
                                    Self::adopt_desktop_profile(&config, &p).await;
                                }
                            }
                        }
                    }
                }
            }
            tokio::time::sleep(tokio::time::Duration::from_secs(30)).await;
        }
    }

    async fn adopt_desktop_profile(config: &Arc<Mutex<PowerConfig>>, ppd_profile: &str) {
        let profile = Self::normalize_profile(ppd_profile);
        {
            let mut cfg = config.lock().await;
            if cfg.power_profile != profile {
                info!("Desktop switched power profile to '{}'", profile);
                cfg.power_profile = profile.clone();
                cfg.save();
            }
        }
        Self::sync_gpu_power(&profile).await;
    }

    // ── Profile application ────────────────────────────────────────────────────

    /// Writes platform_profile (checks _choices) + thermal_profile — mirrors
    /// Python PowerProfileController._sync_omen_profile().
    ///
    /// Fix #282: Guards all WMI/sysfs writes behind an ACPI health check with a
    /// 500 ms timeout.  If ACPI is unresponsive (e.g. AE_AML_BUFFER_LIMIT storm
    /// caused by the OMEN 17-db1xxx Strix Point BIOS), we abort immediately
    /// instead of flooding \_SB.WMID.WMBA with additional commands.
    async fn sync_omen_profile(profile: &str) -> bool {
        // ── ACPI health pre-check ────────────────────────────────────────────
        if !acpi_is_healthy().await {
            warn!(
                "sync_omen_profile('{}') aborted: ACPI platform_profile \
                 unresponsive (possible AE_AML_BUFFER_LIMIT / LOOP_TIMEOUT). \
                 Will NOT write to WMI to prevent system freeze. (fix #282)",
                profile
            );
            return false;
        }

        let mut ok = false;

        if !Self::has_custom_power_manager() {
            // 1. Try setting via system76-power if installed
            let s76_profile = match profile {
                "performance" => "performance",
                "power-saver" => "battery",
                _ => "balanced",
            };
            if let Ok(mut child) = tokio::process::Command::new("system76-power").args(["profile", s76_profile]).spawn() {
                if let Ok(status) = child.wait().await {
                    if status.success() {
                        info!("Set system76-power profile to '{}'", s76_profile);
                    }
                }
            }

            // 2. Notify power-profiles-daemon (fix #283 — two-way sync).
            // sync_ppd() tries powerprofilesctl CLI first, then falls back to
            // a direct D-Bus call so desktop status bars stay in sync even
            // when powerprofilesctl is not in PATH (e.g. NixOS sandboxed units).
            Self::sync_ppd(profile).await;
            ok = true; // PPD path never blocks success of the overall switch
        }

        // 3. Fallback/Explicit Override: ACPI platform_profile — underscore and hyphen variants
        let acpi_paths = [
            "/sys/firmware/acpi/platform_profile",
            "/sys/devices/platform/hp-wmi/platform_profile",
            "/sys/devices/platform/hp-wmi/platform-profile",
        ];
        for p in acpi_paths {
            if !sysfs_exists(p) { continue; }

            // Try _choices then -choices
            let mut choices_raw = String::new();
            for sfx in ["_choices", "-choices"] {
                let cp = format!("{}{}", p, sfx);
                if let Some(raw) = sysfs_read_async(&cp).await {
                    choices_raw = raw;
                    break;
                }
            }

            let choices: std::collections::HashSet<String> = if choices_raw.is_empty() {
                std::collections::HashSet::new()
            } else {
                choices_raw
                    .split_whitespace()
                    .map(|s| s.trim_matches(|c| c == '[' || c == ']').to_lowercase())
                    .collect()
            };

            let candidates: &[&str] = match profile.to_lowercase().as_str() {
                "performance" => &["performance"],
                "power-saver" => &["low-power", "quiet", "cool", "power-saver"],
                _             => &["balanced"],
            };

            let to_write = if choices.is_empty() {
                candidates[0]
            } else {
                candidates
                    .iter()
                    .find(|&&c| choices.contains(c))
                    .copied()
                    .unwrap_or_else(|| {
                        if choices.contains("balanced") { "balanced" } else { candidates[0] }
                    })
            };

            // Skip the write if the current value already matches — avoids
            // redundant ACPI traffic on Strix Point BIOS (fix #282).
            let current = sysfs_read_async(p).await;
            if current.as_deref() == Some(to_write) {
                info!("platform_profile='{}' already set via {} — skipping write", to_write, p);
                ok = true;
                continue;
            }

            if sysfs_write_async(p, to_write).await {
                info!("Set platform_profile='{}' via {}", to_write, p);
                ok = true;
            }
        }

        // thermal_profile / thermal-profile (both naming styles, both hp-wmi paths).
        // Also skip redundant writes (fix #282: each WMI write can trigger
        // \_SB.WMID.WMBA which overflows the Strix Point ACPI buffer).
        let thermal_val = if profile == "performance" { "1" } else { "0" };
        for p in [
            "/sys/devices/platform/hp-wmi/thermal_profile",
            "/sys/devices/platform/hp-wmi/thermal-profile",
            "/sys/devices/platform/hp-omen/thermal_profile",
            "/sys/devices/platform/hp-omen/thermal-profile",
        ] {
            if !sysfs_exists(p) { continue; }
            let current = sysfs_read_async(p).await;
            if current.as_deref() == Some(thermal_val) {
                info!("thermal_profile={} already set via {} — skipping write", thermal_val, p);
                ok = true;
                continue;
            }
            if sysfs_write_async(p, thermal_val).await {
                info!("Set thermal_profile={} via {}", thermal_val, p);
                ok = true;
            }
        }

        ok
    }

    /// Sync GPU TGP + PPAB — mirrors Python _sync_kernel_gpu_power().
    async fn sync_gpu_power(profile: &str) {
        Self::sync_gpu_power_in(Path::new(gpu_power_base()), profile, None).await;
    }

    /// `rearm_delay`: on AC attach, when cTGP is wanted and already reads on, turn it off
    /// for this long and on again so the NVIDIA driver re-reads its limit.
    async fn sync_gpu_power_in(base: &Path, profile: &str, rearm_delay: Option<std::time::Duration>) {
        let tgp = base.join("gpu_tgp");
        let ppab = base.join("gpu_ppab");
        if !tgp.exists() { return; }
        let (tgp, ppab) = (tgp.to_string_lossy().into_owned(), ppab.to_string_lossy().into_owned());
        let (want_ctgp, want_ppab) = gpu_power_targets(profile);
        let _guard = GPU_SYNC_LOCK.lock().await;
        if let (true, Some(delay)) = (want_ctgp, rearm_delay) {
            if sysfs_read_async(&tgp).await.as_deref() == Some("1") {
                // The firmware already reports cTGP on, but after a boot on battery or an AC
                // change NVIDIA can stay at its battery limit: writing 1 again changes nothing
                // it notices. Turning cTGP off and on again makes it re-read the limit.
                info!("Re-arming GPU cTGP so the NVIDIA driver picks up the AC limit");
                let _ = sysfs_write_async(&tgp, "0").await;
                tokio::time::sleep(delay).await;
            }
        }
        // Each write is a WMI call: skip values that are already set (this runs both when
        // OMEN Space and when the desktop changes the profile, often for the same switch).
        let vals = [(&tgp, if want_ctgp { "1" } else { "0" }), (&ppab, if want_ppab { "1" } else { "0" })];
        for (path, val) in vals {
            if sysfs_read_async(path).await.as_deref() != Some(val) {
                let _ = sysfs_write_async(path, val).await;
            }
        }
        info!("GPU TGP/PPAB synced for profile '{}'", profile);
    }

    /// Watches UPower's OnBattery and, when the charger is plugged in, re-arms cTGP if the
    /// active profile wants it (Rendimiento). Sleeps on PropertiesChanged; only retries
    /// (every 30 s) while UPower is unreachable.
    async fn follow_ac_attach(config: Arc<Mutex<PowerConfig>>) {
        use futures::StreamExt;
        let iface = "org.freedesktop.UPower";
        loop {
            if let Ok(conn) = zbus::Connection::system().await {
                let proxy = zbus::fdo::PropertiesProxy::builder(&conn)
                    .destination(iface)
                    .and_then(|b| b.path("/org/freedesktop/UPower"));
                if let Ok(proxy) = match proxy { Ok(b) => b.build().await, Err(e) => Err(e) } {
                    if let Ok(mut stream) = proxy.receive_properties_changed().await {
                        let name = zbus::names::InterfaceName::from_static_str_unchecked(iface);
                        let mut on_battery = proxy.get(name, "OnBattery").await.ok()
                            .and_then(|v| bool::try_from(v).ok());
                        while let Some(signal) = stream.next().await {
                            let Ok(args) = signal.args() else { continue };
                            if args.interface_name() != iface { continue; }
                            let Some(v) = args.changed_properties().get("OnBattery") else { continue };
                            let Ok(now) = <bool>::try_from(v) else { continue };
                            let attached = on_battery == Some(true) && !now;
                            on_battery = Some(now);
                            if attached {
                                // Let the desktop finish any profile switch it does on AC plug.
                                tokio::time::sleep(std::time::Duration::from_secs(3)).await;
                                let profile = config.lock().await.power_profile.clone();
                                Self::sync_gpu_power_in(Path::new(gpu_power_base()), &profile, Some(GPU_CTGP_REARM_DELAY)).await;
                            }
                        }
                    }
                }
            }
            tokio::time::sleep(tokio::time::Duration::from_secs(30)).await;
        }
    }

    // ── Intel RAPL power limits ────────────────────────────────────────────────

    async fn apply_rapl_limits(pl1: u32, pl2: u32) {
        let specs = crate::sysmon::get_hardware_specs();
        let is_amd = specs.cpu_spec.to_uppercase().contains("AMD");

        if is_amd {
            let mw1 = pl1 * 1000;
            let mw2 = pl2 * 1000;
            let _ = tokio::process::Command::new("ryzenadj")
                .arg(format!("--stapm-limit={}", mw1))
                .arg(format!("--slow-limit={}", mw1))
                .arg(format!("--fast-limit={}", mw2))
                .output()
                .await;
            info!("AMD RyzenAdj limits set: STAPM/Slow={}W Fast={}W", pl1, pl2);
        } else {
            let rapl1 = "/sys/class/powercap/intel-rapl/intel-rapl:0/constraint_0_power_limit_uw";
            let rapl2 = "/sys/class/powercap/intel-rapl/intel-rapl:0/constraint_1_power_limit_uw";
            if sysfs_exists(rapl1) {
                let _ = sysfs_write_async(rapl1, &(pl1 * 1_000_000).to_string()).await;
            }
            if sysfs_exists(rapl2) {
                let _ = sysfs_write_async(rapl2, &(pl2 * 1_000_000).to_string()).await;
            }
            info!("Intel RAPL limits set: PL1={}W PL2={}W", pl1, pl2);
        }
    }
}

// ── D-Bus interface ────────────────────────────────────────────────────────────

#[interface(name = "org.hp.omen.Power")]
impl PowerService {

    /// GetAmdPowerLimits — live STAPM / slow PPT / fast PPT limits in W, read from the kernel's
    /// amd-pmf driver (debugfs, root only). The driver asks the PMFW through its own locked
    /// mailbox, so this is safe, but it is a separate method so only the power page calls it
    /// (once, when it loads) instead of every GetPowerProfile poll. Returns "{}" if unreadable.
    async fn get_amd_power_limits(&self) -> String {
        if !Self::is_amd_cpu() {
            return "{}".to_string();
        }
        let text = tokio::fs::read_to_string("/sys/kernel/debug/amd_pmf/current_power_limits")
            .await
            .unwrap_or_default();
        match Self::parse_amd_pmf_limits(&text) {
            Some((spl, sppt, fppt)) => serde_json::json!({
                "spl_w": spl,
                "sppt_w": sppt,
                "fppt_w": fppt,
            })
            .to_string(),
            None => "{}".to_string(),
        }
    }

    /// GetPowerProfile — returns JSON matching Python GetPowerProfile().
    async fn get_power_profile(&self) -> String {
        let cfg = self.config.lock().await.clone();
        let mut active = Self::detect_current_profile().await;
        
        let available_profiles = Self::get_available_profiles().await;
        let has_hw_profile_node = [
            "/sys/firmware/acpi/platform_profile",
            "/sys/class/platform-profile/platform-profile-0/profile",
            "/sys/devices/platform/hp-wmi/platform_profile",
            "/sys/devices/platform/hp-wmi/platform-profile",
            "/sys/devices/platform/hp-wmi/thermal_profile",
            "/sys/devices/platform/hp-wmi/thermal-profile",
        ]
        .iter()
        .any(|p| sysfs_exists(p));
        
        // If hardware doesn't expose a sysfs profile readback node (e.g. #297 on 8786 when
        // stock hp-wmi is loaded) or doesn't support power-saver/performance natively in PPD,
        // report the user-selected profile so the UI doesn't bounce back to "Balanced" (#293, #297).
        if !has_hw_profile_node && !cfg.power_profile.is_empty() {
            active = Self::normalize_profile(&cfg.power_profile);
        } else if active == "balanced" {
            if cfg.power_profile == "power-saver" && !available_profiles.iter().any(|c| c == "power-saver" || c == "low-power" || c == "quiet" || c == "cool") {
                active = "power-saver".to_string();
            } else if cfg.power_profile == "performance" && !available_profiles.iter().any(|c| c == "performance") {
                active = "performance".to_string();
            }
        }

        let mut real_pl1 = cfg.pl1_w;
        let mut real_pl2 = cfg.pl2_w;
        if let Some(val) = sysfs_read_async("/sys/class/powercap/intel-rapl/intel-rapl:0/constraint_0_power_limit_uw").await {
            if let Ok(uw) = val.parse::<u32>() { real_pl1 = uw / 1_000_000; }
        }
        if let Some(val) = sysfs_read_async("/sys/class/powercap/intel-rapl/intel-rapl:0/constraint_1_power_limit_uw").await {
            if let Ok(uw) = val.parse::<u32>() { real_pl2 = uw / 1_000_000; }
        }
        // AMD: limits can't be read back (see is_amd_cpu), so boot values are unknown, not 45/115.
        let is_amd = Self::is_amd_cpu();
        let (boot_pl1, boot_pl2) = if is_amd {
            (None, None)
        } else {
            (Some(self.boot_pl1_w), Some(self.boot_pl2_w))
        };

        let json = serde_json::json!({
            "available": true,
            "active": active,
            "profiles": available_profiles,
            "app_profiles_enabled": cfg.app_profiles_enabled,
            "app_profiles": cfg.app_profiles,
            "active_app": null,
            "undervolt_mv": cfg.undervolt_mv,
            "tcc_offset": cfg.tcc_offset,
            "pl1_w": real_pl1,
            "pl2_w": real_pl2,
            "boot_pl1_w": boot_pl1,
            "boot_pl2_w": boot_pl2,
            "pl_enabled": cfg.pl_enabled,
            "is_amd": is_amd,
            "gpu_w": cfg.gpu_w,
        });
        json.to_string()
    }


    /// SetPowerProfile — mirrors Python SetPowerProfile().
    async fn set_power_profile(&self, profile: String) -> String {
        let normalized = Self::normalize_profile(&profile);
        let ok = Self::sync_omen_profile(&normalized).await;

        if ok {
            {
                let mut cfg = self.config.lock().await;
                cfg.power_profile = normalized.clone();
                cfg.save();
            }
            // Async GPU sync (non-blocking, like Python threads)
            let p = normalized.clone();
            let _cfg_clone = self.config.clone();
            tokio::spawn(async move {
                tokio::time::sleep(tokio::time::Duration::from_millis(500)).await;
                Self::sync_gpu_power(&p).await;
            });
            info!("Power profile set to '{}'", normalized);
            "OK".to_string()
        } else {
            let err_msg = format!(
                "Güç profili '{}' uygulanamadı. BIOS OMEN komut arayüzü erişilebilir değil veya donanım desteklemiyor.",
                profile
            );
            warn!("{}", err_msg);
            crate::notifier::DesktopNotifier::notify_error(
                "Güç Profili Değiştirilemedi",
                &err_msg,
            ).await;
            "FAIL".to_string()
        }
    }

    /// SetPowerLimits — mirrors Python SetPowerLimits(enabled, pl1, pl2).
    async fn set_power_limits(&self, enabled: bool, pl1: i32, pl2: i32) -> String {
        // Strict range validation (same as Python)
        if !(1..=200).contains(&pl1) {
            warn!("SetPowerLimits: pl1={} out of safe range [1, 200]", pl1);
            return "FAIL".to_string();
        }
        if !(1..=250).contains(&pl2) {
            warn!("SetPowerLimits: pl2={} out of safe range [1, 250]", pl2);
            return "FAIL".to_string();
        }
        let pl2 = pl2.max(pl1); // clamp: pl2 must >= pl1

        let target_pl1 = if enabled { pl1 as u32 } else { self.boot_pl1_w };
        let target_pl2 = if enabled { pl2 as u32 } else { self.boot_pl2_w };

        {
            let mut cfg = self.config.lock().await;
            cfg.pl_enabled = enabled;
            cfg.pl1_w = target_pl1;
            cfg.pl2_w = target_pl2;
            cfg.save();
        }

        if enabled || !Self::is_amd_cpu() {
            Self::apply_rapl_limits(target_pl1, target_pl2).await;
        } else {
            // AMD: re-writing a captured "boot" value would pin the limits again and override
            // the firmware/amd-pmf per-profile management; stop overriding instead. Limits set
            // earlier by ryzenadj last until the next boot or profile change.
            info!("SetPowerLimits: AMD custom limits disabled; firmware manages STAPM/PPT again after the next boot or profile change.");
        }

        info!(
            "SetPowerLimits: enabled={}, PL1={}W, PL2={}W",
            enabled, target_pl1, target_pl2
        );
        "OK".to_string()
    }

    /// SetUndervolt — mirrors Python SetUndervolt(mv).
    /// Saves to config; actual MSR write done by undervolt.rs.
    async fn set_undervolt(&self, mv: i32) -> String {
        let mv = mv.clamp(-250, 250);
        let mut cfg = self.config.lock().await;
        cfg.undervolt_mv = mv;
        cfg.save();
        info!("SetUndervolt: {}mV (saved; apply via undervolt service)", mv);
        "OK".to_string()
    }

    /// SetTccOffset — mirrors Python SetTccOffset(val).
    async fn set_tcc_offset(&self, val: i32) -> String {
        let val = val.clamp(0, 15);
        let mut cfg = self.config.lock().await;
        cfg.tcc_offset = val;
        cfg.save();
        info!("SetTccOffset: {} (saved)", val);
        "OK".to_string()
    }

    /// SetAppProfilesEnabled — mirrors Python SetAppProfilesEnabled(enabled).
    async fn set_app_profiles_enabled(&self, enabled: bool) -> String {
        let mut cfg = self.config.lock().await;
        cfg.app_profiles_enabled = enabled;
        cfg.save();
        info!("SetAppProfilesEnabled: {}", enabled);
        "OK".to_string()
    }

    /// SetAppProfiles — mirrors Python SetAppProfiles(profiles_json).
    async fn set_app_profiles(&self, profiles_json: String) -> String {
        match serde_json::from_str::<HashMap<String, serde_json::Value>>(&profiles_json) {
            Ok(data) => {
                let mut cfg = self.config.lock().await;
                cfg.app_profiles = data;
                cfg.save();
                info!("SetAppProfiles: updated {} entries", cfg.app_profiles.len());
                "OK".to_string()
            }
            Err(e) => {
                warn!("SetAppProfiles: JSON parse error: {}", e);
                "FAIL".to_string()
            }
        }
    }

    async fn ping(&self) -> String {
        "OK".to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_amd_pmf_limits() {
        let text = "spl:65000 fppt:65000 sppt:60000 sppt_apu_only:54000 stt_min:45000 stt[APU]:0 stt[HS2]: 0\n";
        assert_eq!(PowerService::parse_amd_pmf_limits(text), Some((65, 60, 65)));
        assert_eq!(PowerService::parse_amd_pmf_limits(""), None);
        assert_eq!(PowerService::parse_amd_pmf_limits("spl:0 fppt:0 sppt:0"), None);
    }
}

#[cfg(test)]
mod gpu_power_sync_tests {
    use super::*;
    use std::path::PathBuf;

    fn fake_hp_wmi(tag: &str, tgp: &str, ppab: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("omen-gpu-sync-{}-{}", tag, std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("gpu_tgp"), tgp).unwrap();
        std::fs::write(dir.join("gpu_ppab"), ppab).unwrap();
        dir
    }

    fn read(dir: &Path, name: &str) -> String {
        std::fs::read_to_string(dir.join(name)).unwrap()
    }

    #[test]
    fn targets_per_profile() {
        assert_eq!(gpu_power_targets("performance"), (true, true));
        assert_eq!(gpu_power_targets("balanced"), (false, true));
        assert_eq!(gpu_power_targets("power-saver"), (false, false));
    }

    #[tokio::test]
    async fn rearm_ends_with_ctgp_on() {
        let dir = fake_hp_wmi("rearm", "1\n", "1\n");
        PowerService::sync_gpu_power_in(&dir, "performance", Some(std::time::Duration::ZERO)).await;
        assert_eq!(read(&dir, "gpu_tgp"), "1");
        assert_eq!(read(&dir, "gpu_ppab"), "1\n");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn balanced_turns_ctgp_off_and_keeps_boost() {
        let dir = fake_hp_wmi("balanced", "1\n", "0\n");
        PowerService::sync_gpu_power_in(&dir, "balanced", Some(std::time::Duration::ZERO)).await;
        assert_eq!(read(&dir, "gpu_tgp"), "0");
        assert_eq!(read(&dir, "gpu_ppab"), "1");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn missing_attributes_are_left_alone() {
        let dir = std::env::temp_dir().join(format!("omen-gpu-sync-none-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        PowerService::sync_gpu_power_in(&dir, "performance", Some(std::time::Duration::ZERO)).await;
        assert!(!dir.join("gpu_tgp").exists());
        let _ = std::fs::remove_dir_all(&dir);
    }
}
