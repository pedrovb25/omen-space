//! System-bus worker: one thread with a small tokio runtime. Results and signals are queued
//! back to the Qt thread with `CxxQtThread::queue`.

use crate::backend::qobject::Backend;
use cxx_qt::CxxQtThread;
use cxx_qt_lib::QString;
use futures_util::StreamExt;
use serde_json::{json, Value as Json};
use std::collections::HashMap;
use std::time::Duration;
use tokio::sync::{mpsc::UnboundedReceiver, watch};
use zbus::zvariant::{OwnedValue, Structure, StructureBuilder, Value};
use zbus::{Connection, MatchRule, MessageStream};

const DAEMON: &str = "org.hp.omen";

pub enum Cmd {
    Call { id: i32, iface: String, method: String, args: String },
    Telemetry(bool),
}

type Qt = CxxQtThread<Backend>;

pub fn spawn_worker(qt: Qt, rx: UnboundedReceiver<Cmd>) {
    std::thread::Builder::new()
        .name("omen-dbus".into())
        .spawn(move || {
            let rt = tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
                .expect("tokio runtime");
            rt.block_on(worker(qt, rx));
        })
        .expect("dbus thread");
}

async fn worker(qt: Qt, mut rx: UnboundedReceiver<Cmd>) {
    let conn = loop {
        match Connection::system().await {
            Ok(c) => break c,
            Err(_) => tokio::time::sleep(Duration::from_secs(3)).await,
        }
    };

    tokio::spawn(watch_daemon_owner(conn.clone(), qt.clone()));
    tokio::spawn(forward_daemon_signals(conn.clone(), qt.clone()));
    for iface in ["net.hadess.PowerProfiles", "org.freedesktop.UPower.PowerProfiles"] {
        tokio::spawn(forward_power_profile(conn.clone(), qt.clone(), iface));
    }
    let (tele_tx, tele_rx) = watch::channel(false);
    tokio::spawn(keep_telemetry(conn.clone(), tele_rx));

    while let Some(cmd) = rx.recv().await {
        match cmd {
            Cmd::Call { id, iface, method, args } => {
                let (conn, qt) = (conn.clone(), qt.clone());
                tokio::spawn(async move {
                    let (ok, out) = match call(&conn, &iface, &method, &args).await {
                        Ok(v) => (true, v.to_string()),
                        Err(e) => (false, Json::String(e).to_string()),
                    };
                    let _ = qt.queue(move |obj| obj.reply(id, ok, QString::from(&out)));
                });
            }
            Cmd::Telemetry(wanted) => {
                tele_tx.send_replace(wanted);
            }
        }
    }
}

/// JSON [[type, value], ...] -> D-Bus call; reply body -> JSON array.
async fn call(conn: &Connection, iface: &str, method: &str, args: &str) -> Result<Json, String> {
    let path = format!("/org/hp/omen/{iface}");
    let interface = format!("org.hp.omen.{iface}");
    let parsed: Vec<(String, Json)> = serde_json::from_str(args).map_err(|e| e.to_string())?;

    let reply = if parsed.is_empty() {
        conn.call_method(Some(DAEMON), path.as_str(), Some(interface.as_str()), method, &())
            .await
    } else {
        let mut b = StructureBuilder::new();
        for (ty, v) in &parsed {
            b = match ty.as_str() {
                "s" => b.append_field(Value::from(v.as_str().unwrap_or_default().to_string())),
                "b" => b.append_field(Value::from(v.as_bool().unwrap_or(false))),
                "u" => b.append_field(Value::from(v.as_u64().unwrap_or(0) as u32)),
                "i" => b.append_field(Value::from(v.as_i64().unwrap_or(0) as i32)),
                "d" => b.append_field(Value::from(v.as_f64().unwrap_or(0.0))),
                other => return Err(format!("unknown argument type {other}")),
            };
        }
        let body = b.build();
        conn.call_method(Some(DAEMON), path.as_str(), Some(interface.as_str()), method, &body)
            .await
    }
    .map_err(|e| e.to_string())?;

    Ok(body_to_json(&reply))
}

fn body_to_json(msg: &zbus::Message) -> Json {
    let body = msg.body();
    match body.deserialize::<Structure>() {
        Ok(s) => Json::Array(s.fields().iter().map(value_to_json).collect()),
        Err(_) => json!([]),
    }
}

