//! Immutable source snapshots, shared between the controller and active mpv
//! readers. Keys identify players but are never dereferenced by Rust.
use std::collections::HashMap;
use std::ffi::{c_char, CStr};
use std::fs::File;
use std::io::Read;
use std::sync::{Arc, LazyLock, Mutex};

type Snapshot = Arc<Vec<u8>>;
static FILES: LazyLock<Mutex<HashMap<usize, Snapshot>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

fn load(path: &str, limit: u64) -> Option<Snapshot> {
    let file = File::open(path).ok()?;
    let stat = file.metadata().ok()?;
    if !stat.is_file() || stat.len() == 0 || stat.len() > limit {
        return None;
    }
    let length = usize::try_from(stat.len()).ok()?;
    let mut data = Vec::new();
    data.try_reserve_exact(length.checked_add(1)?).ok()?;
    // Bound reads even if the file is growing and reject a partial snapshot.
    file.take(stat.len() + 1).read_to_end(&mut data).ok()?;
    (data.len() == length).then(|| Arc::new(data))
}

/// # Safety
/// path points to a valid NUL-terminated UTF-8 file name during this call.
#[no_mangle]
pub unsafe extern "C" fn ram_load(key: usize, path: *const c_char, limit: u64) -> i32 {
    if path.is_null() {
        return 0;
    }
    std::panic::catch_unwind(|| {
        let path = unsafe { CStr::from_ptr(path) }.to_str().ok()?;
        let data = load(path, limit)?;
        FILES.lock().ok()?.insert(key, data);
        Some(1)
    })
    .ok()
    .flatten()
    .unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn ram_release(key: usize) {
    if let Ok(mut files) = FILES.lock() {
        files.remove(&key);
    }
}

pub struct Reader {
    data: Snapshot,
    pos: usize,
}

#[no_mangle]
pub extern "C" fn ram_open(key: usize) -> *mut Reader {
    let Some(data) = FILES.lock().ok().and_then(|files| files.get(&key).cloned()) else {
        return std::ptr::null_mut();
    };
    Box::into_raw(Box::new(Reader { data, pos: 0 }))
}

/// # Safety
/// mpv serializes access to a live reader and provides count writable bytes.
#[no_mangle]
pub unsafe extern "C" fn ram_read(reader: *mut Reader, dst: *mut u8, count: u64) -> i64 {
    let r = unsafe { &mut *reader };
    let n = (r.data.len() - r.pos).min(count as usize);
    if n != 0 {
        unsafe {
            std::ptr::copy_nonoverlapping(r.data.as_ptr().add(r.pos), dst, n);
        }
        r.pos += n;
    }
    n as i64
}

/// # Safety
/// reader must be live and exclusively accessible.
#[no_mangle]
pub unsafe extern "C" fn ram_seek(reader: *mut Reader, offset: i64) -> i64 {
    let r = unsafe { &mut *reader };
    if offset < 0 || offset as u64 > r.data.len() as u64 {
        return -1;
    }
    r.pos = offset as usize;
    offset
}

/// # Safety
/// reader must be live and exclusively accessible.
#[no_mangle]
pub unsafe extern "C" fn ram_size(reader: *mut Reader) -> i64 {
    let r = unsafe { &*reader };
    r.data.len() as i64
}

/// # Safety
/// Each reader from ram_open must be closed exactly once, after its final use.
#[no_mangle]
pub unsafe extern "C" fn ram_close(reader: *mut Reader) {
    if !reader.is_null() {
        drop(unsafe { Box::from_raw(reader) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    #[test]
    fn readers_survive_release_and_seek_independently() {
        let path = CString::new("Cargo.toml").unwrap();
        let bytes = std::fs::read("Cargo.toml").unwrap();
        let len = bytes.len() as i64;
        let key = 100;
        unsafe {
            assert_eq!(ram_load(key, path.as_ptr(), len as u64 - 1), 0);
            assert!(ram_open(key).is_null());
            assert_eq!(ram_load(key, path.as_ptr(), len as u64), 1);
            let a = ram_open(key);
            let b = ram_open(key);
            assert!(!a.is_null() && !b.is_null());
            ram_release(key);
            assert!(ram_open(key).is_null());
            assert_eq!(ram_size(a), len);
            assert_eq!(ram_seek(a, len - 2), len - 2);
            assert_eq!(ram_seek(a, -1), -1);
            assert_eq!(ram_seek(a, len + 1), -1);
            let mut buf = [0; 4];
            assert_eq!(ram_read(a, buf.as_mut_ptr(), 4), 2);
            assert_eq!(buf[..2], bytes[bytes.len() - 2..]);
            assert_eq!(ram_read(a, buf.as_mut_ptr(), 4), 0);
            assert_eq!(ram_read(b, buf.as_mut_ptr(), 4), 4);
            assert_eq!(buf, bytes[..4]);
            ram_close(a);
            ram_close(b);
        }
    }
}
