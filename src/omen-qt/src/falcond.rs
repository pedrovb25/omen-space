//! falcond (Nobara's game-mode daemon) for the "Perfiles de juegos" page: its state from
//! /var/lib/falcond/status and its per-game profiles, as falcond-gui does. System profiles
//! are read-only; the user's live in profiles/user, writable by the `falcond` group, and
//! replace the system profile with the same executable. falcond reloads them by itself.

use serde_json::{json, Map, Value};
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

const STATUS: &str = "/var/lib/falcond/status";
const CONFIG: &str = "/etc/falcond/config.conf";
const SYSTEM_CONF: &str = "/usr/share/falcond/system.conf";
const PROFILES: &str = "/usr/share/falcond/profiles";
/// Exists with a process in it only while the service runs.
const CGROUP: &str = "/sys/fs/cgroup/system.slice/falcond.service/cgroup.procs";

const TEXT_KEYS: [&str; 3] = ["name", "start_script", "stop_script"];
const BOOL_KEYS: [&str; 4] = ["performance_mode", "idle_inhibit", "dmem_protect", "disable_split_lock"];
const WORD_KEYS: [&str; 3] = ["scx_sched", "scx_sched_props", "vcache_mode"];

/// `key = value` lines; quotes removed, true/false as booleans.
fn parse_conf(text: &str) -> Map<String, Value> {
    let mut out = Map::new();
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let Some((k, v)) = line.split_once('=') else { continue };
        let v = v.trim();
        let value = match v {
            "true" => json!(true),
            "false" => json!(false),
            _ => match v.strip_prefix('"').and_then(|r| r.rfind('"').map(|end| &r[..end])) {
                Some(inner) => json!(inner),
                None => json!(v),
            },
        };
        out.insert(k.trim().to_string(), value);
    }
    out
}

/// The parts of falcond's status file the page shows.
fn parse_status(text: &str) -> Value {
    let real = |s: &str| {
        let s = s.trim();
        (!s.is_empty() && s != "None" && s != "(None)").then(|| s.to_string())
    };
    let (mut active, mut queued, mut scheds, mut performance) = (None, Vec::new(), Vec::new(), false);
    let mut section = "";
    for line in text.lines() {
        if !line.starts_with(' ') {
            section = line.split(':').next().unwrap_or("").trim();
            if section == "ACTIVE_PROFILE" {
                active = line.split_once(':').and_then(|(_, v)| real(v));
            }
            continue;
        }
        let item = line.trim();
        match section {
            "QUEUED_PROFILES" => queued.extend(real(item.trim_start_matches("- "))),
            "AVAILABLE_SCX_SCHEDULERS" => {
                scheds.extend(real(item.trim_start_matches("- ")).map(|s| s.trim_start_matches("scx_").to_string()))
            }
            "CURRENT_STATUS" => {
                if let Some(v) = item.strip_prefix("Performance Mode:") {
                    performance = v.trim() == "Active";
                }
            }
            _ => {}
        }
    }
    json!({ "active": active, "queued": queued, "schedulers": scheds, "performance": performance })
}

fn profile_dir(config: &Map<String, Value>) -> PathBuf {
    match config.get("profile_mode").and_then(Value::as_str) {
        Some(mode @ ("handheld" | "htpc")) => Path::new(PROFILES).join(mode),
        _ => PathBuf::from(PROFILES),
    }
}

fn read_profiles(dir: &Path, user: bool) -> Vec<Map<String, Value>> {
    let Ok(entries) = fs::read_dir(dir) else { return Vec::new() };
    let mut list: Vec<Map<String, Value>> = entries
        .flatten()
        .filter_map(|e| {
            let file = e.file_name().to_string_lossy().strip_suffix(".conf")?.to_string();
            let mut p = parse_conf(&fs::read_to_string(e.path()).ok()?);
            p.get("name")?.as_str()?;
            p.insert("file".into(), json!(file));
            p.insert("user".into(), json!(user));
            Some(p)
        })
        .collect();
    list.sort_by_key(|p| p["file"].as_str().unwrap_or("").to_lowercase());
    list
}

