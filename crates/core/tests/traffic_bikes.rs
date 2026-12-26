//! Bảo vệ: V04-02 "xe máy đi chung với ô tô không xuyên nhau"; mục 25.
//! Các ca nhỏ của xe máy, mỗi ca một điều; và ca âm: bộ kiểm phải bắt được lỗi của xe hẹp. Chạy 30 phút ở `traffic_long.rs`.

mod traffic_common;

use carsml_core::road::curve::{direction, flat_distance, right_of};
use carsml_core::road::{LaneId, Network, Turn};
use carsml_core::signals::Light;
use carsml_core::traffic::map::PathKind;
use carsml_core::traffic::{Event, Player, TICK, Traffic, Why};
use std::sync::Arc;
use traffic_common::*;

const HNHP: &str = "ha_noi_hai_phong_01";
/// Phố một làn mỗi chiều của tuyến đang chơi, và bản hẹp: ô tô đứng giữa làn thì hai bên không còn chỗ cho xe máy.
const WIDE: &str = "\"lane_width\": 3.5, \"strip\": 0.5";
const NARROW: &str = "\"lane_width\": 2.9, \"strip\": 0.1";

fn on(net: Arc<Network>) -> Traffic {
    Traffic::new(net, spec(), 1)
}

/// Tuyến đang chơi, mọi phố hai chiều một làn đổi thành làn hẹp; đại lộ cũng vậy.
fn narrow() -> Arc<Network> {
    let path = format!(
        "{}/../../data/roads/{HNHP}.json",
        env!("CARGO_MANIFEST_DIR")
    );
    let text = std::fs::read_to_string(path).unwrap();
    assert!(text.contains(WIDE));
    let text = text.replace(WIDE, NARROW).replace(
        "\"lane_width\": 3.5, \"inner\": 0.3, \"strip\": 0.5",
        "\"lane_width\": 2.9, \"inner\": 0.0, \"strip\": 0.1",
    );
    parse(&text)
}

fn put(t: &mut Traffic, model: &str, at: (&str, i32, f64), v: f64, exit: &str) -> u32 {
    let segment = t.net.segment_index(at.0).unwrap();
    let id = LaneId {
        segment,
        lane: at.1,
    };
    let car = t.place(model, id, at.2, v).unwrap();
    let node = t.net.nodes.iter().position(|n| n.id == exit).unwrap();
    let gate = t.map.gates.iter().position(|g| g.node == node).unwrap();
    t.car_mut(car).unwrap().exit = gate;
    car
}

fn player_on(net: &Network, at: (&str, i32, f64), x: f64, v: f64) -> Player {
    let seg = &net.segments[net.segment_index(at.0).unwrap()];
    let center = seg.curve.at(at.2, seg.lane_center(at.2, at.1) + x);
    player(center, seg.curve.heading(at.2), v)
}

/// Từ xe `from` tới xe `to`: dọc và ngang theo hướng của xe `from`, m.
fn offset(t: &Traffic, from: u32, to: u32) -> (f64, f64) {
    let (a, b) = (t.body(t.car(from).unwrap()), t.body(t.car(to).unwrap()));
    let d = b.at - a.at;
    (d.dot(direction(a.heading)), d.dot(right_of(a.heading)))
}

/// Lúc đèn của hướng này vừa chuyển sang `light` và còn ít nhất `left` giây.
fn when(net: &Network, segment: &str, turn: Turn, light: Light, left: f64) -> f64 {
    let s = net.segment_index(segment).unwrap();
    let node = net.segments[s].to;
    let plan = net.nodes[node].signals.clone().unwrap();
    let ok = |time: f64| {
        let state = plan.state((s, turn), time);
        state.light == light && state.left > left
    };
    (1..400)
        .map(f64::from)
        .find(|&time| ok(time) && !ok(time - 1.0))
        .unwrap()
}

/// Mũi xe còn cách vạch dừng bao xa.
fn to_line(t: &Traffic, id: u32) -> Option<f64> {
    let car = t.car(id)?;
    let line = t.map.paths[car.path].stop?.1;
    Some(line - car.u - t.body(car).half_length)
}

