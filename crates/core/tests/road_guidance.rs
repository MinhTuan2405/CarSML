//! Bảo vệ: V03-05 "rẽ sai thì GPS dẫn lại được đến đích"; mục 33.
//! Chỉ đường: danh sách chỉ dẫn, theo dõi xe, tìm đường lại khi rẽ sai, bỏ lỡ lối ra, vào ngõ cụt.

mod road_common;
use road_common::*;

use carsml_core::road::guidance::{
    Goal, Guide, MoveKind, NoRoute, Status, choices, goal_of, reroute,
};
use carsml_core::road::{Network, Turn};
use carsml_core::vehicle::Vec3;
use std::f64::consts::PI;
use std::time::Instant;

const NET: &str = "thu_chi_duong";

fn guide(net: &Network, route: usize) -> Guide {
    let info = &net.routes[route];
    let route = net.route(&info.steps, info.start_lane).unwrap();
    Guide::new(net, route, goal_of(net, info).unwrap(), info.start).unwrap()
}

/// Chỗ và hướng của xe chạy đúng làn `lane` của đoạn, ở lý trình `s`.
fn on(net: &Network, id: &str, s: f64, lane: i32) -> (Vec3, f64) {
    let seg = &net.segments[net.segment_index(id).unwrap()];
    let turn = if lane > 0 { 0.0 } else { PI };
    (
        seg.curve.at(s, seg.lane_center(s, lane)),
        seg.curve.heading(s) + turn,
    )
}

fn names(net: &Network, guide: &Guide) -> Vec<String> {
    let name = |s: &carsml_core::road::Step| {
        let sign = if s.direction < 0 { "-" } else { "" };
        format!("{sign}{}", net.segments[s.segment].id)
    };
    guide.route.steps.iter().map(name).collect()
}

/// Lái dọc một đoạn từ `from` tới `to` (theo lý trình đoạn), mỗi mét hỏi một lần. Trả quãng đã đi khi bị coi là lệch.
fn leave(net: &Network, g: &mut Guide, id: &str, from: f64, to: f64, lane: i32) -> Option<f64> {
    let n = (to - from).abs() as usize;
    (0..=n).find_map(|i| {
        let s = from + (to - from).signum() * i as f64;
        let (p, h) = on(net, id, s, lane);
        (g.track(net, p, h) == Status::OffRoute).then_some(i as f64)
    })
}

#[test]
fn moves_of_the_route() {
    let net = load(NET);
    let g = guide(&net, 0);
    let list: Vec<_> = g.moves.iter().map(|m| (m.kind, m.name.as_str())).collect();
    assert_eq!(
        list,
        [
            (MoveKind::Right, "Phố Đông"),
            (MoveKind::Ramp, "Đường dẫn cao tốc"),
            (MoveKind::Merge, "Cao tốc thử"),
            (MoveKind::Exit, "Lối ra 1"),
            (MoveKind::Straight, "Phố Đích"),
            (MoveKind::Arrive, ""),
        ]
    );
    // Rẽ phải từ làn ngoài; ra cao tốc từ làn 3; đường dẫn một làn thì không có gì để chọn.
    assert_eq!((g.moves[0].lanes, &g.moves[0].good[..]), (2, &[2][..]));
    assert_eq!((g.moves[3].lanes, &g.moves[3].good[..]), (3, &[3][..]));
    assert_eq!((g.moves[2].lanes, g.moves[4].lanes), (0, 0));
    assert_eq!(g.moves[1].turn, Turn::Straight);
    assert!(
        g.moves
            .windows(2)
            .all(|w| w[0].at < w[0].done && w[0].done <= w[1].at || w[0].at == w[0].done)
    );
    // Tuyến cũ: rẽ trái ở ngã tư, rẽ trái hay phải vào đường dẫn ở ngã ba.
    let net = load("thu_nut_giao");
    let g = guide(&net, 2);
    assert_eq!(g.moves[0].kind, MoveKind::Left);
    assert_eq!(
        (g.moves[1].kind, g.moves[1].turn),
        (MoveKind::Ramp, Turn::Left)
    );
}

#[test]
fn following_the_route_counts_down_and_never_leaves() {
    for id in ["thu_nut_giao", NET, "cao_toc_mau"] {
        let net = load(id);
        for r in 0..net.routes.len() {
            let mut g = guide(&net, r);
            let (mut left, mut seconds, mut next) = (f64::INFINITY, f64::INFINITY, 0);
            let mut s = net.routes[r].start;
            while s <= g.finish + 1.0 {
                let p = g.route.line.at(s, g.route.drive[s as usize]);
                let status = g.track(&net, p, g.route.line.heading(s));
                let at = format!("{id} tuyến {r} s={s}");
                assert_ne!(status, Status::OffRoute, "{at}");
                assert_ne!(status, Status::OffRoad, "{at}");
                assert!((g.station - s).abs() < 6.0, "{at} dò ra {}", g.station);
                assert!(
                    g.meters_left() <= left + 1.0 && g.seconds_left() <= seconds + 0.2,
                    "{at}"
                );
                (left, seconds) = (g.meters_left(), g.seconds_left());
                let i = g.moves.iter().position(|m| m.at == g.next().at).unwrap();
                assert!(i == next || i == next + 1, "{at} nhảy chỉ dẫn");
                next = i;
                s += 1.0;
            }
            assert_eq!((g.status, left, seconds), (Status::Arrived, 0.0, 0.0));
            assert_eq!(next, g.moves.len() - 1);
        }
    }
}

