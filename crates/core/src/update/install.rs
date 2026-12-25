//! Thư mục tạm cạnh game và bước thay file. Game đang chạy không tự thay được chính nó trên Windows, nên việc đổi file do
//! `apply.cmd` làm sau khi game thoát.
//!
//! Trong thư mục cài game:
//! ```text
//! update-tmp/
//!   carsml-update.txt   dấu nhận biết: chỉ xóa thư mục có file này
//!   download.zip        file đang tải
//!   new/                bản mới đã giải nén
//!   old/                bản cũ, để khôi phục
//!   files.txt           các mục cần thay, một dòng một tên
//!   running.lock        game giữ mở cho tới khi thoát
//!   apply.cmd, state.txt
//! ```

use super::UpdateError;
use std::collections::HashSet;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

const STAGING_DIR: &str = "update-tmp";
const MARKER: &str = "carsml-update.txt";
const FILES: &str = "files.txt";
const STATE: &str = "state.txt";
pub const NEW_DIR: &str = "new";
pub const DOWNLOAD_NAME: &str = "download.zip";
pub const LOCK_NAME: &str = "running.lock";
pub const HELPER_NAME: &str = "apply.cmd";
const HELPER: &str = include_str!("apply.cmd");
const EXE: &str = "CarSML.exe";
/// Mọi file của gói, mỗi dòng một đường dẫn kiểu Windows, do `scripts/package/stage.sh` ghi. Bộ gỡ (`installer/carsml.nsi`) chỉ xóa file có
/// tên trong này.
const FILE_LIST: &str = "CarSML-files.txt";
/// Có file này cạnh exe nghĩa là game được cài bằng bộ cài.
#[cfg(windows)]
const UNINSTALLER: &str = "CarSML-go-cai-dat.exe";

/// Kết quả lần thay file trước, do `apply.cmd` ghi lại.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LastRun {
    Updated,
    /// Không thay được, đã trả lại bản cũ, hoặc chưa đụng tới file nào.
    KeptOld,
    /// Bị ngắt giữa chừng hoặc không trả lại được bản cũ: nên tải lại cả gói.
    Broken,
}

impl LastRun {
    pub fn code(self) -> &'static str {
        match self {
            Self::Updated => "updated",
            Self::KeptOld => "kept_old",
            Self::Broken => "broken",
        }
    }
}

/// Tạo thư mục tạm trống trong thư mục cài game.
pub fn prepare_staging(install_dir: &Path) -> Result<PathBuf, UpdateError> {
    let staging = install_dir.join(STAGING_DIR);
    clear(&staging)?;
    fs::create_dir(&staging)?;
    fs::write(
        staging.join(MARKER),
        "CarSML đang cập nhật. Xóa được thư mục này khi game đã tắt.\r\n",
    )?;
    Ok(staging)
}

/// Viết `apply.cmd` và danh sách mục cần thay: mọi thứ ở tầng ngoài cùng của bản mới, exe sau cùng.
pub fn write_helper(staging: &Path) -> Result<(), UpdateError> {
    let mut names = Vec::new();
    for entry in fs::read_dir(staging.join(NEW_DIR))? {
        let name = entry?.file_name();
        let name = name
            .to_str()
            .ok_or_else(|| UpdateError::UnsafeArchive(format!("{name:?}")))?;
        if name.eq_ignore_ascii_case(STAGING_DIR) {
            return Err(UpdateError::UnsafeArchive(name.to_owned()));
        }
        names.push(name.to_owned());
    }
    names.sort_by_key(|name| (name == EXE, name.clone()));
    fs::write(staging.join(FILES), names.join("\r\n") + "\r\n")?;
    fs::write(staging.join(HELPER_NAME), HELPER.replace('\n', "\r\n"))?;
    Ok(())
}

/// Đọc kết quả lần cập nhật trước rồi dọn thư mục tạm. `None` khi trước đó không thay file.
/// Lần trước hỏng giữa chừng thì giữ thư mục lại, vì trong `old/` có thể còn file của bản cũ.
pub fn take_last_run(install_dir: &Path) -> Option<LastRun> {
    let staging = install_dir.join(STAGING_DIR);
    if !staging.join(MARKER).is_file() {
        return None;
    }
    let state = fs::read_to_string(staging.join(STATE)).ok();
    let last = match state.as_deref().map(str::trim) {
        Some("ok") => Some(LastRun::Updated),
        Some("rolled_back" | "still_running") => Some(LastRun::KeptOld),
        Some(_) => return Some(LastRun::Broken),
        None => None,
    };
    if last == Some(LastRun::Updated) {
        // Hỏng thì chỉ là bộ gỡ để sót file cũ, không đáng làm hỏng việc mở game.
        let _ = keep_old_files_listed(install_dir, &staging);
        show_version_in_apps(install_dir);
    }
    // Dọn không hết (file còn bị giữ) thì lần mở sau dọn tiếp.
    let _ = clear(&staging);
    last
}