fn in_junction(t: &Traffic, id: u32) -> bool {
    t.car(id)
        .is_some_and(|c| matches!(t.map.paths[c.path].kind, PathKind::Link(_)))
}

fn steps(t: &mut Traffic, from: f64, seconds: f64, audit: &mut Audit) {
    for i in 1..=(seconds / TICK).round() as usize {
        t.step(from + i as f64 * TICK, None);
        audit.look(t);
    }
}

#[test]
fn passes_a_crawling_car_only_where_the_lane_leaves_room() {
    let passes = |net: Arc<Network>| {
        let mut t = on(net);
        let car = put(&mut t, "sedan", ("pho_2", 1, 60.0), 2.5, "nc_dong");
        t.car_mut(car).unwrap().limit = 2.5;
        let bike = put(&mut t, "xe_so", ("pho_2", 1, 30.0), 8.0, "nc_dong");
        let mut audit = Audit::default();
        let mut beside = 0;
        for i in 1..=700 {
            t.step(f64::from(i) * TICK, None);
            audit.look(&mut t);
            let (along, aside) = offset(&t, car, bike);
            if along.abs() < 2.0 {
                beside += 1;
                assert!(aside.abs() > 1.2, "cách tim ô tô {aside:.2} m");
            }
        }
        let ahead = offset(&t, car, bike).0;
        println!(
            "đi ngang hông {beside} nhịp, sau cùng cách {ahead:.1} m, phanh {:.1}",
            audit.hardest_brake
        );
        audit.finish();
        (beside > 0, ahead > 5.0)
    };
    assert_eq!(passes(network(HNHP)), (true, true));
    assert_eq!(passes(narrow()), (false, false));
}

#[test]
fn keeps_station_beside_a_moving_car_without_either_braking() {
    let mut t = on(network(HNHP));
    let car = put(&mut t, "sedan", ("pho_2", 1, 60.0), 9.0, "nc_dong");
    let bike = put(&mut t, "xe_ga", ("pho_2", 1, 60.0), 9.0, "nc_dong");
    for id in [car, bike] {
        t.car_mut(id).unwrap().limit = 9.0;
    }
    let mut audit = Audit::default();
    run(&mut t, 20.0, &mut audit);
    let (along, aside) = offset(&t, car, bike);
    println!("sau 20 giây: dọc {along:.1} m, ngang {aside:.2} m");
    assert!(along.abs() < 3.0 && aside > 1.2);
    assert!(audit.hardest_brake < 1.0);
    assert_eq!(audit.beside.len(), 1);
    audit.finish();
}

/// Hai hàng ô tô chờ đèn đỏ, một xe máy tới sau cùng.
/// V04-09, seed 30000: xe máy lách ở vạch giữa hai làn, dọc hàng xe đang bò; xe buýt chạy ngang hông nó tới khúc cong trái thì mũi văng sang.
#[test]
fn a_long_bus_does_not_swing_into_a_bike_beside_it() {
    let net = network("thu_nut_giao");
    let map = shared_map(&net);
    let mut beside = 0;
    for n in 0..12 {
        let mut t = Traffic::with_map(net.clone(), map.clone(), spec(), 1);
        let queue = |t: &mut Traffic, model: &str, s: f64| {
            let id = put(t, model, ("pho_tay", 2, s), 2.5, "dau_nam");
            t.car_mut(id).unwrap().limit = 2.5;
        };
        // Từ trái qua phải theo chiều chạy: đuôi hàng là ô tô, rồi xe máy sát lề, rồi lại ô tô.
        queue(&mut t, "sedan", 75.0);
        for k in 0..10 {
            queue(&mut t, "xe_so", 82.0 + 4.5 * f64::from(k));
        }
        for k in 0..5 {
            queue(&mut t, "sedan", 132.0 + 9.0 * f64::from(k));
        }
        let bus = put(&mut t, "citybus", ("pho_tay", 1, 85.0), 9.5, "dau_nam");
        let at = 84.0 + 0.5 * f64::from(n);
        let bike = put(&mut t, "xe_ga", ("pho_tay", 2, at), 8.5, "dau_nam");
        t.shift_bike(bike, -1.57);
        let mut audit = Audit::default();
        for i in 1..=120 {
            t.step(f64::from(i) * TICK, None);
            audit.look(&mut t);
            let (along, aside) = offset(&t, bus, bike);
            beside += u32::from(along.abs() < 5.0 && aside < 2.2);
        }
        println!(
            "ca {n}: phanh {:.1}, {} lỗi",
            audit.hardest_brake, audit.count
        );
        audit.finish();
    }
    assert!(beside > 100, "chỉ {beside} nhịp đi sát hông");
}

