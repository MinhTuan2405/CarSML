//! Thư viện biển báo `data/signs/signs.json`: đọc và kiểm từng biển. Ý nghĩa các trường ghi ở `data/signs/README.md`.

use serde::Deserialize;
use std::collections::BTreeMap;

pub const FORMAT: &str = "carsml-signs";
pub const VERSION: u32 = 1;
/// Cỡ biển theo loại đường, khóa của `z_mm`.
pub const SIZES: [&str; 4] = ["cao_toc", "duong_doi", "thong_thuong", "do_thi"];
pub const MOUNTS: [&str; 4] = ["post", "gantry", "below", "gore"];
/// Các hình mũi tên dùng được trong biển chỉ hướng.
pub const ARROWS: [&str; 5] = ["up", "left", "right", "up_left", "up_right"];

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Library {
    pub format: String,
    pub version: u32,
    pub source: Source,
    pub notes: Vec<String>,
    pub colors_srgb: BTreeMap<String, String>,
    /// Cạnh ô lưới z (mm) của từng nhóm kích thước theo loại đường.
    pub z_mm: BTreeMap<String, BTreeMap<String, f64>>,
    pub z_notes: Vec<String>,
    pub mounting: Mounting,
    pub signs: Vec<Sign>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Source {
    pub document: String,
    pub published: String,
    pub url: String,
    pub read_on: String,
}

/// Quy định chung về cột, độ cao, khoảng cách tới mép đường.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Mounting {
    pub bottom_m: BTreeMap<String, f64>,
    pub edge_min_m: f64,
    pub edge_max_m: f64,
    pub edge_far_m: f64,
    pub gap_m: f64,
    pub max_per_post: usize,
    pub order: Vec<String>,
    pub post_diameter_m: f64,
    pub gantry_bottom_m: BTreeMap<String, f64>,
    pub gantry_foot_min_m: f64,
    pub article: String,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Sign {
    pub code: String,
    pub name: String,
    pub category: String,
    pub shape: String,
    pub colors: Colors,
    pub symbol: String,
    pub dimensions: Dimensions,
    pub placement: Placement,
    pub orientation: String,
    pub effective_direction: String,
    pub effective_area: String,
    pub lane_applicability: String,
    pub vehicle_applicability: String,
    pub time_applicability: String,
    /// Mã các biển phụ hay đi kèm.
    pub supplementary: Vec<String>,
    pub legal_reference: Reference,
    pub version: String,
    pub validation_status: Status,
    /// Trường nào chưa đối chiếu và vì sao.
    pub unverified: Vec<String>,
    /// Biển có số thay đổi được.
    pub value: Option<Value>,
    /// Biển có chữ: cách xếp chữ, xem `game/world/signs/panel.gd`.
    pub layout: Option<String>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Colors {
    pub ground: String,
    pub border: String,
    pub symbol: String,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Dimensions {
    pub width: f64,
    pub height: f64,
    /// `z` (nhân với `z_mm`) hoặc `cm`.
    pub unit: String,
    /// Nhóm trong `z_mm`; `fixed` là cỡ cố định, `fit` là rộng theo chữ.
    pub table: String,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Placement {
    pub mount: String,
    pub rule: String,
    /// Đặt trước chỗ báo hiệu bao nhiêu mét, khi quy chuẩn cho con số.
    pub ahead_m: Option<[f64; 2]>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Reference {
    pub document: String,
    pub article: String,
    pub figure: String,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Status {
    DaDoiChieu,
    ChuaDoiChieu,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Value {
    pub kind: String,
    pub allowed: Vec<f64>,
}

impl Library {
    /// Đọc và kiểm; trả mọi lỗi cùng lúc.
    pub fn from_json(text: &str) -> Result<Self, Vec<String>> {
        let lib: Self =
            serde_json::from_str(text).map_err(|e| vec![format!("JSON không đọc được: {e}")])?;
        let problems = lib.problems();
        if problems.is_empty() {
            Ok(lib)
        } else {
            Err(problems)
        }
    }

    pub fn find(&self, code: &str) -> Option<&Sign> {
        self.signs.iter().find(|s| s.code == code)
    }

    fn problems(&self) -> Vec<String> {
        let mut out = Vec::new();
        if self.format != FORMAT || self.version != VERSION {
            out.push(format!("cần format \"{FORMAT}\" bản {VERSION}"));
        }
        for (table, sizes) in &self.z_mm {
            if SIZES
                .iter()
                .any(|s| sizes.get(*s).is_none_or(|v| *v <= 0.0))
            {
                out.push(format!("z_mm/{table}: thiếu cỡ của một loại đường"));
            }
        }
        for size in SIZES {
            if !self.mounting.bottom_m.contains_key(size) {
                out.push(format!("mounting/bottom_m: thiếu \"{size}\""));
            }
        }
        for (i, s) in self.signs.iter().enumerate() {
            let mut bad = |reason: String| out.push(format!("biển \"{}\": {reason}", s.code));
            if self.signs[..i].iter().any(|o| o.code == s.code) {
                bad("trùng mã".into());
            }
            for color in [&s.colors.ground, &s.colors.border, &s.colors.symbol] {
                if color != "none" && !self.colors_srgb.contains_key(color) {
                    bad(format!("không có màu \"{color}\""));
                }
            }
            let texts = [
                ("name", &s.name),
                ("category", &s.category),
                ("symbol", &s.symbol),
                ("placement", &s.placement.rule),
                ("orientation", &s.orientation),
                ("effective_direction", &s.effective_direction),
                ("effective_area", &s.effective_area),
                ("lane_applicability", &s.lane_applicability),
                ("vehicle_applicability", &s.vehicle_applicability),
                ("time_applicability", &s.time_applicability),
                ("legal_reference", &s.legal_reference.article),
                ("version", &s.version),
            ];
            for (key, _) in texts.iter().filter(|(_, v)| v.trim().is_empty()) {
                bad(format!("{key} bỏ trống"));
            }
            let d = &s.dimensions;
            let known = match d.unit.as_str() {
                "z" => self.z_mm.contains_key(&d.table),
                "cm" => d.table == "fixed" || d.table == "fit",
                _ => false,
            };
            if !known || d.width <= 0.0 || d.height <= 0.0 {
                bad("dimensions sai đơn vị, nhóm hoặc số".into());
            }
            if !MOUNTS.contains(&s.placement.mount.as_str()) {
                bad(format!("không có kiểu đặt \"{}\"", s.placement.mount));
            }
            // Không ghi là đã đối chiếu khi còn trường chưa đối chiếu.
            if (s.validation_status == Status::DaDoiChieu) != s.unverified.is_empty() {
                bad("validation_status không khớp với unverified".into());
            }
        }
        out
    }
}
