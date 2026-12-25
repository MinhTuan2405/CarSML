//! Bảo vệ: V05-02 "Đổi ngày trong game thì áp đúng bản luật của ngày đó"; mục 29: công cụ kiểm dữ liệu, quy định chưa đối chiếu không kèm mức phạt.
//! Bảng thật trong `data/laws/vietnam/`, và bảng nhỏ với văn bản bịa dựng ngay ở đây.

use carsml_core::law::{Carriageway, Date, Laws, NoAnswer, Rule, Status};
use serde_json::{Value, json};
use std::path::Path;

const CAR: &str = "o_to_con";

fn day(text: &str) -> Date {
    Date::parse(text).unwrap_or_else(|| panic!("{text}"))
}

fn real() -> Laws {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../data/laws/vietnam");
    Laws::open(&dir).unwrap_or_else(|p| panic!("{p:#?}"))
}

fn ids(rules: &[&Rule]) -> Vec<String> {
    rules.iter().map(|r| r.id.clone()).collect()
}

// --- Bảng thật

#[test]
fn only_amended_points_change_with_the_decree() {
    let laws = real();
    let (before, after) = (day("2026-08-14"), day("2026-08-15"));
    let mut amended = 0;
    for r in laws
        .all_rules()
        .iter()
        .filter(|r| r.effective_from.is_some())
    {
        // Danh sách điểm bị sửa lấy từ trường `amendment` của bảng.
        let point = r.base_id();
        let touched = laws
            .all_rules()
            .iter()
            .any(|o| o.base_id() == point && o.amendment.is_some());
        let on = |d: Date| {
            let mut found = laws.rules(&r.behaviour, CAR, None, d).unwrap();
            found.retain(|f| f.base_id() == point);
            ids(&found)
        };
        let (old, new) = (on(before), on(after));
        assert_eq!(new.len(), 1, "{point}: {new:?}");
        if r.effective_from == Some(after) && !touched {
            // Điều khoản mới của chính văn bản sửa đổi: trước đó chưa có.
            assert!(old.is_empty(), "{point}: {old:?}");
        } else {
            assert_eq!(old.len(), 1, "{point}: {old:?}");
            assert_eq!(old != new, touched, "{point}: {old:?} {new:?}");
        }
        amended += usize::from(r.amendment.is_some());
    }
    assert!(amended > 0);
}

#[test]
fn a_day_before_the_table_has_no_answer() {
    let laws = real();
    let early = day("2024-12-31");
    for b in laws.behaviours(CAR).unwrap() {
        assert_eq!(
            laws.rules(b, CAR, None, early).unwrap_err(),
            NoAnswer::NoData(early),
            "{b}"
        );
        assert!(laws.rules(b, CAR, None, day("2026-12-25")).is_ok(), "{b}");
    }
    assert!(laws.speeding(30.0, CAR, early).is_err());
    assert!(laws.following_distance(80.0, CAR, early).is_err());
    let town = ["khu_dong_dan_cu"];
    assert!(
        laws.speed_limit(&town, Carriageway::DuongDoi, CAR, early)
            .is_err()
    );
}

#[test]
fn four_speeding_bands_at_their_edges() {
    let laws = real();
    let band = |over: f64| {
        let rule = laws.speeding(over, CAR, day("2026-12-25")).unwrap()?;
        Some((rule.id.clone(), rule.penalty().unwrap().fine_min_vnd))
    };
    assert_eq!(band(4.0), None);
    let bands = [[5.0, 9.0], [10.0, 20.0], [21.0, 35.0], [36.0, 90.0]].map(|[low, high]| {
        assert_eq!(band(low), band(high), "{low} và {high}");
        band(low).unwrap()
    });
    // Bốn bậc khác nhau, càng vượt nhiều càng nặng.
    assert!(bands.windows(2).all(|p| p[0].1 < p[1].1), "{bands:?}");
}

#[test]
fn distances_and_default_limits_follow_the_road() {
    let laws = real();
    let today = day("2026-12-25");
    let meters = |v: f64| {
        laws.following_distance(v, CAR, today)
            .unwrap()
            .map(|(m, _)| m)
    };
    assert_eq!(meters(59.0), None);
    let steps = [60.0, 61.0, 81.0, 101.0].map(|v| meters(v).unwrap());
    assert!(steps.is_sorted_by(|a, b| a < b), "{steps:?}");
    let max = |place: &str, way: Carriageway| {
        let limit = laws.speed_limit(&[place], way, CAR, today).unwrap();
        (limit.max.map(|m| m.0), limit.min.map(|m| m.0))
    };
    use Carriageway::{DuongDoi, DuongHaiChieu};
    for place in ["khu_dong_dan_cu", "ngoai_khu_dong_dan_cu"] {
        assert!(
            max(place, DuongDoi).0 > max(place, DuongHaiChieu).0,
            "{place}"
        );
        assert_eq!(max(place, DuongDoi).1, None);
    }
    assert!(max("cao_toc", DuongDoi).1.is_some());
}

