//! Bảo vệ: V04-01 (giữ làn, giữ khoảng cách, chuyển làn, dừng đèn đỏ) và mục 25: nhập làn, vượt, nhường, tránh vật cản, không sinh xe ngay trước đầu xe
//! người chơi. Mỗi ca một điều; và ca âm: bộ kiểm phải bắt được lỗi khi có lỗi. 30 phút giao thông ở `traffic_long.rs`.

mod traffic_common;

use carsml_core::road::curve::{direction, flat_distance, right_of};
use carsml_core::road::{LaneId, Network, Turn};
use carsml_core::signals::Light;
use carsml_core::traffic::map::PathKind;
use carsml_core::traffic::{Event, Player, TICK, Traffic, Why};
use traffic_common::*;

fn empty(road: &str) -> Traffic {
    Traffic::new(network(road), spec(), 1)
}

fn lane(net: &Network, segment: &str, lane: i32) -> LaneId {
    LaneId {
        segment: net.segment_index(segment).unwrap(),
        lane,
    }
}

/// Đặt xe có đích ở đầu cụt `exit`.
fn put(t: &mut Traffic, model: &str, at: (&str, i32, f64), v: f64, exit: &str) -> u32 {
    let id = lane(&t.net, at.0, at.1);
    let car = t.place(model, id, at.2, v).unwrap();
    let node = t.net.nodes.iter().position(|n| n.id == exit).unwrap();
    let gate = t.map.gates.iter().position(|g| g.node == node).unwrap();
    t.car_mut(car).unwrap().exit = gate;
    car
}

/// Từ mũi xe `back` tới đuôi xe `front`, đo thẳng.
fn gap(t: &Traffic, back: u32, front: u32) -> f64 {
    let (a, b) = (t.body(t.car(back).unwrap()), t.body(t.car(front).unwrap()));
    flat_distance(a.at, b.at) - a.half_length - b.half_length
}

#[test]
fn follows_a_slower_car_at_a_safe_distance() {
    let mut t = empty("thu_nut_giao");
    let slow = put(&mut t, "pickup", ("loi_ra", 1, 120.0), 6.0, "cuoi_loi_ra");
    let back = put(&mut t, "sedan", ("loi_ra", 1, 20.0), 14.0, "cuoi_loi_ra");
    t.car_mut(slow).unwrap().limit = 6.0;
    let mut audit = Audit::default();
    run(&mut t, 30.0, &mut audit);
    let (car, gap) = (t.car(back).unwrap(), gap(&t, back, slow));
    assert!((car.v - 6.0).abs() < 0.2, "chạy {:.2} m/s", car.v);
    assert_eq!(car.why, Why::Behind(slow));
    // Khoảng khi đứng cộng quãng đi trong một giây rưỡi.
    assert!((6.0..15.0).contains(&gap), "cách {gap:.1} m");
    assert!(
        audit.hardest_brake < 2.5,
        "phanh {:.1}",
        audit.hardest_brake
    );
    audit.finish();
}