/// User profiles hide the system profile with the same executable name.
fn merge_profiles(system: Vec<Map<String, Value>>, user: Vec<Map<String, Value>>) -> Vec<Map<String, Value>> {
    let mut out: Vec<Map<String, Value>> = user
        .into_iter()
        .map(|mut u| {
            let replaces = system.iter().any(|s| s["name"] == u["name"]);
            u.insert("replaces".into(), json!(replaces));
            u
        })
        .collect();
    let rest: Vec<_> = system.into_iter().filter(|s| !out.iter().any(|u| u["name"] == s["name"])).collect();
    out.extend(rest);
    out
}

fn writable(dir: &Path) -> bool {
    use std::os::unix::ffi::OsStrExt;
    let Ok(c) = std::ffi::CString::new(dir.as_os_str().as_bytes()) else { return false };
    // SAFETY: `c` is a valid NUL-terminated path for the whole call.
    unsafe { libc::access(c.as_ptr(), libc::W_OK) == 0 }
}

pub fn state() -> Value {
    let config = parse_conf(&fs::read_to_string(CONFIG).unwrap_or_default());
    let user_dir = Path::new(PROFILES).join("user");
    let running = fs::read_to_string(CGROUP).map(|t| !t.trim().is_empty()).unwrap_or(false);
    // The file can outlive the service: a stopped falcond has nothing active.
    let status = parse_status(&if running { fs::read_to_string(STATUS).unwrap_or_default() } else { String::new() });
    json!({
        "installed": Path::new("/usr/bin/falcond").exists(),
        "running": running,
        "writable": writable(&user_dir),
        "vcache": fs::read_dir("/sys/bus/platform/drivers/amd_x3d_vcache")
            .map(|d| d.flatten().any(|e| e.file_name().to_string_lossy().starts_with("AMDI"))).unwrap_or(false),
        "performanceEnabled": config.get("enable_performance_mode").and_then(Value::as_bool).unwrap_or(true),
        "status": status,
        "profiles": merge_profiles(read_profiles(&profile_dir(&config), false), read_profiles(&user_dir, true)),
    })
}

fn valid_file(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 100
        && !name.starts_with(['.', '-'])
        && name.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | '.'))
}

/// File name for a new profile, from the executable ("Forza Horizon.exe" -> "forza-horizon").
fn file_for(exe: &str) -> String {
    let stem = exe.to_lowercase();
    let stem = stem.strip_suffix(".exe").unwrap_or(&stem);
    let slug: String = stem.chars().map(|c| if c.is_ascii_alphanumeric() || c == '_' { c } else { '-' }).collect();
    slug.split('-').filter(|s| !s.is_empty()).collect::<Vec<_>>().join("-")
}

/// Writes the known keys of `profile`, after those in `old` that this page does not know.
fn render(profile: &Map<String, Value>, old: &str) -> Result<String, String> {
    let mut out = String::new();
    for key in TEXT_KEYS {
        let v = profile.get(key).and_then(Value::as_str).unwrap_or("").trim();
        if v.chars().any(|c| c == '"' || c == '\\' || c.is_control()) {
            return Err("chars".into());
        }
        if !v.is_empty() {
            out += &format!("{key} = \"{v}\"\n");
        } else if key == "name" {
            return Err("name".into());
        }
    }
    for key in BOOL_KEYS {
        out += &format!("{key} = {}\n", profile.get(key).and_then(Value::as_bool).unwrap_or(false));
    }
    for key in WORD_KEYS {
        let v = profile.get(key).and_then(Value::as_str).unwrap_or("");
        if !v.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
            return Err("chars".into());
        }
        if !v.is_empty() {
            out += &format!("{key} = {v}\n");
        }
    }
    for line in old.lines() {
        let key = line.split('=').next().unwrap_or("").trim();
        let known = TEXT_KEYS.contains(&key) || BOOL_KEYS.contains(&key) || WORD_KEYS.contains(&key);
        if line.contains('=') && !known {
            out += &format!("{}\n", line.trim());
        }
    }
    Ok(out)
}

