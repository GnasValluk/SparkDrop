//! Receive-side path policy.
//!
//! Everything a sender proposes is untrusted. A relative path must stay
//! relative, must not escape the receive root, and (on Windows) must not use
//! characters or names the filesystem rejects. The rules are the executable
//! form of `plan.md` §5.5.

use std::path::{Component, Path, PathBuf};

use thiserror::Error;

/// Maximum byte length of a relative path (`plan.md` §4.5).
pub const MAX_REL_PATH_LEN: usize = 1024;

/// Maximum directory depth of a relative path.
pub const MAX_DEPTH: usize = 64;

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum PathError {
    #[error("path is empty")]
    Empty,
    #[error("path must be relative")]
    Absolute,
    #[error("path escapes the receive directory")]
    Traversal,
    #[error("path contains a NUL byte")]
    Nul,
    #[error("path contains a control character")]
    Control,
    #[error("path is longer than {MAX_REL_PATH_LEN} bytes")]
    TooLong,
    #[error("path is deeper than {MAX_DEPTH} levels")]
    TooDeep,
    #[error("path component is empty")]
    EmptyComponent,
}

/// Validate a proposed relative path before it touches the filesystem.
pub fn validate_rel_path(rel_path: &str) -> Result<(), PathError> {
    if rel_path.is_empty() {
        return Err(PathError::Empty);
    }
    if rel_path.len() > MAX_REL_PATH_LEN {
        return Err(PathError::TooLong);
    }
    if rel_path.starts_with('/') || rel_path.starts_with('\\') {
        return Err(PathError::Absolute);
    }
    if rel_path.contains('\0') {
        return Err(PathError::Nul);
    }
    if rel_path.chars().any(char::is_control) {
        return Err(PathError::Control);
    }

    let components: Vec<&str> = rel_path
        .split(['/', '\\'])
        .filter(|part| !part.is_empty())
        .collect();
    if components.is_empty() {
        return Err(PathError::Empty);
    }
    if components.len() > MAX_DEPTH {
        return Err(PathError::TooDeep);
    }
    for component in components {
        if component == "." || component == ".." {
            return Err(PathError::Traversal);
        }
        // A drive prefix or alternate data stream always contains a colon.
        if component.contains(':') {
            return Err(PathError::Absolute);
        }
    }
    Ok(())
}

/// Resolve `rel_path` beneath `root`, sanitizing components for the host
/// filesystem. The result is guaranteed to stay inside `root`.
pub fn safe_join(root: &Path, rel_path: &str) -> Result<PathBuf, PathError> {
    validate_rel_path(rel_path)?;
    let mut target = root.to_path_buf();
    let components: Vec<&str> = rel_path.split(['/', '\\']).collect();
    for component in components {
        if component.is_empty() {
            continue;
        }
        target.push(sanitize_component(component));
    }
    // Defense in depth: refuse anything the platform parser does not see as a
    // plain child of the root.
    let components = target.components().count();
    let root_components = root.components().count();
    if components <= root_components {
        return Err(PathError::Traversal);
    }
    if target
        .strip_prefix(root)
        .ok()
        .and_then(|rest| rest.components().next())
        .is_none()
    {
        return Err(PathError::Traversal);
    }
    if target
        .components()
        .any(|component| matches!(component, Component::ParentDir))
    {
        return Err(PathError::Traversal);
    }
    Ok(target)
}

/// Sibling temp path used while a file is being received.
#[must_use]
pub fn part_path(target: &Path) -> PathBuf {
    let mut name = target.as_os_str().to_os_string();
    name.push(".sparkdrop-part");
    PathBuf::from(name)
}

/// State file used for durable resume (M4).
#[must_use]
pub fn state_path(target: &Path) -> PathBuf {
    let mut name = target.as_os_str().to_os_string();
    name.push(".sparkdrop-state");
    PathBuf::from(name)
}