#[test]
fn overtakes_and_returns_to_the_outer_lane() {
    let mut t = empty("ha_noi_hai_phong_01");
    let slow = put(&mut t, "postvan", ("ct_2", 2, 300.0), 14.0, "ct_dong");
    let fast = put(&mut t, "sedan", ("ct_2", 2, 150.0), 25.0, "ct_dong");
    t.car_mut(slow).unwrap().limit = 14.0;
    let mut audit = Audit::default();
    let of = |t: &Traffic| match t.map.paths[t.car(fast).unwrap().path].kind {
        PathKind::Lane(l) => l.lane,
        PathKind::Link(_) => 0,
    };
    let mut lanes = vec![2];
    // (bắt đầu xi nhan, bắt đầu sang, sang xong) của từng lần.
    let (mut signalled, mut moving) = (None, None);
    let mut changes = Vec::new();
    for i in 1..=1500 {
        let time = f64::from(i) * TICK;
        t.step(time, None);
        audit.look(&mut t);
        let car = t.car(fast).unwrap();
        if car.signal != 0 && signalled.is_none() {
            signalled = Some(time);
        }
        if of(&t) != lanes[lanes.len() - 1] {
            lanes.push(of(&t));
            moving = Some(time);
        }
        let center = t.map.paths[t.car(fast).unwrap().path].curve.point(car.u);
        if let Some(start) = moving
            && flat_distance(t.body(t.car(fast).unwrap()).at, center) < 0.02
        {
            changes.push((start - signalled.unwrap(), time - start));
            (signalled, moving) = (None, None);
        }
        if lanes == [2, 1, 2] && moving.is_none() {
            break;
        }
    }
    println!("xi nhan trước, thời gian sang làn: {changes:.1?}");
    assert_eq!(lanes, [2, 1, 2]);
    assert_eq!(changes.len(), 2);
    for (warned, took) in changes {
        assert!(warned >= 1.4, "chỉ báo trước {warned:.1} s");
        assert!((3.0..8.0).contains(&took), "sang làn mất {took:.1} s");
    }
    let along = |id: u32| t.body(t.car(id).unwrap()).at;
    assert!(flat_distance(along(fast), along(slow)) > 10.0);
    audit.finish();
}

#[test]
fn does_not_cut_off_a_car_coming_up_in_the_next_lane() {
    let mut t = empty("ha_noi_hai_phong_01");
    let slow = put(&mut t, "postvan", ("ct_2", 2, 300.0), 13.0, "ct_dong");
    let waits = put(&mut t, "suv", ("ct_2", 2, 265.0), 13.0, "ct_dong");
    let quick = put(&mut t, "sedan", ("ct_2", 1, 235.0), 25.0, "ct_dong");
    t.car_mut(slow).unwrap().limit = 13.0;
    let mut audit = Audit::default();
    let mut worst = 0.0_f64;
    let mut passed = false;
    for i in 1..=800 {
        t.step(f64::from(i) * TICK, None);
        audit.look(&mut t);
        worst = worst.min(t.car(quick).unwrap().a);
        let lane = |id: u32| t.car(id).unwrap().path;
        if lane(waits) == lane(quick) && !passed {
            passed = true;
            assert!(
                t.car(quick).unwrap().u > t.car(waits).unwrap().u,
                "sang trước mũi xe đang tới"
            );
        }
    }
    assert!(passed, "không vượt sau khi xe kia đi qua");
    assert!(worst > -2.0, "xe ở làn kia phải phanh {worst:.1}");
    audit.finish();
}

#[test]
fn merges_from_the_ramp_without_making_the_expressway_brake_hard() {
    let mut t = empty("thu_nut_giao");
    let mut stream = Vec::new();
    for i in 0..12 {
        let s = 20.0 + 38.0 * f64::from(i);
        stream.push(put(&mut t, "sedan", ("ct_1", 2, s), 24.0, "ct_dong"));
    }
    let ramp = t.net.segments[t.net.segment_index("duong_dan").unwrap()].length();
    let joins = put(
        &mut t,
        "suv",
        ("duong_dan", 1, ramp - 150.0),
        14.0,
        "ct_dong",
    );
    let mut audit = Audit::default();
    let (mut merged, mut slowest) = (None, f64::MAX);
    for i in 1..=1200 {
        t.step(f64::from(i) * TICK, None);
        audit.look(&mut t);
        let Some(car) = t.car(joins) else { break };
        slowest = slowest.min(car.v);
        if let PathKind::Lane(l) = t.map.paths[car.path].kind
            && t.net.segments[l.segment].id == "ct_2"
            && l.lane == 2
        {
            merged.get_or_insert(f64::from(i) * TICK);
        }
    }
    println!(
        "nhập làn lúc {merged:.1?} s, chậm nhất {slowest:.1} m/s, phanh {:.1}",
        audit.hardest_brake
    );
    assert!(merged.is_some());
    assert!(slowest > 5.0, "xe nhập phải bò {slowest:.1} m/s");
    assert!(
        audit.hardest_brake < 4.0,
        "có xe phanh {:.1}",
        audit.hardest_brake
    );
    audit.finish();
}

