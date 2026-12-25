//! Bảo vệ: V03-02, V03-05; mục 16.
//! Mạng đường: đọc hai file thật, câu báo lỗi, đồ thị làn, định vị, tìm đường.

mod road_common;
use road_common::*;

use carsml_core::road::curve::wrap;
use carsml_core::road::{LaneId, Network, NodeKind, Step, Turn};
use carsml_core::vehicle::Vec3;

fn lane(net: &Network, segment: &str, lane: i32) -> LaneId {
    LaneId {
        segment: net.segment_index(segment).unwrap(),
        lane,
    }
}

fn names(net: &Network, steps: &[Step]) -> Vec<String> {
    steps
        .iter()
        .map(|s| {
            let sign = if s.direction < 0 { "-" } else { "" };
            format!("{sign}{}", net.segments[s.segment].id)
        })
        .collect()
}

/// (đoạn ra, làn ra, kiểu rẽ) của một làn.
fn exits(net: &Network, id: LaneId) -> Vec<(String, i32, Turn)> {
    let mut out: Vec<_> = net
        .next_lanes(id)
        .map(|l| (net.segments[l.to.segment].id.clone(), l.to.lane, l.turn))
        .collect();
    out.sort_by(|a, b| a.0.cmp(&b.0));
    out
}

#[test]
fn sample_expressway_keeps_its_shape() {
    let net = load("cao_toc_mau");
    let seg = &net.segments[0];
    assert_eq!(seg.length(), 4000.0);
    // Số đo của bản v0.1, lấy từ road_path.gd trước khi đổi định dạng.
    let old: Vec<[f64; 7]> =
        serde_json::from_str(include_str!("data/cao_toc_mau_v1.json")).unwrap();
    for [s, x, y, z, right_x, right_z, up_y] in old {
        if s >= 4000.0 {
            continue;
        }
        let f = seg.curve.frame(s);
        assert!((f.origin - Vec3::new(x, y, z)).length() < 2e-3, "s={s}");
        assert!((f.right.x - right_x).abs() < 1e-6 && (f.right.z - right_z).abs() < 1e-6);
        assert!((f.up.y - up_y).abs() < 1e-6);
    }
    let side = seg.side_at(1000.0, 0);
    assert_eq!((side.inner_line(), side.outer_line()), (1.5, 9.0));
    assert!((side.border - 12.7).abs() < 1e-9 && (side.edge - 13.1).abs() < 1e-9);
}

#[test]
fn crossroads_connects_every_lane() {
    let net = load("thu_nut_giao");
    // Từ nam lên: làn trong rẽ trái hoặc đi thẳng, làn ngoài rẽ phải hoặc đi thẳng.
    assert_eq!(
        exits(&net, lane(&net, "pho_nam", 1)),
        [
            ("pho_tay".into(), -1, Turn::Left),
            ("pho_vong".into(), -1, Turn::Straight)
        ]
    );
    assert_eq!(
        exits(&net, lane(&net, "pho_nam", 2)),
        [
            ("pho_dong".into(), 2, Turn::Right),
            ("pho_vong".into(), -2, Turn::Straight)
        ]
    );
    // Ngã ba: từ Phố Đông đi thẳng ra đường dẫn một làn, làn trong được rẽ trái.
    assert_eq!(
        exits(&net, lane(&net, "pho_dong", 1)),
        [
            ("duong_dan".into(), 1, Turn::Straight),
            ("pho_vong".into(), 1, Turn::Left)
        ]
    );
}

#[test]
fn ramps_feed_the_auxiliary_lane() {
    let net = load("thu_nut_giao");
    assert_eq!(
        exits(&net, lane(&net, "duong_dan", 1)),
        [("ct_2".into(), 3, Turn::Merge)]
    );
    // Làn tăng tốc hết ở cuối đoạn, phải chuyển sang làn 2.
    let aux = lane(&net, "ct_2", 3);
    assert!(exits(&net, aux).is_empty());
    let [left, right] = net.neighbours(aux, 150.0);
    assert_eq!(left.map(|n| (n.lane.lane, n.allowed)), Some((2, true)));
    assert!(right.is_none());
    assert_eq!(
        exits(&net, lane(&net, "ct_4", 3)),
        [("loi_ra".into(), 1, Turn::Diverge)]
    );
    assert_eq!(net.gores.len(), 2);
}

