//! Giải nén gói game. Kiểm mọi mục trong ZIP trước, có mục nào đáng ngờ thì từ chối cả gói và không ghi gì ra đĩa.

use super::{Phase, Progress, UpdateError};
use std::collections::HashSet;
use std::fs::{self, File};
use std::io::{BufReader, Read, Write};
use std::path::{Path, PathBuf};
use zip::{CompressionMethod, ZipArchive};

/// Thư mục gốc duy nhất trong ZIP.
pub const PACKAGE_DIR: &str = "CarSML";
/// Gói thiếu một trong các mục này thì không thay bản đang chạy.
const REQUIRED: [&str; 3] = ["CarSML.exe", "CarSML.pck", "carsml_godot.dll"];
const MAX_ENTRIES: usize = 20_000;
const MAX_UNPACKED: u64 = 8 << 30;
/// Chừa lại trên ổ đĩa sau khi giải nén.
pub const SPARE_SPACE: u64 = 64 << 20;

/// Giải nén nội dung thư mục `CarSML/` trong ZIP vào `dest` (chưa có sẵn).
pub fn extract(
    zip: &Path,
    dest: &Path,
    free_bytes: u64,
    progress: &Progress,
) -> Result<(), UpdateError> {
    let mut archive = ZipArchive::new(BufReader::new(File::open(zip)?)).map_err(zip_error)?;
    let entries = check(&mut archive)?;
    let total: u64 = entries.iter().map(|e| e.size).sum();
    if free_bytes < total.saturating_add(SPARE_SPACE) {
        return Err(UpdateError::DiskFull);
    }
    progress.start(Phase::Extracting, total);
    fs::create_dir(dest)?;
    let mut buffer = vec![0; 1 << 20];
    for (i, entry) in entries.iter().enumerate() {
        let Some(relative) = &entry.path else {
            continue;
        };
        let target = dest.join(relative);
        if entry.is_dir {
            fs::create_dir_all(&target)?;
            continue;
        }
        if let Some(parent) = target.parent() {
            fs::create_dir_all(parent)?;
        }
        // Đọc quá cỡ đã khai một byte là biết gói nói dối về dung lượng.
        let mut from = archive.by_index(i).map_err(zip_error)?.take(entry.size + 1);
        let mut to = File::create_new(&target)?;
        let mut written = 0;
        loop {
            let n = from.read(&mut buffer).map_err(read_error)?;
            if n == 0 {
                break;
            }
            written += n as u64;
            if written > entry.size {
                return Err(UpdateError::BadArchive("sai dung lượng đã khai".into()));
            }
            to.write_all(&buffer[..n])?;
            progress.advance(n as u64)?;
        }
        if written != entry.size {
            return Err(UpdateError::BadArchive("thiếu dữ liệu".into()));
        }
        // Đẩy hẳn ra đĩa: ổ đầy hay lỗi ghi phải lộ ra ở đây, trước khi thay bản đang chạy.
        to.sync_all()?;
    }
    Ok(())
}

struct Entry {
    /// Đường dẫn bên trong `CarSML/`; `None` là chính thư mục gốc.
    path: Option<PathBuf>,
    size: u64,
    is_dir: bool,
}

fn check(archive: &mut ZipArchive<BufReader<File>>) -> Result<Vec<Entry>, UpdateError> {
    if archive.len() > MAX_ENTRIES {
        return Err(UpdateError::BadArchive("quá nhiều file".into()));
    }
    let mut entries = Vec::with_capacity(archive.len());
    let mut seen = HashSet::new();
    let mut total = 0u64;
    for i in 0..archive.len() {
        let file = archive.by_index_raw(i).map_err(zip_error)?;
        let name = &*file.name().map_err(zip_error)?;
        let unsafe_entry = |why: &str| UpdateError::UnsafeArchive(format!("{name:?}: {why}"));
        if file.is_symlink() {
            return Err(unsafe_entry("liên kết"));
        }
        if file.encrypted()
            || !matches!(
                file.compression(),
                CompressionMethod::Stored | CompressionMethod::Deflated
            )
        {
            return Err(UpdateError::BadArchive(format!("{name:?}: kiểu nén lạ")));
        }
        let path = safe_path(name).map_err(unsafe_entry)?;
        // Windows không phân biệt hoa thường: hai tên chỉ khác hoa thường sẽ ghi đè nhau.
        if !seen.insert(name.trim_end_matches('/').to_lowercase()) {
            return Err(unsafe_entry("trùng tên"));
        }
        total = total.saturating_add(file.size());
        entries.push(Entry {
            path,
            size: file.size(),
            is_dir: file.is_dir(),
        });
    }
    if total > MAX_UNPACKED {
        return Err(UpdateError::TooLarge);
    }
    for required in REQUIRED {
        let found = entries
            .iter()
            .any(|e| !e.is_dir && e.size > 0 && e.path.as_deref() == Some(Path::new(required)));
        if !found {
            return Err(UpdateError::BadArchive(format!("thiếu {required}")));
        }
    }
    Ok(entries)
}