/// V04-09, `thu_nut_giao 80 120 0 119002`: xe buýt chạy nhanh tới vượt một xe máy đang bò ở vạch giữa hai làn. Lúc bắt đầu vượt thì đường còn thẳng, lúc
/// ngang hàng thì đã vào khúc cong trái và mũi xe buýt văng vào nó.
#[test]
fn a_bus_does_not_start_passing_a_bike_just_before_a_bend() {
    let net = network("thu_nut_giao");
    let map = shared_map(&net);
    let mut near = 0;
    for n in 0..16 {
        let mut t = Traffic::with_map(net.clone(), map.clone(), spec(), 1);
        // Hàng ô tô đứng ở làn phải giữ xe máy ở sát vạch.
        for s in [94.8, 105.9, 117.0, 128.0, 139.0] {
            let id = put(&mut t, "sedan", ("pho_tay", 2, s), 0.0, "dau_nam");
            t.car_mut(id).unwrap().limit = 0.0;
        }
        let bus = put(&mut t, "citybus", ("pho_tay", 1, 58.0), 11.6, "dau_nam");
        let at = 92.0 + 0.75 * f64::from(n);
        let bike = put(&mut t, "xe_ga", ("pho_tay", 2, at), 2.5, "dau_nam");
        t.shift_bike(bike, -1.59);
        t.car_mut(bike).unwrap().limit = 2.5;
        let mut audit = Audit::default();
        for i in 1..=160 {
            // Bò sau hàng xe rồi thoáng đường thì tăng tốc.
            if i == 60 {
                t.car_mut(bike).unwrap().limit = 14.0;
            }
            t.step(f64::from(i) * TICK, None);
            audit.look(&mut t);
            near += u32::from(offset(&t, bus, bike).0 < 12.0);
        }
        println!(
            "ca {n}: phanh {:.1}, {} lỗi",
            audit.hardest_brake, audit.count
        );
        audit.finish();
    }
    assert!(near > 300, "chỉ {near} nhịp xe buýt tới gần xe máy");
}

#[test]
fn filters_up_to_the_line_between_standing_cars_but_not_through_a_tight_gap() {
    let gap = |net: Arc<Network>, lane: i32, exit: &str| {
        let mut t = on(net);
        let start = when(&t.net, "dai_lo_1", Turn::Straight, Light::Red, 22.0);
        let line = t.map.paths[t
            .map
            .lane(LaneId {
                segment: t.net.segment_index("dai_lo_1").unwrap(),
                lane: 1,
            })
            .unwrap()]
        .stop
        .unwrap()
        .1;
        for lane in [1, 2] {
            for n in 0..4 {
                let s = line - 4.0 - 7.0 * f64::from(n);
                put(&mut t, "sedan", ("dai_lo_1", lane, s), 0.0, "nc_dong");
            }
        }
        let from = ("dai_lo_1", lane, line - 70.0);
        let bike = put(&mut t, "xe_so", from, 9.0, exit);
        let mut audit = Audit::default();
        steps(&mut t, start, 21.0, &mut audit);
        let left = to_line(&t, bike).unwrap();
        println!(
            "dừng cách vạch {left:.1} m: {}",
            place(&t, t.car(bike).unwrap())
        );
        audit.finish();
        left
    };
    // Ở lề phải, và ở giữa hai hàng xe.
    for (lane, exit) in [(2, "nc_dong"), (1, "n2_bac")] {
        let wide = gap(network(HNHP), lane, exit);
        assert!((0.0..4.0).contains(&wide));
        let tight = gap(narrow(), lane, exit);
        assert!((25.0..32.0).contains(&tight), "phải dừng sau xe cuối");
    }
}