#[test]
fn solid_line_before_the_stop_line() {
    let net = load("thu_nut_giao");
    let id = lane(&net, "pho_nam", 1);
    let end = net.segments[id.segment].length();
    let allowed = |s: f64| net.neighbours(id, s)[1].map(|n| n.allowed);
    assert_eq!(
        (allowed(100.0), allowed(end - 40.0)),
        (Some(true), Some(false))
    );
}

#[test]
fn locate_finds_segment_lane_and_speed() {
    let net = load("thu_nut_giao");
    // Mọi làn của mọi đoạn: đặt một điểm ở tim làn rồi hỏi lại.
    for id in net.lane_ids() {
        let seg = &net.segments[id.segment];
        let (from, to) = seg.lane_range(id.lane);
        for i in 0..20 {
            let s = from + (to - from) * (i as f64 + 0.5) / 20.0;
            let p = seg.curve.at(s, seg.lane_center(s, id.lane));
            let place = net
                .locate(p, None)
                .unwrap_or_else(|| panic!("{} {s}", seg.id));
            assert_eq!(place.lane, Some(id), "{} s={s}", seg.id);
            assert!((place.s - s).abs() < 0.1, "{} {s} {}", seg.id, place.s);
            assert_eq!(place.speed_kmh, seg.speed_kmh(s));
        }
    }
    let speed = |s: f64| {
        let seg = &net.segments[net.segment_index("pho_vong").unwrap()];
        net.locate(seg.curve.at(s, 1.0), None).unwrap().speed_kmh
    };
    assert_eq!(
        (speed(50.0), speed(200.0), speed(450.0)),
        (50.0, 40.0, 50.0)
    );
    // Ngoài đồng, và trên cao như trên cầu vượt.
    assert!(net.locate(Vec3::new(150.0, 0.0, 100.0), None).is_none());
    assert!(net.locate(Vec3::new(0.0, 8.0, 150.0), None).is_none());
}

#[test]
fn locate_inside_a_junction_follows_the_turn() {
    let net = load("thu_nut_giao");
    for link in net.links.iter().filter(|l| l.curve.is_some()) {
        let c = link.curve.as_ref().unwrap();
        let s = c.length() * 0.6;
        let place = net.locate(c.point(s), Some(c.heading(s))).unwrap();
        assert_eq!(place.junction, Some(link.node));
        let found = &net.links[place.link.unwrap()];
        assert_eq!(
            (found.from.segment, found.node),
            (link.from.segment, link.node)
        );
        let f = found.curve.as_ref().unwrap();
        let (at, x) = f.project(c.point(s), 0.0, f.length());
        assert!(x.abs() < 0.3 && wrap(f.heading(at) - c.heading(s)).abs() < 0.3);
    }
}

#[test]
fn shortest_route_and_recalculation() {
    let net = load("thu_nut_giao");
    let at = |id: &str, s: f64, lane: i32| {
        let seg = &net.segments[net.segment_index(id).unwrap()];
        net.locate(seg.curve.at(s, seg.lane_center(s, lane)), None)
            .unwrap()
    };
    let goal = at("loi_ra", 300.0, 1);
    let steps = net.shortest(&at("pho_nam", 40.0, 1), 1, &goal, 1).unwrap();
    assert_eq!(
        names(&net, &steps),
        [
            "pho_nam",
            "pho_dong",
            "duong_dan",
            "ct_2",
            "ct_3",
            "ct_4",
            "loi_ra"
        ]
    );
    // Đi thẳng nhầm vào Phố Vòng: đi tiếp hết vòng tới ngã ba rồi rẽ ra đường dẫn, không quay đầu.
    let steps = net
        .shortest(&at("pho_vong", 400.0, -1), -1, &goal, 1)
        .unwrap();
    assert_eq!(
        names(&net, &steps),
        ["-pho_vong", "duong_dan", "ct_2", "ct_3", "ct_4", "loi_ra"]
    );
    // Đích ở phía sau trên cùng đoạn: không lùi, đi hết Phố Vòng rồi rẽ lại.
    let steps = net
        .shortest(&at("pho_dong", 200.0, 1), 1, &at("pho_dong", 80.0, 1), 1)
        .unwrap();
    assert_eq!(names(&net, &steps), ["pho_dong", "pho_vong", "pho_dong"]);
    // Đang trong nút giao, giữa lúc rẽ phải từ nam sang đông: tuyến phải đi theo hướng đang rẽ.
    let link = net
        .links
        .iter()
        .find(|l| l.turn == Turn::Right && l.from == lane(&net, "pho_nam", 2))
        .unwrap();
    let c = link.curve.as_ref().unwrap();
    let here = net.locate(c.point(8.0), Some(c.heading(8.0))).unwrap();
    let steps = net.shortest(&here, 1, &goal, 1).unwrap();
    assert_eq!(names(&net, &steps)[..2], ["pho_nam", "pho_dong"]);
    // Đường cụt thì không có tuyến.
    assert!(
        net.shortest(&at("loi_ra", 200.0, 1), 1, &at("pho_nam", 40.0, 1), 0)
            .is_none()
    );
}

