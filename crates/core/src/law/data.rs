//! Định dạng các file trong `data/laws/<nước>/`. Ý nghĩa từng trường ghi ở `data/laws/README.md`.

use super::date::Date;
use serde::Deserialize;
use serde_json::Value;
use std::collections::BTreeMap;

pub const VERSION: u32 = 1;
pub const MANIFEST: &str = "carsml-laws";
pub const SOURCES: &str = "carsml-law-sources";
pub const RULES: &str = "carsml-law-rules";

/// Loại đường, bối cảnh mà một dòng áp dụng. Hai mục đầu nói về mọi đường, xem `Rule::fits`.
pub const ROADS: [&str; 13] = [
    ANY_ROAD,
    NOT_EXPRESSWAY,
    EXPRESSWAY,
    "khu_dong_dan_cu",
    "ngoai_khu_dong_dan_cu",
    "duong_pho",
    "duong_nhieu_lan",
    "duong_mot_chieu",
    "nut_giao",
    "nut_co_den",
    "noi_co_vach_di_bo",
    "ham",
    "doan_co_toc_do_toi_thieu",
];
pub const ANY_ROAD: &str = "moi_duong";
pub const NOT_EXPRESSWAY: &str = "moi_duong_tru_cao_toc";
pub const EXPRESSWAY: &str = "cao_toc";

/// Xe hỏi được, và các nhóm trong bảng mà xe đó thuộc về.
pub const VEHICLES: [(&str, &[&str]); 1] = [(
    "o_to_con",
    &["o_to_con", "o_to", "moi_xe_co_gioi", "moi_phuong_tien"],
)];

/// Phần đường xe chạy, khóa `carriageway` của một dòng tốc độ mặc định.
#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Carriageway {
    /// Có dải phân cách giữa, hoặc một chiều có từ hai làn xe cơ giới.
    DuongDoi,
    /// Hai chiều chung phần đường, hoặc một chiều có một làn xe cơ giới.
    DuongHaiChieu,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Status {
    DaDoiChieu,
    ChuaDoiChieu,
}

#[derive(Clone, Debug, Deserialize)]
pub struct Manifest {
    pub format: String,
    pub version: u32,
    /// Ngày đối chiếu văn bản gần nhất: sau ngày này luật có thể đã đổi mà bảng chưa biết.
    pub checked_on: Date,
    pub files: Vec<ManifestFile>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct ManifestFile {
    pub file: String,
    pub rules: Option<usize>,
    pub da_doi_chieu: Option<usize>,
    pub chua_doi_chieu: Option<usize>,
}

/// Một văn bản trong `sources.json`.
#[derive(Clone, Debug, Deserialize)]
pub struct Document {
    pub id: String,
    pub number: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub title: String,
    pub effective_from: Option<Date>,
    pub effective_to: Option<Date>,
    pub files: Vec<SourceFile>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct SourceFile {
    pub url: String,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Rule {
    pub id: String,
    pub behaviour: String,
    pub document: String,
    pub article: String,
    pub clause: String,
    pub point: String,
    pub effective_from: Option<Date>,
    pub effective_to: Option<Date>,
    pub vehicle: String,
    pub road: String,
    pub context: String,
    pub trigger: String,
    pub exceptions: String,
    pub evidence: String,
    // Bốn trường của mức phạt không mở ra ngoài: hỏi `penalty`, để dòng chưa đối chiếu không lọt mức phạt.
    pub(super) fine_min_vnd: Option<u64>,
    pub(super) fine_max_vnd: Option<u64>,
    pub(super) points: Option<u32>,
    pub(super) extra: String,
    pub description: String,
    pub quote: String,
    pub(super) fine_quote: Option<String>,
    pub(super) points_ref: Option<String>,
    pub url: String,
    pub checked_on: Date,
    pub status: Status,
    pub unverified: String,
    #[serde(default)]
    pub params: Params,
    pub amendment: Option<Amendment>,
    pub note: Option<String>,
    pub consolidated: Option<Value>,
}

/// Số đã tách sẵn cho máy. Khóa mà bộ đọc không dùng nằm ở `other`.
#[derive(Clone, Debug, Default, Deserialize)]
pub struct Params {
    pub over_kmh_from: Option<f64>,
    pub over_kmh_to: Option<f64>,
    pub speed_kmh_from: Option<f64>,
    pub speed_kmh_to: Option<f64>,
    pub from_inclusive: Option<bool>,
    pub to_inclusive: Option<bool>,
    pub distance_m: Option<f64>,
    pub max_kmh: Option<f64>,
    pub min_kmh: Option<f64>,
    pub carriageway: Option<Carriageway>,
    #[serde(flatten)]
    pub other: BTreeMap<String, Value>,
}

/// Văn bản sau sửa điểm này: câu sửa nguyên văn, đứng cạnh câu gốc ở `quote`.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Amendment {
    pub document: String,
    pub article: String,
    pub quote: String,
    pub url: String,
    pub effect: String,
}

/// Mức phạt chính thức; chỉ dòng đã đối chiếu mới có.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Penalty<'a> {
    pub fine_min_vnd: u64,
    pub fine_max_vnd: u64,
    pub points: u32,
    /// Hậu quả thêm như tước giấy phép; rỗng là không có.
    pub extra: &'a str,
    pub fine_quote: &'a str,
    pub points_ref: &'a str,
}

impl Rule {
    pub fn verified(&self) -> bool {
        self.status == Status::DaDoiChieu
    }