#[test]
fn bunches_up_at_the_red_light_then_leaves_before_the_cars() {
    let mut t = on(network(HNHP));
    let start = when(&t.net, "dai_lo_1", Turn::Straight, Light::Red, 22.0);
    let mut cars = Vec::new();
    let mut bikes = Vec::new();
    for lane in [1, 2] {
        for n in 0..3 {
            let s = 150.0 - 14.0 * f64::from(n);
            cars.push(put(&mut t, "sedan", ("dai_lo_1", lane, s), 9.0, "nc_dong"));
        }
    }
    for n in 0..8_i32 {
        let s = 100.0 - 6.0 * f64::from(n);
        let model = ["xe_so", "xe_ga"][(n % 2) as usize];
        bikes.push(put(&mut t, model, ("dai_lo_1", 2, s), 9.0, "nc_dong"));
    }
    let mut audit = Audit::default();
    let segment = t.net.segment_index("dai_lo_1").unwrap();
    let node = t.net.segments[segment].to;
    let plan = t.net.nodes[node].signals.clone().unwrap();
    let left = plan.state((segment, Turn::Straight), start).left;
    steps(&mut t, start, left - 0.5, &mut audit);
    let near = |ids: &[u32], within: f64| {
        let far = ids.iter().filter_map(|&id| to_line(&t, id));
        far.filter(|&d| (0.0..within).contains(&d)).count()
    };
    let (bunched, first) = (near(&bikes, 14.0), near(&bikes, 4.0));
    println!("trước khi xanh: {bunched} xe máy cách vạch dưới 14 m, {first} xe dưới 4 m");
    assert!(bunched >= 5 && first >= 2);
    let was: Vec<(u32, _)> = t.cars().iter().map(|c| (c.id, t.body(c).at)).collect();
    steps(&mut t, start + left - 0.5, 4.5, &mut audit);
    let moved = |ids: &[u32]| {
        let far = was.iter().filter(|(id, _)| ids.contains(id));
        far.filter_map(|(id, at)| Some(flat_distance(t.body(t.car(*id)?).at, *at)))
            .fold(0.0, f64::max)
    };
    let (bike, car) = (moved(&bikes), moved(&cars));
    println!("bốn giây sau khi xanh: xe máy đi được {bike:.1} m, ô tô {car:.1} m");
    assert!(bike > car + 1.0);
    steps(&mut t, start + left + 4.0, 30.0, &mut audit);
    assert!(
        bikes
            .iter()
            .chain(&cars)
            .all(|&id| to_line(&t, id).is_none_or(|d| d > 30.0))
    );
    audit.finish();
}

#[test]
fn a_car_turning_right_lets_the_motorbike_beside_it_go_first() {
    let mut t = on(network(HNHP));
    let start = when(&t.net, "pho_1", Turn::Straight, Light::Red, 14.0);
    let car = put(&mut t, "suv", ("pho_1", 1, 20.0), 8.0, "n1_nam");
    let bike = put(&mut t, "xe_so", ("pho_1", 1, 15.0), 8.0, "nc_dong");
    // Tới vạch lúc đèn đỏ, rồi cùng đi khi đèn xanh.
    let mut audit = Audit::default();
    let (mut turned, mut went, mut signalled, mut slowed) = (None, None, false, 0.0_f64);
    for i in 1..=900 {
        let time = start + f64::from(i) * TICK;
        t.step(time, None);
        audit.look(&mut t);
        if in_junction(&t, car) {
            turned.get_or_insert(f64::from(i) * TICK);
        } else if turned.is_none() {
            signalled |= t.car(car).unwrap().signal == 1;
        }
        if in_junction(&t, bike) {
            went.get_or_insert(f64::from(i) * TICK);
        }
        if let Some(b) = t.car(bike)
            && b.why == Why::Behind(car)
        {
            slowed = slowed.min(b.a);
        }
    }
    println!(
        "xe máy vào nút {went:.1?} s, ô tô rẽ {turned:.1?} s, xe máy phanh vì ô tô {slowed:.1}"
    );
    assert!(signalled);
    assert!(turned.unwrap() > went.unwrap());
    // Không quá mức phanh êm của xe máy.
    assert!(slowed > -2.4);
    audit.finish();
}