#[test]
fn unverified_rows_never_carry_a_fine() {
    let laws = real();
    assert!(
        laws.all_rules()
            .iter()
            .any(|r| r.status == Status::ChuaDoiChieu)
    );
    for r in laws.all_rules().iter().filter(|r| !r.verified()) {
        assert!(r.penalty().is_none(), "{}", r.id);
        assert!(!r.unverified.is_empty(), "{}", r.id);
    }
    // Kể cả khi có người ghi sẵn số tiền vào dòng chưa đối chiếu.
    let mut t = Table::new();
    t.rules[0]["status"] = json!("chua_doi_chieu");
    t.rules[0]["unverified"] = json!("chưa đọc");
    let laws = t.open().unwrap();
    let found = laws.speeding(7.0, CAR, day("2030-06-01")).unwrap().unwrap();
    assert_eq!(
        (found.status, found.penalty()),
        (Status::ChuaDoiChieu, None)
    );
}

// --- Văn bản bịa: đổi luật chỉ bằng dữ liệu

/// Hai văn bản: "cu" từ 2030-01-01, "moi" từ 2031-01-01. Hai bậc vượt tốc độ và một dòng khoảng cách của "cu".
struct Table {
    documents: Vec<Value>,
    rules: Vec<Value>,
}

fn row(id: &str, from: &str, params: Value) -> Value {
    json!({
        "id": id, "behaviour": "qua_toc_do", "document": "cu", "article": "Điều giả", "clause": "", "point": "",
        "effective_from": from, "effective_to": null, "vehicle": "o_to", "road": "moi_duong", "context": "", "trigger": "",
        "exceptions": "không nêu", "evidence": "", "fine_min_vnd": 100, "fine_max_vnd": 200, "points": 1, "extra": "",
        "description": "dòng giả", "quote": "câu giả", "fine_quote": "tiền giả", "url": "https://cu", "checked_on": "2030-01-01",
        "status": "da_doi_chieu", "unverified": "", "params": params,
    })
}

fn over(from: f64, to: Option<f64>) -> Value {
    json!({"over_kmh_from": from, "from_inclusive": true, "over_kmh_to": to, "to_inclusive": false})
}

impl Table {
    fn new() -> Self {
        let document = |id: &str, from: &str| {
            json!({"id": id, "number": id, "type": "Văn bản giả", "title": id, "effective_from": from, "effective_to": null,
                "files": [{"url": format!("https://{id}")}]})
        };
        Self {
            documents: vec![document("cu", "2030-01-01"), document("moi", "2031-01-01")],
            rules: vec![
                row("BAC-1", "2030-01-01", over(5.0, Some(10.0))),
                row("BAC-2", "2030-01-01", over(10.0, None)),
                row(
                    "CACH",
                    "2030-01-01",
                    json!({"speed_kmh_from": 60, "from_inclusive": true, "speed_kmh_to": 80, "to_inclusive": true, "distance_m": 9}),
                ),
            ],
        }
    }

    fn open(&self) -> Result<Laws, Vec<String>> {
        let sure = self
            .rules
            .iter()
            .filter(|r| r["status"] == "da_doi_chieu")
            .count();
        self.open_counted(self.rules.len(), sure)
    }

    fn open_counted(&self, all: usize, sure: usize) -> Result<Laws, Vec<String>> {
        Laws::read(|file| {
            Ok(match file {
                "manifest.json" => json!({"format": "carsml-laws", "version": 1, "checked_on": "2031-02-01", "files": [
                    {"file": "nguon.json"},
                    {"file": "bang.json", "rules": all, "da_doi_chieu": sure, "chua_doi_chieu": self.rules.len() - sure}]}),
                "nguon.json" => json!({"format": "carsml-law-sources", "version": 1, "documents": self.documents}),
                _ => json!({"format": "carsml-law-rules", "version": 1, "rules": self.rules}),
            }
            .to_string())
        })
    }

