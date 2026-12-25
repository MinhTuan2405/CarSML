//! Bảng mật độ, đọc từ `data/traffic/density.toml`: mỗi mức là số xe trên mỗi km làn của từng khu, và tỉ lệ các loại xe.

use super::spec::Spec;
use crate::road::Network;
use crate::road::data::{Class, Zone};
use serde::Deserialize;
use std::collections::BTreeMap;

/// Khu của một đường, theo cách bảng mật độ chia.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Region {
    TrungTam,
    DanCu,
    VenDo,
    NgoaiThanh,
    DongTrong,
    DuongDan,
    CaoToc,
}

impl Region {
    pub const COUNT: usize = 7;

    pub fn of(class: Class, zone: Zone) -> Self {
        match (class, zone) {
            (Class::Expressway, _) => Self::CaoToc,
            (Class::Ramp, _) => Self::DuongDan,
            (_, Zone::TrungTam) => Self::TrungTam,
            (_, Zone::DanCu) => Self::DanCu,
            (_, Zone::VenDo) => Self::VenDo,
            (_, Zone::NgoaiThanh) => Self::NgoaiThanh,
            (_, Zone::DongTrong) => Self::DongTrong,
        }
    }
}

/// Số xe trên mỗi km làn ở từng khu.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PerRegion {
    trung_tam: f64,
    dan_cu: f64,
    ven_do: f64,
    ngoai_thanh: f64,
    dong_trong: f64,
    #[serde(default)]
    duong_dan: f64,
    #[serde(default)]
    cao_toc: f64,
}

impl PerRegion {
    pub fn each(&self) -> [f64; Region::COUNT] {
        [
            self.trung_tam,
            self.dan_cu,
            self.ven_do,
            self.ngoai_thanh,
            self.dong_trong,
            self.duong_dan,
            self.cao_toc,
        ]
    }
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Level {
    pub id: String,
    pub cars: PerRegion,
    pub bikes: PerRegion,
    /// Loại xe -> tỉ lệ.
    pub shares: BTreeMap<String, f64>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Density {
    pub default: String,
    pub levels: Vec<Level>,
}

impl Density {
    /// `spec` để kiểm bảng tỉ lệ có đủ mọi loại xe.
    pub fn from_toml(text: &str, spec: &Spec) -> Result<Self, String> {
        let density: Self = toml::from_str(text).map_err(|e| e.to_string())?;
        density.check(spec)?;
        Ok(density)
    }

    pub fn find(&self, id: &str) -> Option<&Level> {
        self.levels.iter().find(|l| l.id == id)
    }

    fn check(&self, spec: &Spec) -> Result<(), String> {
        if self.find(&self.default).is_none() {
            return Err(format!("mức mặc định \"{}\" không có", self.default));
        }
        for (n, level) in self.levels.iter().enumerate() {
            let id = &level.id;
            if self.levels[..n].iter().any(|l| l.id == *id) {
                return Err(format!("mức \"{id}\" khai hai lần"));
            }
            let numbers = level.cars.each().into_iter().chain(level.bikes.each());
            if numbers
                .chain(level.shares.values().copied())
                .any(|v| !(0.0..=200.0).contains(&v))
            {
                return Err(format!("mức \"{id}\" có số ngoài khoảng 0 tới 200"));
            }
            if level.bikes.duong_dan > 0.0 || level.bikes.cao_toc > 0.0 {
                return Err(format!(
                    "mức \"{id}\": xe máy không được lên đường dẫn, cao tốc"
                ));
            }
            let known = |m: &String| spec.find(m).is_some();
            if !level.shares.keys().all(known) || level.shares.len() != spec.vehicles.len() {
                return Err(format!(
                    "mức \"{id}\": `shares` phải có đúng mọi loại xe của vehicles.toml"
                ));
            }
            for bike in [false, true] {
                let of = spec.vehicles.iter().filter(|v| v.bike.is_some() == bike);
                if of.map(|v| level.shares[&v.model]).sum::<f64>() <= 0.0 {
                    return Err(format!("mức \"{id}\": tổng `shares` phải lớn hơn 0"));
                }
            }
        }
        Ok(())
    }
}

/// Km làn ở từng khu của một mạng.
pub fn lane_km(net: &Network) -> [f64; Region::COUNT] {
    let mut out = [0.0; Region::COUNT];
    for seg in &net.segments {
        let lanes = seg.lanes(1) + seg.lanes(-1);
        out[Region::of(seg.class, seg.zone) as usize] += seg.length() * lanes as f64 / 1000.0;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read(path: &str) -> String {
        let root = env!("CARGO_MANIFEST_DIR");
        std::fs::read_to_string(format!("{root}/../../data/{path}")).unwrap()
    }

    /// Sáu mức của mục 26, mức sau đông hơn mức trước ở mọi khu; mức thường giữ số xe quanh mức mà các bài 30 phút trước V04-04 đã chạy.
    #[test]
    fn the_shipped_levels_grow_from_empty_to_jammed() {
        let spec = Spec::from_toml(&read("traffic/vehicles.toml")).unwrap();
        let density = Density::from_toml(&read("traffic/density.toml"), &spec).unwrap();
        let ids: Vec<&str> = density.levels.iter().map(|l| l.id.as_str()).collect();
        assert_eq!(
            ids,
            ["vang", "thua", "binh_thuong", "dong", "cao_diem", "un_tac"]
        );
        for pair in density.levels.windows(2) {
            let more =
                |a: PerRegion, b: PerRegion| a.each().iter().zip(b.each()).all(|(a, b)| *a <= b);
            assert!(more(pair[0].cars, pair[1].cars) && more(pair[0].bikes, pair[1].bikes));
        }
        let net = Network::from_json(&read("roads/ha_noi_hai_phong_01.json")).unwrap();
        let km = lane_km(&net);
        println!("km làn: {km:.2?}");
        for level in &density.levels {
            let total = |of: PerRegion| of.each().iter().zip(km).map(|(d, km)| d * km).sum::<f64>();
            println!(
                "{}: {:.0} ô tô, {:.0} xe máy",
                level.id,
                total(level.cars),
                total(level.bikes)
            );
        }
    }

    #[test]
    fn nonsense_is_refused() {
        let spec = Spec::from_toml(&read("traffic/vehicles.toml")).unwrap();
        let text = read("traffic/density.toml");
        for (from, to) in [
            ("default = \"binh_thuong\"", "default = \"khong_co\""),
            ("id = \"thua\"", "id = \"vang\""),
            ("citybus = 2, ", ""),
            ("cars = { trung_tam = 2,", "cars = { trung_tam = -2,"),
            (
                "bikes = { trung_tam = 4,",
                "bikes = { cao_toc = 4, trung_tam = 4,",
            ),
            (
                "bikes = { trung_tam = 4,",
                "bikes = { bien = 4, trung_tam = 4,",
            ),
        ] {
            assert_eq!(text.matches(from).count(), 1, "{from}");
            assert!(
                Density::from_toml(&text.replace(from, to), &spec).is_err(),
                "{to}"
            );
        }
    }
}