    pub fn penalty(&self) -> Option<Penalty<'_>> {
        if !self.verified() {
            return None;
        }
        Some(Penalty {
            fine_min_vnd: self.fine_min_vnd?,
            fine_max_vnd: self.fine_max_vnd?,
            points: self.points.unwrap_or(0),
            extra: &self.extra,
            fine_quote: self.fine_quote.as_deref().unwrap_or(""),
            points_ref: self.points_ref.as_deref().unwrap_or(""),
        })
    }

    /// Dòng có ghi ngày hiệu lực và ngày `day` nằm trong đó, kể cả hai đầu.
    pub fn in_force(&self, day: Date) -> bool {
        self.effective_from.is_some_and(|f| f <= day) && self.effective_to.is_none_or(|t| day <= t)
    }

    /// Dòng này nói về xe thuộc các nhóm `groups`, ở nơi có các đặc điểm `place` (`None` là chưa rõ nơi: dòng nào cũng nhận).
    pub(super) fn fits(&self, groups: &[&str], place: Option<&[&str]>) -> bool {
        groups.contains(&self.vehicle.as_str())
            && place.is_none_or(|p| match self.road.as_str() {
                ANY_ROAD => true,
                NOT_EXPRESSWAY => !p.contains(&EXPRESSWAY),
                road => p.contains(&road),
            })
    }

    /// Tên chung của mọi bản theo ngày của cùng một điểm: `id` bỏ đuôi `@ngày`.
    pub fn base_id(&self) -> &str {
        self.id.split('@').next().unwrap_or(&self.id)
    }

    pub(super) fn band(&self, kind: Band) -> Option<Span> {
        let p = &self.params;
        let (from, to) = match kind {
            Band::Over => (p.over_kmh_from, p.over_kmh_to),
            Band::Speed => (p.speed_kmh_from, p.speed_kmh_to),
        };
        Some(Span {
            from: from?,
            from_in: p.from_inclusive?,
            to: to.unwrap_or(f64::INFINITY),
            to_in: p.to_inclusive?,
        })
    }
}

/// Hai loại bậc: theo số km/h vượt giới hạn, theo tốc độ đang chạy.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Band {
    Over,
    Speed,
}

#[derive(Clone, Copy, Debug)]
pub(super) struct Span {
    pub from: f64,
    pub from_in: bool,
    pub to: f64,
    pub to_in: bool,
}

impl Span {
    pub fn holds(&self, x: f64) -> bool {
        (x > self.from || (self.from_in && x == self.from))
            && (x < self.to || (self.to_in && x == self.to))
    }
}