    /// Văn bản mới viết lại bậc 1 từ 2031-01-01.
    fn with_new_version() -> Self {
        let mut t = Self::new();
        t.rules[0]["effective_to"] = json!("2030-12-31");
        let mut new = row("BAC-1@2031-01-01", "2031-01-01", over(5.0, Some(10.0)));
        new["document"] = json!("moi");
        new["url"] = json!("https://moi");
        new["fine_min_vnd"] = json!(150);
        t.rules.push(new);
        t
    }
}

#[test]
fn a_new_document_applies_from_its_day_by_data_alone() {
    let laws = Table::with_new_version().open().unwrap();
    let fine = |d: &str, over: f64| {
        let r = laws.speeding(over, CAR, day(d)).unwrap().unwrap();
        (r.document.clone(), r.penalty().unwrap().fine_min_vnd)
    };
    assert_eq!(fine("2030-12-31", 7.0), ("cu".into(), 100));
    assert_eq!(fine("2031-01-01", 7.0), ("moi".into(), 150));
    assert_eq!(fine("2031-01-01", 12.0), ("cu".into(), 100));
    assert_eq!(
        laws.days_of_change(),
        [day("2030-01-01"), day("2031-01-01")]
    );
}

#[test]
fn answers_depend_on_the_place_and_reject_unknown_words() {
    let mut t = Table::new();
    t.rules[2]["road"] = json!("cao_toc");
    t.rules[1]["road"] = json!("moi_duong_tru_cao_toc");
    let laws = t.open().unwrap();
    let today = day("2030-06-01");
    let at = |place: Option<&[&str]>| laws.rules("qua_toc_do", CAR, place, today).map(|r| ids(&r));
    assert_eq!(at(None).unwrap(), ["BAC-1", "BAC-2", "CACH"]);
    assert_eq!(at(Some(&["cao_toc"])).unwrap(), ["BAC-1", "CACH"]);
    assert_eq!(at(Some(&["nut_giao"])).unwrap(), ["BAC-1", "BAC-2"]);
    assert_eq!(
        at(Some(&["mat_trang"])).unwrap_err(),
        NoAnswer::UnknownRoad("mat_trang".into())
    );
    assert!(matches!(
        laws.rules("bay", CAR, None, today),
        Err(NoAnswer::UnknownBehaviour(_))
    ));
    assert!(matches!(
        laws.rules("qua_toc_do", "tau", None, today),
        Err(NoAnswer::UnknownVehicle(_))
    ));
}

// --- Công cụ kiểm: mỗi phép kiểm một ca âm

/// Sửa bảng đúng rồi xem lỗi: phải có một lỗi nêu `id` và `reason`.
fn broken(mut t: Table, id: &str, reason: &str, edit: impl Fn(&mut Table)) {
    if let Err(p) = t.open() {
        panic!("bảng gốc phải đúng: {p:#?}");
    }
    edit(&mut t);
    let problems = t.open().expect_err(reason);
    assert!(
        problems
            .iter()
            .any(|p| p.contains(&format!(": {id}: ")) && p.contains(reason)),
        "cần {id}, \"{reason}\", nhận {problems:#?}"
    );
}

#[test]
fn every_kind_of_bad_row_is_named() {
    // (dòng, tên trường, giá trị sai, lời báo)
    let cases = [
        ("id", json!("BAC-2"), "BAC-2", "trùng ID"),
        ("document", json!(""), "BAC-1", "thiếu nguồn"),
        ("document", json!("la"), "BAC-1", "không có văn bản"),
        ("url", json!("https://la"), "BAC-1", "không có URL"),
        ("quote", json!(" "), "BAC-1", "thiếu câu trích"),
        ("unverified", json!("còn"), "BAC-1", "unverified còn chữ"),
        (
            "status",
            json!("chua_doi_chieu"),
            "BAC-1",
            "không ghi lý do",
        ),
        ("fine_min_vnd", json!(201), "BAC-1", "khoảng tiền phạt sai"),
        ("fine_max_vnd", json!(null), "BAC-1", "khoảng tiền phạt sai"),
        ("points", json!(null), "BAC-1", "points bỏ trống"),
        ("exceptions", json!(""), "BAC-1", "thiếu ngoại lệ"),
        (
            "effective_from",
            json!("2030-02-30"),
            "BAC-1",
            "không có thật",
        ),
        ("effective_from", json!(null), "BAC-1", "thiếu ngày bắt đầu"),
        (
            "effective_from",
            json!("2029-12-31"),
            "BAC-1",
            "trước ngày 2030-01-01 của văn bản",
        ),
        (
            "effective_to",
            json!("2029-01-01"),
            "BAC-1",
            "hết hiệu lực trước ngày bắt đầu",
        ),
        ("vehicle", json!("tau_hoa"), "BAC-1", "loại xe lạ"),
        ("road", json!("duong_bay"), "BAC-1", "loại đường lạ"),
        ("behaviour", json!(""), "BAC-1", "behaviour bỏ trống"),
        ("go_sai", json!(1), "BAC-1", "unknown field"),
        (
            "amendment",
            json!({"document": "la", "article": "", "quote": "x", "url": "", "effect": ""}),
            "BAC-1",
            "nguồn của amendment",
        ),
    ];
    for (key, value, id, reason) in cases {
        broken(Table::new(), id, reason, |t| {
            t.rules[0][key] = value.clone()
        });
    }
    broken(Table::new(), "cu", "trùng ID", |t| {
        t.documents[1]["id"] = json!("cu")
    });
    broken(Table::new(), "BAC-1", "hết hiệu lực từ sau", |t| {
        t.documents[0]["effective_to"] = json!("2030-12-31");
    });
    let wrong_count = Table::new().open_counted(4, 3).unwrap_err();
    assert!(wrong_count[0].contains("ghi số dòng"), "{wrong_count:?}");
}

