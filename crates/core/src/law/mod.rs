//! Bộ đọc luật giao thông: bảng `data/laws/<nước>/` và câu trả lời "ngày đó, xe đó, nơi đó thì quy định nào đang hiệu lực".
//! Không biết gì về người chơi hay giao diện. Đổi văn bản là sửa file dữ liệu: số hiệu, điều khoản, mức tiền không nằm trong mã.
//!
//! Dòng `chua_doi_chieu` vẫn được trả về để nhắc kỹ năng, nhưng `Rule::penalty` của nó luôn là `None`.

mod check;
mod data;
mod date;

pub use data::{
    Amendment, Carriageway, Document, EXPRESSWAY, Params, Penalty, ROADS, Rule, Status, VEHICLES,
};
pub use date::Date;

use data::{Band, MANIFEST, Manifest, RULES, SOURCES, VERSION};
use serde_json::Value;
use std::collections::BTreeSet;
use std::path::Path;

#[derive(Clone, Debug)]
pub struct Laws {
    checked_on: Date,
    documents: Vec<Document>,
    rules: Vec<Rule>,
}

/// Vì sao không trả lời được. Không bao giờ lấy tạm bản luật của ngày khác.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NoAnswer {
    /// Không dòng nào của hành vi này có hiệu lực ngày đó.
    NoData(Date),
    UnknownBehaviour(String),
    UnknownVehicle(String),
    UnknownRoad(String),
}

