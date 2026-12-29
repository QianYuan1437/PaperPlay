//! Read-only Workshop scanner. The caller owns policy (formats, ordering,
//! reconciling missing items). No player, UI or app state is shared across FFI.
mod media;
use serde_json::{json, Value};
use std::ffi::{c_char, CStr, CString};
use std::fs;
use std::path::{Component, Path, PathBuf, MAIN_SEPARATOR_STR};
use std::time::UNIX_EPOCH;

fn child(root: &Path, canonical: &Path, field: &Value) -> Option<PathBuf> {
    let input = field.as_str()?.replace('\\', MAIN_SEPARATOR_STR);
    let mut relative = PathBuf::new();
    for part in Path::new(&input).components() {
        match part {
            Component::Normal(name) => relative.push(name),
            Component::CurDir => {}
            Component::ParentDir if relative.pop() => {}
            _ => return None,
        }
    }
    let path = root.join(relative);
    if !path.is_file() || !path.canonicalize().ok()?.starts_with(canonical) {
        return None;
    }
    Some(path)
}

// Return None on an unreadable root or unexpected metadata. Dart repeats the
// scan with its normal diagnostics instead of reconciling a partial result.
fn scan(request: &[u8]) -> Option<Value> {
    let (roots, extensions): (Vec<String>, Vec<String>) = serde_json::from_slice(request).ok()?;
    let mut items = Vec::new();
    let mut warnings = Vec::new();
    let mut skipped = 0;
    for root in &roots {
        for dir in fs::read_dir(root).ok()? {
            let dir = dir.ok()?;
            if !dir.file_type().ok()?.is_dir() {
                continue;
            }
            let folder = dir.path();
            let project = folder.join("project.json");
            if !project.is_file() {
                skipped += 1;
                continue;
            }
            let bytes = fs::read(&project).ok()?;
            let data: Value =
                serde_json::from_slice(bytes.strip_prefix(b"\xef\xbb\xbf").unwrap_or(&bytes))
                    .ok()?;
            data.as_object()?;
            if !data["type"]
                .as_str()
                .unwrap_or("")
                .eq_ignore_ascii_case("video")
            {
                skipped += 1;
                continue;
            }
            let id = folder.file_name()?.to_str()?;
            let base = folder.canonicalize().ok()?;
            let video = child(&folder, &base, &data["file"]).filter(|path| {
                path.extension()
                    .and_then(|s| s.to_str())
                    .is_some_and(|ext| extensions.iter().any(|v| v.eq_ignore_ascii_case(ext)))
            });
            let Some(video) = video else {
                warnings.push(format!("{id}：视频文件缺失或路径无效"));
                continue;
            };
            let stat = video.metadata().ok()?;
            let modified = stat
                .modified()
                .ok()?
                .duration_since(UNIX_EPOCH)
                .ok()?
                .as_millis();
            // Dart File.stat on Windows exposes whole-second timestamps.
            #[cfg(windows)]
            let modified = modified / 1000 * 1000;
            let preview = child(&folder, &base, &data["preview"]);
            let preview = match preview.as_ref() {
                Some(path) => Some(path.to_str()?),
                None => None,
            };
            let title = if data["title"].is_null() {
                video.file_stem()?.to_str()?
            } else {
                data["title"].as_str()?
            };
            let tags: Vec<&str> = data["tags"]
                .as_array()
                .into_iter()
                .flatten()
                .map(Value::as_str)
                .collect::<Option<_>>()?;
            items.push(json!({
                "path": video.to_str()?, "title": title, "preview": preview,
                "source": "wallpaper", "workshopId": id, "tags": tags,
                "bytes": stat.len(), "modified": modified
            }));
        }
    }
    Some(json!({"items": items, "skipped": skipped, "warnings": warnings}))
}

/// # Safety
/// The input must be a live NUL-terminated string for the duration of the call.
/// Release each non-null result exactly once via paperplay_free.
#[no_mangle]
pub unsafe extern "C" fn paperplay_scan(input: *const c_char) -> *mut c_char {
    if input.is_null() {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let result = scan(unsafe { CStr::from_ptr(input) }.to_bytes())?;
        Some(
            CString::new(serde_json::to_vec(&result).ok()?)
                .ok()?
                .into_raw(),
        )
    })
    .ok()
    .flatten()
    .unwrap_or(std::ptr::null_mut())
}

/// # Safety
/// The caller returns an unmodified buffer from paperplay_scan exactly once.
#[no_mangle]
pub unsafe extern "C" fn paperplay_free(result: *mut c_char) {
    if !result.is_null() {
        drop(unsafe { CString::from_raw(result) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_partial_enumeration_and_bad_inputs() {
        assert!(scan(b"{}").is_none());
        assert!(scan(br#"[["./missing-root-for-test"],["mp4"]]"#).is_none());
        assert!(unsafe { paperplay_scan(std::ptr::null()) }.is_null());
    }

    #[test]
    fn rejects_absolute_and_parent_escapes() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("src");
        let base = root.canonicalize().unwrap();
        assert!(child(&root, &base, &json!("../Cargo.toml")).is_none());
        assert!(child(&root, &base, &json!(root.join("lib.rs"))).is_none());
        assert_eq!(
            child(&root, &base, &json!("sub\\..\\lib.rs")),
            Some(root.join("lib.rs"))
        );
    }
}