#[test]
fn versions_of_a_point_must_join() {
    let new = "BAC-1@2031-01-01";
    broken(Table::with_new_version(), new, "chồng ngày", |t| {
        t.rules[0]["effective_to"] = json!("2031-01-01");
    });
    broken(Table::with_new_version(), new, "chồng ngày", |t| {
        t.rules[0]["effective_to"] = json!(null);
    });
    broken(Table::with_new_version(), new, "hở ngày", |t| {
        t.rules[0]["effective_to"] = json!("2030-12-30");
    });
    broken(Table::with_new_version(), new, "đuôi của ID", |t| {
        t.rules[3]["effective_from"] = json!("2031-01-02");
    });
}

#[test]
fn bands_and_limits_must_not_clash() {
    broken(Table::new(), "BAC-2", "bậc chồng", |t| {
        t.rules[1]["params"]["over_kmh_from"] = json!(9)
    });
    broken(Table::new(), "BAC-2", "bậc hở", |t| {
        t.rules[1]["params"]["over_kmh_from"] = json!(11)
    });
    // 10 km/h không thuộc bậc nào.
    broken(Table::new(), "BAC-2", "bậc hở", |t| {
        t.rules[1]["params"]["from_inclusive"] = json!(false)
    });
    broken(Table::new(), "BAC-2", "bậc hở", |t| {
        t.rules[1]["params"]["over_kmh_to"] = json!(50)
    });
    broken(Table::new(), "BAC-2", "bậc thiếu", |t| {
        t.rules[1]["params"]["over_kmh_from"] = json!(null)
    });
    // Hở chỉ từ ngày bản mới có hiệu lực.
    broken(Table::with_new_version(), "BAC-2", "bậc hở", |t| {
        t.rules[3]["params"]["over_kmh_to"] = json!(8)
    });
    broken(Table::new(), "CACH-2", "bậc chồng", |t| {
        let mut second = t.rules[2].clone();
        second["id"] = json!("CACH-2");
        t.rules.push(second);
    });
    broken(Table::new(), "NHANH-2", "xung đột", |t| {
        t.rules
            .push(row("NHANH-1", "2030-01-01", json!({"max_kmh": 50})));
        t.rules.push(row(
            "NHANH-2",
            "2030-01-01",
            json!({"max_kmh": 60, "carriageway": "duong_doi"}),
        ));
    });
}

#[test]
fn dates_step_across_months_and_leap_years() {
    assert_eq!(day("2027-12-31").next(), day("2028-01-01"));
    assert_eq!(day("2028-02-28").next(), day("2028-02-29"));
    assert_eq!(day("2028-03-01").previous(), day("2028-02-29"));
    assert_eq!(day("2027-01-01").previous(), day("2026-12-31"));
    assert_eq!(day("2028-02-29").add_months(12), day("2029-02-28"));
    assert_eq!(day("2028-01-31").add_months(-2), day("2027-11-30"));
    for bad in [
        "2027-02-29",
        "2027-13-01",
        "27-01-01",
        "2027-1-01",
        "2027-01-01-",
        "hôm nay",
        "",
    ] {
        assert_eq!(Date::parse(bad), None, "{bad}");
    }
}