/// Đổi tên trong ZIP thành đường dẫn tương đối nằm trong `CarSML/`, hoặc trả lý do từ chối.
fn safe_path(name: &str) -> Result<Option<PathBuf>, &'static str> {
    let mut parts = name.strip_suffix('/').unwrap_or(name).split('/');
    if parts.next() != Some(PACKAGE_DIR) {
        return Err("nằm ngoài thư mục CarSML");
    }
    let mut path = PathBuf::new();
    for (depth, part) in parts.enumerate() {
        if part.is_empty() || part == "." || part == ".." {
            return Err("đường dẫn thoát ra ngoài");
        }
        let bad = |c: char| c.is_control() || r#"\:*?"<>|"#.contains(c);
        if part.contains(bad) || part.ends_with(['.', ' ']) || is_device_name(part) {
            return Err("tên không dùng được trên Windows");
        }
        // Tên ở tầng ngoài cùng được script .cmd đọc, nên chỉ nhận ký tự mà cmd không hiểu thành lệnh.
        let plain = |c: char| c.is_ascii_alphanumeric() || "._- ".contains(c);
        if depth == 0 && !part.chars().all(plain) {
            return Err("tên lạ ở thư mục ngoài cùng");
        }
        path.push(part);
    }
    Ok(Some(path).filter(|p| !p.as_os_str().is_empty()))
}

/// CON, NUL, COM1... là thiết bị trên Windows dù có phần mở rộng hay không.
fn is_device_name(part: &str) -> bool {
    let stem = part.split('.').next().unwrap_or_default().trim_end();
    let stem = stem.to_ascii_uppercase();
    let numbered = |prefix: &str| {
        stem.strip_prefix(prefix)
            .is_some_and(|n| n.chars().count() == 1 && !n.starts_with(|c: char| c.is_alphabetic()))
    };
    matches!(
        stem.as_str(),
        "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$"
    ) || numbered("COM")
        || numbered("LPT")
}

fn zip_error(e: zip::result::ZipError) -> UpdateError {
    match e {
        zip::result::ZipError::Io(e) => read_error(e),
        other => UpdateError::BadArchive(other.to_string()),
    }
}

/// Lỗi khi đọc: dữ liệu nén hỏng cũng được báo dưới dạng `io::Error`.
fn read_error(e: std::io::Error) -> UpdateError {
    use std::io::ErrorKind::{InvalidData, InvalidInput, Other, UnexpectedEof};
    match e.kind() {
        InvalidData | InvalidInput | UnexpectedEof | Other => {
            UpdateError::BadArchive(e.to_string())
        }
        _ => e.into(),
    }
}

#[cfg(test)]
pub(super) mod tests {
    use super::super::testing::TempDir;
    use super::*;
    use zip::write::{SimpleFileOptions, ZipWriter};

    pub const GAME: [(&str, &str); 5] = [
        ("CarSML/", ""),
        ("CarSML/CarSML.exe", "exe mới"),
        ("CarSML/CarSML.pck", "pck mới"),
        ("CarSML/carsml_godot.dll", "dll mới"),
        ("CarSML/data/roads/đường thử.json", "{}"),
    ];

