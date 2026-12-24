//! Tự cập nhật: đọc thông tin bản phát hành, so phiên bản, kiểm checksum, giải nén an toàn, chuẩn bị thay file.
//! Không tải mạng ở đây; Godot tải rồi đưa nội dung hoặc đường dẫn file vào.

mod archive;
mod checksum;
mod install;
mod release;
mod source;

pub use install::{DOWNLOAD_NAME, HELPER_NAME, LOCK_NAME, LastRun, prepare_staging, take_last_run};
pub use release::{Offer, find_update};
pub use source::{Source, UrlPolicy};

use install::NEW_DIR;
use std::io;
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU64, Ordering};

/// Lỗi cập nhật. Giao diện đổi `code()` thành câu tiếng Việt; phần chữ trong lỗi chỉ để ghi log.
#[derive(Debug)]
pub enum UpdateError {
    /// File cấu hình nguồn cập nhật hỏng hoặc trỏ tới địa chỉ không được phép.
    Config(String),
    /// Trả lời của máy chủ không đọc được.
    BadRelease(String),
    /// Bản phát hành thiếu file ZIP hoặc SHA256SUMS đúng quy ước.
    MissingAsset(String),
    TooLarge,
    /// Có SHA256SUMS nhưng không có dòng nào cho file ZIP.
    NoChecksum,
    ChecksumMismatch,
    /// ZIP hỏng hoặc thiếu file bắt buộc.
    BadArchive(String),
    /// ZIP có đường dẫn thoát ra ngoài, liên kết hoặc tên không dùng được trên Windows.
    UnsafeArchive(String),
    DiskFull,
    Cancelled,
    Io(io::Error),
}

impl UpdateError {
    pub fn code(&self) -> &'static str {
        match self {
            Self::Config(_) => "config",
            Self::BadRelease(_) => "bad_release",
            Self::MissingAsset(_) => "missing_asset",
            Self::TooLarge => "too_large",
            Self::NoChecksum => "no_checksum",
            Self::ChecksumMismatch => "checksum",
            Self::BadArchive(_) => "bad_archive",
            Self::UnsafeArchive(_) => "unsafe_archive",
            Self::DiskFull => "disk_full",
            Self::Cancelled => "cancelled",
            Self::Io(_) => "io",
        }
    }
}

impl std::fmt::Display for UpdateError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Config(s)
            | Self::BadRelease(s)
            | Self::MissingAsset(s)
            | Self::BadArchive(s)
            | Self::UnsafeArchive(s) => write!(f, "{}: {s}", self.code()),
            Self::Io(e) => write!(f, "io: {e}"),
            _ => f.write_str(self.code()),
        }
    }
}

impl std::error::Error for UpdateError {}

impl From<io::Error> for UpdateError {
    fn from(e: io::Error) -> Self {
        match e.kind() {
            io::ErrorKind::StorageFull | io::ErrorKind::QuotaExceeded => Self::DiskFull,
            _ => Self::Io(e),
        }
    }
}

/// Việc đang làm trong lúc chuẩn bị thay bản.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Phase {
    Waiting = 0,
    Verifying = 1,
    Extracting = 2,
}

/// Tiến độ của việc đang chạy ở luồng khác, đọc và hủy được từ luồng chính.
#[derive(Default)]
pub struct Progress {
    phase: AtomicU8,
    done: AtomicU64,
    total: AtomicU64,
    cancelled: AtomicBool,
}

impl Progress {
    pub fn cancel(&self) {
        self.cancelled.store(true, Ordering::Relaxed);
    }

    pub fn phase(&self) -> Phase {
        match self.phase.load(Ordering::Relaxed) {
            1 => Phase::Verifying,
            2 => Phase::Extracting,
            _ => Phase::Waiting,
        }
    }

    /// Phần đã xong của việc đang làm, 0..1.
    pub fn fraction(&self) -> f64 {
        let total = self.total.load(Ordering::Relaxed);
        if total == 0 {
            return 0.0;
        }
        (self.done.load(Ordering::Relaxed) as f64 / total as f64).min(1.0)
    }

    fn start(&self, phase: Phase, total: u64) {
        self.done.store(0, Ordering::Relaxed);
        self.total.store(total, Ordering::Relaxed);
        self.phase.store(phase as u8, Ordering::Relaxed);
    }

    /// Ghi nhận thêm `bytes` đã xử lý; trả lỗi nếu người chơi đã hủy.
    fn advance(&self, bytes: u64) -> Result<(), UpdateError> {
        self.done.fetch_add(bytes, Ordering::Relaxed);
        if self.cancelled.load(Ordering::Relaxed) {
            return Err(UpdateError::Cancelled);
        }
        Ok(())
    }
}

/// Chỗ trống tối thiểu trước khi tải: file ZIP, bản giải nén cỡ tương đương, và một ít dự phòng. Dung lượng giải nén thật
/// được kiểm lại sau khi mở ZIP.
pub fn space_to_download(zip_bytes: u64) -> u64 {
    zip_bytes
        .saturating_mul(2)
        .saturating_add(archive::SPARE_SPACE)
}

/// Kiểm checksum file ZIP đã tải trong `staging`, giải nén rồi viết script thay file. Chạy lâu nên gọi ở luồng khác.
/// `free_bytes` là chỗ trống trên ổ đĩa.
pub fn prepare(
    staging: &Path,
    zip_name: &str,
    sums: &str,
    free_bytes: u64,
    progress: &Progress,
) -> Result<(), UpdateError> {
    let zip = staging.join(DOWNLOAD_NAME);
    let expected = checksum::digest_for(sums, zip_name)?;
    checksum::verify_file(&zip, &expected, progress)?;
    archive::extract(&zip, &staging.join(NEW_DIR), free_bytes, progress)?;
    install::write_helper(staging)?;
    // Không cần nữa, trả lại chỗ trống.
    std::fs::remove_file(&zip)?;
    Ok(())
}

/// Thư mục tạm riêng cho từng test, tự xóa khi xong.
#[cfg(test)]
pub(crate) mod testing {
    use std::path::{Path, PathBuf};
    use std::sync::atomic::{AtomicU32, Ordering};

    pub struct TempDir(PathBuf);

    impl TempDir {
        pub fn new() -> Self {
            static NEXT: AtomicU32 = AtomicU32::new(0);
            let n = NEXT.fetch_add(1, Ordering::Relaxed);
            let dir = std::env::temp_dir().join(format!("carsml-thử {}-{n}", std::process::id()));
            std::fs::create_dir_all(&dir).unwrap();
            Self(dir)
        }

        pub fn path(&self) -> &Path {
            &self.0
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn full_disk_has_its_own_code() {
        let full = UpdateError::from(io::Error::from(io::ErrorKind::StorageFull));
        assert_eq!(full.code(), "disk_full");
        let other = UpdateError::from(io::Error::from(io::ErrorKind::PermissionDenied));
        assert_eq!(other.code(), "io");
    }

    #[test]
    fn progress_reports_fraction_and_cancel() {
        let p = Progress::default();
        assert_eq!(p.fraction(), 0.0);
        p.start(Phase::Extracting, 200);
        assert_eq!(p.phase(), Phase::Extracting);
        p.advance(50).unwrap();
        assert_eq!(p.fraction(), 0.25);
        p.cancel();
        assert!(matches!(p.advance(1), Err(UpdateError::Cancelled)));
    }
}