/// Ô tô đi thẳng và xe máy rẽ trái từ sát lề cùng đứng ở vạch, vướng đường nhau, dòng xe ngược chiều kéo dài. Ô tô chờ đã lâu nên được đi
/// trước; được quyền là nó nối theo chiếc xe đang chạy đi ở xa phía trước, và không được vì thế mà mất lượt.
#[test]
fn a_car_that_waited_long_keeps_its_turn_behind_a_car_driving_away() {
    let net = network(HNHP);
    let mut t = on(net.clone());
    let start = when(&net, "pho_1", Turn::Straight, Light::Green, 24.0);
    let car = put(&mut t, "sedan", ("pho_1", 1, 153.2), 0.0, "nc_dong");
    let bike = put(&mut t, "xe_ga", ("pho_1", 1, 155.0), 0.0, "n1_bac");
    t.close("nga_tu_1", true);
    let mut audit = Audit::default();
    steps(&mut t, start, 10.0, &mut audit);
    println!(
        "sau 10 s: ô tô {:?}, xe máy {:?}",
        to_line(&t, car),
        to_line(&t, bike)
    );
    for n in 0..8 {
        put(
            &mut t,
            "sedan",
            ("pho_2", -1, 380.0 - 14.0 * f64::from(n)),
            8.0,
            "dau_pho",
        );
    }
    let ahead = put(&mut t, "sedan", ("pho_2", 1, 20.0), 3.0, "nc_dong");
    t.car_mut(ahead).unwrap().limit = 3.0;
    t.close("nga_tu_1", false);
    let mut entered = None;
    for i in 1..=200 {
        t.step(start + 10.0 + f64::from(i) * TICK, None);
        audit.look(&mut t);
        if entered.is_none() && in_junction(&t, car) {
            entered = Some(f64::from(i) * TICK);
        }
    }
    println!(
        "ô tô vào nút sau {entered:?} s, xe máy còn cách vạch {:?}",
        to_line(&t, bike)
    );
    assert!(entered.is_some_and(|s| s < 5.0));
    audit.finish();
}

/// Ô tô xi nhan rẽ phải đứng chờ đèn đỏ: xe máy tới sau ở lại sau đuôi nó. Ô tô đi thẳng thì xe máy len lên cạnh.
#[test]
fn does_not_slip_in_on_the_right_of_a_car_about_to_turn_right() {
    let ends = |exit: &str| {
        let mut t = on(network(HNHP));
        let start = when(&t.net, "pho_1", Turn::Straight, Light::Red, 20.0);
        let segment = t.net.segment_index("pho_1").unwrap();
        let line = t.map.paths[t.map.lane(LaneId { segment, lane: 1 }).unwrap()]
            .stop
            .unwrap()
            .1;
        let car = put(&mut t, "suv", ("pho_1", 1, line - 3.0), 0.0, exit);
        let bike = put(&mut t, "xe_so", ("pho_1", 1, line - 45.0), 8.0, "nc_dong");
        let mut audit = Audit::default();
        steps(&mut t, start, 18.0, &mut audit);
        let waits = offset(&t, car, bike);
        println!(
            "ô tô tới {exit}: xe máy dọc {:.1}, ngang {:.1}",
            waits.0, waits.1
        );
        steps(&mut t, start + 18.0, 30.0, &mut audit);
        assert!(!in_junction(&t, bike) && to_line(&t, bike).is_none_or(|d| d > 30.0));
        audit.finish();
        waits.0
    };
    assert!(ends("n1_nam") < -3.0);
    assert!(ends("nc_dong") > -1.0);
}