#[test]
fn time_follows_the_speed_limits() {
    let net = load("cao_toc_mau");
    let g = guide(&net, 0);
    // 2600 m ở 100 km/h.
    assert!((g.meters_left() - 2600.0).abs() < 1e-6 && (g.seconds_left() - 93.6).abs() < 0.1);
}

#[test]
fn wrong_turn_at_the_crossroads() {
    let net = load(NET);
    let mut g = guide(&net, 0);
    // Đi thẳng vào Phố Vòng thay vì rẽ phải.
    let length = net.segments[net.segment_index("pho_vong").unwrap()].length();
    g.station = g.moves[0].done;
    let off = leave(&net, &mut g, "pho_vong", length - 20.0, 100.0, -1).unwrap();
    assert!((10.0..20.0).contains(&off), "{off}");
    let (p, h) = on(&net, "pho_vong", length - 20.0 - off, -1);
    let new = reroute(&net, p, h, g.goal).unwrap();
    assert_eq!(names(&net, &new)[..2], ["-pho_vong", "duong_dan"]);
    assert_eq!(names(&net, &new).last().unwrap(), "pho_dich");
    let mut new = new;
    assert_eq!(new.track(&net, p, h), Status::OnRoute);
    assert_eq!(
        (new.next().kind, new.next().turn),
        (MoveKind::Ramp, Turn::Left)
    );
    // Rẽ trái nhầm vào phố cụt phía tây: không có vòng về, không được bảo quay đầu.
    let (p, h) = on(&net, "pho_tay", 200.0, -1);
    assert_eq!(reroute(&net, p, h, g.goal).unwrap_err(), NoRoute::NoWay);
}

#[test]
fn missed_exit_leads_to_the_next_one() {
    let net = load(NET);
    let mut g = guide(&net, 0);
    g.station = g.moves[3].at;
    let off = leave(&net, &mut g, "ct_5", 1.0, 200.0, 2).unwrap();
    assert!(off < 20.0, "{off}");
    let (p, h) = on(&net, "ct_5", 1.0 + off, 2);
    let new = reroute(&net, p, h, g.goal).unwrap();
    assert_eq!(
        names(&net, &new),
        ["ct_5", "ct_6", "loi_ra_2", "-pho_ngang", "pho_dich"]
    );
    let kinds: Vec<_> = new.moves.iter().map(|m| m.kind).collect();
    assert_eq!(
        kinds,
        [
            MoveKind::Exit,
            MoveKind::Right,
            MoveKind::Left,
            MoveKind::Arrive
        ]
    );
    // Qua luôn lối ra cuối: cao tốc không có chỗ quay lại.
    let (p, h) = on(&net, "ct_7", 60.0, 1);
    assert_eq!(reroute(&net, p, h, g.goal).unwrap_err(), NoRoute::NoWay);
    // Mạng không có lối ra thứ hai thì cũng nói rõ.
    let old = load("thu_nut_giao");
    let goal = goal_of(&old, &old.routes[0]).unwrap();
    let (p, h) = on(&old, "ct_5", 60.0, 1);
    assert_eq!(reroute(&old, p, h, goal).unwrap_err(), NoRoute::NoWay);
}

#[test]
fn dead_end_wrong_way_and_field() {
    let net = load(NET);
    let goal = guide(&net, 0).goal;
    let (p, h) = on(&net, "pho_cut", 100.0, 1);
    assert_eq!(reroute(&net, p, h, goal).unwrap_err(), NoRoute::NoWay);
    // Người chơi tự quay được đầu ở phố cụt thì có đường.
    let (p, h) = on(&net, "pho_cut", 100.0, -1);
    assert_eq!(
        names(&net, &reroute(&net, p, h, goal).unwrap()),
        ["-pho_cut", "-pho_ngang", "pho_dich"]
    );
    // Chạy ngược chiều trên đường dẫn một chiều.
    let (p, h) = on(&net, "duong_dan", 100.0, 1);
    assert_eq!(reroute(&net, p, h + PI, goal).unwrap_err(), NoRoute::NoWay);
    let field = Vec3::new(150.0, 0.0, 150.0);
    assert_eq!(
        reroute(&net, field, 0.0, goal).unwrap_err(),
        NoRoute::OffRoad
    );
    let mut g = guide(&net, 0);
    assert_eq!(g.track(&net, field, 0.0), Status::OffRoad);
    // Hết phố cụt.
    let end = net.segments[net.segment_index("pho_cut").unwrap()].length();
    let (p, h) = on(&net, "pho_cut", end - 1.0, 1);
    g.track(&net, p, h);
    assert!(g.at_edge);
}