#[test]
fn a_left_turn_waits_for_oncoming_traffic() {
    let mut t = empty("ha_noi_hai_phong_01");
    let start = both_streets_go(&t);
    let from = t.net.segment_index("pho_1").unwrap();
    let length = t.net.segments[from].length();
    let turning = put(&mut t, "sedan", ("pho_1", 1, length - 32.0), 6.0, "n1_bac");
    let straight = put(&mut t, "suv", ("pho_2", -1, 62.0), 11.0, "dau_pho");
    let mut audit = Audit::default();
    let (mut turned, mut went, mut waited) = (None, None, 0.0_f64);
    for i in 1..=440 {
        let time = start + f64::from(i) * TICK;
        t.step(time, None);
        audit.look(&mut t);
        let on_link = |id: u32| {
            t.car(id)
                .is_some_and(|c| matches!(t.map.paths[c.path].kind, PathKind::Link(_)))
        };
        if on_link(turning) {
            turned.get_or_insert(time);
        }
        if on_link(straight) {
            went.get_or_insert(time);
            waited = waited.min(t.car(straight).unwrap().a);
        }
    }
    println!("xe thẳng vào nút {went:.1?}, xe rẽ trái {turned:.1?}");
    assert!(turned.unwrap() > went.unwrap() + 0.5);
    assert!(waited > -1.0, "xe đi thẳng phải phanh {waited:.1}");
    audit.finish();
}

/// Lúc hai phía phố ở ngã tư 1 bắt đầu cùng xanh, còn hơn 22 giây.
fn both_streets_go(t: &Traffic) -> f64 {
    let node = t.net.nodes.iter().find(|n| n.id == "nga_tu_1").unwrap();
    let plan = node.signals.as_ref().unwrap();
    let from = t.net.segment_index("pho_1").unwrap();
    let start = (0..200).map(f64::from).find(|&s| {
        let state = plan.state((from, Turn::Left), s);
        state.light == Light::Green && state.left > 22.0
    });
    start.unwrap()
}

/// Như trên, mà xe đi thẳng ngược chiều là người chơi.
#[test]
fn a_left_turn_waits_for_the_player_coming_the_other_way() {
    let mut t = empty("ha_noi_hai_phong_01");
    let start = both_streets_go(&t);
    let length = t.net.segments[t.net.segment_index("pho_1").unwrap()].length();
    let turning = put(&mut t, "sedan", ("pho_1", 1, length - 32.0), 6.0, "n1_bac");
    let me = player_on(&t.net, ("pho_2", -1, 62.0), 0.0, 11.0);
    let center = t.net.nodes.iter().find(|n| n.id == "nga_tu_1").unwrap().at;
    let mut audit = Audit::default();
    let (mut turned, mut passed) = (None, None);
    for i in 1..=300 {
        let time = f64::from(i) * TICK;
        let mut now = me;
        now.body.at = me.body.at + me.velocity * time;
        if flat_distance(now.body.at, me.body.at) > flat_distance(center, me.body.at) {
            passed.get_or_insert(time);
        }
        t.step(start + time, Some(now));
        audit.look(&mut t);
        let car = t.car(turning).unwrap();
        if matches!(t.map.paths[car.path].kind, PathKind::Link(_)) {
            turned.get_or_insert(time);
        }
    }
    println!("người chơi qua giữa nút {passed:.1?}, xe rẽ trái vào nút {turned:.1?}");
    assert!(turned.unwrap() > passed.unwrap());
    audit.finish();
}

