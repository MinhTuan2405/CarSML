//! Lõi mô phỏng CarSML. Không phụ thuộc Godot, test chạy được không cần GPU.

pub mod gpu;
pub mod law;
pub mod lesson;
pub mod lights;
pub mod road;
pub mod save;
pub mod signals;
pub mod signs;
pub mod traffic;
pub mod units;
pub mod update;
pub mod vehicle;

/// Phiên bản lõi, dùng để phát hiện DLL cũ đi kèm bản game mới.
pub const VERSION: &str = env!("CARGO_PKG_VERSION");