    pub fn write_zip(path: &Path, entries: &[(&str, &str)]) {
        let mut zip = ZipWriter::new(File::create(path).unwrap());
        for (name, content) in entries {
            if name.ends_with('/') {
                zip.add_directory(*name, SimpleFileOptions::default())
                    .unwrap();
            } else {
                zip.start_file(*name, SimpleFileOptions::default()).unwrap();
                zip.write_all(content.as_bytes()).unwrap();
            }
        }
        zip.finish().unwrap();
    }

    fn try_extract(entries: &[(&str, &str)], free: u64) -> (TempDir, Result<(), UpdateError>) {
        let dir = TempDir::new();
        let zip = dir.path().join("a.zip");
        write_zip(&zip, entries);
        let result = extract(&zip, &dir.path().join("new"), free, &Progress::default());
        (dir, result)
    }

    #[test]
    fn extracts_package_content() {
        let (dir, result) = try_extract(&GAME, u64::MAX);
        result.unwrap();
        let read = |p: &str| fs::read_to_string(dir.path().join("new").join(p)).unwrap();
        assert_eq!(read("CarSML.exe"), "exe mới");
        assert_eq!(read("data/roads/đường thử.json"), "{}");
    }

    #[test]
    fn dangerous_paths_reject_the_whole_archive() {
        for bad in [
            "../ngoai.txt",
            "CarSML/../ngoai.txt",
            "CarSML/data/../../ngoai.txt",
            "/etc/ngoai.txt",
            "C:/ngoai.txt",
            "CarSML/C:/ngoai.txt",
            "CarSML/..\\ngoai.txt",
            "\\\\may\\ngoai.txt",
            "CarSML//ngoai.txt",
            "CarSML/data/nul.txt",
            "CarSML/data/com1",
            "CarSML/data/a:luong_phu",
            "CarSML/data/cham.",
            "CarSML/a&calc.exe",
            "CarSML/%PATH%",
            "CarSML/CARSML.EXE",
            "carsml/x",
            "khac/x",
        ] {
            let mut entries = GAME.to_vec();
            entries.push((bad, "x"));
            let (dir, result) = try_extract(&entries, u64::MAX);
            assert_eq!(result.unwrap_err().code(), "unsafe_archive", "{bad}");
            assert!(
                !dir.path().join("new").exists(),
                "đã ghi ra đĩa trước khi từ chối {bad}"
            );
        }
    }

    #[test]
    fn symlinks_are_rejected() {
        let dir = TempDir::new();
        let path = dir.path().join("a.zip");
        let mut zip = ZipWriter::new(File::create(&path).unwrap());
        zip.add_symlink("CarSML/data", "/etc", SimpleFileOptions::default())
            .unwrap();
        zip.finish().unwrap();
        let error = extract(
            &path,
            &dir.path().join("new"),
            u64::MAX,
            &Progress::default(),
        );
        assert_eq!(error.unwrap_err().code(), "unsafe_archive");
    }

    #[test]
    fn incomplete_or_broken_archive_is_reported() {
        let (_, result) = try_extract(&GAME[..3], u64::MAX);
        assert_eq!(result.unwrap_err().code(), "bad_archive");

        let dir = TempDir::new();
        let zip = dir.path().join("a.zip");
        fs::write(&zip, "không phải zip").unwrap();
        let result = extract(
            &zip,
            &dir.path().join("new"),
            u64::MAX,
            &Progress::default(),
        );
        assert_eq!(result.unwrap_err().code(), "bad_archive");

        // Hỏng vài byte giữa dữ liệu nén của file đầu.
        write_zip(&zip, &GAME);
        let mut bytes = fs::read(&zip).unwrap();
        let at = bytes.windows(4).rposition(|w| w == b"PK\x03\x04").unwrap() - 6;
        bytes[at] ^= 0xff;
        fs::write(&zip, bytes).unwrap();
        let result = extract(
            &zip,
            &dir.path().join("new"),
            u64::MAX,
            &Progress::default(),
        );
        assert_eq!(result.unwrap_err().code(), "bad_archive");
    }

    #[test]
    fn needs_free_space_before_writing() {
        let (dir, result) = try_extract(&GAME, 1 << 20);
        assert_eq!(result.unwrap_err().code(), "disk_full");
        assert!(!dir.path().join("new").exists());
    }
}