fn save_in(user_dir: &Path, system_dir: &Path, profile: &Map<String, Value>) -> Result<(), String> {
    let exe = profile.get("name").and_then(Value::as_str).unwrap_or("").trim();
    let given = profile.get("file").and_then(Value::as_str).unwrap_or("");
    let creating = given.is_empty();
    let file = if creating { file_for(exe) } else { given.to_string() };
    if exe.is_empty() || !valid_file(&file) {
        return Err("name".into());
    }
    let clash = read_profiles(user_dir, true)
        .iter()
        .any(|p| p["file"].as_str() != Some(file.as_str()) && p["name"].as_str() == Some(exe));
    let path = user_dir.join(format!("{file}.conf"));
    if clash || (creating && path.exists()) {
        return Err("exists".into());
    }
    let old = fs::read_to_string(&path)
        .or_else(|_| fs::read_to_string(system_dir.join(format!("{file}.conf"))))
        .unwrap_or_default();
    let text = render(profile, &old)?;
    // Written aside and renamed, so falcond never reads half a file.
    let tmp = user_dir.join(format!(".{file}.{}.tmp", std::process::id()));
    let result = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&tmp)
        .and_then(|mut f| f.write_all(text.as_bytes()))
        .and_then(|_| fs::rename(&tmp, &path));
    result.map_err(|e| {
        let _ = fs::remove_file(&tmp);
        if e.kind() == std::io::ErrorKind::PermissionDenied { "permission".into() } else { e.to_string() }
    })
}

/// Creates (no "file") or replaces a user profile. Error: "name", "chars", "exists",
/// "permission" or the system's message.
pub fn save(profile: &Value) -> Result<(), String> {
    let config = parse_conf(&fs::read_to_string(CONFIG).unwrap_or_default());
    let profile = profile.as_object().ok_or("name")?;
    save_in(&Path::new(PROFILES).join("user"), &profile_dir(&config), profile)
}

/// Deletes a user profile; the system one with the same executable, if any, applies again.
pub fn delete(file: &str) -> Result<(), String> {
    if !valid_file(file) {
        return Err("name".into());
    }
    fs::remove_file(Path::new(PROFILES).join("user").join(format!("{file}.conf"))).map_err(|e| {
        if e.kind() == std::io::ErrorKind::PermissionDenied { "permission".into() } else { e.to_string() }
    })
}

/// Executable name of a game from its command line: Windows programs (Proton/Wine) and
/// anything installed under a Steam library.
fn game_exe(cmdline: &[u8], ignored: &str) -> Option<String> {
    let arg0 = String::from_utf8_lossy(cmdline.split(|&b| b == 0).next()?).into_owned();
    let exe = arg0.rsplit(['/', '\\']).next()?.trim().to_string();
    let windows = exe.to_lowercase().ends_with(".exe");
    let native = arg0.contains("/steamapps/common/")
        && !["/Proton", "/SteamLinuxRuntime", "/Steamworks"].iter().any(|d| arg0.contains(&format!("common{d}")));
    let skip = ignored.to_lowercase().contains(&format!("\"{}\"", exe.to_lowercase()));
    (!exe.is_empty() && (windows || native) && !skip).then_some(exe)
}

/// Games open right now, to pick the executable of a new profile.
pub fn running_games() -> Vec<String> {
    let ignored = fs::read_to_string(SYSTEM_CONF).unwrap_or_default();
    let Ok(entries) = fs::read_dir("/proc") else { return Vec::new() };
    let mut games: Vec<String> = entries
        .flatten()
        .filter(|e| e.file_name().to_string_lossy().bytes().all(|b| b.is_ascii_digit()))
        .filter_map(|e| game_exe(&fs::read(e.path().join("cmdline")).ok()?, &ignored))
        .collect();
    games.sort();
    games.dedup();
    games
}