/// Đèn xanh mà bên kia nút không còn chỗ thì đứng sau vạch, không vào nút rồi chắn hướng khác.
#[test]
fn does_not_enter_a_junction_it_cannot_leave() {
    let mut t = empty("ha_noi_hai_phong_01");
    let start = both_streets_go(&t);
    let length = t.net.segments[t.net.segment_index("pho_1").unwrap()].length();
    let car = put(&mut t, "sedan", ("pho_1", 1, length - 60.0), 9.0, "nc_dong");
    let me = player_on(&t.net, ("pho_2", 1, 16.0), 0.0, 0.0);
    let mut audit = Audit::default();
    for i in 1..=300 {
        t.step(start + f64::from(i) * TICK, Some(me));
        audit.look(&mut t);
        let car = t.car(car).unwrap();
        assert!(
            matches!(t.map.paths[car.path].kind, PathKind::Lane(_)),
            "vào nút ở giây {:.1}",
            f64::from(i) * TICK
        );
    }
    // Đèn vẫn đang xanh, nên đứng yên là vì bên kia hết chỗ.
    assert!(t.car(car).unwrap().v < 0.1);
    audit.finish();
}

#[test]
fn waits_at_the_red_light_just_behind_the_line() {
    let mut t = empty("ha_noi_hai_phong_01");
    let node = t.net.nodes.iter().position(|n| n.id == "nga_tu_2").unwrap();
    let plan = t.net.nodes[node].signals.clone().unwrap();
    let segment = t.net.segment_index("dai_lo_1").unwrap();
    let start = (0..200).map(f64::from).find(|&s| {
        let state = plan.state((segment, Turn::Straight), s);
        state.light == Light::Red && state.left > 24.0
    });
    let start = start.unwrap();
    let length = t.net.segments[segment].length();
    let first = put(
        &mut t,
        "sedan",
        ("dai_lo_1", 1, length - 150.0),
        13.0,
        "nc_dong",
    );
    let second = put(
        &mut t,
        "citybus",
        ("dai_lo_1", 1, length - 180.0),
        13.0,
        "nc_dong",
    );
    let mut audit = Audit::default();
    for i in 1..=460 {
        t.step(start + f64::from(i) * TICK, None);
        audit.look(&mut t);
    }
    let car = t.car(first).unwrap();
    let nose = car.u + t.body(car).half_length;
    let end = &t.net.segments[segment].ends[1];
    let line = t.map.paths[car.path].length() - (end.stop.unwrap() - end.cut);
    println!(
        "mũi xe cách vạch {:.2} m, xe sau cách {:.2} m",
        line - nose,
        gap(&t, second, first)
    );
    assert!(car.v == 0.0 && car.why == Why::Light);
    // Dung sai: không lấn vạch, và không đứng xa vạch quá 2,5 m.
    assert!((0.0..2.5).contains(&(line - nose)));
    assert!((1.0..4.0).contains(&gap(&t, second, first)));
    assert!(
        audit.hardest_brake < 3.6,
        "phanh {:.1}",
        audit.hardest_brake
    );
    // Đèn xanh thì đi.
    for i in 461..=1000 {
        t.step(start + f64::from(i) * TICK, None);
        audit.look(&mut t);
    }
    assert!(
        t.car(first)
            .is_none_or(|c| c.path != t.map.lane(LaneId { segment, lane: 1 }).unwrap())
    );
    audit.finish();
}

#[test]
fn stops_behind_a_player_standing_in_the_only_lane() {
    let mut t = empty("thu_nut_giao");
    let car = put(&mut t, "suv", ("loi_ra", 1, 60.0), 15.0, "cuoi_loi_ra");
    let me = player_on(&t.net, ("loi_ra", 1, 250.0), 0.0, 0.0);
    let mut audit = Audit::default();
    for i in 1..=1000 {
        t.step(f64::from(i) * TICK, Some(me));
        audit.look(&mut t);
    }
    let c = t.car(car).unwrap();
    let gap = flat_distance(t.body(c).at, me.body.at) - t.body(c).half_length - me.body.half_length;
    println!("{}, cách {gap:.1} m", place(&t, c));
    assert!(c.v == 0.0 && c.why == Why::Player);
    assert!((1.0..6.0).contains(&gap), "cách {gap:.1} m");
    assert!(audit.hardest_brake < 2.6);
    // Người chơi đi khỏi thì xe đi tiếp.
    for i in 1001..=2400 {
        t.step(f64::from(i) * TICK, None);
    }
    assert!(t.car(car).is_none(), "không đi tiếp");
}

