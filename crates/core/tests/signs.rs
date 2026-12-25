//! Bảo vệ: V03-04 "biển và đèn đúng vị trí"; mục 28.
//! Thư viện biển, chỗ đặt biển và đèn tín hiệu của các mạng đường trong `data/roads/`.

mod road_common;
use road_common::*;

use carsml_core::road::{Network, cross};
use carsml_core::signals::Light;
use carsml_core::signs::{Library, Status};

fn library_text() -> String {
    let path = format!("{}/../../data/signs/signs.json", env!("CARGO_MANIFEST_DIR"));
    std::fs::read_to_string(path).unwrap()
}

fn library() -> Library {
    Library::from_json(&library_text()).unwrap_or_else(|p| panic!("{p:#?}"))
}

/// Sửa một chỗ trong mạng thử rồi trả lỗi của phần biển và đèn.
fn broken(from: &str, to: &str) -> String {
    let text = change(&text("thu_nut_giao"), from, to);
    match Network::from_json(&text) {
        Ok(net) => list(&net.check_signs(&text, &library())),
        Err(p) => list(&p),
    }
}

fn expect(report: &str, parts: &[&str]) {
    assert!(
        report
            .lines()
            .any(|l| l.starts_with("dòng ") && parts.iter().all(|p| l.contains(p))),
        "cần {parts:?}, nhận:\n{report}"
    );
}

#[test]
fn library_has_every_required_sign() {
    let lib = library();
    for code in [
        "P.127", "DP.134", "P.102", "P.123a", "P.123b", "P.124a", "P.130", "R.122", "W.208",
        "I.401", "W.209", "W.224", "W.201a", "W.201b", "W.203a", "R.301a", "R.301h", "IE.452",
        "IE.453c", "IE.454", "IE.474", "I.414c", "TEN_PHO", "S.502", "I.408", "IE.464a", "IE.467b",
        "R.420", "R.421", "R.306", "P.121",
    ] {
        assert!(lib.find(code).is_some(), "thiếu {code}");
    }
    // V05-06: trị số của biển là số có trong luật, và bốn mã đứng ngoài nhóm chưa đọc quy chuẩn.
    let numbers = |code: &str| lib.find(code).unwrap().value.clone().unwrap().allowed;
    assert!(numbers("R.306").contains(&60.0));
    assert!(
        [35.0, 55.0, 70.0, 100.0]
            .iter()
            .all(|m| numbers("P.121").contains(m))
    );
    for code in ["R.420", "R.421", "R.306"] {
        let sign = lib.find(code).unwrap();
        assert_eq!(sign.validation_status, Status::DaDoiChieu, "{code}");
        assert_eq!(sign.category, "hieu_lenh", "{code}");
    }
    // Điều 47.25: IE.474 bên lề hoặc trên giá, không ở mũi tách.
    assert_ne!(lib.find("IE.474").unwrap().placement.mount, "gore");
    // Biển không có trong quy chuẩn không bao giờ được coi là đã đối chiếu.
    let street = lib.find("TEN_PHO").unwrap();
    assert_eq!(street.validation_status, Status::ChuaDoiChieu);
}

#[test]
fn library_problems_are_reported() {
    let text = library_text();
    let bad = |from: &str, to: &str| {
        assert!(text.contains(from), "{from}");
        Library::from_json(&text.replacen(from, to, 1))
            .unwrap_err()
            .join("\n")
    };
    assert!(bad("\"code\": \"P.123b\"", "\"code\": \"P.123a\"").contains("trùng mã"));
    assert!(bad("\"ground\": \"red\"", "\"ground\": \"tim\"").contains("không có màu"));
    let claimed = bad("\"chua_doi_chieu\"", "\"da_doi_chieu\"");
    assert!(claimed.contains("validation_status"), "{claimed}");
}

#[test]
fn every_road_file_passes() {
    let lib = library();
    let folder = format!("{}/../../data/roads", env!("CARGO_MANIFEST_DIR"));
    let mut seen = 0;
    for file in std::fs::read_dir(folder).unwrap() {
        let path = file.unwrap().path();
        if path.extension().is_some_and(|e| e == "json") {
            let text = std::fs::read_to_string(&path).unwrap();
            let problems = parse(&text).check_signs(&text, &lib);
            assert!(problems.is_empty(), "{path:?}:\n{}", list(&problems));
            seen += 1;
        }
    }
    assert!(seen >= 2);
}

