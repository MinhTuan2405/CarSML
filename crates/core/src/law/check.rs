//! Kiểm bảng luật: mỗi lỗi nêu file và `id` của dòng. Danh sách kiểm theo mục 29 của đặc tả.

use super::data::{Band, Document, ManifestFile, ROADS, Rule, Span, VEHICLES};
use super::date::Date;
use std::collections::{BTreeMap, BTreeSet};

type Row = (String, Rule);

/// Số dòng ghi trong `manifest.json` khớp với file.
pub(super) fn counts(entry: &ManifestFile, rows: &[Row], out: &mut Vec<String>) {
    let checked = rows.iter().filter(|(_, r)| r.verified()).count();
    let found = [rows.len(), checked, rows.len() - checked].map(Some);
    let written = [entry.rules, entry.da_doi_chieu, entry.chua_doi_chieu];
    if written != found {
        out.push(format!(
            "{}: manifest.json ghi số dòng {written:?}, trong file là {found:?}",
            entry.file
        ));
    }
}

pub(super) fn all(documents: &[Document], rows: &[Row], out: &mut Vec<String>) {
    let mut seen = BTreeSet::new();
    for d in documents {
        let mut bad = |e: &str| out.push(format!("sources.json: {}: {e}", d.id));
        if !seen.insert(&d.id) {
            bad("trùng ID");
        }
        if matches!((d.effective_from, d.effective_to), (Some(from), Some(to)) if to < from) {
            bad("ngày hết hiệu lực trước ngày bắt đầu");
        }
    }
    let urls: BTreeSet<&str> = documents
        .iter()
        .flat_map(|d| d.files.iter().map(|f| f.url.as_str()))
        .collect();
    let mut ids = BTreeSet::new();
    for (file, r) in rows {
        let mut bad = |e: String| out.push(format!("{file}: {}: {e}", r.id));
        if !ids.insert(&r.id) {
            bad("trùng ID".into());
        }
        source(r, documents, &urls, &mut bad);
        dates(r, documents, &mut bad);
        content(r, &mut bad);
    }
    versions(rows, out);
    bands(rows, Band::Over, out);
    bands(rows, Band::Speed, out);
    limits(rows, out);
}

fn source(r: &Rule, documents: &[Document], urls: &BTreeSet<&str>, bad: &mut impl FnMut(String)) {
    let known = |id: &str| documents.iter().any(|d| d.id == id);
    if r.document.is_empty() || r.url.is_empty() {
        if r.verified() {
            bad("đã đối chiếu mà thiếu nguồn (document, url)".into());
        }
    } else {
        if !known(&r.document) {
            bad(format!("sources.json không có văn bản \"{}\"", r.document));
        }
        if !urls.contains(r.url.as_str()) {
            bad(format!("sources.json không có URL {}", r.url));
        }
    }
    if let Some(a) = &r.amendment {
        if !known(&a.document) || !urls.contains(a.url.as_str()) {
            bad("nguồn của amendment không có trong sources.json".into());
        }
        if a.quote.trim().is_empty() {
            bad("amendment thiếu câu trích".into());
        }
    }
}

fn dates(r: &Rule, documents: &[Document], bad: &mut impl FnMut(String)) {
    let Some(from) = r.effective_from else {
        if r.verified() || r.effective_to.is_some() {
            bad("thiếu ngày bắt đầu hiệu lực".into());
        }
        return;
    };
    if r.effective_to.is_some_and(|to| to < from) {
        bad("ngày hết hiệu lực trước ngày bắt đầu".into());
    }
    if let Some((_, day)) = r.id.split_once('@')
        && day != from.to_string()
    {
        bad(format!("đuôi của ID khác ngày bắt đầu {from}"));
    }
    let find = |id: &str| documents.iter().find(|d| d.id == id);
    let amended = r.amendment.as_ref().and_then(|a| find(&a.document));
    for d in find(&r.document).into_iter().chain(amended) {
        if let Some(start) = d.effective_from.filter(|start| from < *start) {
            bad(format!(
                "hiệu lực từ {from}, trước ngày {start} của văn bản \"{}\"",
                d.id
            ));
        }
        if let Some(end) = d.effective_to
            && r.effective_to.is_none_or(|to| to > end)
        {
            bad(format!("văn bản \"{}\" hết hiệu lực từ sau {end}", d.id));
        }
    }
}