#[test]
fn turns_left_from_the_kerb_by_drifting_across_in_time() {
    let mut t = on(network(HNHP));
    let start = when(&t.net, "dai_lo_1", Turn::Left, Light::Red, 22.0) - 5.0;
    let bike = put(&mut t, "xe_ga", ("dai_lo_1", 2, 40.0), 8.0, "n2_bac");
    t.car_mut(bike).unwrap().limit = 8.0;
    // Hai ô tô ở làn trong, nhanh hơn: một ngay sau xe máy, một ở xa.
    let mut cars = Vec::new();
    for s in [32.0, 5.0] {
        cars.push(put(&mut t, "sedan", ("dai_lo_1", 1, s), 12.0, "nc_dong"));
    }
    let mut audit = Audit::default();
    let (mut turned, mut hardest) = (None, 0.0_f64);
    for i in 1..=2400 {
        t.step(start + f64::from(i) * TICK, None);
        audit.look(&mut t);
        for &id in &cars {
            hardest = hardest.min(t.car(id).map_or(0.0, |c| c.a));
        }
        if in_junction(&t, bike) && turned.is_none() {
            let PathKind::Link(l) = t.map.paths[t.car(bike).unwrap().path].kind else {
                unreachable!()
            };
            turned = Some(t.net.links[l].turn);
        }
    }
    println!(
        "rẽ {turned:?}, sang làn {} lần, xi nhan trước {:.1} s; ô tô phanh nhiều nhất {hardest:.1}",
        audit.signal_lead[1].0, audit.signal_lead[1].1
    );
    assert_eq!(turned, Some(Turn::Left));
    assert_eq!(audit.signal_lead[1].0, 1);
    assert!(hardest > -4.0);
    audit.finish();
}

/// Người chơi chạy ngang hàng ở giữa làn bên, thân không lấn sang làn của xe máy: xe máy muốn rẽ trái vẫn phải thấy họ. Trước V04-04 thì nó lấn vào.
#[test]
fn does_not_drift_into_a_player_beside_it() {
    let mut t = on(network(HNHP));
    let start = when(&t.net, "dai_lo_1", Turn::Left, Light::Red, 22.0) - 5.0;
    let bike = put(&mut t, "xe_ga", ("dai_lo_1", 2, 30.0), 8.0, "n2_bac");
    t.car_mut(bike).unwrap().limit = 8.0;
    let mut audit = Audit::default();
    let mut nearest = f64::MAX;
    for i in 1..=360 {
        let time = f64::from(i) * TICK;
        let me = player_on(&t.net, ("dai_lo_1", 1, 30.0 + 8.0 * time), 0.0, 8.0);
        t.step(start + time, Some(me));
        audit.look(&mut t);
        let body = t.body(t.car(bike).unwrap());
        nearest = nearest.min(flat_distance(body.at, me.body.at));
    }
    println!("gần nhất {nearest:.2} m");
    audit.finish();
}