#[test]
fn unknown_codes() {
    let r = broken(r#""code": "P.123a""#, r#""code": "P.999""#);
    expect(&r, &["pho_vong_re_trai", "không có mã biển \"P.999\""]);
    let r = broken(
        r#""extra": {"code": "S.501", "text": "40 m"}"#,
        r#""extra": {"code": "S.599"}"#,
    );
    expect(&r, &["không có mã biển phụ \"S.599\""]);
    let r = broken(
        r#""extra": {"code": "S.501", "text": "40 m"}"#,
        r#""extra": {"code": "P.102"}"#,
    );
    expect(&r, &["không phải biển phụ"]);
    let r = broken(
        r#""kind": "sign", "s": 555, "side": "right", "signs": [{"code": "P.123a"}]"#,
        r#""kind": "sign", "s": 555, "side": "right", "size": "do_thi""#,
    );
    expect(&r, &["pho_vong_re_trai", "chưa ghi mã biển"]);
}

#[test]
fn a_reserved_place_without_a_code_is_fine() {
    let text = change(
        &text("thu_nut_giao"),
        r#""kind": "sign", "s": 555, "side": "right", "signs": [{"code": "P.123a"}]"#,
        r#""kind": "sign", "s": 555, "side": "right""#,
    );
    let net = parse(&text);
    let problems = net.check_signs(&text, &library());
    assert!(problems.is_empty(), "{}", list(&problems));
    let spots = net.spots();
    let spot = spots.iter().find(|s| s.id == "pho_vong_re_trai").unwrap();
    assert!(spot.signs.is_empty());
}

#[test]
fn speed_sign_must_match_the_limit() {
    let r = broken(
        r#""s": 60, "side": "right", "signs": [{"code": "P.127", "value": 50}]"#,
        r#""s": 60, "side": "right", "signs": [{"code": "P.127", "value": 60}]"#,
    );
    expect(&r, &["pho_nam_toc_do", "ghi 60", "50 km/h"]);
    // Đổi giới hạn của đoạn mà quên biển cũng bị bắt.
    let r = broken("[[70, 40], [420, 50]]", "[[70, 30], [420, 50]]");
    expect(&r, &["pho_vong_40", "30 km/h"]);
    expect(&r, &["pho_vong_het_40", "trước", "30 km/h"]);
    // Biển tốc độ tối thiểu so với "min_kmh" của mặt cắt, không so với giới hạn.
    let minimum = |v: u32| {
        broken(
            r#""signs": [{"code": "P.127", "value": 100}]"#,
            &format!(r#""signs": [{{"code": "R.306", "value": {v}}}]"#),
        )
    };
    assert_eq!(minimum(60), "");
    expect(&minimum(80), &["ct_2_toc_do", "ghi 80", "60 km/h"]);
    let r = broken(r#""value": 100"#, r#""value": 105"#);
    expect(&r, &["ct_2_toc_do", "không có số 105"]);
}

#[test]
fn signal_data_problems() {
    let r = broken(
        r#""arms": ["pho_nam", "pho_vong"]"#,
        r#""arms": ["pho_nam", "pho_tay"]"#,
    );
    expect(&r, &["nga_tu", "cắt nhau mà cùng xanh"]);
    let r = broken(
        r#"{"green": 25, "arms": ["pho_dong"]},"#,
        r#"{"green": 25, "arms": ["duong_dan"]},"#,
    );
    expect(&r, &["nga_ba", "\"duong_dan\""]);
    let r = broken(
        r#"{"green": 25, "arms": ["pho_dong"]},
        {"green": 20, "arms": ["pho_vong"]}"#,
        r#"{"green": 20, "arms": ["pho_vong"]}"#,
    );
    expect(&r, &["nga_ba", "\"pho_dong\"", "không có pha xanh"]);
    let r = broken(
        r#""slots": [
        {"id": "ct_2_toc_do", "kind": "sign""#,
        r#""slots": [
        {"id": "ct_2_toc_do", "kind": "signal""#,
    );
    expect(&r, &["ct_2_toc_do", "không thuộc vạch dừng"]);
}

#[test]
fn signalled_arm_without_stop_line() {
    let text = text("thu_nut_giao");
    let mut net = parse(&text);
    let arm = net.nodes[net.nodes.iter().position(|n| n.id == "nga_ba").unwrap()].arms[0];
    let incoming = net.nodes[3]
        .arms
        .iter()
        .copied()
        .find(|a| net.segments[a.segment].lanes(a.incoming()) > 0)
        .unwrap_or(arm);
    net.segments[incoming.segment].ends[incoming.end].stop = None;
    let r = list(&net.check_signs(&text, &library()));
    expect(&r, &["nga_ba", "thiếu vạch dừng"]);
    expect(&r, &["nga_ba", "thiếu chỗ đặt cột đèn"]);
}

/// Quét cả chu kỳ của mọi nút: hai luồng cắt nhau không bao giờ cùng được đi (xanh hoặc vàng), và luồng nào cũng có lúc xanh.
#[test]
fn crossing_ways_are_never_open_together() {
    let net = load("thu_nut_giao");
    let mut junctions = 0;
    for (i, node) in net.nodes.iter().enumerate() {
        let Some(plan) = &node.signals else { continue };
        junctions += 1;
        let links: Vec<_> = net.links.iter().filter(|l| l.node == i).collect();
        let mut greens = vec![0; links.len()];
        let mut pairs = 0;
        for tick in 0..=(plan.cycle() * 20.0) as usize {
            let t = tick as f64 / 20.0;
            let open: Vec<bool> = links
                .iter()
                .map(|l| plan.state((l.from.segment, l.turn), t).light != Light::Red)
                .collect();
            for (a, la) in links.iter().enumerate() {
                greens[a] += usize::from(open[a]);
                for (b, lb) in links.iter().enumerate().skip(a + 1) {
                    if la.from.segment != lb.from.segment && cross(la, lb) {
                        pairs += 1;
                        assert!(!(open[a] && open[b]), "{} giây {t}: {la:?} {lb:?}", node.id);
                    }
                }
            }
        }
        assert!(pairs > 1000 && greens.iter().all(|g| *g > 0), "{}", node.id);
    }
    assert_eq!(junctions, 2);
}