fn value_to_json(v: &Value) -> Json {
    match v {
        Value::Bool(b) => json!(b),
        Value::U8(n) => json!(n),
        Value::I16(n) => json!(n),
        Value::U16(n) => json!(n),
        Value::I32(n) => json!(n),
        Value::U32(n) => json!(n),
        Value::I64(n) => json!(n),
        Value::U64(n) => json!(n),
        Value::F64(n) => json!(n),
        Value::Str(s) => json!(s.as_str()),
        Value::ObjectPath(p) => json!(p.as_str()),
        Value::Signature(s) => json!(s.as_str()),
        Value::Value(inner) => value_to_json(inner),
        Value::Array(a) => Json::Array(a.inner().iter().map(value_to_json).collect()),
        Value::Structure(s) => Json::Array(s.fields().iter().map(value_to_json).collect()),
        Value::Dict(d) => {
            let mut m = serde_json::Map::new();
            for (k, v) in d.iter() {
                let key = match value_to_json(k) {
                    Json::String(s) => s,
                    other => other.to_string(),
                };
                m.insert(key, value_to_json(v));
            }
            Json::Object(m)
        }
        _ => Json::Null,
    }
}

/// daemonOnline follows the bus owner of org.hp.omen (NameOwnerChanged), no polling.
async fn watch_daemon_owner(conn: Connection, qt: Qt) {
    let set = |qt: &Qt, online: bool| {
        let _ = qt.queue(move |obj| obj.set_daemon_online(online));
    };
    loop {
        if let Ok(dbus) = zbus::fdo::DBusProxy::new(&conn).await {
            if let Ok(mut changes) = dbus.receive_name_owner_changed_with_args(&[(0, DAEMON)]).await {
                let name = zbus::names::WellKnownName::from_static_str_unchecked(DAEMON).into();
                if let Ok(has) = dbus.name_has_owner(name).await {
                    set(&qt, has);
                }
                while let Some(change) = changes.next().await {
                    if let Ok(args) = change.args() {
                        set(&qt, args.new_owner().is_some());
                    }
                }
            }
        }
        tokio::time::sleep(Duration::from_secs(3)).await;
    }
}

/// Every signal from the daemon, as (interface without "org.hp.omen.", member, JSON args).
async fn forward_daemon_signals(conn: Connection, qt: Qt) {
    loop {
        let rule = MatchRule::builder()
            .msg_type(zbus::message::Type::Signal)
            .sender(DAEMON)
            .map(|b| b.build());
        if let Ok(rule) = rule {
            if let Ok(mut stream) = MessageStream::for_match_rule(rule, &conn, None).await {
                while let Some(Ok(msg)) = stream.next().await {
                    let header = msg.header();
                    let iface = header
                        .interface()
                        .map(|i| i.as_str().trim_start_matches("org.hp.omen.").to_string())
                        .unwrap_or_default();
                    let member = header.member().map(|m| m.as_str().to_string()).unwrap_or_default();
                    let args = body_to_json(&msg).to_string();
                    let _ = qt.queue(move |obj| {
                        obj.daemon_signal(QString::from(&iface), QString::from(&member), QString::from(&args))
                    });
                }
            }
        }
        tokio::time::sleep(Duration::from_secs(3)).await;
    }
}

/// ActiveProfile changes from power-profiles-daemon (KDE's slider, the AC adapter, the daemon).
async fn forward_power_profile(conn: Connection, qt: Qt, iface: &'static str) {
    let rule = MatchRule::builder()
        .msg_type(zbus::message::Type::Signal)
        .interface("org.freedesktop.DBus.Properties")
        .and_then(|b| b.member("PropertiesChanged"))
        .and_then(|b| b.arg(0, iface))
        .map(|b| b.build());
    let Ok(rule) = rule else { return };
    let Ok(mut stream) = MessageStream::for_match_rule(rule, &conn, None).await else { return };
    while let Some(Ok(msg)) = stream.next().await {
        let Ok((_, changed, _)) =
            msg.body().deserialize::<(String, HashMap<String, OwnedValue>, Vec<String>)>()
        else {
            continue;
        };
        if let Some(Value::Str(profile)) = changed.get("ActiveProfile").map(|v| &**v) {
            let profile = profile.to_string();
            let _ = qt.queue(move |obj| obj.power_profile_changed(QString::from(&profile)));
        }
    }
}

/// While the window wants live stats, ask the daemon to keep sending them (every 4 s, as the
/// daemon expects); stop as soon as it is hidden.
async fn keep_telemetry(conn: Connection, mut wanted: watch::Receiver<bool>) {
    loop {
        if !*wanted.borrow_and_update() {
            if wanted.changed().await.is_err() {
                return;
            }
            continue;
        }
        let _ = conn
            .call_method(Some(DAEMON), "/org/hp/omen/SysMon", Some("org.hp.omen.SysMon"), "KeepTelemetry", &())
            .await;
        tokio::select! {
            _ = tokio::time::sleep(Duration::from_secs(4)) => {}
            r = wanted.changed() => { if r.is_err() { return; } }
        }
    }
}
