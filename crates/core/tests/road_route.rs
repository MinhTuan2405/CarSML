//! Bảo vệ: V03-03 "lái được từ bãi đỗ đến lối ra"; mục 14, 16.
//! Tuyến Hà Nội - Hải Phòng chặng 1: đủ thành phần, đủ hồ sơ, và các phần định dạng mà nó dùng (ô đỗ đầu tuyến, khu, cầu vượt).

mod road_common;
use road_common::*;

use carsml_core::road::curve::flat_distance;
use carsml_core::road::data::Class;
use carsml_core::road::{Network, NodeKind, RouteInfo, Turn};
use carsml_core::vehicle::Vec3;

const FILE: &str = "ha_noi_hai_phong_01";

fn first(net: &Network) -> &RouteInfo {
    &net.routes[0]
}

/// Chiều dài phần của tuyến, từ chỗ xuất phát tới đích, đi trên loại đường này.
fn metres(net: &Network, wanted: impl Fn(usize) -> bool) -> f64 {
    let info = first(net);
    let route = net.route(&info.steps, info.start_lane).unwrap();
    (info.start as usize..info.finish as usize)
        .filter(|s| wanted(route.stretch(net, *s as f64).step.segment))
        .count() as f64
}

#[test]
fn route_has_every_part_of_the_trip() {
    let net = load(FILE);
    let info = first(&net);
    let driven = info.finish - info.start;
    println!("dài {driven:.0} m, cả tuyến {:.0} m", info.length);
    assert!((5000.0..8000.0).contains(&driven));
    let class = |c: Class| metres(&net, |i| net.segments[i].class == c);
    println!(
        "phố {:.0}, đường dẫn {:.0}, cao tốc {:.0}",
        class(Class::Street),
        class(Class::Ramp),
        class(Class::Expressway)
    );
    assert!(class(Class::Expressway) >= 3000.0);
    let town = metres(&net, |i| {
        matches!(
            net.segments[i].zone.name(),
            "trung_tam" | "dan_cu" | "ven_do"
        ) && net.segments[i].curve.points[0].x < 1200.0
    });
    assert!(town >= 1200.0, "phố {town:.0} m");
    assert!(metres(&net, |i| net.segments[i].id == "duong_ngoai") >= 500.0);
    let junctions = |arms: usize| {
        net.nodes
            .iter()
            .filter(|n| matches!(n.kind, NodeKind::Junction(_)) && n.arms.len() == arms)
            .count()
    };
    assert_eq!((junctions(4), junctions(3)), (3, 3));
    let zones: Vec<_> = info.zones.iter().map(|z| z.zone).collect();
    println!("{:?}", info.zones);
    assert_eq!(
        zones,
        [
            "dan_cu",
            "trung_tam",
            "dan_cu",
            "ven_do",
            "ngoai_thanh",
            "dong_trong",
            "ngoai_thanh",
            "ven_do"
        ]
    );
    assert!((info.zones.last().unwrap().to - info.length).abs() < 1.0);
}

#[test]
fn route_card_is_complete() {
    let net = load(FILE);
    let info = first(&net);
    let about = info.about.as_ref().unwrap();
    for text in [
        &info.start_name,
        &info.status,
        &about.end_name,
        &about.traffic_note,
        &about.map_version,
        &about.data_source,
        &about.validation_status,
    ] {
        assert!(!text.is_empty());
    }
    assert!(
        !about.road_types.is_empty() && !about.directions.is_empty() && !about.weather.is_empty()
    );
    assert!(about.data_source.contains("tự dựng") && about.validation_status.contains("[ước]"));
    // Thời gian ghi trong hồ sơ phải hợp với quãng đường và giới hạn tốc độ: từ chạy đúng giới hạn tới chậm gấp đôi.
    let route = net.route(&info.steps, info.start_lane).unwrap();
    let fastest: f64 = (info.start as usize..info.finish as usize)
        .map(|s| 3.6 / route.speed_kmh(&net, s as f64) / 60.0)
        .sum();
    println!("nhanh nhất {fastest:.1} phút, ghi {} phút", about.minutes);
    assert!((fastest..fastest * 2.0).contains(&about.minutes));
    let json = info.to_json();
    for key in [
        "about",
        "start_pose",
        "zones",
        "traffic_route",
        "difficulty",
    ] {
        assert!(json.contains(&format!("\"{key}\"")), "thiếu {key}");
    }
}

#[test]
fn trip_starts_in_a_stall_facing_the_gate() {
    let net = load(FILE);
    let info = first(&net);
    let pose = info.start_pose.unwrap();
    let parking = &net.parkings[0];
    let seg = &net.segments[parking.segment];
    let at = Vec3::new(pose.at[0], pose.at[1], pose.at[2]);
    let (s, x) = seg.curve.project(at, 0.0, seg.length());
    assert!(parking.gate[0] + 1.5 < s && s < parking.gate[1] - 1.5);
    let out = seg.side_at(s, parking.side).walk;
    assert!(x > out && x < out + parking.depth);
    // Mũi xe quay ra đường: vuông góc với hướng đoạn, về bên trái.
    let turn = pose.heading - seg.curve.heading(s);
    assert!((turn + std::f64::consts::FRAC_PI_2).abs() < 1e-6);
    let route = net.route(&info.steps, info.start_lane).unwrap();
    assert!(flat_distance(route.line.point(info.start), seg.curve.point(s)) < 0.5);
}

