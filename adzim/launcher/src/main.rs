//! WordAI's launcher on Windows: what `adzim/app-launcher.zsh` does on the Mac.
//!
//! Installed as `<App>\WordAI.exe` beside the engine (`wordcraft.exe`), `adzim\` (the brain `kraf_otak.py`, its guide
//! `WORDAI.md`, `build.json`, `wordcraft-cli.exe`) and `tools\` (uv.exe, codex.exe). It:
//! 1. keeps WordCraft's settings in `%APPDATA%\WordAI` (WORDCRAFT_PROFILE_DIR) and the Agent's chat in its `adzim\`,
//!    and starts the chat empty;
//! 2. puts `tools\` first on PATH, starts the app and waits. The Agent panel starts the brain itself (through
//!    `tools\uv.exe`) and writes its pid to `adzim\brain.pid`; when the app quits, that brain is ended too.
//!
//! `wordcraft-cli mcp` finds the open window by the connection file WordCraft writes in its settings folder; ADZIM_DIR
//! tells it the Agent panel lets it in.
#![cfg_attr(windows, windows_subsystem = "windows")]

use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

/// CREATE_NO_WINDOW: console programs (taskkill, tasklist, powershell) run without a window.
#[cfg(windows)]
fn no_window(c: &mut Command) -> &mut Command {
    use std::os::windows::process::CommandExt;
    c.creation_flags(0x0800_0000)
}
#[cfg(not(windows))]
fn no_window(c: &mut Command) -> &mut Command {
    c
}

/// A message box without any extra crate: PowerShell's.
fn alert(title: &str, text: &str) {
    let ps = format!(
        "Add-Type -AssemblyName PresentationFramework; [System.Windows.MessageBox]::Show('{}', '{}') | Out-Null",
        text.replace('\'', "''"),
        title.replace('\'', "''")
    );
    let _ = no_window(Command::new("powershell.exe").args(["-NoProfile", "-Command", &ps])).status();
}

fn log_file(p: &Path) -> Stdio {
    std::fs::OpenOptions::new().create(true).append(true).open(p).map_or_else(|_| Stdio::null(), Stdio::from)
}

/// Ends this app's brain (the pid the panel wrote), with everything it started (uv → python → claude). Only when that
/// pid is still a uv or python process: a pid left from a crash may belong to something else by now.
fn end_brain(dir: &Path) {
    let pid_file = dir.join("brain.pid");
    let Some(pid) = std::fs::read_to_string(&pid_file).ok().map(|s| s.trim().to_string()).filter(|s| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())) else {
        return;
    };
    let image = no_window(Command::new("tasklist").args(["/FI", &format!("PID eq {pid}"), "/FO", "CSV", "/NH"]).stdin(Stdio::null()).stderr(Stdio::null()))
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).to_lowercase())
        .unwrap_or_default();
    if image.contains("\"uv.exe\"") || image.contains("\"python") {
        let _ = no_window(Command::new("taskkill").args(["/F", "/T", "/PID", &pid]).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null())).status();
    }
    let _ = std::fs::remove_file(pid_file);
}

/// Whether a WordAI engine from this folder is running already.
fn running(engine: &Path) -> bool {
    let name = engine.file_name().map(|n| n.to_string_lossy().to_lowercase()).unwrap_or_default();
    no_window(Command::new("tasklist").args(["/FI", &format!("IMAGENAME eq {name}"), "/FO", "CSV", "/NH"]).stdin(Stdio::null()).stderr(Stdio::null()))
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).to_lowercase().contains(&format!("\"{name}\"")))
        .unwrap_or(false)
}

fn main() {
    let exe = std::env::current_exe().expect("own path");
    let here = exe.parent().expect("own folder").to_path_buf();
    let app = "WordAI";
    let engine = here.join("wordcraft.exe");

    let base = std::env::var_os("APPDATA").map(PathBuf::from).unwrap_or_else(|| here.clone());
    let data = base.join(app);
    let dir = data.join("adzim");
    let _ = std::fs::create_dir_all(dir.join("inbox"));
    let home = std::env::var_os("USERPROFILE").map(PathBuf::from).unwrap_or_else(|| here.clone());
    let _ = std::fs::create_dir_all(home.join("Adzim").join(app)); // where the Agent puts finished files

    let tools = here.join("tools");
    let path = std::env::join_paths(std::iter::once(tools.clone()).chain(std::env::var_os("PATH").iter().flat_map(std::env::split_paths)))
        .unwrap_or_default();
    let mut app_cmd = Command::new(&engine);
    app_cmd
        .args(std::env::args_os().skip(1))
        .env("PATH", &path)
        .env("ADZIM_DIR", &dir)
        .env("ADZIM_TOOLS", &tools)
        .env("ADZIM_APP", app)
        .env("ADZIM_CLI", here.join("adzim").join("wordcraft-cli.exe"))
        .env("WORDCRAFT_PROFILE_DIR", &data)
        .stdin(Stdio::null())
        .stdout(Stdio::null());

    // WordAI is open already: hand the files over to it (WordCraft passes them to the open window)
    if running(&engine) {
        let _ = app_cmd.spawn();
        return;
    }
    // a brain left from a crash, then a fresh start with an empty chat (the brain clears it when the app quits, too)
    end_brain(&dir);
    let _ = std::fs::write(dir.join("state.json"), r#"{"lines": [], "busy": false, "status": ""}"#);
    let _ = std::fs::write(dir.join("sessions.json"), "{}");
    for f in std::fs::read_dir(dir.join("inbox")).into_iter().flatten().flatten() {
        let _ = std::fs::remove_file(f.path());
    }
    for f in ["clear", "stop", "login", "login_cancel", "logout", "login.json"] {
        let _ = std::fs::remove_file(dir.join(f));
    }
    let app_log = dir.join("app.log");
    if app_log.is_file() {
        let _ = std::fs::rename(&app_log, dir.join("app.prev.log"));
    }
    app_cmd.stderr(log_file(&app_log));
    let status = app_cmd.spawn().and_then(|mut c| c.wait());
    if let Err(e) = &status {
        alert(app, &format!("{app} could not start: {e}\n{}", engine.display()));
    }
    // the app is gone: its brain too (it also notices by itself, within a second)
    end_brain(&dir);
}