#[test]
fn goes_round_a_player_standing_in_one_of_two_lanes() {
    let mut t = empty("ha_noi_hai_phong_01");
    let mut cars = Vec::new();
    for i in 0..4 {
        let s = 60.0 + 18.0 * f64::from(i);
        cars.push(put(&mut t, "sedan", ("dai_lo_2", 2, s), 8.0, "nc_dong"));
    }
    let me = player_on(&t.net, ("dai_lo_2", 2, 170.0), 0.0, 0.0);
    let mut audit = Audit::default();
    for i in 1..=1800 {
        t.step(f64::from(i) * TICK, Some(me));
        audit.look(&mut t);
    }
    let segment = t.net.segment_index("dai_lo_2").unwrap();
    for id in cars {
        let past = t.car(id).is_none_or(|c| match t.map.paths[c.path].kind {
            PathKind::Lane(l) => l.segment != segment || c.u > 178.0,
            PathKind::Link(_) => true,
        });
        assert!(past, "xe {id} vẫn ở sau: {}", place(&t, t.car(id).unwrap()));
    }
    audit.finish();
}

#[test]
fn brakes_when_the_player_cuts_in() {
    // Người chơi chạy 15 m/s ở làn 1, sang làn 2 trong 2,5 giây ngay trước xe đang chạy 24 m/s.
    for ahead in [22.0, 28.0, 40.0] {
        let mut t = empty("ha_noi_hai_phong_01");
        let car = put(&mut t, "sedan", ("ct_2", 2, 300.0), 24.0, "ct_dong");
        let mut audit = Audit::default();
        let mut closest = f64::MAX;
        for i in 1..=400 {
            let time = f64::from(i) * TICK;
            let part = (time / 2.5).min(1.0);
            let s = 300.0 + ahead + 15.0 * time;
            let mut me = player_on(&t.net, ("ct_2", 1, s), 3.75 * part, 15.0);
            if part < 1.0 {
                me.velocity = me.velocity + right_of(me.body.heading) * 1.5;
            }
            t.step(time, Some(me));
            audit.look(&mut t);
            let c = t.car(car).unwrap();
            let away = me.body.at - t.body(c).at;
            // Chỉ tính lúc còn ở sau: về sau xe này vượt lên.
            let along = away.dot(direction(me.body.heading));
            if away.dot(right_of(me.body.heading)).abs() < 1.9 && along > 0.0 {
                closest = closest.min(away.dot(direction(me.body.heading)) - 4.7);
            }
        }
        println!(
            "cắt mặt cách {ahead} m: phanh {:.1} m/s², gần nhất {closest:.1} m",
            audit.hardest_brake
        );
        assert!(closest > 1.0);
        audit.finish();
    }
}

/// Lỗi V04-05: trong game người chơi 60 km/h đâm vào đuôi xe đang chạy rồi bật ra gọn trong một phần sáu mươi giây, giữa hai nhịp của giao thông, nên không
/// có cú chạm nào được ghi và xe kia chạy tiếp. Thử mọi pha giữa cú chạm và nhịp. Phanh hết sức mà dừng kịp ngay sau đuôi thì không phải là chạm.
#[test]
fn a_crash_between_two_ticks_is_still_a_crash() {
    const FRAME: f64 = 1.0 / 60.0;
    let run = |behind: f64, crash: bool| {
        let mut t = empty("thu_nut_giao");
        let car = put(&mut t, "sedan", ("loi_ra", 1, 60.0), 5.0, "cuoi_loi_ra");
        t.car_mut(car).unwrap().limit = 5.0;
        let half = t.body(t.car(car).unwrap()).half_length + 2.48;
        let (mut s, mut v) = (60.0 - half - behind, 16.8);
        let mut hits = 0;
        for frame in 0..180 {
            let road = &t.net.segments[t.net.segment_index("loi_ra").unwrap()].curve;
            let tail = road.project(t.body(t.car(car).unwrap()).at, 0.0, 120.0).0 - half;
            if crash && s + v * FRAME >= tail && v > 0.0 {
                // Vật lý của game: khung hình này chạm, khung hình sau đã lùi ra.
                v = -0.5;
            } else if !crash {
                let need = v * v / (2.0 * (tail - s - 0.2).max(0.01));
                v = (v - need.min(9.5) * FRAME).max(0.0);
            }
            s += v * FRAME;
            if frame % 3 == 2 {
                let me = player_on(&t.net, ("loi_ra", 1, s), 0.0, v);
                t.step(f64::from(frame + 1) * FRAME, Some(me));
                let hit = |e: &&Event| matches!(e, Event::Hit { id, .. } if *id == car);
                hits += t.events().iter().filter(hit).count();
            }
            if hits > 0 || v <= 0.0 && frame % 3 == 2 {
                break;
            }
        }
        (hits, t.car(car).unwrap().v)
    };
    for phase in 0..12 {
        let behind = 6.0 + 0.07 * f64::from(phase);
        assert_eq!(run(behind, true).0, 1, "cách {behind:.2} m");
    }
    assert_eq!(run(22.0, false).0, 0);
}

