//! Session-bus name org.hp.OmenSpace, the same one the GTK window owns: only one window
//! runs at a time (a second launch brings the first to the front), and the tray icon's
//! toggle (org.gtk.Actions.Activate "close-window") keeps working.

use crate::backend::qobject::Backend;
use cxx_qt::CxxQtThread;
use std::collections::HashMap;
use std::sync::Mutex;
use std::time::Duration;
use zbus::zvariant::{OwnedValue, Value};
use zbus::Connection;

const NAME: &str = "org.hp.OmenSpace";
const PATH: &str = "/org/hp/OmenSpace";

static QT: Mutex<Option<CxxQtThread<Backend>>> = Mutex::new(None);

/// Called once the QML backend exists, so bus requests can reach the window.
pub fn set_qt(qt: CxxQtThread<Backend>) {
    *QT.lock().unwrap_or_else(|e| e.into_inner()) = Some(qt);
}

fn with_qt(f: impl FnOnce(core::pin::Pin<&mut Backend>) + Send + 'static) {
    if let Some(qt) = QT.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
        let _ = qt.queue(f);
    }
}

struct Actions;

#[zbus::interface(name = "org.gtk.Actions")]
impl Actions {
    async fn activate(&self, name: String, _params: Vec<OwnedValue>, _platform: HashMap<String, OwnedValue>) {
        if name == "close-window" {
            with_qt(|obj| obj.close_requested());
        }
    }
}

struct Application;

#[zbus::interface(name = "org.gtk.Application")]
impl Application {
    async fn activate(&self, _platform: HashMap<String, OwnedValue>) {
        with_qt(|obj| obj.raise_requested());
    }
}

async fn own_name() -> zbus::Result<Connection> {
    zbus::connection::Builder::session()?
        .name(NAME)?
        .serve_at(PATH, Actions)?
        .serve_at(PATH, Application)?
        .build()
        .await
}

/// Takes the name and serves it for the life of the process. Returns false when another
/// window already has it (that window has been asked to come to the front).
pub fn claim() -> bool {
    let (tx, rx) = std::sync::mpsc::channel();
    let spawned = std::thread::Builder::new().name("omen-session".into()).spawn(move || {
        let Ok(rt) = tokio::runtime::Builder::new_current_thread().enable_all().build() else {
            let _ = tx.send(true);
            return;
        };
        rt.block_on(async move {
            match own_name().await {
                Ok(conn) => {
                    let _ = tx.send(true);
                    std::future::pending::<()>().await;
                    drop(conn);
                }
                Err(_) => {
                    // Name taken: raise the running window. If that fails too (no session
                    // bus, odd owner), start anyway rather than show nothing.
                    let raised = match Connection::session().await {
                        Ok(c) => c
                            .call_method(Some(NAME), PATH, Some("org.gtk.Application"), "Activate",
                                         &(HashMap::<&str, Value>::new(),))
                            .await
                            .is_ok(),
                        Err(_) => false,
                    };
                    let _ = tx.send(!raised);
                }
            }
        });
    });
    if spawned.is_err() {
        return true;
    }
    rx.recv_timeout(Duration::from_secs(3)).unwrap_or(true)
}