#[cfg(test)]
mod tests {
    use super::*;

    fn obj(v: Value) -> Map<String, Value> {
        v.as_object().unwrap().clone()
    }

    #[test]
    fn reads_profiles_and_status() {
        let p = parse_conf("name = \"Hades2.exe\"\nscx_sched = none\nperformance_mode = true\nstop_script = \"notify-send 'fin = si'\"\n");
        assert_eq!(p["name"], "Hades2.exe");
        assert_eq!(p["performance_mode"], true);
        assert_eq!(p["scx_sched"], "none");
        assert_eq!(p["stop_script"], "notify-send 'fin = si'");

        let idle = parse_status("AVAILABLE_SCX_SCHEDULERS:\n  - scx_lavd\n\nACTIVE_PROFILE: None\n\nQUEUED_PROFILES:\n  (None)\n");
        assert_eq!(idle["active"], Value::Null);
        assert_eq!(idle["queued"], json!([]));
        assert_eq!(idle["schedulers"], json!(["lavd"]));
        let on = parse_status("ACTIVE_PROFILE: cs2\n\nQUEUED_PROFILES:\n  - Proton\n\nCURRENT_STATUS:\n  Performance Mode: Active\n");
        assert_eq!(on["active"], "cs2");
        assert_eq!(on["queued"], json!(["Proton"]));
        assert_eq!(on["performance"], true);
    }

    #[test]
    fn saves_overrides_and_rejects_bad_input() {
        let base = std::env::temp_dir().join(format!("omen-falcond-{}", std::process::id()));
        let (user, system) = (base.join("user"), base.join("system"));
        fs::create_dir_all(&user).unwrap();
        fs::create_dir_all(&system).unwrap();
        fs::write(system.join("cs2.conf"), "name = \"cs2\"\nperformance_mode = true\nfuture_key = 7\n").unwrap();

        // Editing a system profile writes the user's copy, keeping keys unknown to the page.
        save_in(&user, &system, &obj(json!({"file": "cs2", "name": "cs2", "performance_mode": false, "scx_sched": "none"}))).unwrap();
        let text = fs::read_to_string(user.join("cs2.conf")).unwrap();
        assert!(text.contains("performance_mode = false") && text.contains("future_key = 7"), "{text}");
        let merged = merge_profiles(read_profiles(&system, false), read_profiles(&user, true));
        assert_eq!(merged.len(), 1);
        assert_eq!((&merged[0]["user"], &merged[0]["replaces"]), (&json!(true), &json!(true)));

        save_in(&user, &system, &obj(json!({"name": "Forza Horizon 6.exe", "performance_mode": true}))).unwrap();
        assert!(user.join("forza-horizon-6.conf").exists());
        let again = save_in(&user, &system, &obj(json!({"name": "Forza Horizon 6.exe"})));
        assert_eq!(again, Err("exists".into()));
        for bad in [json!({"name": ""}), json!({"file": "../x", "name": "x"}), json!({"name": "a\"b"}),
                    json!({"name": "a", "scx_sched": "x\nname = y"})] {
            assert!(save_in(&user, &system, &obj(bad.clone())).is_err(), "{bad}");
        }
        assert_eq!(fs::read_dir(&user).unwrap().count(), 2);
        fs::remove_dir_all(&base).unwrap();
    }

    #[test]
    fn finds_game_executables() {
        let ignored = "system_processes = [\n  \"services.exe\",\n]";
        assert_eq!(game_exe(b"Z:\\games\\Hades2.exe\0-x\0", ignored), Some("Hades2.exe".into()));
        assert_eq!(game_exe(b"/home/p/steamapps/common/cs2/bin/cs2\0", ignored), Some("cs2".into()));
        assert_eq!(game_exe(b"C:\\windows\\system32\\services.exe\0", ignored), None);
        assert_eq!(game_exe(b"/home/p/steamapps/common/Proton 10/proton\0", ignored), None);
        assert_eq!(game_exe(b"/usr/bin/bash\0", ignored), None);
    }
}