#[test]
fn a_car_hit_by_the_player_stops_then_goes_on() {
    let mut t = empty("thu_nut_giao");
    let car = put(&mut t, "sedan", ("loi_ra", 1, 60.0), 10.0, "cuoi_loi_ra");
    let mut hits = Vec::new();
    let mut stopped = None;
    let mut i = 0;
    // Người chơi húc từ phía sau ở 20 m/s, rồi biến mất.
    while i < 2400 {
        i += 1;
        let time = f64::from(i) * TICK;
        let me = (hits.is_empty())
            .then(|| player_on(&t.net, ("loi_ra", 1, 30.0 + 20.0 * time), 0.0, 20.0));
        t.step(time, me);
        for event in t.events() {
            if let Event::Hit { id, speed } = event {
                hits.push((id, speed, time));
            }
        }
        let Some(c) = t.car(car) else { break };
        if !hits.is_empty() && c.v == 0.0 {
            stopped.get_or_insert(time);
        }
    }
    assert_eq!(hits.len(), 1);
    assert_eq!(hits[0].0, car);
    assert!((5.0..14.0).contains(&hits[0].1), "{hits:?}");
    assert!(
        stopped.unwrap() - hits[0].2 < 5.0,
        "không dừng lại sau va chạm"
    );
    assert!(t.car(car).is_none(), "đứng mãi sau va chạm");
}

#[test]
fn the_same_seed_gives_the_same_traffic_to_the_last_bit() {
    let runs: Vec<Vec<u64>> = [5, 5, 6]
        .into_iter()
        .map(|seed| {
            let mut t = Traffic::new(network("ha_noi_hai_phong_01"), spec(), seed);
            t.set_target(120);
            t.populate(None);
            let me = |i: u32| {
                player_on(
                    &t.net.clone(),
                    ("dai_lo_1", 1, 60.0 + f64::from(i) * 0.01),
                    0.0,
                    0.2,
                )
            };
            let players: Vec<Player> = (0..6000).map(me).collect();
            for (i, p) in players.iter().enumerate() {
                t.step((i + 1) as f64 * TICK, Some(*p));
            }
            let mut bits = Vec::new();
            for c in t.cars() {
                let body = t.body(c);
                bits.extend([u64::from(c.id), c.path as u64]);
                bits.extend(
                    [body.at.x, body.at.y, body.at.z, body.heading, c.v, c.a].map(f64::to_bits),
                );
            }
            bits
        })
        .collect();
    assert_eq!(runs[0], runs[1]);
    assert_ne!(runs[0], runs[2]);
}