/// Xe máy đi cạnh bên phải người chơi, tới ngã tư thì rẽ trái còn người chơi đi thẳng: nó đợi người chơi qua rồi mới cắt ngang (gặp ở V04-03 khi lái hết
/// tuyến).
#[test]
fn does_not_turn_left_across_a_player_riding_beside_it() {
    let mut t = on(network(HNHP));
    let green = when(&t.net, "pho_1", Turn::Straight, Light::Green, 12.0);
    t.clear(1, green);
    let net = t.net.clone();
    let seg = &net.segments[net.segment_index("pho_1").unwrap()];
    let (line, end) = (seg.length() - 45.0, seg.length());
    let bike = put(&mut t, "xe_ga", ("pho_1", 1, line), 6.0, "n1_bac");
    // Người chơi chạy thẳng 6 m/s, hơn xe máy một mét, qua hết nút.
    let straight = |s: f64| {
        let at = seg
            .curve
            .at(s.min(end), seg.lane_center(end - 1.0, 1) - 0.3);
        let heading = seg.curve.heading(end);
        player(at + direction(heading) * (s - end).max(0.0), heading, 6.0)
    };
    let (mut audit, mut nearest, mut turned) = (Audit::default(), f64::INFINITY, None);
    for i in 1..=600 {
        let time = f64::from(i) * TICK;
        let me = (time < 20.0).then(|| straight(line + 1.0 + 6.0 * time));
        t.step(green + time, me);
        assert!(
            !t.events().iter().any(|e| matches!(e, Event::Hit { .. })),
            "chạm lúc {time:.1} s"
        );
        audit.look(&mut t);
        if let (Some(me), Some(c)) = (me, t.car(bike)) {
            nearest = nearest.min(flat_distance(me.body.at, t.body(c).at));
        }
        if in_junction(&t, bike) && turned.is_none() {
            turned = Some(time);
        }
    }
    println!("xe máy vào nút lúc {turned:?} s, gần người chơi nhất {nearest:.2} m");
    assert!(turned.is_some() && nearest < 3.0);
    audit.finish();
}

/// Người chơi chạy sát lề: bên phải họ không còn chỗ cho một xe máy.
#[test]
fn slows_behind_a_player_hugging_the_kerb() {
    let mut t = on(network(HNHP));
    let bike = put(&mut t, "xe_so", ("pho_2", 1, 30.0), 11.0, "nc_dong");
    let mut audit = Audit::default();
    let mut slowest = f64::MAX;
    for i in 1..=500 {
        let time = f64::from(i) * TICK;
        let me = player_on(&t.net, ("pho_2", 1, 60.0 + 6.0 * time), 1.0, 6.0);
        t.step(time, Some(me));
        audit.look(&mut t);
        let to = t.body(t.car(bike).unwrap()).at - me.body.at;
        let (along, aside) = (
            to.dot(direction(me.body.heading)),
            to.dot(right_of(me.body.heading)),
        );
        assert!(
            along < -3.0 || aside < 0.0,
            "chui vào bên phải người chơi: dọc {along:.1}, ngang {aside:.2}"
        );
        slowest = slowest.min(t.car(bike).unwrap().v);
    }
    println!(
        "chậm nhất {slowest:.1} m/s, phanh {:.1}, {:?}",
        audit.hardest_brake,
        t.car(bike).unwrap().why
    );
    assert!(slowest < 6.5);
    assert_eq!(t.car(bike).unwrap().why, Why::Player);
    assert!(audit.hardest_brake < 3.0);
    audit.finish();
}

#[test]
fn records_a_motorbike_in_the_blind_spot_once() {
    let seen = |behind: f64| {
        let mut t = on(network(HNHP));
        let bike = put(&mut t, "xe_ga", ("pho_2", 1, 60.0 - behind), 7.0, "nc_dong");
        t.car_mut(bike).unwrap().limit = 7.0;
        let mut events = Vec::new();
        for i in 1..=100 {
            let time = f64::from(i) * TICK;
            let me = player_on(&t.net, ("pho_2", 1, 60.0 + 7.0 * time), -0.3, 7.0);
            t.step(time, Some(me));
            for e in t.events() {
                match e {
                    Event::BlindSpot { id, side } => events.push((id == bike, side)),
                    other => panic!("{other:?}"),
                }
            }
        }
        events
    };
    assert_eq!(seen(3.0), [(true, 1)]);
    assert_eq!(seen(-12.0), []);
    assert_eq!(seen(25.0), []);
}