fn sanitize_component(component: &str) -> String {
    let mut out: String = component
        .chars()
        .map(|character| {
            if is_forbidden(character) {
                '_'
            } else {
                character
            }
        })
        .collect();

    // Windows silently strips trailing dots and spaces.
    while out.ends_with(' ') || out.ends_with('.') {
        out.pop();
    }
    if out.is_empty() {
        out.push('_');
    }
    if is_reserved_name(&out) {
        // `CON.txt` is reserved too, so escape the stem rather than the suffix.
        match out.find('.') {
            Some(dot) => out.insert(dot, '_'),
            None => out.push('_'),
        }
    }
    out
}

fn is_forbidden(character: char) -> bool {
    character.is_control() || matches!(character, '<' | '>' | ':' | '"' | '|' | '?' | '*')
}

fn is_reserved_name(name: &str) -> bool {
    let stem = name.split('.').next().unwrap_or(name).trim();
    let upper = stem.to_ascii_uppercase();
    matches!(upper.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || (upper.len() == 4
            && matches!(&upper[..3], "COM" | "LPT")
            && upper.as_bytes()[3].is_ascii_digit()
            && upper.as_bytes()[3] != b'0')
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_plain_relative_paths() {
        assert!(validate_rel_path("photo.jpg").is_ok());
        assert!(validate_rel_path("albums/2026/photo.jpg").is_ok());
        assert!(validate_rel_path("albums\\2026\\photo.jpg").is_ok());
    }

    #[test]
    fn rejects_traversal() {
        assert_eq!(validate_rel_path("../secret"), Err(PathError::Traversal));
        assert_eq!(
            validate_rel_path("albums/../../secret"),
            Err(PathError::Traversal)
        );
        assert_eq!(validate_rel_path("albums/./x"), Err(PathError::Traversal));
    }

    #[test]
    fn rejects_absolute_and_drive_paths() {
        assert_eq!(validate_rel_path("/etc/passwd"), Err(PathError::Absolute));
        assert_eq!(
            validate_rel_path("\\windows\\system32"),
            Err(PathError::Absolute)
        );
        assert_eq!(validate_rel_path("C:\\temp\\x"), Err(PathError::Absolute));
        assert_eq!(validate_rel_path("C:relative"), Err(PathError::Absolute));
    }

    #[test]
    fn rejects_nul_and_control_characters() {
        assert_eq!(validate_rel_path("a\0b"), Err(PathError::Nul));
        assert_eq!(validate_rel_path("a\nb"), Err(PathError::Control));
    }

    #[test]
    fn rejects_depth_and_length_limits() {
        let deep = std::iter::repeat_n("a", MAX_DEPTH + 1)
            .collect::<Vec<_>>()
            .join("/");
        assert_eq!(validate_rel_path(&deep), Err(PathError::TooDeep));
        let long = "a".repeat(MAX_REL_PATH_LEN + 1);
        assert_eq!(validate_rel_path(&long), Err(PathError::TooLong));
    }

    #[test]
    fn safe_join_stays_under_root() {
        let root = Path::new("/tmp/sparkdrop-receive");
        let target = safe_join(root, "albums/photo.jpg").expect("safe");
        assert!(target.starts_with(root));
        assert!(target.ends_with("photo.jpg"));
    }

    #[test]
    fn windows_hostile_names_are_sanitized() {
        let root = Path::new("root");
        let target = safe_join(root, "a?b*c.txt").expect("safe");
        assert!(!target.to_string_lossy().contains('?'));
        assert!(!target.to_string_lossy().contains('*'));
    }

    #[test]
    fn reserved_names_are_escaped() {
        let root = Path::new("root");
        let target = safe_join(root, "CON.txt").expect("safe");
        assert_eq!(
            target.file_name().and_then(|name| name.to_str()),
            Some("CON_.txt")
        );
    }

    #[test]
    fn part_path_keeps_the_original_name() {
        let target = Path::new("root/photo.jpg");
        assert_eq!(
            part_path(target),
            Path::new("root/photo.jpg.sparkdrop-part")
        );
    }
}