/// Xếp lại xe quanh người chơi, như lúc mở chuyến đã lưu: không xe nào đè lên hay ngay trước mũi, và không ai phải phanh gấp.
#[test]
fn filling_the_road_leaves_room_around_the_player() {
    let mut t = empty("ha_noi_hai_phong_01");
    let places = [
        ("pho_dau", 1, 60.0),
        ("dai_lo_1", 1, 120.0),
        ("dai_lo_2", 2, 90.0),
        ("duong_ngoai", 1, 200.0),
        ("duong_len", 1, 150.0),
        ("ct_2", 2, 900.0),
        ("loi_ra", 1, 200.0),
    ];
    for seed in 1..=12 {
        for (segment, l, s) in places {
            let me = player_on(&t.net, (segment, l, s), 0.0, 10.0);
            t.clear(seed, 40.0);
            t.set_target(150);
            t.populate(Some(me));
            assert!(t.cars().len() > 140, "chỉ xếp được {}", t.cars().len());
            let mut nearest = f64::MAX;
            for c in t.cars() {
                let body = t.body(c);
                assert!(
                    !body.grown(3.0).overlaps(&me.body),
                    "xe đè lên người chơi ở {segment}"
                );
                let to = body.at - me.body.at;
                let (ahead, aside) = (
                    to.dot(direction(me.body.heading)),
                    to.dot(right_of(me.body.heading)),
                );
                if ahead > 0.0 && aside.abs() < 1.8 && (to.y).abs() < 3.0 {
                    nearest = nearest.min(ahead - body.half_length - 2.48);
                }
            }
            assert!(
                nearest > 25.0,
                "{segment}: xe ngay trước mũi, cách {nearest:.1} m"
            );
            let mut audit = Audit::default();
            run(&mut t, 3.0, &mut audit);
            assert!(
                audit.hardest_brake < 5.0,
                "{segment} seed {seed}: phanh {:.1} ngay lúc đầu",
                audit.hardest_brake
            );
            audit.finish();
        }
    }
}

// Ca âm: cố ý gây lỗi, bộ kiểm phải kêu.

#[test]
fn the_checker_sees_two_cars_in_the_same_place() {
    let mut t = empty("thu_nut_giao");
    put(&mut t, "sedan", ("loi_ra", 1, 100.0), 0.0, "cuoi_loi_ra");
    put(&mut t, "suv", ("loi_ra", 1, 102.0), 0.0, "cuoi_loi_ra");
    let mut audit = Audit::default();
    run(&mut t, 0.1, &mut audit);
    assert!(
        audit.problems.iter().any(|p| p.contains("chồng lên")),
        "{:?}",
        audit.problems
    );
}

#[test]
fn the_checker_sees_a_car_running_a_red_light() {
    let seen = |blind: bool| {
        let mut t = empty("ha_noi_hai_phong_01");
        let car = put(&mut t, "sedan", ("dai_lo_1", 1, 200.0), 12.0, "nc_dong");
        t.car_mut(car).unwrap().blind = blind;
        let segment = t.net.segment_index("dai_lo_1").unwrap();
        let node = t.net.nodes.iter().position(|n| n.id == "nga_tu_2").unwrap();
        let plan = t.net.nodes[node].signals.clone().unwrap();
        let start = (0..200).map(f64::from).find(|&s| {
            let state = plan.state((segment, Turn::Straight), s);
            state.light == Light::Red && state.left > 20.0
        });
        let mut audit = Audit::default();
        for i in 1..=300 {
            t.step(start.unwrap() + f64::from(i) * TICK, None);
            audit.look(&mut t);
        }
        audit.problems.iter().any(|p| p.contains("vượt đèn đỏ"))
    };
    assert!(seen(true));
    assert!(!seen(false));
}

#[test]
fn the_checker_sees_a_locked_junction() {
    let mut t = Traffic::new(network("thu_chi_duong"), spec(), 1);
    t.set_target(60);
    t.populate(None);
    t.close("nga_tu", true);
    let mut audit = Audit::default();
    run(&mut t, 400.0, &mut audit);
    assert!(
        audit.slow.iter().any(|p| p.contains("vì Closed")),
        "{:?}",
        audit.slow
    );
    assert!(
        audit.problems.iter().any(|p| p.contains("kẹt một chỗ")),
        "{:?}",
        audit.problems
    );
}