#[test]
fn turning_around_on_the_route_is_noticed() {
    let net = load(NET);
    let mut g = guide(&net, 0);
    g.station = g.route.step_start(1) + 100.0;
    assert!(leave(&net, &mut g, "pho_dong", 200.0, 100.0, -1).is_some());
    // Lùi xe thì đầu xe vẫn đúng hướng: không lệch, quãng còn lại tăng lên.
    let mut g = guide(&net, 0);
    g.station = g.route.step_start(1) + 100.0;
    for i in 0..40 {
        let (p, h) = on(&net, "pho_dong", 150.0 - f64::from(i), 1);
        assert_eq!(g.track(&net, p, h), Status::OnRoute);
    }
}

#[test]
fn lane_binds_only_past_the_solid_line() {
    let net = load(NET);
    let goal = guide(&net, 0).goal;
    let end = net.segments[net.segment_index("pho_nam").unwrap()].length();
    let next = |s: f64, lane: i32| {
        let (p, h) = on(&net, "pho_nam", s, lane);
        names(&net, &reroute(&net, p, h, goal).unwrap())[1].clone()
    };
    // Còn đổi làn được thì rẽ phải; đã sát vạch dừng ở làn trong thì chỉ còn đi thẳng, rồi vòng về.
    assert_eq!(next(end - 150.0, 1), "pho_dong");
    assert_eq!(next(end - 20.0, 2), "pho_dong");
    assert_eq!(next(end - 20.0, 1), "-pho_vong");
}

#[test]
fn every_lane_gets_a_legal_route_or_a_clear_no() {
    // Đứng ở mọi làn, mọi 20 m của mọi mạng: đường tìm được chỉ gồm liên kết có thật, không quay đầu.
    for id in ["thu_nut_giao", NET] {
        let net = load(id);
        let goal: Goal = guide(&net, 0).goal;
        let (mut found, mut none) = (0, 0);
        for lane in net.lane_ids() {
            let (from, to) = net.segments[lane.segment].lane_range(lane.lane);
            let mut s = from + 1.0;
            while s < to {
                let (p, h) = on(&net, &net.segments[lane.segment].id.clone(), s, lane.lane);
                match reroute(&net, p, h, goal) {
                    Ok(g) => {
                        found += 1;
                        for w in g.route.steps.windows(2) {
                            assert!(
                                !(w[0].segment == w[1].segment && w[0].direction != w[1].direction)
                            );
                        }
                        assert!(g.station <= g.finish);
                    }
                    Err(e) => {
                        assert_eq!(e, NoRoute::NoWay);
                        none += 1;
                    }
                }
                s += 20.0;
            }
        }
        assert!(found > 100 && none > 10, "{id} {found} {none}");
    }
}

#[test]
fn choices_differ_and_reach_the_goal() {
    let net = load(NET);
    let list = choices(&net, &net.routes[0], 2);
    let via: Vec<_> = list.iter().map(|c| c.via.as_str()).collect();
    assert_eq!(list.len(), 3, "{via:?}");
    assert_eq!(list[0].guide.route.steps, net.routes[0].steps);
    // Phố Vòng thay Phố Đông; hoặc bỏ lối ra 1, đi lối ra 2 rồi Phố Ngang.
    assert_eq!(via[0], "");
    assert!(
        via[1..].contains(&"Phố Vòng") && !via[1..].contains(&""),
        "{via:?}"
    );
    assert!(list.iter().all(|c| c.guide.finish > c.guide.station));
    let net = load("cao_toc_mau");
    let list = choices(&net, &net.routes[0], 2);
    assert_eq!((list.len(), list[0].via.as_str()), (1, ""));
}

/// In thời gian tìm đường lại, kể cả bảng theo từng mét.
#[test]
fn rerouting_time() {
    let net = load(NET);
    let goal = guide(&net, 0).goal;
    let (p, h) = on(&net, "pho_vong", 400.0, -1);
    let mut times: Vec<[f64; 2]> = (0..20)
        .map(|_| {
            let start = Instant::now();
            let g = reroute(&net, p, h, goal).unwrap();
            let searched = start.elapsed().as_secs_f64() * 1e3;
            let table = g.route.table(&net);
            assert_eq!(table.speeds.len(), g.route.line.points.len());
            [searched, start.elapsed().as_secs_f64() * 1e3]
        })
        .collect();
    times.sort_by(|a, b| a[1].total_cmp(&b[1]));
    let length = reroute(&net, p, h, goal).unwrap().finish;
    println!(
        "tính lại {length:.0} m: tìm {:.2} ms, cả bảng {:.2} ms",
        times[10][0], times[10][1]
    );
}
