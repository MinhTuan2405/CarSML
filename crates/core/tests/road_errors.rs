//! Bảo vệ: V03-02; mục 49 (báo lỗi dữ liệu bản đồ).
//! Lỗi dữ liệu phải nêu đúng dòng, đúng tên và lý do.

mod road_common;
use road_common::*;

use carsml_core::road::Network;

/// Sửa một chỗ trong mạng thử rồi trả câu báo lỗi.
fn broken(from: &str, to: &str) -> String {
    let changed = change(&text("thu_nut_giao"), from, to);
    match Network::from_json(&changed) {
        Ok(_) => "không có lỗi".into(),
        Err(p) => list(&p),
    }
}

/// Dòng mở ngoặc của phần tử có đoạn chữ `needle` trong file gốc: cùng dòng nếu phần tử viết trên một dòng.
fn line_of(needle: &str) -> usize {
    let text = text("thu_nut_giao");
    let before = &text[..text.find(needle).unwrap()];
    let line = before.matches('\n').count() + 1;
    let own = before.rsplit('\n').next().unwrap();
    let inside = needle.starts_with('{')
        || needle.starts_with(r#""segments""#)
        || needle.starts_with(r#""finish""#);
    if inside || own.contains('{') {
        line
    } else {
        line - 1
    }
}

fn expect(report: &str, line: usize, parts: &[&str]) {
    let found = report
        .lines()
        .find(|l| l.starts_with(&format!("dòng {line}: ")) && parts.iter().all(|p| l.contains(p)));
    assert!(
        found.is_some(),
        "cần dòng {line} có {parts:?}, nhận:\n{report}"
    );
}

#[test]
fn syntax_and_unknown_keys() {
    let r = broken(r#""id": "ct_1", "name""#, r#""id": "ct_1" "name""#);
    expect(&r, line_of(r#""id": "ct_1""#), &["JSON"]);
    let r = broken(
        r#""lead": {"length": 50, "radius": 400}
    },
    {"id": "ct_1""#,
        r#""led": {"length": 50, "radius": 400}
    },
    {"id": "ct_1""#,
    );
    assert!(r.contains("led"), "{r}");
}

#[test]
fn missing_node_is_an_open_segment() {
    let r = broken(r#""to": "mo_lan_ra""#, r#""to": "mo_lan""#);
    // Báo đúng dòng của khóa "to", ngay dưới dòng mở ngoặc.
    expect(
        &r,
        line_of(r#""id": "ct_3""#) + 1,
        &["đoạn \"ct_3\"", "đoạn hở", "\"mo_lan\""],
    );
}

#[test]
fn alignment_that_misses_its_node() {
    let t = change(
        &text("cao_toc_mau"),
        r#"{"id": "cuoi", "y": 0}"#,
        r#"{"id": "cuoi", "at": [10, 20], "y": 0}"#,
    );
    let r = list(&Network::from_json(&t).unwrap_err());
    assert!(r.contains("đoạn hở") && r.contains("nút \"cuoi\""), "{r}");
}

#[test]
fn radius_too_small() {
    let r = broken(
        r#"{"at": [300, -200], "radius": 40}"#,
        r#"{"at": [300, -200], "radius": 6}"#,
    );
    expect(
        &r,
        line_of(r#"{"at": [300, -200], "radius": 40}"#),
        &["\"pho_vong\"", "bán kính quá nhỏ"],
    );
    // Bán kính quá lớn so với chỗ trống.
    let r = broken(
        r#"{"at": [300, -200], "radius": 40}"#,
        r#"{"at": [300, -200], "radius": 400}"#,
    );
    expect(
        &r,
        line_of(r#"{"at": [300, -200], "radius": 40}"#),
        &["không đủ chỗ"],
    );
}

#[test]
fn grade_too_steep() {
    let r = broken(
        r#""at": [300, -60], "y": 5"#,
        r#""at": [300, -60], "y": 25"#,
    );
    expect(
        &r,
        line_of(r#""id": "pho_dong""#),
        &["\"pho_dong\"", "dốc quá lớn"],
    );
}

#[test]
fn lanes_that_do_not_connect() {
    let r = broken(
        r#""ramps": {"duong_dan": 3}"#,
        r#""ramps": {"duong_dan": 2}"#,
    );
    expect(
        &r,
        line_of(r#""id": "nhap""#),
        &["nút \"nhap\"", "làn không nối"],
    );
    let r = broken(
        r#""corner_radius": 9, "crosswalks": true,"#,
        r#""links": [{"from": ["pho_dong", 5], "to": ["pho_vong", 1]}],"#,
    );
    expect(
        &r,
        line_of(r#""corner_radius": 9"#) + 1,
        &["nút \"nga_ba\"", "không có làn 5"],
    );
    // Liên kết ghi tay mà bỏ sót làn: báo từng làn cụt.
    let r = broken(
        r#""corner_radius": 9, "crosswalks": true,"#,
        r#""links": [{"from": ["pho_dong", 1], "to": ["pho_vong", 1]}],"#,
    );
    expect(
        &r,
        line_of(r#""id": "pho_dong""#),
        &["làn 2", "không đi tiếp được"],
    );
    expect(
        &r,
        line_of(r#""id": "duong_dan", "name""#),
        &["không có làn nào đi vào"],
    );
}

#[test]
fn overlapping_roads() {
    // Nắn Phố Vòng lên sát cao tốc.
    let r = broken(
        r#""points": [{"at": [300, -200], "radius": 40}, {"at": [0, -200], "radius": 40}]"#,
        r#""points": [{"at": [300, -290], "radius": 40}, {"at": [0, -290], "radius": 40}]"#,
    );
    expect(
        &r,
        line_of(r#""id": "ct_1""#),
        &["\"ct_1\"", "chồng lấn", "\"pho_vong\""],
    );
    // Cho đường ở dưới đi thấp hẳn xuống thì là khác mức, không phải lỗi chồng lấn.
    assert!(r.lines().all(|l| l.contains("chồng lấn")), "{r}");
}

#[test]
fn kinked_join_and_curved_junction() {
    let r = broken(r#""at": [1060, -300]"#, r#""at": [1060, -280]"#);
    expect(&r, line_of(r#""id": "het_lan_nhap""#), &["gãy góc"]);
    let r = broken(
        r#"{"at": [-90, 0], "radius": 80}"#,
        r#"{"at": [-18, 0], "radius": 80}"#,
    );
    assert!(r.contains("\"pho_tay\"") && r.contains("nga_tu"), "{r}");
}

#[test]
fn routes_must_follow_the_lanes() {
    let r = broken(
        r#""segments": ["pho_tay", "pho_dong", "pho_vong", "-pho_nam"]"#,
        r#""segments": ["pho_tay", "duong_dan"]"#,
    );
    expect(
        &r,
        line_of(r#""segments": ["pho_tay", "pho_dong""#),
        &["tuyến \"di_thang\"", "không có làn nào đi từ"],
    );
    let r = broken(
        r#""finish": ["loi_ra", 400]"#,
        r#""finish": ["loi_ra", 4000]"#,
    );
    expect(
        &r,
        line_of(r#""finish": ["loi_ra", 400]"#),
        &["không đi qua"],
    );
}

#[test]
fn several_problems_at_once_in_line_order() {
    let t = change(
        &text("thu_nut_giao"),
        r#"{"at": [300, -200], "radius": 40}"#,
        r#"{"at": [300, -200], "radius": 4}"#,
    );
    let t = change(
        &t,
        r#"{"at": [440, -60], "radius": 70"#,
        r#"{"at": [440, -60], "radius": 7"#,
    );
    let t = change(
        &t,
        r#"{"at": [-180, 40], "radius": 60}"#,
        r#"{"at": [-180, 40], "radius": 1}"#,
    );
    let problems = Network::from_json(&t).unwrap_err();
    assert!(problems.len() >= 2);
    assert!(problems.windows(2).all(|w| w[0].line <= w[1].line));
    assert!(problems.iter().all(|p| p.at.is_some()));
}

#[test]
fn traffic_keys_in_the_wrong_place() {
    let r = broken(
        r#"{"id": "dau_nam","#,
        r#"{"id": "dau_nam", "traffic": {"flow": -1},"#,
    );
    expect(&r, line_of(r#"{"id": "dau_nam","#), &["dau_nam", "flow"]);
    let r = broken(
        r#"{"id": "nga_tu","#,
        r#"{"id": "nga_tu", "traffic": {"flow": 1},"#,
    );
    expect(&r, line_of(r#"{"id": "nga_tu","#), &["đầu cụt"]);
    let r = broken(
        r#""corner_radius": 8, "crosswalks": true,"#,
        r#""corner_radius": 8, "crosswalks": true, "priority": ["duong_dan"],"#,
    );
    let line = line_of(r#"{"id": "nga_tu","#);
    expect(&r, line, &["nga_tu", "đèn quyết định"]);
    expect(&r, line, &["nga_tu", "duong_dan"]);
}