/// Tốc độ mặc định khi không có biển. Trên cao tốc, `max` là mức trần của biển, vì cao tốc luôn phải có biển.
#[derive(Clone, Copy, Debug)]
pub struct SpeedLimit<'a> {
    pub max: Option<(f64, &'a Rule)>,
    pub min: Option<(f64, &'a Rule)>,
}

type Answer<T> = Result<T, NoAnswer>;

impl Laws {
    /// Đọc thư mục có `manifest.json`. Lỗi trả cùng lúc, mỗi lỗi nêu file và `id` của dòng.
    pub fn open(dir: &Path) -> Result<Self, Vec<String>> {
        Self::read(|file| std::fs::read_to_string(dir.join(file)).map_err(|e| e.to_string()))
    }

    /// Như `open`, `text_of` trả nội dung của từng file.
    pub fn read(text_of: impl Fn(&str) -> Result<String, String>) -> Result<Self, Vec<String>> {
        let one = |file: &str, e: String| vec![format!("{file}: {e}")];
        let json = |file: &str| -> Result<Value, Vec<String>> {
            let text = text_of(file).map_err(|e| one(file, e))?;
            serde_json::from_str(&text).map_err(|e| one(file, format!("JSON không đọc được: {e}")))
        };
        let name = "manifest.json";
        let manifest: Manifest =
            serde_json::from_value(json(name)?).map_err(|e| one(name, e.to_string()))?;
        if manifest.format != MANIFEST || manifest.version != VERSION {
            return Err(one(name, format!("cần \"{MANIFEST}\" bản {VERSION}")));
        }

        let mut problems = Vec::new();
        let mut documents = Vec::new();
        let mut rules: Vec<(String, Rule)> = Vec::new();
        for entry in &manifest.files {
            let file = entry.file.as_str();
            let mut content = match json(file) {
                Ok(v) => v,
                Err(e) => {
                    problems.extend(e);
                    continue;
                }
            };
            let format = content["format"].as_str().unwrap_or("").to_owned();
            // File khác, như bảng số của game, không phải việc của bộ đọc.
            let list = match format.as_str() {
                SOURCES => "documents",
                RULES => "rules",
                _ if entry.rules.is_none() => continue,
                _ => {
                    problems.push(format!("{file}: format lạ \"{format}\""));
                    continue;
                }
            };
            if content["version"] != VERSION {
                problems.push(format!("{file}: cần bản {VERSION}"));
                continue;
            }
            let Value::Array(items) = content[list].take() else {
                problems.push(format!("{file}: thiếu danh sách \"{list}\""));
                continue;
            };
            let before = rules.len();
            for (i, item) in items.into_iter().enumerate() {
                let id = match item["id"].as_str() {
                    Some(id) => id.to_owned(),
                    None => format!("dòng thứ {}", i + 1),
                };
                let bad = |e: serde_json::Error| format!("{file}: {id}: {e}");
                if format == SOURCES {
                    match serde_json::from_value(item) {
                        Ok(d) => documents.push(d),
                        Err(e) => problems.push(bad(e)),
                    }
                } else {
                    match serde_json::from_value(item) {
                        Ok(r) => rules.push((file.to_owned(), r)),
                        Err(e) => problems.push(bad(e)),
                    }
                }
            }
            if format == RULES {
                check::counts(entry, &rules[before..], &mut problems);
            }
        }
        check::all(&documents, &rules, &mut problems);
        if !problems.is_empty() {
            return Err(problems);
        }
        Ok(Self {
            checked_on: manifest.checked_on,
            documents,
            rules: rules.into_iter().map(|(_, r)| r).collect(),
        })
    }

    pub fn checked_on(&self) -> Date {
        self.checked_on
    }

    pub fn all_rules(&self) -> &[Rule] {
        &self.rules
    }

    pub fn document(&self, id: &str) -> Option<&Document> {
        self.documents.iter().find(|d| d.id == id)
    }

    /// Các hành vi có dòng áp dụng cho xe này, theo thứ tự trong bảng.
    pub fn behaviours(&self, vehicle: &str) -> Answer<Vec<&str>> {
        let groups = groups(vehicle)?;
        let mut out: Vec<&str> = Vec::new();
        for r in self.rules.iter().filter(|r| r.fits(groups, None)) {
            if !out.contains(&r.behaviour.as_str()) {
                out.push(&r.behaviour);
            }
        }
        Ok(out)
    }

    /// Các ngày mà nội dung bảng đổi: ngày bắt đầu của mọi bản, và ngày sau khi một bản hết hiệu lực.
    pub fn days_of_change(&self) -> Vec<Date> {
        let days: BTreeSet<Date> = self
            .rules
            .iter()
            .flat_map(|r| [r.effective_from, r.effective_to.map(Date::next)])
            .flatten()
            .collect();
        days.into_iter().collect()
    }

    /// Các dòng của `behaviour` đang hiệu lực ngày `day` với xe `vehicle`. `place` là các đặc điểm của nơi đó, lấy trong `ROADS`,
    /// như `["cao_toc"]` hay `["khu_dong_dan_cu", "nut_co_den"]`; `None` là hỏi cho mọi nơi. Rỗng là có luật ngày đó nhưng
    /// không dòng nào nói về nơi này. Dòng không rõ ngày hiệu lực (luôn là `chua_doi_chieu`) đi kèm khi ngày đó có dữ liệu.
    pub fn rules(
        &self,
        behaviour: &str,
        vehicle: &str,
        place: Option<&[&str]>,
        day: Date,
    ) -> Answer<Vec<&Rule>> {
        let groups = groups(vehicle)?;
        known_roads(place)?;
        let all: Vec<&Rule> = self
            .rules
            .iter()
            .filter(|r| r.behaviour == behaviour && r.fits(groups, None))
            .collect();
        if all.is_empty() {
            return Err(NoAnswer::UnknownBehaviour(behaviour.to_owned()));
        }
        if !all.iter().any(|r| r.in_force(day)) {
            return Err(NoAnswer::NoData(day));
        }
        Ok(all
            .into_iter()
            .filter(|r| r.in_force(day) || r.effective_from.is_none())
            .filter(|r| r.fits(groups, place))
            .collect())
    }

    /// Bậc phạt khi chạy quá giới hạn `over_kmh` km/h; `None` là chưa tới bậc thấp nhất.
    pub fn speeding(&self, over_kmh: f64, vehicle: &str, day: Date) -> Answer<Option<&Rule>> {
        self.in_band(Band::Over, over_kmh, vehicle, day)
    }

    /// Khoảng cách an toàn tối thiểu (mét) ở tốc độ này khi không có biển; `None` là văn bản không cho số.
    pub fn following_distance(
        &self,
        speed_kmh: f64,
        vehicle: &str,
        day: Date,
    ) -> Answer<Option<(f64, &Rule)>> {
        let rule = self.in_band(Band::Speed, speed_kmh, vehicle, day)?;
        Ok(rule.and_then(|r| Some((r.params.distance_m?, r))))
    }

    /// Tốc độ tối đa, tối thiểu theo loại đường khi không có biển. Chỉ dùng dòng đã đối chiếu.
    pub fn speed_limit(
        &self,
        place: &[&str],
        carriageway: Carriageway,
        vehicle: &str,
        day: Date,
    ) -> Answer<SpeedLimit<'_>> {
        let groups = groups(vehicle)?;
        known_roads(Some(place))?;
        let mut rules = self
            .rules
            .iter()
            .filter(|r| r.params.max_kmh.or(r.params.min_kmh).is_some())
            .filter(|r| r.verified() && r.in_force(day))
            .peekable();
        if rules.peek().is_none() {
            return Err(NoAnswer::NoData(day));
        }
        let here: Vec<&Rule> = rules
            .filter(|r| r.fits(groups, Some(place)))
            .filter(|r| r.params.carriageway.is_none_or(|c| c == carriageway))
            .collect();
        let find = |of: fn(&Params) -> Option<f64>| {
            here.iter()
                .find_map(|r| of(&r.params).map(|number| (number, *r)))
        };
        Ok(SpeedLimit {
            max: find(|p| p.max_kmh),
            min: find(|p| p.min_kmh),
        })
    }

    fn in_band(&self, kind: Band, x: f64, vehicle: &str, day: Date) -> Answer<Option<&Rule>> {
        let groups = groups(vehicle)?;
        let mut bands = self
            .rules
            .iter()
            .filter(|r| r.fits(groups, None) && r.in_force(day))
            .filter_map(|r| Some((r.band(kind)?, r)))
            .peekable();
        if bands.peek().is_none() {
            return Err(NoAnswer::NoData(day));
        }
        Ok(bands.find(|(span, _)| span.holds(x)).map(|(_, r)| r))
    }
}

fn groups(vehicle: &str) -> Answer<&'static [&'static str]> {
    VEHICLES
        .iter()
        .find(|(name, _)| *name == vehicle)
        .map(|(_, groups)| *groups)
        .ok_or_else(|| NoAnswer::UnknownVehicle(vehicle.to_owned()))
}

fn known_roads(place: Option<&[&str]>) -> Answer<()> {
    match place.unwrap_or(&[]).iter().find(|p| !ROADS.contains(p)) {
        Some(p) => Err(NoAnswer::UnknownRoad((*p).to_owned())),
        None => Ok(()),
    }
}
