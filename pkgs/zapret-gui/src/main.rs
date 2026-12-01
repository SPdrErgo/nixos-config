use gtk::prelude::*;
use gtk4 as gtk;
use std::cell::RefCell;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::rc::Rc;

const APP_ID: &str = "io.github.spdr.ZapretControl";

const CSS: &str = r#"
window { background-color: #1b1e23; color: #e3e6ea; }
headerbar { background: #23272d; border-bottom: 1px solid #383d45; }
notebook > header { background: #23272d; }
notebook > header > tabs > tab { padding: 8px 18px; color: #b8bec7; }
notebook > header > tabs > tab:checked { background: #343941; color: #f0f2f5; }
.title { font-size: 18px; font-weight: 800; color: #f0f2f5; }
.subtitle { color: #a4abb4; font-size: 12px; }
.status-pill { padding: 4px 12px; border-radius: 999px; font-weight: 700; font-size: 12px; }
.status-active { background: #343b45; color: #e4e9ef; }
.status-inactive { background: #2a2e34; color: #a6adb7; }
.status-unknown { background: #2d3239; color: #c3c9d1; }
.card { background: #24282e; border: 1px solid #363b43; border-radius: 14px; padding: 14px; }
.card-title { font-weight: 700; font-size: 14px; color: #e7eaee; }
.hint { color: #9da4ae; font-size: 12px; }
button.start { background: #424a55; color: #f2f4f7; font-weight: 700; }
button.stop { background: #4a3f42; color: #f2edec; font-weight: 700; }
button.restart { background: #363c44; color: #e9edf1; font-weight: 700; }
button.warp-connect { background: #3f4a59; color: #f0f3f7; font-weight: 700; }
button.warp-disconnect { background: #4a3d38; color: #f1eae7; font-weight: 700; }
textview.log { background: #181b1f; color: #c7ccd4; font-family: monospace; font-size: 12px; }
list.warp-list row { padding: 7px 4px; }
list.warp-list row:selected { background: #3a414b; color: #f0f2f5; }
"#;

#[derive(Clone)]
struct WarpConfig {
    path: PathBuf,
    file_name: String,
    endpoint: String,
    address: String,
    dns: String,
    allowed: String,
    private_key: String,
    public_key: String,
    preshared_key: String,
    mtu: String,
    keepalive: String,
    awg: Vec<(String, String)>,
}

#[derive(Clone)]
struct Strategy {
    name: String,
    category: String,
    args: String,
}

fn pick(candidates: &[&str], fallback: &str) -> String {
    candidates
        .iter()
        .find(|path| Path::new(path).exists())
        .map(|path| (*path).to_string())
        .unwrap_or_else(|| fallback.to_string())
}

fn systemctl() -> String {
    pick(
        &["/run/current-system/sw/bin/systemctl", "/usr/bin/systemctl"],
        "systemctl",
    )
}

fn journalctl() -> String {
    pick(
        &["/run/current-system/sw/bin/journalctl", "/usr/bin/journalctl"],
        "journalctl",
    )
}

fn pkexec() -> String {
    pick(
        &["/run/wrappers/bin/pkexec", "/run/current-system/sw/bin/pkexec"],
        "pkexec",
    )
}

fn awg_quick() -> String {
    pick(
        &["/run/current-system/sw/bin/awg-quick", "/usr/bin/awg-quick"],
        "awg-quick",
    )
}

fn ip() -> String {
    pick(&["/run/current-system/sw/bin/ip", "/usr/bin/ip"], "ip")
}

fn nfqws() -> String {
    pick(&["/run/current-system/sw/bin/nfqws", "/usr/bin/nfqws"], "nfqws")
}

fn systemd_run() -> String {
    pick(
        &["/run/current-system/sw/bin/systemd-run", "/usr/bin/systemd-run"],
        "systemd-run",
    )
}

fn curl() -> String {
    pick(&["/run/current-system/sw/bin/curl", "/usr/bin/curl"], "curl")
}

fn tar() -> String {
    pick(&["/run/current-system/sw/bin/tar", "/usr/bin/tar"], "tar")
}

fn strategies_dir() -> PathBuf {
    let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
    PathBuf::from(home)
        .join(".local")
        .join("share")
        .join("zapret-control")
        .join("strategies")
}

fn run(program: &str, args: &[&str]) -> (bool, String) {
    match Command::new(program).args(args).output() {
        Ok(output) => {
            let mut text = String::from_utf8_lossy(&output.stdout).to_string();
            let stderr = String::from_utf8_lossy(&output.stderr);
            if !stderr.trim().is_empty() {
                if !text.trim().is_empty() {
                    text.push('\n');
                }
                text.push_str(&stderr);
            }
            (output.status.success(), text.trim_end().to_string())
        }
        Err(error) => (false, format!("{program}: {error}")),
    }
}

fn shell_quote(value: &str) -> String {
    format!("'{}'", value.replace('\'', "'\\''"))
}

fn set_status(label: &gtk::Label, text: &str, class: &str) {
    label.set_text(text);
    for current in ["status-active", "status-inactive", "status-unknown"] {
        label.remove_css_class(current);
    }
    label.add_css_class(class);
    label.set_tooltip_text(Some(text));
}

fn refresh(
    status: &gtk::Label,
    start: &gtk::Button,
    stop: &gtk::Button,
    restart: &gtk::Button,
    log: &gtk::TextView,
) {
    let (_, state_text) = run(&systemctl(), &["is-active", "zapret"]);
    let state = if state_text.trim().is_empty() {
        "unknown"
    } else {
        state_text.trim()
    };

    let (status_text, status_class) = match state {
        "active" => ("● работает", "status-active"),
        "inactive" => ("● остановлен", "status-inactive"),
        "failed" => ("● ошибка", "status-inactive"),
        "activating" => ("● запускается", "status-unknown"),
        _ => ("● неизвестно", "status-unknown"),
    };

    set_status(status, status_text, status_class);

    let is_active = state == "active";
    let is_starting = state == "activating";
    start.set_sensitive(!is_active && !is_starting);
    stop.set_sensitive(is_active || is_starting);
    restart.set_sensitive(true);

    let (ok, log_text) = run(
        &journalctl(),
        &["-u", "zapret", "-n", "100", "--no-pager", "-o", "short-iso"],
    );
    let text = if ok {
        log_text
    } else {
        format!("journalctl: {log_text}")
    };
    let buffer = log.buffer();
    let current = buffer
        .text(&buffer.start_iter(), &buffer.end_iter(), false)
        .to_string();
    if current != text {
        buffer.set_text(&text);
    }
}

fn run_action(
    action: &str,
    status: &gtk::Label,
    start: &gtk::Button,
    stop: &gtk::Button,
    restart: &gtk::Button,
    log: &gtk::TextView,
) {
    let systemctl = systemctl();
    let pkexec = pkexec();
    let args = [systemctl.as_str(), action, "zapret"];
    let result = if Path::new(&pkexec).exists() {
        if action == "start" || action == "restart" {
            let script = format!(
                "export PATH=/run/current-system/sw/bin:/run/wrappers/bin:/usr/bin:/bin; systemctl stop zapret-strategy >/dev/null 2>&1 || true; {} {} zapret",
                shell_quote(&systemctl),
                action
            );
            run(&pkexec, &["/bin/sh", "-c", script.as_str()])
        } else {
            run(&pkexec, &args)
        }
    } else {
        run(&systemctl, &[action, "zapret"])
    };

    refresh(status, start, stop, restart, log);

    if !result.0 {
        let buffer = log.buffer();
        let current = buffer
            .text(&buffer.start_iter(), &buffer.end_iter(), false)
            .to_string();
        buffer.set_text(&format!(
            "{current}\n\nНе удалось выполнить '{action}':\n{}",
            result.1
        ));
    }
}

fn attach_action(
    button: &gtk::Button,
    action: &'static str,
    status: &gtk::Label,
    start: &gtk::Button,
    stop: &gtk::Button,
    restart: &gtk::Button,
    log: &gtk::TextView,
) {
    let status = status.clone();
    let start = start.clone();
    let stop = stop.clone();
    let restart = restart.clone();
    let log = log.clone();
    button.connect_clicked(move |_| {
        run_action(action, &status, &start, &stop, &restart, &log);
    });
}

fn is_awg_key(key: &str) -> bool {
    matches!(
        key,
        "s1" | "s2" | "s3" | "s4" | "jc" | "jmin" | "jmax" | "h1" | "h2" | "h3" | "h4"
            | "i1" | "i2" | "i3" | "i4" | "i5"
    )
}

fn parse_warp_config(path: &Path) -> Result<WarpConfig, String> {
    let text = fs::read_to_string(path).map_err(|error| error.to_string())?;
    let mut section = String::new();
    let mut address = String::new();
    let mut dns = String::new();
    let mut endpoint = String::new();
    let mut allowed = String::new();
    let mut private_key = String::new();
    let mut public_key = String::new();
    let mut preshared_key = String::new();
    let mut mtu = String::new();
    let mut keepalive = String::new();
    let mut awg = Vec::new();

    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') || line.starts_with(';') {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') {
            section = line[1..line.len() - 1].trim().to_lowercase();
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        let original_key = key.trim().to_string();
        let key = original_key.to_lowercase();
        let value = value.trim().to_string();
        match (section.as_str(), key.as_str()) {
            ("interface", "address") => address = value,
            ("interface", "dns") => dns = value,
            ("interface", "privatekey") => private_key = value,
            ("interface", "mtu") => mtu = value,
            ("peer", "endpoint") => endpoint = value,
            ("peer", "allowedips") => allowed = value,
            ("peer", "publickey") => public_key = value,
            ("peer", "presharedkey") => preshared_key = value,
            ("peer", "persistentkeepalive") => keepalive = value,
            ("interface", k) if is_awg_key(k) => awg.push((original_key, value)),
            _ => {}
        }
    }

    if private_key.is_empty() || public_key.is_empty() || endpoint.is_empty() {
        return Err(format!(
            "{}: нет PrivateKey/PublicKey/Endpoint",
            path.display()
        ));
    }

    Ok(WarpConfig {
        path: path.to_path_buf(),
        file_name: path
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .to_string(),
        endpoint,
        address,
        dns,
        allowed,
        private_key,
        public_key,
        preshared_key,
        mtu,
        keepalive,
        awg,
    })
}

fn scan_warp(dir: &Path) -> Result<Vec<WarpConfig>, String> {
    let mut configs = Vec::new();
    for entry in fs::read_dir(dir).map_err(|error| format!("{}: {error}", dir.display()))? {
        let Ok(entry) = entry else { continue };
        let path = entry.path();
        let extension = path
            .extension()
            .and_then(|value| value.to_str())
            .unwrap_or_default()
            .to_lowercase();
        if extension != "conf" && extension != "wg" {
            continue;
        }
        if let Ok(config) = parse_warp_config(&path) {
            configs.push(config);
        }
    }
    configs.sort_by(|left, right| left.file_name.cmp(&right.file_name));
    if configs.is_empty() {
        return Err("В папке нет валидных .conf".to_string());
    }
    Ok(configs)
}

fn warp_details(config: &WarpConfig) -> String {
    format!(
        "Файл: {}\nEndpoint: {}\nAddress: {}\nDNS: {}\nAllowedIPs: {}",
        config.file_name,
        config.endpoint,
        if config.address.is_empty() {
            "—"
        } else {
            &config.address
        },
        if config.dns.is_empty() {
            "—"
        } else {
            &config.dns
        },
        if config.allowed.is_empty() {
            "—"
        } else {
            &config.allowed
        }
    )
}

fn warp_cache_path() -> PathBuf {
    let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
    PathBuf::from(home)
        .join(".cache")
        .join("zapret-control")
        .join("zapret-warp.conf")
}

fn warp_active() -> bool {
    run(&ip(), &["link", "show", "zapret-warp"]).0
}

fn refresh_warp_status(status: &gtk::Label, connect: &gtk::Button, disconnect: &gtk::Button) {
    let active = warp_active();
    set_status(
        status,
        if active {
            "● WARP подключён"
        } else {
            "● WARP отключён"
        },
        if active {
            "status-active"
        } else {
            "status-inactive"
        },
    );
    connect.set_sensitive(!active);
    disconnect.set_sensitive(active);
}

fn warp_config_text(config: &WarpConfig) -> String {
    let mut text = String::from("[Interface]\n");
    text.push_str(&format!("PrivateKey = {}\n", config.private_key));
    if !config.address.is_empty() {
        text.push_str(&format!("Address = {}\n", config.address));
    }
    if !config.dns.is_empty() {
        text.push_str(&format!("DNS = {}\n", config.dns));
    }
    if !config.mtu.is_empty() {
        text.push_str(&format!("MTU = {}\n", config.mtu));
    }
    for (key, value) in &config.awg {
        text.push_str(&format!("{key} = {value}\n"));
    }
    text.push_str("\n[Peer]\n");
    text.push_str(&format!("PublicKey = {}\n", config.public_key));
    if !config.preshared_key.is_empty() {
        text.push_str(&format!("PresharedKey = {}\n", config.preshared_key));
    }
    if !config.allowed.is_empty() {
        text.push_str(&format!("AllowedIPs = {}\n", config.allowed));
    }
    text.push_str(&format!("Endpoint = {}\n", config.endpoint));
    if !config.keepalive.is_empty() {
        text.push_str(&format!("PersistentKeepalive = {}\n", config.keepalive));
    }
    text
}

fn connect_warp(config: &WarpConfig, status: &gtk::Label) {
    let cache = warp_cache_path();
    if let Some(parent) = cache.parent() {
        if let Err(error) = fs::create_dir_all(parent) {
            set_status(
                status,
                &format!("● ошибка: {error}"),
                "status-inactive",
            );
            return;
        }
    }
    if let Err(error) = fs::write(&cache, warp_config_text(config)) {
        set_status(
            status,
            &format!("● ошибка: {error}"),
            "status-inactive",
        );
        return;
    }

    let cache = cache.to_string_lossy().to_string();
    let wg = awg_quick();
    let script = format!(
        "export PATH=/run/wrappers/bin:/run/current-system/sw/bin:/usr/bin:/bin; {} down {} >/dev/null 2>&1 || true; {} up {}",
        shell_quote(&wg),
        shell_quote(&cache),
        shell_quote(&wg),
        shell_quote(&cache)
    );
    let result = run(&pkexec(), &["/bin/sh", "-c", script.as_str()]);
    if result.0 {
        set_status(status, "● WARP подключается", "status-unknown");
    } else {
        set_status(
            status,
            &format!("● ошибка: {}", result.1),
            "status-inactive",
        );
    }
}

fn disconnect_warp(status: &gtk::Label) {
    let cache = warp_cache_path().to_string_lossy().to_string();
    let script = format!(
        "export PATH=/run/wrappers/bin:/run/current-system/sw/bin:/usr/bin:/bin; {} down {} >/dev/null 2>&1 || true",
        shell_quote(&awg_quick()),
        shell_quote(&cache)
    );
    let result = run(&pkexec(), &["/bin/sh", "-c", script.as_str()]);
    if result.0 {
        set_status(status, "● WARP отключён", "status-inactive");
    } else {
        set_status(
            status,
            &format!("● ошибка: {}", result.1),
            "status-inactive",
        );
    }
}

fn scan_into(
    entry: &gtk::Entry,
    list: &gtk::ListBox,
    state: &Rc<RefCell<Vec<WarpConfig>>>,
    selected: &Rc<RefCell<Option<usize>>>,
    details: &gtk::Label,
    status: &gtk::Label,
) {
    while let Some(child) = list.first_child() {
        list.remove(&child);
    }
    state.borrow_mut().clear();
    selected.replace(None);

    match scan_warp(Path::new(entry.text().as_str())) {
        Ok(configs) => {
            for config in &configs {
                let row = gtk::ListBoxRow::new();
                let label = gtk::Label::new(Some(&format!(
                    "{}  ·  {}",
                    config.file_name, config.endpoint
                )));
                label.set_xalign(0.0);
                label.set_ellipsize(gtk::pango::EllipsizeMode::Middle);
                label.set_tooltip_text(Some(&config.path.display().to_string()));
                row.set_child(Some(&label));
                list.append(&row);
            }
            let count = configs.len();
            *state.borrow_mut() = configs;
            if let Some(row) = list.row_at_index(0) {
                list.select_row(Some(&row));
            }
            set_status(
                status,
                &format!("● найдено конфигов: {count}"),
                "status-unknown",
            );
        }
        Err(error) => {
            details.set_text(&error);
            set_status(status, "● конфиги не найдены", "status-inactive");
        }
    }
}

const STRATEGY_URL: &str =
    "https://github.com/ushan0v/forkop-zapret-strategies/archive/refs/heads/main.tar.gz";

fn find_dir_named(root: &Path, name: &str) -> Option<PathBuf> {
    let mut stack = vec![root.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_dir() {
                if path.file_name().and_then(|value| value.to_str()) == Some(name) {
                    return Some(path);
                }
                stack.push(path);
            }
        }
    }
    None
}

fn collect_strategy_files(dir: &Path, files: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect_strategy_files(&path, files);
        } else if path
            .extension()
            .and_then(|value| value.to_str())
            .map(|value| value.eq_ignore_ascii_case("txt"))
            .unwrap_or(false)
        {
            files.push(path);
        }
    }
}

fn normalize_strategy_args(text: &str, assets: &Path) -> String {
    let assets = format!("{}/", assets.display());
    text.replace("/opt/zapret/files/fake/", &assets)
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn scan_strategies(root: &Path) -> Vec<Strategy> {
    let assets = find_dir_named(root, "assets").unwrap_or_else(|| root.to_path_buf());
    let mut files = Vec::new();
    collect_strategy_files(root, &mut files);

    let mut strategies = Vec::new();
    for path in files {
        let Ok(text) = fs::read_to_string(&path) else {
            continue;
        };
        let text = text.trim();
        if text.is_empty() {
            continue;
        }
        let args = normalize_strategy_args(text, &assets);
        if !args.contains("--dpi-desync") && !args.contains("--wf-") {
            continue;
        }
        let name = path
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .to_string();
        let category = path
            .parent()
            .and_then(|parent| parent.file_name())
            .and_then(|value| value.to_str())
            .unwrap_or("general")
            .to_string();
        strategies.push(Strategy {
            name,
            category,
            args,
        });
    }

    strategies.sort_by(|left, right| {
        left.category
            .cmp(&right.category)
            .then_with(|| left.name.cmp(&right.name))
    });
    strategies
}

fn scan_strategies_into(
    list: &gtk::ListBox,
    state: &Rc<RefCell<Vec<Strategy>>>,
    selected: &Rc<RefCell<Option<usize>>>,
    details: &gtk::Label,
    status: &gtk::Label,
) {
    while let Some(child) = list.first_child() {
        list.remove(&child);
    }
    state.borrow_mut().clear();
    selected.replace(None);

    let root = strategies_dir();
    if !root.exists() {
        details.set_text("Стратегии ещё не скачаны");
        set_status(status, "● нажми «Скачать»", "status-inactive");
        return;
    }

    let strategies = scan_strategies(&root);
    if strategies.is_empty() {
        details.set_text("В кэше нет валидных стратегий");
        set_status(status, "● стратегии не найдены", "status-inactive");
        return;
    }

    for strategy in &strategies {
        let row = gtk::ListBoxRow::new();
        let label = gtk::Label::new(Some(&format!(
            "{}  ·  {}",
            strategy.category, strategy.name
        )));
        label.set_xalign(0.0);
        label.set_ellipsize(gtk::pango::EllipsizeMode::Middle);
        label.set_tooltip_text(Some(&strategy.args));
        row.set_child(Some(&label));
        list.append(&row);
    }

    let count = strategies.len();
    *state.borrow_mut() = strategies;
    if let Some(row) = list.row_at_index(0) {
        list.select_row(Some(&row));
    }
    set_status(
        status,
        &format!("● доступно стратегий: {count}"),
        "status-unknown",
    );
}

fn download_strategies(status: &gtk::Label) {
    let root = strategies_dir();
    if root.exists() {
        let _ = fs::remove_dir_all(&root);
    }
    if let Err(error) = fs::create_dir_all(&root) {
        set_status(
            status,
            &format!("● ошибка: {error}"),
            "status-inactive",
        );
        return;
    }

    let tmp = std::env::temp_dir().join("zapret-control-strategies.tar.gz");
    let tmp_path = tmp.to_string_lossy().to_string();
    let root_path = root.to_string_lossy().to_string();
    let (downloaded, output) = run(
        &curl(),
        &[
            "-L",
            "--fail",
            "--silent",
            "--show-error",
            "--max-time",
            "180",
            "--output",
            &tmp_path,
            STRATEGY_URL,
        ],
    );
    if !downloaded {
        set_status(
            status,
            &format!("● ошибка загрузки: {output}"),
            "status-inactive",
        );
        return;
    }

    let (extracted, output) = run(&tar(), &["-xzf", &tmp_path, "-C", &root_path]);
    let _ = fs::remove_file(&tmp);
    if !extracted {
        set_status(
            status,
            &format!("● ошибка распаковки: {output}"),
            "status-inactive",
        );
        return;
    }

    set_status(status, "● стратегии скачаны", "status-unknown");
}

fn strategy_active() -> bool {
    run(&systemctl(), &["is-active", "zapret-strategy"])
        .1
        .trim()
        == "active"
}

fn refresh_strategy_status(status: &gtk::Label, apply: &gtk::Button, stop: &gtk::Button) {
    let active = strategy_active();
    set_status(
        status,
        if active {
            "● стратегия активна"
        } else {
            "● стратегия не применена"
        },
        if active {
            "status-active"
        } else {
            "status-inactive"
        },
    );
    apply.set_sensitive(!active);
    stop.set_sensitive(active);
}

fn apply_strategy(strategy: &Strategy, status: &gtk::Label) {
    let nfqws = nfqws();
    let systemd_run = systemd_run();
    let mut script = String::from(
        "export PATH=/run/current-system/sw/bin:/run/wrappers/bin:/usr/bin:/bin; systemctl stop zapret >/dev/null 2>&1 || true; systemctl stop zapret-strategy >/dev/null 2>&1 || true; systemctl reset-failed zapret-strategy >/dev/null 2>&1 || true; ",
    );
    script.push_str(&format!(
        "{} --unit=zapret-strategy --collect --property=Restart=always --property=RestartSec=2 {} --qnum=200 --pidfile=/run/nfqws.pid",
        shell_quote(&systemd_run),
        shell_quote(&nfqws)
    ));
    for arg in strategy.args.split_whitespace() {
        script.push(' ');
        script.push_str(&shell_quote(arg));
    }

    let result = run(&pkexec(), &["/bin/sh", "-c", script.as_str()]);
    if result.0 {
        set_status(status, "● стратегия применена", "status-unknown");
    } else {
        set_status(
            status,
            &format!("● ошибка: {}", result.1),
            "status-inactive",
        );
    }
}

fn stop_strategy(status: &gtk::Label) {
    let script = "export PATH=/run/current-system/sw/bin:/run/wrappers/bin:/usr/bin:/bin; systemctl stop zapret-strategy >/dev/null 2>&1 || true; systemctl reset-failed zapret-strategy >/dev/null 2>&1 || true";
    let result = run(&pkexec(), &["/bin/sh", "-c", script]);
    if result.0 {
        set_status(status, "● стратегия остановлена", "status-inactive");
    } else {
        set_status(
            status,
            &format!("● ошибка: {}", result.1),
            "status-inactive",
        );
    }
}

fn build_strategies_page() -> gtk::Box {
    let page = gtk::Box::new(gtk::Orientation::Vertical, 12);
    page.set_margin_top(18);
    page.set_margin_bottom(18);
    page.set_margin_start(18);
    page.set_margin_end(18);

    let card = gtk::Box::new(gtk::Orientation::Vertical, 10);
    card.add_css_class("card");
    let title = gtk::Label::new(Some("Стратегии zapret"));
    title.add_css_class("card-title");
    title.set_xalign(0.0);
    card.append(&title);

    let hint = gtk::Label::new(Some(
        "NFQWS-стратегии для Linux из github.com/ushan0v/forkop-zapret-strategies. Применение идёт через временный systemd-юнит.",
    ));
    hint.add_css_class("hint");
    hint.set_xalign(0.0);
    hint.set_wrap(true);
    hint.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    card.append(&hint);

    let status = gtk::Label::new(Some("● стратегия не применена"));
    status.add_css_class("status-pill");
    status.add_css_class("status-inactive");
    status.set_xalign(0.0);
    card.append(&status);

    let buttons = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    let download = gtk::Button::with_label("Скачать / обновить");
    download.add_css_class("restart");
    download.set_hexpand(true);
    let apply = gtk::Button::with_label("Применить");
    apply.add_css_class("start");
    apply.set_hexpand(true);
    let stop = gtk::Button::with_label("Остановить");
    stop.add_css_class("stop");
    stop.set_hexpand(true);
    stop.set_sensitive(false);
    buttons.append(&download);
    buttons.append(&apply);
    buttons.append(&stop);
    card.append(&buttons);
    page.append(&card);

    let list = gtk::ListBox::new();
    list.add_css_class("warp-list");
    list.set_selection_mode(gtk::SelectionMode::Single);
    let list_scrolled = gtk::ScrolledWindow::builder()
        .hexpand(true)
        .vexpand(true)
        .min_content_height(220)
        .child(&list)
        .build();
    page.append(&list_scrolled);

    let details = gtk::Label::new(Some("Выбери стратегию из списка"));
    details.add_css_class("hint");
    details.set_xalign(0.0);
    details.set_wrap(true);
    details.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    details.set_selectable(true);
    page.append(&details);

    let state = Rc::new(RefCell::new(Vec::<Strategy>::new()));
    let selected = Rc::new(RefCell::new(None::<usize>));

    {
        let state = state.clone();
        let selected = selected.clone();
        let details = details.clone();
        list.connect_row_selected(move |_, row| {
            let index = row.map(|row| row.index() as usize);
            selected.replace(index);
            if let Some(strategy) = index.and_then(|index| state.borrow().get(index).cloned()) {
                details.set_text(&strategy.args);
            } else {
                details.set_text("Выбери стратегию из списка");
            }
        });
    }

    {
        let list = list.clone();
        let state = state.clone();
        let selected = selected.clone();
        let details = details.clone();
        let status = status.clone();
        download.connect_clicked(move |_| {
            download_strategies(&status);
            scan_strategies_into(&list, &state, &selected, &details, &status);
        });
    }

    {
        let state = state.clone();
        let selected = selected.clone();
        let status = status.clone();
        apply.connect_clicked(move |_| {
            let index = *selected.borrow();
            let strategy = index.and_then(|index| state.borrow().get(index).cloned());
            match strategy {
                Some(strategy) => apply_strategy(&strategy, &status),
                None => set_status(&status, "● выбери стратегию", "status-inactive"),
            }
        });
    }

    {
        let status = status.clone();
        stop.connect_clicked(move |_| {
            stop_strategy(&status);
        });
    }

    let timer_status = status.clone();
    let timer_apply = apply.clone();
    let timer_stop = stop.clone();
    gtk::glib::timeout_add_seconds_local(2, move || {
        refresh_strategy_status(&timer_status, &timer_apply, &timer_stop);
        gtk::glib::ControlFlow::Continue
    });

    refresh_strategy_status(&status, &apply, &stop);
    scan_strategies_into(&list, &state, &selected, &details, &status);

    page
}

fn build_zapret_page(status: &gtk::Label) -> gtk::Box {
    let page = gtk::Box::new(gtk::Orientation::Vertical, 14);
    page.set_margin_top(18);
    page.set_margin_bottom(18);
    page.set_margin_start(18);
    page.set_margin_end(18);

    let card = gtk::Box::new(gtk::Orientation::Vertical, 10);
    card.add_css_class("card");
    let card_title = gtk::Label::new(Some("Служба zapret"));
    card_title.add_css_class("card-title");
    card_title.set_xalign(0.0);
    card.append(&card_title);

    let service_hint = gtk::Label::new(Some(
        "DPI bypass для доменов из whitelist. Управление идёт через systemd.",
    ));
    service_hint.add_css_class("hint");
    service_hint.set_xalign(0.0);
    service_hint.set_wrap(true);
    service_hint.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    card.append(&service_hint);

    let buttons = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    let start = gtk::Button::with_label("Запустить");
    start.add_css_class("start");
    start.set_tooltip_text(Some("pkexec systemctl start zapret"));
    let stop = gtk::Button::with_label("Остановить");
    stop.add_css_class("stop");
    stop.set_tooltip_text(Some("pkexec systemctl stop zapret"));
    let restart = gtk::Button::with_label("Перезапустить");
    restart.add_css_class("restart");
    restart.set_tooltip_text(Some("pkexec systemctl restart zapret"));
    for button in [&start, &stop, &restart] {
        button.set_hexpand(true);
    }
    buttons.append(&start);
    buttons.append(&stop);
    buttons.append(&restart);
    card.append(&buttons);

    let config_hint = gtk::Label::new(Some(
        "Настройки: /etc/nixos/configuration.nix · services.zapret",
    ));
    config_hint.add_css_class("hint");
    config_hint.set_xalign(0.0);
    config_hint.set_selectable(true);
    card.append(&config_hint);

    page.append(&card);

    let log_title = gtk::Label::new(Some("Журнал службы"));
    log_title.add_css_class("card-title");
    log_title.set_xalign(0.0);
    page.append(&log_title);

    let log_view = gtk::TextView::builder()
        .editable(false)
        .monospace(true)
        .wrap_mode(gtk::WrapMode::WordChar)
        .build();
    log_view.add_css_class("log");
    log_view.set_top_margin(10);
    log_view.set_bottom_margin(10);
    log_view.set_left_margin(10);
    log_view.set_right_margin(10);

    let scrolled = gtk::ScrolledWindow::builder()
        .hexpand(true)
        .vexpand(true)
        .min_content_height(280)
        .child(&log_view)
        .build();
    page.append(&scrolled);

    attach_action(
        &start,
        "start",
        status,
        &start,
        &stop,
        &restart,
        &log_view,
    );
    attach_action(
        &stop,
        "stop",
        status,
        &start,
        &stop,
        &restart,
        &log_view,
    );
    attach_action(
        &restart,
        "restart",
        status,
        &start,
        &stop,
        &restart,
        &log_view,
    );

    let timer_status = status.clone();
    let timer_start = start.clone();
    let timer_stop = stop.clone();
    let timer_restart = restart.clone();
    let timer_log = log_view.clone();
    gtk::glib::timeout_add_seconds_local(2, move || {
        refresh(
            &timer_status,
            &timer_start,
            &timer_stop,
            &timer_restart,
            &timer_log,
        );
        gtk::glib::ControlFlow::Continue
    });

    refresh(status, &start, &stop, &restart, &log_view);
    page
}

fn build_warp_page() -> gtk::Box {
    let page = gtk::Box::new(gtk::Orientation::Vertical, 12);
    page.set_margin_top(18);
    page.set_margin_bottom(18);
    page.set_margin_start(18);
    page.set_margin_end(18);

    let card = gtk::Box::new(gtk::Orientation::Vertical, 10);
    card.add_css_class("card");
    let title = gtk::Label::new(Some("WARP конфиги"));
    title.add_css_class("card-title");
    title.set_xalign(0.0);
    card.append(&title);

    let hint = gtk::Label::new(Some(
        "Сканирует папку с .conf (PORTAL WG / AmneziaWG / WARP) и поднимает выбранный конфиг через awg-quick.",
    ));
    hint.add_css_class("hint");
    hint.set_xalign(0.0);
    hint.set_wrap(true);
    hint.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    card.append(&hint);

    let dir_row = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    let dir_entry = gtk::Entry::new();
    dir_entry.set_hexpand(true);
    dir_entry.set_placeholder_text(Some("Папка с .conf"));
    let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
    dir_entry.set_text(&format!("{home}/Downloads"));
    let scan_button = gtk::Button::with_label("Сканировать");
    dir_row.append(&dir_entry);
    dir_row.append(&scan_button);
    card.append(&dir_row);

    let status = gtk::Label::new(Some("● WARP отключён"));
    status.add_css_class("status-pill");
    status.add_css_class("status-inactive");
    status.set_xalign(0.0);
    card.append(&status);

    page.append(&card);

    let list = gtk::ListBox::new();
    list.add_css_class("warp-list");
    list.set_selection_mode(gtk::SelectionMode::Single);
    let list_scrolled = gtk::ScrolledWindow::builder()
        .hexpand(true)
        .vexpand(true)
        .min_content_height(180)
        .child(&list)
        .build();
    page.append(&list_scrolled);

    let details = gtk::Label::new(Some("Выбери конфиг из списка"));
    details.add_css_class("hint");
    details.set_xalign(0.0);
    details.set_wrap(true);
    details.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    details.set_selectable(true);
    page.append(&details);

    let actions = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    let connect = gtk::Button::with_label("Подключить");
    connect.add_css_class("warp-connect");
    connect.set_hexpand(true);
    let disconnect = gtk::Button::with_label("Отключить");
    disconnect.add_css_class("warp-disconnect");
    disconnect.set_hexpand(true);
    disconnect.set_sensitive(false);
    actions.append(&connect);
    actions.append(&disconnect);
    page.append(&actions);

    let state = Rc::new(RefCell::new(Vec::<WarpConfig>::new()));
    let selected = Rc::new(RefCell::new(None::<usize>));

    {
        let list = list.clone();
        let state = state.clone();
        let selected = selected.clone();
        let details = details.clone();
        list.connect_row_selected(move |_, row| {
            let index = row.map(|row| row.index() as usize);
            selected.replace(index);
            if let Some(config) = index.and_then(|index| state.borrow().get(index).cloned()) {
                details.set_text(&warp_details(&config));
            } else {
                details.set_text("Выбери конфиг из списка");
            }
        });
    }

    {
        let entry = dir_entry.clone();
        let list = list.clone();
        let state = state.clone();
        let selected = selected.clone();
        let details = details.clone();
        let status = status.clone();
        scan_button.connect_clicked(move |_| {
            scan_into(&entry, &list, &state, &selected, &details, &status);
        });
    }

    {
        let entry = dir_entry.clone();
        let list = list.clone();
        let state = state.clone();
        let selected = selected.clone();
        let details = details.clone();
        let status = status.clone();
        dir_entry.connect_activate(move |_| {
            scan_into(&entry, &list, &state, &selected, &details, &status);
        });
    }

    {
        let state = state.clone();
        let selected = selected.clone();
        let status = status.clone();
        connect.connect_clicked(move |_| {
            let index = *selected.borrow();
            let config = index.and_then(|index| state.borrow().get(index).cloned());
            match config {
                Some(config) => connect_warp(&config, &status),
                None => set_status(&status, "● выбери конфиг", "status-inactive"),
            }
        });
    }

    {
        let status = status.clone();
        disconnect.connect_clicked(move |_| {
            disconnect_warp(&status);
        });
    }

    let timer_status = status.clone();
    let timer_connect = connect.clone();
    let timer_disconnect = disconnect.clone();
    gtk::glib::timeout_add_seconds_local(2, move || {
        refresh_warp_status(&timer_status, &timer_connect, &timer_disconnect);
        gtk::glib::ControlFlow::Continue
    });

    refresh_warp_status(&status, &connect, &disconnect);

    scan_into(
        &dir_entry,
        &list,
        &state,
        &selected,
        &details,
        &status,
    );

    page
}

fn load_css() {
    if let Some(settings) = gtk::Settings::default() {
        settings.set_gtk_application_prefer_dark_theme(true);
    }
    let provider = gtk::CssProvider::new();
    provider.load_from_data(CSS);
    if let Some(display) = gtk::gdk::Display::default() {
        gtk::style_context_add_provider_for_display(
            &display,
            &provider,
            gtk::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
    }
}

fn build_ui(app: &gtk::Application) {
    let window = gtk::ApplicationWindow::builder()
        .application(app)
        .title("Zapret Control")
        .default_width(820)
        .default_height(740)
        .build();

    let header = gtk::HeaderBar::new();
    let title_box = gtk::Box::new(gtk::Orientation::Vertical, 0);
    let title = gtk::Label::new(Some("Zapret Control"));
    title.add_css_class("title");
    title.set_xalign(0.0);
    let subtitle = gtk::Label::new(Some("zapret + WARP + стратегии"));
    subtitle.add_css_class("subtitle");
    subtitle.set_xalign(0.0);
    title_box.append(&title);
    title_box.append(&subtitle);
    header.set_title_widget(Some(&title_box));

    let status_label = gtk::Label::new(Some("● проверка"));
    status_label.add_css_class("status-pill");
    status_label.add_css_class("status-unknown");
    header.pack_end(&status_label);
    window.set_titlebar(Some(&header));

    let notebook = gtk::Notebook::new();
    notebook.set_vexpand(true);

    let zapret_page = build_zapret_page(&status_label);
    let zapret_tab = gtk::Label::new(Some("Zapret"));
    notebook.append_page(&zapret_page, Some(&zapret_tab));

    let warp_page = build_warp_page();
    let warp_tab = gtk::Label::new(Some("WARP"));
    notebook.append_page(&warp_page, Some(&warp_tab));

    let strategies_page = build_strategies_page();
    let strategies_tab = gtk::Label::new(Some("Стратегии"));
    notebook.append_page(&strategies_page, Some(&strategies_tab));

    window.set_child(Some(&notebook));
    window.present();
}

fn main() {
    let app = gtk::Application::builder().application_id(APP_ID).build();
    app.connect_startup(|_| load_css());
    app.connect_activate(build_ui);
    let _ = app.run();
}
