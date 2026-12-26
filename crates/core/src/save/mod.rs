//! Lưu chuyến đang chạy: nội dung (`Trip`), định dạng file (`format`), và ghi đọc an toàn trên đĩa (`store`).
//!
//! Hồ sơ, replay, lịch sử (mục 44) của các bản sau là file riêng với `kind` khác, dùng lại cùng khuôn: phiên bản, mã kiểm, chuyển
//! đổi. Thêm một mục không bắt buộc vào `Trip` thì đánh `#[serde(default)]`, không cần tăng phiên bản; đổi nghĩa, đổi tên hay bỏ mục thì
//! tăng `VERSION` và thêm một bước vào `MIGRATIONS`.

mod format;
mod store;

pub use format::{VERSION, decode, encode};
pub use store::{Loaded, TripStore};

use crate::lights::CarLights;
use crate::traffic::TrafficSnapshot;
use crate::vehicle::VehicleSnapshot;
use serde::{Deserialize, Serialize};
use std::io;

/// Chuyến đang chạy. Vị trí xe là tọa độ thế giới nằm trong `car`; `station` chỉ để biết đang ở lượt nào khi tuyến đi qua một chỗ
/// nhiều lần.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Trip {
    /// Bản game đã ghi file, chỉ để tra cứu.
    pub game_version: String,
    /// Giây Unix lúc lưu.
    pub saved_at: u64,
    /// Tên file trong `data/roads/`, không có đuôi.
    pub road: String,
    /// Tên tuyến để hiện cho người chơi.
    pub route: String,
    /// Mã tuyến trong file đường. Rỗng: file ghi trước khi có mạng đường, coi như đúng tuyến.
    #[serde(default)]
    pub route_id: String,
    /// Lý trình dọc tuyến lúc lưu, m.
    #[serde(default)]
    pub station: Option<f64>,
    /// Các đoạn đang đi khi khác tuyến trong file: người chơi chọn đường khác, hoặc GPS đã tính lại. `"-tên"` là đi ngược. Đích thì vẫn
    /// là đích của `route_id`.
    #[serde(default)]
    pub segments: Vec<String>,
    /// Tên file trong `data/vehicles/`, không có đuôi.
    pub vehicle: String,
    /// Thời gian và quãng đường của chuyến. Đồng hồ quãng đường trong `car` về 0 khi đổi hộp số giữa chuyến, số này thì không.
    pub seconds: f64,
    pub distance_m: f64,
    /// Đồng hồ của đèn tín hiệu, giây, để mở lại thì đèn đúng pha. Không có: file ghi trước khi có đèn.
    #[serde(default)]
    pub signal_seconds: Option<f64>,
    /// Mức mật độ giao thông, `id` trong `data/traffic/density.toml`. Rỗng: file ghi trước khi có các mức.
    #[serde(default)]
    pub density: String,
    pub car: VehicleSnapshot,
    pub lights: CarLights,
    /// Mọi xe do máy lái, người đi bộ và tình huống đang diễn. Không có: file ghi trước V04-05, hay lúc lưu không có giao thông; khi đó dòng xe được rải
    /// lại quanh người chơi. Không khớp dữ liệu đang có thì cũng vậy, chuyến đi vẫn tiếp tục được.
    pub traffic: Option<TrafficSnapshot>,
}

/// Vì sao một file lưu không dùng được. Chỉ để ghi log; người chơi thấy một câu chung trong `ui/texts.gd`.
#[derive(Debug)]
pub enum SaveError {
    /// Cắt cụt, sai mã kiểm, không phải JSON, thiếu mục.
    Damaged(String),
    /// Do bản game mới hơn ghi.
    Newer(u32),
    /// Đọc được nhưng tuyến hay xe trong đó không còn dùng được.
    Unusable(String),
    Io(io::Error),
}

impl std::fmt::Display for SaveError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Damaged(why) => write!(f, "file hỏng: {why}"),
            Self::Newer(version) => {
                write!(f, "định dạng {version} mới hơn bản game này ({VERSION})")
            }
            Self::Unusable(why) => write!(f, "không dùng được: {why}"),
            Self::Io(e) => write!(f, "không đọc ghi được: {e}"),
        }
    }
}

impl std::error::Error for SaveError {}

impl From<io::Error> for SaveError {
    fn from(e: io::Error) -> Self {
        Self::Io(e)
    }
}
