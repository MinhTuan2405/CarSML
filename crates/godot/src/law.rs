//! `CarSmlLaw`: bộ đọc luật `carsml_core::law` nhìn từ GDScript. Ngày là chuỗi `YYYY-MM-DD`.

use crate::car_sim::data_dir;
use carsml_core::law::{Date, Laws, NoAnswer, Rule};
use godot::prelude::*;

/// Gọi `load` trước; khi chưa có bảng thì `find` trả `error` là `no_table`, các danh sách khác rỗng.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct CarSmlLaw {
    laws: Option<Laws>,
}

#[godot_api]
impl CarSmlLaw {
    /// Đọc và kiểm `data/laws/vietnam/`. Trả mọi lỗi, rỗng là được.
    #[func]
    fn load(&mut self) -> PackedStringArray {
        match Laws::open(&data_dir().join("laws/vietnam")) {
            Ok(laws) => {
                self.laws = Some(laws);
                PackedStringArray::new()
            }
            Err(problems) => problems.iter().map(GString::from).collect(),
        }
    }

    /// Ngày đối chiếu văn bản gần nhất.
    #[func]
    fn checked_on(&self) -> GString {
        self.laws
            .as_ref()
            .map_or(GString::new(), |l| text(l.checked_on()))
    }

    /// Các ngày mà quy định trong bảng đổi, tăng dần.
    #[func]
    fn days_of_change(&self) -> PackedStringArray {
        let days = self.laws.as_ref().map(Laws::days_of_change);
        days.unwrap_or_default().into_iter().map(text).collect()
    }

    #[func]
    fn is_date(&self, day: GString) -> bool {
        Date::parse(&day.to_string()).is_some()
    }

    /// Dời `day` đi `months` tháng rồi `days` ngày (âm là lùi). Ngày sai thì trả rỗng.
    #[func]
    fn shift(&self, day: GString, months: i32, days: i32) -> GString {
        let Some(start) = Date::parse(&day.to_string()) else {
            return GString::new();
        };
        let step = if days < 0 { Date::previous } else { Date::next };
        text((0..days.unsigned_abs()).fold(start.add_months(months), |d, _| step(d)))
    }

    /// Mã các hành vi có quy định cho xe này, theo thứ tự trong bảng.
    #[func]
    fn behaviours(&self, vehicle: GString) -> PackedStringArray {
        let list = self
            .laws
            .as_ref()
            .and_then(|l| l.behaviours(&vehicle.to_string()).ok());
        list.unwrap_or_default()
            .into_iter()
            .map(GString::from)
            .collect()
    }

    /// Quy định của một hành vi đang hiệu lực ngày `day`, ở mọi loại đường: `error` (rỗng, `no_table`, `no_data`, `unknown`) và `rules`.
    /// Dòng chưa đối chiếu có `verified` là false và không bao giờ có khóa `penalty`.
    #[func]
    fn find(&self, behaviour: GString, vehicle: GString, day: GString) -> VarDictionary {
        let (error, rules) = match (&self.laws, Date::parse(&day.to_string())) {
            (None, _) => ("no_table", Array::new()),
            (_, None) => ("unknown", Array::new()),
            (Some(laws), Some(day)) => {
                match laws.rules(&behaviour.to_string(), &vehicle.to_string(), None, day) {
                    Ok(found) => ("", found.iter().map(|r| rule(laws, r)).collect()),
                    Err(NoAnswer::NoData(_)) => ("no_data", Array::new()),
                    Err(_) => ("unknown", Array::new()),
                }
            }
        };
        vdict! { "error" => error, "rules" => &rules }
    }
}

fn text(day: Date) -> GString {
    GString::from(&day.to_string())
}

/// "Nghị định 1/2030, Điều 2 khoản 3"
fn source(laws: &Laws, document: &str, place: &str) -> String {
    match laws.document(document) {
        Some(d) if d.number.starts_with(&d.kind) => format!("{}, {place}", d.number),
        Some(d) => format!("{} {}, {place}", d.kind, d.number),
        None => place.to_owned(),
    }
}

fn rule(laws: &Laws, r: &Rule) -> VarDictionary {
    let place: Vec<&str> = [&r.article, &r.clause, &r.point]
        .into_iter()
        .map(String::as_str)
        .filter(|p| !p.is_empty())
        .collect();
    let day = |d: Option<Date>| d.map_or(GString::new(), text);
    let mut out = vdict! {
        "id" => &GString::from(&r.id),
        "point" => &GString::from(r.base_id()),
        "description" => &GString::from(&r.description),
        "source" => &GString::from(&source(laws, &r.document, &place.join(" "))),
        "effective_from" => &day(r.effective_from),
        "effective_to" => &day(r.effective_to),
        "context" => &GString::from(&r.context),
        "trigger" => &GString::from(&r.trigger),
        "exceptions" => &GString::from(&r.exceptions),
        "quote" => &GString::from(&r.quote),
        "note" => &GString::from(r.note.as_deref().unwrap_or("")),
        "url" => &GString::from(&r.url),
        "checked_on" => &text(r.checked_on),
        "verified" => r.verified(),
        "unverified" => &GString::from(&r.unverified),
    };
    if let Some(p) = r.penalty() {
        let penalty = vdict! {
            "fine_min" => p.fine_min_vnd as i64,
            "fine_max" => p.fine_max_vnd as i64,
            "points" => p.points as i64,
            "extra" => &GString::from(p.extra),
            "fine_quote" => &GString::from(p.fine_quote),
            "points_ref" => &GString::from(p.points_ref),
        };
        out.set("penalty", &penalty);
    }
    if let Some(a) = &r.amendment {
        let amendment = vdict! {
            "source" => &GString::from(&source(laws, &a.document, &a.article)),
            "quote" => &GString::from(&a.quote),
            "effect" => &GString::from(&a.effect),
            "url" => &GString::from(&a.url),
        };
        out.set("amendment", &amendment);
    }
    out
}