/// Người chơi lao từ bên phải ra, mũi chỉ chạm đuôi xe máy đang lướt qua: giữa hai nhịp xe máy đã đi khỏi chỗ đó.
#[test]
fn notices_the_player_clipping_the_tail_of_a_passing_motorbike() {
    let hits = |deep: f64| {
        let mut t = on(network(HNHP));
        let bike = put(&mut t, "xe_ga", ("pho_2", 1, 40.0), 11.0, "nc_dong");
        t.step(TICK, None);
        let b = t.body(t.car(bike).unwrap());
        let along = direction(b.heading);
        let side = right_of(b.heading);
        let half = player(b.at, 0.0, 0.0).body;
        let at = b.at + along * (deep - b.half_length - half.half_width) + side * half.half_length;
        let me = player(at, b.heading - std::f64::consts::FRAC_PI_2, 10.0);
        t.step(2.0 * TICK, Some(me));
        let gone = t.body(t.car(bike).unwrap());
        assert!(!gone.grown(0.12).overlaps(&me.body));
        t.events()
            .iter()
            .filter(|e| matches!(e, Event::Hit { id, .. } if *id == bike))
            .count()
    };
    assert_eq!(hits(0.2), 1);
    assert_eq!(hits(-0.3), 0);
}

#[test]
fn the_same_seed_gives_the_same_motorbikes_to_the_last_bit() {
    let bits = |seed: u64| {
        let mut t = Traffic::new(network(HNHP), spec(), seed);
        t.set_target(60);
        t.set_bikes(110);
        t.populate(None);
        assert_eq!(t.cars().len(), 170);
        for i in 1..=4000 {
            t.step(f64::from(i) * TICK, None);
        }
        let of = |c: &carsml_core::traffic::Car| {
            let b = t.body(c);
            let x = c.ride.map_or(0.0, |r| r.x);
            [f64::from(c.id), b.at.x, b.at.z, b.heading, c.v, x].map(f64::to_bits)
        };
        t.cars().iter().flat_map(of).collect::<Vec<u64>>()
    };
    let first = bits(5);
    assert_eq!(first, bits(5));
    assert_ne!(first, bits(6));
}

// Ca âm: cố ý gây lỗi, bộ kiểm phải kêu; và không được kêu khi hai xe chỉ sát nhau.

#[test]
fn the_checker_sees_narrow_boxes_touching() {
    let says = |net: Arc<Network>, cars: &[(&str, f64)]| {
        let mut t = on(net);
        for &(model, s) in cars {
            put(&mut t, model, ("pho_2", 1, s), 0.0, "nc_dong");
        }
        let mut audit = Audit::default();
        t.step(TICK, None);
        audit.look(&mut t);
        audit.problems.iter().any(|p| p.contains("chồng lên"))
    };
    let wide = || network(HNHP);
    // Ô tô và xe máy cùng chỗ trong làn hẹp thì hộp lấn nhau vài phân; làn rộng thì chỉ đứng cạnh nhau.
    assert!(says(narrow(), &[("sedan", 100.0), ("xe_so", 100.0)]));
    assert!(!says(wide(), &[("sedan", 100.0), ("xe_so", 100.0)]));
    // Hai xe máy cùng sát lề.
    assert!(says(wide(), &[("xe_so", 100.0), ("xe_ga", 101.8)]));
    assert!(!says(wide(), &[("xe_so", 100.0), ("xe_ga", 102.0)]));
}

#[test]
fn the_checker_sees_a_lane_change_without_a_signal() {
    let problems = |hide: bool, model: &str, exit: &str| {
        let mut t = on(network(HNHP));
        let id = put(&mut t, model, ("dai_lo_1", 2, 40.0), 9.0, exit);
        let mut audit = Audit::default();
        for i in 1..=500 {
            t.step(f64::from(i) * TICK, None);
            if hide && let Some(car) = t.car_mut(id) {
                car.signal = 0;
            }
            audit.look(&mut t);
        }
        assert_eq!(audit.lane_changes, 1);
        let says = |p: &String| p.contains("xi nhan mới bật");
        audit.problems.iter().filter(|p| says(p)).count()
    };
    for model in ["sedan", "xe_so"] {
        assert_eq!(problems(true, model, "n2_bac"), 1, "{model}");
        assert_eq!(problems(false, model, "n2_bac"), 0, "{model}");
    }
}