/// `apply.cmd` chỉ thay những mục có trong bản mới, nên file ở tầng ngoài mà bản mới bỏ đi vẫn còn trên đĩa. Chép tên chúng từ danh sách
/// của bản cũ sang danh sách mới để bộ gỡ vẫn biết đó là file của game.
fn keep_old_files_listed(install_dir: &Path, staging: &Path) -> io::Result<()> {
    let old = fs::read_to_string(staging.join("old").join(FILE_LIST))?;
    let mut list = fs::read_to_string(install_dir.join(FILE_LIST))?;
    let known: HashSet<String> = list.lines().map(str::to_ascii_lowercase).collect();
    let left: Vec<&str> = old
        .lines()
        .filter(|line| !line.is_empty() && !known.contains(&line.to_ascii_lowercase()))
        .filter(|line| install_dir.join(line.replace('\\', "/")).is_file())
        .collect();
    if left.is_empty() {
        return Ok(());
    }
    for line in left {
        list += &format!("{line}\r\n");
    }
    let temp = staging.join(FILE_LIST);
    fs::write(&temp, list)?;
    fs::rename(temp, install_dir.join(FILE_LIST))
}

/// Mục "Apps" của Windows hiện version mà bộ cài đã ghi; tự cập nhật xong thì sửa cho đúng bản đang có. Bản giải nén từ ZIP không có mục đó.
#[cfg(windows)]
fn show_version_in_apps(install_dir: &Path) {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const KEY: &str = r"HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\CarSML";

    if !install_dir.join(UNINSTALLER).is_file() {
        return;
    }
    // Đường dẫn đầy đủ, để không chạy nhầm một reg.exe nằm cạnh game.
    let system = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
    let reg = |args: &[&str]| {
        std::process::Command::new(format!(r"{system}\System32\reg.exe"))
            .args(args)
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .creation_flags(CREATE_NO_WINDOW)
            .status()
            .is_ok_and(|status| status.success())
    };
    if reg(&["query", KEY]) {
        reg(&[
            "add",
            KEY,
            "/v",
            "DisplayVersion",
            "/d",
            crate::VERSION,
            "/f",
        ]);
    }
}

#[cfg(not(windows))]
fn show_version_in_apps(_install_dir: &Path) {}

/// Xóa thư mục tạm của lần trước. Thư mục trùng tên mà không có dấu của game thì không đụng vào.
fn clear(staging: &Path) -> io::Result<()> {
    if !staging.exists() {
        return Ok(());
    }
    let marker = staging.join(MARKER);
    if !marker.is_file() {
        return Err(io::Error::new(
            io::ErrorKind::AlreadyExists,
            format!("thư mục {STAGING_DIR} không phải do game tạo"),
        ));
    }
    // state.txt xóa trước để không báo lại kết quả cũ, dấu nhận biết xóa sau cùng để lần sau còn dọn tiếp được.
    match fs::remove_file(staging.join(STATE)) {
        Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e),
        _ => {}
    }
    for entry in fs::read_dir(staging)? {
        let entry = entry?;
        if entry.file_name() == MARKER {
            continue;
        }
        if entry.file_type()?.is_dir() {
            fs::remove_dir_all(entry.path())?;
        } else {
            fs::remove_file(entry.path())?;
        }
    }
    fs::remove_file(marker)?;
    fs::remove_dir(staging)
}

#[cfg(test)]
mod tests {
    use super::super::archive::tests::{GAME, write_zip};
    use super::super::testing::TempDir;
    use super::super::{Progress, prepare};
    use super::*;
    use sha2::{Digest, Sha256};

    fn sums_of(zip: &Path) -> String {
        let hash = Sha256::digest(fs::read(zip).unwrap());
        let hex: String = hash.iter().map(|b| format!("{b:02x}")).collect();
        format!("{hex}  CarSML-v0.2.0-win64.zip\n")
    }

    #[test]
    fn prepares_new_version_beside_the_game() {
        let dir = TempDir::new();
        let staging = prepare_staging(dir.path()).unwrap();
        let zip = staging.join(DOWNLOAD_NAME);
        write_zip(&zip, &GAME);
        let sums = sums_of(&zip);
        let progress = Progress::default();
        prepare(
            &staging,
            "CarSML-v0.2.0-win64.zip",
            &sums,
            u64::MAX,
            &progress,
        )
        .unwrap();
        assert_eq!(progress.fraction(), 1.0);
        assert_eq!(
            fs::read_to_string(staging.join(FILES)).unwrap(),
            "CarSML.pck\r\ncarsml_godot.dll\r\ndata\r\nCarSML.exe\r\n"
        );
        assert!(!zip.exists());
        let helper = fs::read_to_string(staging.join(HELPER_NAME)).unwrap();
        assert!(
            helper.is_ascii(),
            "cmd đọc file theo bảng mã của máy, chỉ dùng ASCII"
        );
        assert!(helper.lines().count() > 20 && !helper.replace("\r\n", "").contains('\n'));
        assert!(helper.contains(&format!("set \"S={STAGING_DIR}\"")));
    }