#[test]
fn a_wrong_stall_or_two_starts_are_errors() {
    let bad = |from: &str, to: &str| {
        let changed = change(&text(FILE), from, to);
        list(&Network::from_json(&changed).err().unwrap_or_default())
    };
    let r = bad(r#"["bai_dau", 7]"#, r#"["bai_dau", 70]"#);
    assert!(r.contains("không có ô 70"), "{r}");
    let r = bad(r#""start_stall": ["bai_dau", 7],"#, "");
    assert!(r.contains("start_stall"), "{r}");
    let r = bad(
        r#""traffic_route": "doc_cao_toc""#,
        r#""traffic_route": "cho_khac""#,
    );
    assert!(r.contains("không có tuyến \"cho_khac\""), "{r}");
}

#[test]
fn every_town_junction_is_lit_and_every_limit_has_a_sign() {
    let net = load(FILE);
    let spots = net.spots();
    let dark: Vec<&str> = net
        .stop_lines()
        .iter()
        .filter(|line| {
            !spots.iter().any(|p| {
                p.kind == "signal" && p.segment == line.segment && (p.s - line.s).abs() < 15.0
            })
        })
        .map(|line| net.nodes[line.node].id.as_str())
        .collect();
    // Chỉ ngã ba lên cao tốc ở ngoại thành là không có đèn.
    assert_eq!(dark, ["nga_ba_cao_toc"; 2]);
    let info = first(&net);
    // Từ chỗ xe vào đường, mỗi lần giới hạn đổi phải có biển P.127 trong 80 m; biển bắt đầu cao tốc IE.452 cũng ghi số.
    let route = net.route(&info.steps, info.start_lane).unwrap();
    let mut last = 0.0;
    for s in info.start as usize..info.finish as usize {
        let limit = route.speed_kmh(&net, s as f64);
        if limit != last {
            last = limit;
            let found = (s..s + 80).any(|u| {
                let at = route.stretch(&net, u as f64);
                spots.iter().any(|p| {
                    p.segment == at.step.segment
                        && (p.s - at.s).abs() < 1.0
                        && p.signs.iter().any(|b| {
                            ["P.127", "IE.452"].contains(&b.code.as_str()) && b.value == Some(limit)
                        })
                })
            });
            assert!(found, "không có biển {limit} sau lý trình {s}");
        }
    }
    for code in ["I.414c", "I.414d", "IE.452", "IE.454", "IE.474"] {
        let found = spots.iter().any(|p| p.signs.iter().any(|b| b.code == code));
        assert!(found, "thiếu biển {code}");
    }
}

#[test]
fn route_turns_where_the_trip_says() {
    let net = load(FILE);
    let info = first(&net);
    let turns: Vec<Turn> = info
        .steps
        .windows(2)
        .filter_map(|w| {
            let node = net.segments[w[0].segment].to;
            if !matches!(net.nodes[node].kind, NodeKind::Junction(_)) {
                return None;
            }
            net.links
                .iter()
                .find(|l| {
                    l.node == node && l.from.segment == w[0].segment && l.to.segment == w[1].segment
                })
                .map(|l| l.turn)
        })
        .collect();
    assert_eq!(
        turns,
        [
            Turn::Straight,
            Turn::Left,
            Turn::Straight,
            Turn::Straight,
            Turn::Left,
            Turn::Left
        ]
    );
}

#[test]
fn overpass_clears_the_expressway_and_carries_no_slope() {
    let net = load(FILE);
    let bridge = &net.segments[net.segment_index("cau_vuot").unwrap()];
    let below = &net.segments[net.segment_index("ct_2").unwrap()];
    let span = &bridge.bridges[0];
    let mut least = f64::MAX;
    for s in span.s[0] as usize..span.s[1] as usize {
        let p = bridge.curve.point(s as f64);
        let (u, x) = below.curve.project(p, 0.0, below.length());
        if x.abs() < 13.0 {
            least = least.min(p.y - 1.1 - below.curve.point(u).y);
        }
    }
    println!("tĩnh không dưới dầm {least:.2} m");
    assert!((4.75..8.0).contains(&least));
    let middle = bridge.curve.point((span.s[0] + span.s[1]) / 2.0);
    let under = Vec3::new(middle.x, below.curve.point(900.0).y, middle.z);
    assert!(net.is_under_bridge(under, 0.0));
    assert!(!net.is_under_bridge(below.curve.point(300.0), 5.0));
    // Dưới cầu là mặt cao tốc hay đồng, không phải mái taluy của cầu.
    assert!(net.ground_height(middle) < 4.0);
    let r = {
        let changed = change(
            &text(FILE),
            "\"piers\": [282, 318]",
            "\"piers\": [290, 318]",
        );
        list(&Network::from_json(&changed).err().unwrap_or_default())
    };
    assert!(r.contains("trụ cầu"), "{r}");
}
