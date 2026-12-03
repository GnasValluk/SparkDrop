//! Functions exposed to Dart through `flutter_rust_bridge`.

use std::sync::{Mutex, OnceLock};

use sparkdrop_node::NodeService;

static NODE: OnceLock<Mutex<Option<NodeService>>> = OnceLock::new();

fn slot() -> &'static Mutex<Option<NodeService>> {
    NODE.get_or_init(|| Mutex::new(None))
}

/// Execute one JSON command. See `sparkdrop-node` for the command schema.
pub fn sd_call(request: String) -> String {
    let mut guard = match slot().lock() {
        Ok(guard) => guard,
        Err(_) => return r#"{"ok":false,"error":"node lock poisoned"}"#.to_owned(),
    };
    if guard.is_none() {
        match NodeService::new() {
            Ok(service) => *guard = Some(service),
            Err(error) => {
                return serde_json_error(&error);
            }
        }
    }
    match guard.as_ref() {
        Some(service) => service.call(&request),
        None => serde_json_error("node is not available"),
    }
}

/// Bridge version shown in diagnostics.
pub fn sd_version() -> String {
    env!("CARGO_PKG_VERSION").to_owned()
}

/// Native file/folder chooser. Empty when the user cancels.
#[cfg(any(target_os = "windows", target_os = "macos", target_os = "linux"))]
pub fn sd_pick_paths(folders: bool, multiple: bool) -> Vec<String> {
    if folders {
        return rfd::FileDialog::new()
            .pick_folder()
            .map(|path| vec![path.display().to_string()])
            .unwrap_or_default();
    }
    if multiple {
        return rfd::FileDialog::new()
            .pick_files()
            .unwrap_or_default()
            .into_iter()
            .map(|path| path.display().to_string())
            .collect();
    }
    rfd::FileDialog::new()
        .pick_file()
        .map(|path| vec![path.display().to_string()])
        .unwrap_or_default()
}

/// Mobile shells use their own document picker and pass filesystem paths.
#[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
pub fn sd_pick_paths(_folders: bool, _multiple: bool) -> Vec<String> {
    Vec::new()
}

/// Open a received file or folder in the platform file manager.
#[cfg(any(target_os = "windows", target_os = "macos", target_os = "linux"))]
pub fn sd_open_path(path: String) -> String {
    use std::path::Path;

    let target = Path::new(&path);
    let directory = if target.is_dir() {
        target
    } else {
        target.parent().unwrap_or(target)
    };
    let result = if cfg!(target_os = "windows") {
        if target.is_dir() {
            std::process::Command::new("explorer").arg(target).spawn()
        } else {
            std::process::Command::new("explorer")
                .arg(format!("/select,{}", target.display()))
                .spawn()
        }
    } else if cfg!(target_os = "macos") {
        std::process::Command::new("open").arg(directory).spawn()
    } else {
        std::process::Command::new("xdg-open")
            .arg(directory)
            .spawn()
    };
    match result {
        Ok(_) => String::new(),
        Err(error) => error.to_string(),
    }
}

/// Mobile shells open files through the platform channel instead.
#[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
pub fn sd_open_path(_path: String) -> String {
    String::new()
}

/// Wire protocol version spoken by this build.
pub fn sd_protocol_version() -> u16 {
    sparkdrop_node::protocol_version()
}

fn serde_json_error(message: &str) -> String {
    let escaped = message.replace('\\', "\\\\").replace('"', "\\\"");
    format!(r#"{{"ok":false,"error":"{escaped}"}}"#)
}