    #[test]
    fn wrong_checksum_extracts_nothing() {
        let dir = TempDir::new();
        let staging = prepare_staging(dir.path()).unwrap();
        let zip = staging.join(DOWNLOAD_NAME);
        write_zip(&zip, &GAME);
        let sums = sums_of(&zip);
        fs::write(&zip, "khác").unwrap();
        let name = "CarSML-v0.2.0-win64.zip";
        let error = prepare(&staging, name, &sums, u64::MAX, &Progress::default()).unwrap_err();
        assert_eq!(error.code(), "checksum");
        assert!(!staging.join(NEW_DIR).exists() && !staging.join(HELPER_NAME).exists());
    }

    #[test]
    fn last_run_is_reported_once_and_cleaned() {
        let dir = TempDir::new();
        assert_eq!(take_last_run(dir.path()), None);
        for (state, expected) in [
            ("ok\r\n", LastRun::Updated),
            ("rolled_back", LastRun::KeptOld),
            ("still_running", LastRun::KeptOld),
        ] {
            let staging = prepare_staging(dir.path()).unwrap();
            fs::create_dir(staging.join("old")).unwrap();
            fs::write(staging.join(STATE), state).unwrap();
            assert_eq!(take_last_run(dir.path()), Some(expected));
            assert!(!staging.exists());
            assert_eq!(take_last_run(dir.path()), None);
        }
        // Tải dở rồi tắt game: dọn đi, không báo gì.
        let staging = prepare_staging(dir.path()).unwrap();
        fs::write(staging.join(DOWNLOAD_NAME), "dở").unwrap();
        assert_eq!(take_last_run(dir.path()), None);
        assert!(!staging.exists());
    }

    #[test]
    fn files_dropped_by_the_new_version_stay_known_to_the_uninstaller() {
        let dir = TempDir::new();
        let staging = prepare_staging(dir.path()).unwrap();
        fs::create_dir(staging.join("old")).unwrap();
        fs::write(staging.join(STATE), "ok").unwrap();
        // cu.txt còn trên đĩa; data của bản cũ đã được thay cả thư mục nên data\\cu.json không còn.
        let old = "CarSML.exe\r\ncu.txt\r\ndata\\cu.json\r\n";
        fs::write(staging.join("old").join(FILE_LIST), old).unwrap();
        let new = "carsml.exe\r\nmoi.txt\r\n";
        fs::write(dir.path().join(FILE_LIST), new).unwrap();
        for file in ["CarSML.exe", "cu.txt", "moi.txt", "của người chơi.txt"] {
            fs::write(dir.path().join(file), "").unwrap();
        }
        assert_eq!(take_last_run(dir.path()), Some(LastRun::Updated));
        let list = fs::read_to_string(dir.path().join(FILE_LIST)).unwrap();
        assert_eq!(list, format!("{new}cu.txt\r\n"));
        assert!(!staging.exists());
    }

    #[test]
    fn interrupted_swap_keeps_the_old_files() {
        let dir = TempDir::new();
        let staging = prepare_staging(dir.path()).unwrap();
        fs::create_dir(staging.join("old")).unwrap();
        fs::write(staging.join("old/CarSML.pck"), "cũ").unwrap();
        for state in ["swapping", "broken"] {
            fs::write(staging.join(STATE), state).unwrap();
            assert_eq!(take_last_run(dir.path()), Some(LastRun::Broken));
            assert!(staging.join("old/CarSML.pck").exists());
        }
        // Cập nhật lại lần nữa thì thay trọn gói nên dọn được.
        prepare_staging(dir.path()).unwrap();
        assert!(!staging.join("old").exists());
    }

    #[test]
    fn foreign_folder_with_the_same_name_is_left_alone() {
        let dir = TempDir::new();
        let staging = dir.path().join(STAGING_DIR);
        fs::create_dir(&staging).unwrap();
        fs::write(staging.join("anh.jpg"), "của người chơi").unwrap();
        assert_eq!(prepare_staging(dir.path()).unwrap_err().code(), "io");
        assert_eq!(take_last_run(dir.path()), None);
        assert!(staging.join("anh.jpg").exists());
    }
}
