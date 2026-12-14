//! Battery charge limit shared by the device card (first page) and Settings.
//!
//! The daemon owns the limit (100 = no limit) and "charge to 100 % once". Both places show
//! the same state: a change in one is sent to the daemon and mirrored in the other through
//! the listeners below, and so is the daemon's BatteryLimitChanged signal (e.g. when the
//! full charge ends).

use crate::i18n;
use gtk::prelude::*;
use std::cell::{Cell, RefCell};

/// Choices offered: 50..=95 % in steps of 5. Off means 100 %.
pub const LIMITS: [u32; 10] = [50, 55, 60, 65, 70, 75, 80, 85, 90, 95];
/// Selected when the limit is turned on for the first time.
const DEFAULT_LIMIT: u32 = 80;
/// Same gap as the daemon's battery_limit::RESUME_GAP.
const RESUME_GAP: u32 = 25;

/// (limit, charge to 100 % once)
pub type State = (u32, bool);
type Listener = Box<dyn Fn(State) -> bool>;

thread_local! {
    static CURRENT: Cell<Option<State>> = const { Cell::new(None) };
    static UPDATING: Cell<bool> = const { Cell::new(false) };
    static LISTENERS: RefCell<Vec<Listener>> = RefCell::new(Vec::new());
    static WATCHING: Cell<bool> = const { Cell::new(false) };
}

/// True if the daemon can cap charging: kernel threshold or the hp-wmi WMI 0x2B attribute.
pub fn supported() -> bool {
    std::path::Path::new("/sys/devices/platform/hp-wmi/battery_charge_mode").exists()
        || std::fs::read_dir("/sys/class/power_supply")
            .map(|entries| {
                entries.flatten().any(|e| {
                    e.file_name().to_string_lossy().starts_with("BAT")
                        && e.path().join("charge_control_end_threshold").exists()
                })
            })
            .unwrap_or(false)
}

/// "Charge to 100 % once" only exists with the WMI limiter, not with kernel thresholds.
fn full_once_supported() -> bool {
    std::path::Path::new("/sys/devices/platform/hp-wmi/battery_charge_mode").exists()
}

/// Current state, read from the daemon once and then kept up to date by its signal.
pub fn current() -> State {
    if let Some(s) = CURRENT.get() {
        return s;
    }
    let s = crate::daemon_client::get_battery_limit_sync().unwrap_or((100, false));
    CURRENT.set(Some(s));
    watch_daemon();
    s
}

fn watch_daemon() {
    if WATCHING.replace(true) {
        return;
    }
    crate::daemon_client::subscribe_battery_limit(publish);
    // A restarted daemon forgets "charge to 100 % once": read the state again.
    crate::daemon_client::subscribe_daemon_status(|status| {
        if status == crate::daemon_client::DaemonStatus::Online && CURRENT.get().is_some() {
            if let Some(s) = crate::daemon_client::get_battery_limit_sync() {
                publish(s);
            }
        }
    });
}

/// Updates every widget with a new state (no D-Bus calls).
fn publish(s: State) {
    if CURRENT.get() == Some(s) {
        return;
    }
    CURRENT.set(Some(s));
    UPDATING.set(true);
    LISTENERS.with(|l| l.borrow_mut().retain(|f| f(s)));
    UPDATING.set(false);
}

/// Index in LIMITS for a limit (the default one when the limit is off).
pub fn index_of(limit: u32) -> u32 {
    let l = if limit >= 100 { DEFAULT_LIMIT } else { limit };
    LIMITS.iter().position(|&x| x >= l).unwrap_or(LIMITS.len() - 1) as u32
}

pub fn limit_at(index: u32) -> u32 {
    LIMITS.get(index as usize).copied().unwrap_or(DEFAULT_LIMIT)
}

pub fn options_model() -> gtk::StringList {
    let labels: Vec<String> = LIMITS.iter().map(|l| format!("{} %", l)).collect();
    let refs: Vec<&str> = labels.iter().map(|s| s.as_str()).collect();
    gtk::StringList::new(&refs)
}

/// True while listeners are being updated: widget handlers must not send anything then.
pub fn updating() -> bool {
    UPDATING.get()
}