#[test]
fn route_line_is_smooth_and_lanes_follow_it() {
    let net = load("thu_nut_giao");
    for info in &net.routes {
        let route = net.route(&info.steps, info.start_lane).unwrap();
        for i in 1..route.line.points.len() {
            let (a, b) = (route.line.points[i - 1], route.line.points[i]);
            let gap = (b - a).length();
            assert!((gap - 1.0).abs() < 0.12, "{} s={i} hở {gap}", info.id);
            let bend = (route.line.headings[i] - route.line.headings[i - 1]).abs();
            assert!(bend < 0.13, "{} s={i} gãy {bend}", info.id);
            let jump = (route.drive[i] - route.drive[i - 1]).abs();
            assert!(jump < 0.25, "{} s={i} đường chạy nhảy {jump}", info.id);
        }
        // Đường xe chạy luôn nằm trong một làn hoặc đang chuyển giữa hai làn, trên mặt đường.
        for (i, x) in route.drive.iter().enumerate() {
            let s = i as f64;
            let p = route.line.at(s, *x);
            assert!(net.locate(p, None).is_some(), "{} s={s}", info.id);
        }
    }
    // Tuyến ra cao tốc: vào làn 3 rồi chuyển sang làn 2 trước khi hết làn; sang làn 3 trước lối ra.
    let info = &net.routes[0];
    let route = net.route(&info.steps, info.start_lane).unwrap();
    assert_eq!(
        route.lanes,
        [(2, 2), (2, 2), (1, 1), (3, 2), (2, 2), (2, 3), (1, 1)]
    );
}

#[test]
fn stop_lines_and_spots() {
    let net = load("thu_nut_giao");
    // Bốn nhánh của ngã tư và hai nhánh có xe đi vào của ngã ba.
    assert_eq!(net.stop_lines().len(), 6);
    let spots = net.spots();
    let count = |kind: &str| spots.iter().filter(|s| s.kind == kind).count();
    // Phố Vòng: chỗ đổi giới hạn có biển khai tay cho chiều đi, chiều về tự sinh. Hai đường dẫn mỗi đường một biển.
    let slots: usize = net.segments.iter().map(|s| s.slots.len()).sum();
    assert_eq!(
        (count("signal"), count("sign"), count("speed")),
        (6, slots, 4)
    );
    for s in &spots {
        let seg = &net.segments[s.segment];
        assert!(
            s.x.abs() > seg.side_at(s.s, usize::from(s.x < 0.0)).border,
            "{}",
            s.id
        );
    }
    let lot = &net.parkings[0];
    let stalls = net.stalls(lot);
    assert_eq!(stalls.len(), 20);
    assert!(net.locate(stalls[0].0, None).is_none());
    assert!(!net.is_clear(stalls[0].0, 1.0) && net.is_clear(Vec3::new(150.0, 0.0, 100.0), 5.0));
}

#[test]
fn junction_reports_its_kind() {
    let net = load("thu_nut_giao");
    let kinds: Vec<_> = net
        .nodes
        .iter()
        .map(|n| match n.kind {
            NodeKind::End => 'E',
            NodeKind::Join => 'J',
            NodeKind::Ramps => 'R',
            NodeKind::Junction(_) => 'X',
        })
        .collect();
    assert_eq!(
        kinds,
        ['E', 'E', 'X', 'X', 'E', 'R', 'J', 'J', 'R', 'E', 'E']
    );
}