fn content(r: &Rule, bad: &mut impl FnMut(String)) {
    for (key, text) in [("behaviour", &r.behaviour), ("description", &r.description)] {
        if text.trim().is_empty() {
            bad(format!("{key} bỏ trống"));
        }
    }
    if !VEHICLES
        .iter()
        .any(|(_, groups)| groups.contains(&r.vehicle.as_str()))
    {
        bad(format!("loại xe lạ \"{}\"", r.vehicle));
    }
    if !ROADS.contains(&r.road.as_str()) {
        bad(format!("loại đường lạ \"{}\"", r.road));
    }
    if r.verified() {
        if r.quote.trim().is_empty() || r.article.trim().is_empty() {
            bad("đã đối chiếu mà thiếu câu trích hoặc điều khoản".into());
        }
        if !r.unverified.is_empty() {
            bad("đã đối chiếu mà unverified còn chữ".into());
        }
    } else if r.unverified.trim().is_empty() {
        bad("chưa đối chiếu mà không ghi lý do ở unverified".into());
    }
    let p = &r.params;
    let ends = [
        p.over_kmh_from,
        p.over_kmh_to,
        p.speed_kmh_from,
        p.speed_kmh_to,
    ];
    let part_of_band =
        ends.iter().any(Option::is_some) || p.from_inclusive.is_some() || p.to_inclusive.is_some();
    if part_of_band && r.band(Band::Over).or(r.band(Band::Speed)).is_none() {
        bad("bậc thiếu đầu dưới, from_inclusive hoặc to_inclusive".into());
    }
    match (r.fine_min_vnd, r.fine_max_vnd) {
        (None, None) => {}
        (Some(min), Some(max)) if 0 < min && min <= max => {
            if r.points.is_none() {
                bad("có mức phạt mà points bỏ trống".into());
            }
            if r.verified() && r.exceptions.trim().is_empty() {
                bad("mức phạt thiếu ngoại lệ: không có thì ghi rõ là văn bản không nêu".into());
            }
            if r.verified() && r.fine_quote.as_deref().is_none_or(str::is_empty) {
                bad("mức phạt thiếu fine_quote".into());
            }
        }
        (min, max) => bad(format!("khoảng tiền phạt sai: {min:?} tới {max:?}")),
    }
}

/// Các bản theo ngày của cùng một điểm nối nhau, không chồng, không hở.
fn versions(rows: &[Row], out: &mut Vec<String>) {
    let mut points: BTreeMap<&str, Vec<(Date, &Row)>> = BTreeMap::new();
    for row in rows {
        if let Some(from) = row.1.effective_from {
            points.entry(row.1.base_id()).or_default().push((from, row));
        }
    }
    for list in points.values_mut() {
        list.sort_by_key(|(from, _)| *from);
        for pair in list.windows(2) {
            let ((_, (_, old)), (from, (file, new))) = (pair[0], pair[1]);
            let what = match old.effective_to {
                Some(to) if to.next() == from => continue,
                Some(to) if to < from => "hở",
                _ => "chồng",
            };
            out.push(format!(
                "{file}: {}: {what} ngày với bản trước ({})",
                new.id, old.id
            ));
        }
    }
}

/// Ở mọi ngày, các bậc của một loại xe nối nhau; bậc vượt tốc độ cuối cùng không có đầu trên.
fn bands(rows: &[Row], kind: Band, out: &mut Vec<String>) {
    let mut lists: BTreeMap<&str, Vec<(&Row, Span)>> = BTreeMap::new();
    for row in rows {
        match row.1.band(kind) {
            Some(span) if span.from > span.to => {
                out.push(format!(
                    "{}: {}: bậc có đầu dưới lớn hơn đầu trên",
                    row.0, row.1.id
                ));
            }
            Some(span) => lists.entry(&row.1.vehicle).or_default().push((row, span)),
            None => {}
        }
    }
    let mut found = BTreeSet::new();
    for list in lists.values_mut() {
        list.sort_by(|a, b| {
            a.1.from
                .total_cmp(&b.1.from)
                .then(a.1.to.total_cmp(&b.1.to))
        });
        let days: BTreeSet<Date> = list
            .iter()
            .filter_map(|((_, r), _)| r.effective_from)
            .collect();
        for day in days {
            let now: Vec<_> = list.iter().filter(|((_, r), _)| r.in_force(day)).collect();
            for pair in now.windows(2) {
                let (((_, low), a), ((file, high), b)) = (pair[0], pair[1]);
                let what = if b.from < a.to || (b.from == a.to && a.to_in && b.from_in) {
                    "chồng"
                } else if b.from > a.to || !(a.to_in || b.from_in) {
                    "hở"
                } else {
                    continue;
                };
                found.insert(format!("{file}: {}: bậc {what} với {}", high.id, low.id));
            }
            if let Some(((file, last), span)) = now.last()
                && kind == Band::Over
                && span.to.is_finite()
            {
                found.insert(format!(
                    "{file}: {}: bậc hở, trên {} không có bậc nào",
                    last.id, span.to
                ));
            }
        }
    }
    out.extend(found);
}

/// Hai dòng tốc độ mặc định cùng xe, cùng đường, cùng lúc thì máy không biết theo số nào.
fn limits(rows: &[Row], out: &mut Vec<String>) {
    for (i, (file, a)) in rows.iter().enumerate() {
        for (_, b) in &rows[..i] {
            let (p, q) = (&a.params, &b.params);
            let same_kind = (p.max_kmh.is_some() && q.max_kmh.is_some())
                || (p.min_kmh.is_some() && q.min_kmh.is_some());
            let same_way = match (p.carriageway, q.carriageway) {
                (Some(x), Some(y)) => x == y,
                _ => true,
            };
            let together = [a, b]
                .iter()
                .filter_map(|r| r.effective_from)
                .any(|day| a.in_force(day) && b.in_force(day));
            if same_kind && same_way && together && (&a.vehicle, &a.road) == (&b.vehicle, &b.road) {
                out.push(format!(
                    "{file}: {}: xung đột với {}, không có gì để chọn một trong hai",
                    a.id, b.id
                ));
            }
        }
    }
}