/// New limit from a widget: send it to the daemon and update the other widgets.
pub fn set(limit: u32) {
    let (old, once) = current();
    if updating() || old == limit {
        return;
    }
    crate::daemon_client::set_battery_care_sync(limit);
    publish((limit, once && limit < 100));
}

fn set_full_once(enable: bool) {
    let (limit, once) = current();
    if updating() || once == enable {
        return;
    }
    crate::daemon_client::set_battery_full_charge_once_sync(enable);
    publish((limit, enable));
}

/// Called with every new state; return false once the widget is gone to be dropped.
pub fn subscribe(f: impl Fn(State) -> bool + 'static) {
    LISTENERS.with(|l| l.borrow_mut().push(Box::new(f)));
}

fn hint_text((limit, once): State) -> String {
    if limit >= 100 {
        i18n::t("battery_limit_off").to_string()
    } else if once {
        i18n::t("battery_full_once_active").to_string()
    } else {
        i18n::t("battery_limit_range")
            .replace("{l}", &limit.to_string())
            .replace("{r}", &limit.saturating_sub(RESUME_GAP).to_string())
    }
}

fn button_text(once: bool) -> &'static str {
    if once { i18n::t("battery_full_once_cancel") } else { i18n::t("battery_full_once") }
}

/// Compact box for the device card: title + switch, the limit and when it resumes, and
/// "charge to 100 % once". None if this laptop has no charge control.
pub fn build_card_box() -> Option<gtk::Box> {
    if !supported() {
        return None;
    }
    let state = current();
    let (limit, once) = state;

    let root = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(8)
        .css_classes(["battery-limit-box"])
        .halign(gtk::Align::End)
        .valign(gtk::Align::Center)
        .build();

    let header = gtk::Box::builder().spacing(12).build();
    header.append(
        &gtk::Label::builder()
            .label(i18n::t("battery_limit_title").to_uppercase())
            .css_classes(["spec-label"])
            .halign(gtk::Align::Start)
            .valign(gtk::Align::Center)
            .hexpand(true)
            .build(),
    );
    let switch = gtk::Switch::builder()
        .active(limit < 100)
        .valign(gtk::Align::Center)
        .build();
    header.append(&switch);
    root.append(&header);

    let row = gtk::Box::builder().spacing(10).build();
    let dropdown = gtk::DropDown::builder()
        .model(&options_model())
        .selected(index_of(limit))
        .sensitive(limit < 100 && !once)
        .valign(gtk::Align::Center)
        .build();
    row.append(&dropdown);
    let hint = gtk::Label::builder()
        .label(hint_text(state))
        .css_classes(["battery-limit-hint"])
        .halign(gtk::Align::Start)
        .valign(gtk::Align::Center)
        .build();
    row.append(&hint);
    root.append(&row);

    let full_btn = gtk::Button::builder()
        .label(button_text(once))
        .visible(full_once_supported() && limit < 100)
        .build();
    if once {
        full_btn.add_css_class("suggested-action");
    }
    root.append(&full_btn);

    // Shows a state in this box's widgets.
    let show = {
        let (switch, dropdown, hint, full_btn) =
            (switch.downgrade(), dropdown.downgrade(), hint.downgrade(), full_btn.downgrade());
        move |s: State| -> bool {
            let (Some(sw), Some(dd), Some(h), Some(b)) =
                (switch.upgrade(), dropdown.upgrade(), hint.upgrade(), full_btn.upgrade())
            else {
                return false;
            };
            let (limit, once) = s;
            sw.set_active(limit < 100);
            if limit < 100 {
                dd.set_selected(index_of(limit));
            }
            dd.set_sensitive(limit < 100 && !once);
            h.set_label(&hint_text(s));
            b.set_visible(full_once_supported() && limit < 100);
            b.set_label(button_text(once));
            if once { b.add_css_class("suggested-action") } else { b.remove_css_class("suggested-action") }
            true
        }
    };

    {
        let (sw, dd) = (switch.clone(), dropdown.clone());
        let apply = std::rc::Rc::new(move || {
            if updating() {
                return;
            }
            set(if sw.is_active() { limit_at(dd.selected()) } else { 100 });
        });
        let a = apply.clone();
        switch.connect_active_notify(move |_| a());
        dropdown.connect_selected_notify(move |_| apply());
    }
    full_btn.connect_clicked(|_| set_full_once(!current().1));

    subscribe(show);
    Some(root)
}
