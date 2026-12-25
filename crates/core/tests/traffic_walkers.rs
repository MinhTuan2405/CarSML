//! Bảo vệ: V04-03 "người qua đường tránh xe và không đi xuyên vật cản"; mục 25 (xe nhường người, không dừng trên vạch) và 27 (chạm người thì chỉ ghi sự
//! kiện). Các ca nhỏ của người đi bộ, mỗi ca một điều; và ca âm: bộ kiểm `Crowd` phải bắt được từng loại lỗi. Chạy 30 phút ở `traffic_long.rs`.

mod traffic_common;

use carsml_core::road::curve::{direction, flat_distance, right_of};
use carsml_core::road::{LaneId, Network, Turn};
use carsml_core::signals::Light;
use carsml_core::traffic::walkers::ways::{Crossing, Post, RADIUS, SHOULDERS};
use carsml_core::traffic::{Body, Doing, Event, Player, TICK, Traffic, Walker, Why};
use carsml_core::vehicle::Vec3;
use traffic_common::people::*;
use traffic_common::*;

const HNHP: &str = "ha_noi_hai_phong_01";
const MAN: &str = "nguoi_nam_tre";

/// Tuyến đang chơi, không có xe, không có người nào ngoài những người bài thử đặt.
fn empty(road: &str) -> Traffic {
    let mut t = Traffic::new(network(road), spec(), 1);
    invite(&mut t, &[], 0);
    t
}

fn segment(t: &Traffic, id: &str) -> usize {
    t.net.segment_index(id).unwrap()
}

/// Đặt một người cạnh lý trình `s` (`side` 1 là bên phải), cách bó vỉa `aside` mét, rồi bảo đi tới chỗ kia.
fn person(
    t: &mut Traffic,
    model: &str,
    from: (&str, i32, f64),
    aside: f64,
    to: (&str, i32, f64),
) -> u32 {
    let (a, b) = (segment(t, from.0), segment(t, to.0));
    let id = t.place_walker(model, (a, from.1, from.2), aside).unwrap();
    assert!(t.send_walker(id, (b, to.1, to.2)));
    id
}

fn car(t: &mut Traffic, model: &str, at: (&str, i32, f64), v: f64, exit: &str) -> u32 {
    let lane = LaneId {
        segment: segment(t, at.0),
        lane: at.1,
    };
    let id = t.place(model, lane, at.2, v).unwrap();
    let node = t.net.nodes.iter().position(|n| n.id == exit).unwrap();
    t.car_mut(id).unwrap().exit = t.map.gates.iter().position(|g| g.node == node).unwrap();
    id
}

/// Vạch đi bộ của đoạn ở phía nút `node`.
fn zebra(t: &Traffic, segment_id: &str, node: &str) -> Crossing {
    let (s, n) = (
        segment(t, segment_id),
        t.net.nodes.iter().position(|n| n.id == node),
    );
    let all = &t.sidewalks().crossings;
    all.iter()
        .find(|c| c.segment == s && c.zebra == n)
        .unwrap()
        .clone()
}

/// Lúc đèn của hướng này vừa chuyển sang `light` và còn ít nhất `left` giây.
fn when(net: &Network, segment: &str, turn: Turn, light: Light, left: f64) -> f64 {
    let s = net.segment_index(segment).unwrap();
    let plan = net.nodes[net.segments[s].to].signals.clone().unwrap();
    let ok = |time: f64| {
        let state = plan.state((s, turn), time);
        state.light == light && state.left > left
    };
    (1..400)
        .map(f64::from)
        .find(|&time| ok(time) && !ok(time - 1.0))
        .unwrap()
}

/// Chạy từng nhịp với người chơi do `player(giây)` cho, mọi điều đều qua hai bộ kiểm; `each` nhìn sau mỗi nhịp.
fn play(
    t: &mut Traffic,
    seconds: f64,
    player: impl Fn(f64) -> Option<Player>,
    mut each: impl FnMut(&Traffic, f64),
) -> (Audit, Crowd) {
    let (mut audit, mut crowd) = (Audit::default(), Crowd::new());
    let start = t.time();
    for i in 1..=(seconds / TICK) as usize {
        let after = i as f64 * TICK;
        let me = player(after);
        t.step(start + after, me);
        audit.look(t);
        crowd.look(t, me);
        each(t, after);
    }
    assert_eq!(audit.problems, Vec::<String>::new());
    assert_eq!(crowd.problems, Vec::<String>::new());
    (audit, crowd)
}

fn doing(t: &Traffic, id: u32) -> Doing {
    t.walker(id).unwrap().doing
}

/// Người đã sang tới bờ kia của đoạn chưa, tính theo lệch ngang.
fn x_of(t: &Traffic, id: u32) -> f64 {
    t.net
        .locate(t.walker(id).unwrap().at, None)
        .map_or(f64::NAN, |p| p.x)
}

/// Đèn xe đang xanh thì đứng chờ trên vỉa hè; xe đỏ rồi mới bước, và sang tới bờ kia trước khi xe được đi lại.
#[test]
fn waits_for_the_light_then_crosses() {
    let mut t = empty(HNHP);
    let green = when(&t.net, "pho_1", Turn::Straight, Light::Green, 12.0);
    t.clear(1, green);
    let c = zebra(&t, "pho_1", "nga_tu_1");
    let id = person(
        &mut t,
        MAN,
        ("pho_1", 1, c.s - 4.0),
        1.0,
        ("pho_1", -1, c.s - 60.0),
    );
    let (mut waited, mut stepped, mut across) = (0.0, None, None);
    let node = c.zebra.unwrap();
    play(
        &mut t,
        90.0,
        |_| None,
        |t, after| {
            let Some(w) = t.walker(id) else { return };
            waited += if w.doing == Doing::Wait { TICK } else { 0.0 };
            let x = x_of(t, id);
            if x.abs() < 4.0 {
                stepped.get_or_insert(after);
                let plan = t.net.nodes[node].signals.as_ref().unwrap();
                let light = plan.state((c.segment, Turn::Straight), t.time()).light;
                assert_eq!(light, Light::Red, "đang ở lòng đường lúc {after:.1} s");
            }
            if stepped.is_some() && x < -4.0 {
                across.get_or_insert(after);
            }
        },
    );
    assert!(waited > 5.0, "chỉ chờ {waited:.1} s");
    assert!(across.unwrap() - stepped.unwrap() < 8.0);
}

/// Xe rẽ phải, rẽ trái lúc đèn xanh phải nhường người đang qua đường ngang, không dừng đè lên vạch; người đi xong thì xe đi tiếp.
#[test]
fn turning_cars_yield_to_people_on_the_side_road() {
    for (exit, side_road) in [("n1_bac", "ngang_1_bac"), ("n1_nam", "ngang_1_nam")] {
        let mut t = empty(HNHP);
        let green = when(&t.net, "pho_1", Turn::Straight, Light::Green, 15.0);
        t.clear(1, green - 2.0);
        let c = zebra(&t, side_road, "nga_tu_1");
        let on_zebra: Vec<_> = t.sidewalks().ways[c.way]
            .rows
            .iter()
            .filter(|r| r.s.abs() < 3.5)
            .map(|r| r.at)
            .collect();
        // Người chậm nhất, đi từ phía làn mà xe rẽ sẽ vào.
        let id = person(
            &mut t,
            "nguoi_ba",
            (side_road, 1, c.s),
            0.5,
            (side_road, -1, c.s + 40.0),
        );
        let length = t.net.segments[segment(&t, "pho_1")].length();
        let turning = car(&mut t, "sedan", ("pho_1", 1, length - 45.0), 8.0, exit);
        let (mut yielded, mut crossed_at, mut passed_at) = (false, None, None);
        play(
            &mut t,
            50.0,
            |_| None,
            |t, after| {
                if crossed_at.is_none() && x_of(t, id) < -4.0 {
                    crossed_at = Some(after);
                }
                let Some(car) = t.car(turning) else { return };
                yielded |= car.why == Why::Walker;
                let body = t.body(car);
                assert!(
                    car.v > 0.05 || on_zebra.iter().all(|p| body.distance(*p) > 0.1),
                    "xe dừng trên vạch"
                );
                if passed_at.is_none()
                    && t.net
                        .locate(body.at, None)
                        .is_some_and(|p| p.segment == c.segment && p.s > c.s)
                {
                    passed_at = Some(after);
                }
            },
        );
        assert!(yielded, "{exit}: xe không nhường");
        assert!(
            crossed_at.is_some() && passed_at.is_some(),
            "{exit}: người {crossed_at:?}, xe {passed_at:?}"
        );
    }
}

/// Góc phố đông tới mức người qua xong không lên hẳn được vỉa hè: họ và người chờ qua đều không được thò chân xuống lòng đường lúc xe xanh.
#[test]
fn a_crowded_corner_does_not_spill_onto_the_road() {
    let mut t = empty(HNHP);
    let c = zebra(&t, "dai_lo_2", "nga_tu_2");
    let mut crowd = Crowd::new();
    for i in 0..(100.0 / TICK) as usize {
        if i % 80 == 0 {
            for side in [-1, 1] {
                let from = ("dai_lo_2", side, c.s + 12.0);
                let id = person(
                    &mut t,
                    "nguoi_ba",
                    from,
                    1.0,
                    ("dai_lo_2", -side, c.s + 60.0),
                );
                let at = t.walker(id).unwrap().at;
                let taken = |w: &Walker| w.id != id && flat_distance(w.at, at) < 1.0;
                if t.walkers().iter().any(taken) {
                    t.remove_walker(id);
                }
            }
        }
        t.step((i + 1) as f64 * TICK, None);
        crowd.look(&t, None);
    }
    assert_eq!(crowd.problems, Vec::<String>::new());
    assert!(crowd.crossings[0] > 10, "{:?}", crowd.crossings);
}

/// Vạch không đèn: xe tới gần thì người chờ, chờ lâu thì xe từ xa dừng êm để nhường.
#[test]
fn cars_stop_for_someone_waiting_where_no_lights_are() {
    let mut t = empty("thu_chi_duong");
    let c = zebra(&t, "pho_tay", "nga_tu");
    let id = person(
        &mut t,
        MAN,
        ("pho_tay", 1, c.s),
        0.5,
        ("pho_tay", -1, c.s - 40.0),
    );
    // Hai làn xe nối đuôi, cách nhau gần ba giây: không lúc nào có khoảng trống đủ để bước xuống trước mũi xe.
    for n in 0..14 {
        car(
            &mut t,
            "sedan",
            ("pho_tay", 1 + n % 2, c.s - 25.0 - 14.0 * f64::from(n)),
            10.0,
            "cuoi_pho_dich",
        );
    }
    let (mut hardest, mut across) = (0.0_f64, false);
    play(
        &mut t,
        40.0,
        |_| None,
        |t, _| {
            across |= x_of(t, id) < -4.0;
            hardest = t
                .cars()
                .iter()
                .filter(|c| c.why == Why::Walker)
                .map(|c| -c.a)
                .fold(hardest, f64::max);
        },
    );
    assert!(across, "không qua được: {:?}", t.walker(id));
    assert!(
        (0.5..3.5).contains(&hardest),
        "xe nhường mà phanh {hardest:.1} m/s²"
    );
}

/// Người chơi lao tới thì người không bước xuống trước mũi xe; xe qua rồi mới đi.
#[test]
fn nobody_steps_out_in_front_of_a_rushing_player() {
    let mut t = empty("thu_chi_duong");
    let c = zebra(&t, "pho_tay", "nga_tu");
    let id = person(
        &mut t,
        MAN,
        ("pho_tay", 1, c.s),
        0.5,
        ("pho_tay", -1, c.s - 40.0),
    );
    let net = t.net.clone();
    // 50 km/h, tới vạch sau 4 giây, không hề phanh.
    let v = 50.0 / 3.6;
    let s = |after: f64| c.s - 4.0 * v + v * after;
    let me = |after: f64| (after < 5.0).then(|| player_on(&net, ("pho_tay", 1, s(after)), 0.0, v));
    let mut across = false;
    play(&mut t, 25.0, me, |t, after| {
        // Từ khi xe còn cách 50 m tới khi qua khỏi vạch.
        if s(after) > c.s - 50.0 && s(after) < c.s + 3.0 {
            assert!(
                x_of(t, id) > net.segments[c.segment].side_at(c.s, 1).edge.min(4.0),
                "bước xuống lúc {after:.1} s"
            );
        }
        across |= x_of(t, id) < -4.0;
    });
    assert!(across);
}

/// Người chơi đứng đè lên một phần vạch: người đi vòng qua đầu xe hoặc đuôi xe, vẫn trong vạch, không chạm xe (bộ kiểm lo).
#[test]
fn walks_round_a_player_standing_on_the_crosswalk() {
    for shift in [-3.0, 3.0] {
        let mut t = empty("thu_chi_duong");
        let c = zebra(&t, "pho_tay", "nga_tu");
        let id = person(
            &mut t,
            MAN,
            ("pho_tay", 1, c.s),
            0.5,
            ("pho_tay", -1, c.s - 40.0),
        );
        let me = player_on(&t.net, ("pho_tay", 1, c.s + shift), 0.0, 0.0);
        let mut across = false;
        play(
            &mut t,
            40.0,
            |_| Some(me),
            |t, _| across |= x_of(t, id) < -4.0,
        );
        assert!(across, "lệch {shift}: {:?}", t.walker(id));
    }
}

/// Xe người chơi từ bãi đi ra, băng chậm qua vỉa hè: người đang đi tới đứng lại chứ không bước vào sườn xe; xe đỗ luôn ở đó thì người đi vòng.
#[test]
fn nobody_walks_into_a_player_on_the_sidewalk() {
    for stays in [false, true] {
        let mut t = empty("thu_chi_duong");
        let id = person(
            &mut t,
            MAN,
            ("pho_tay", 1, 100.0),
            2.0,
            ("pho_tay", 1, 140.0),
        );
        let net = t.net.clone();
        let segment = net.segment_index("pho_tay").unwrap();
        let seg = &net.segments[segment];
        let (edge, sidewalk) = (seg.side_at(110.0, 1).edge, seg.side_at(110.0, 1).walk);
        // Xe đỗ chừa 1,2 m vỉa hè phía trong; xe đi thì chạy thẳng từ trong bãi ra tới giữa đường.
        let x = move |after: f64| {
            if stays {
                edge + sidewalk - 1.2 - 2.48
            } else {
                edge + 9.0 - 1.5 * after
            }
        };
        let me = |after: f64| {
            let speed = if stays { 0.0 } else { 1.5 };
            let heading = seg.curve.heading(110.0) - std::f64::consts::FRAC_PI_2;
            let body = Body {
                at: seg.curve.at(110.0, x(after)),
                heading,
                half_length: 2.48,
                half_width: 0.94,
            };
            (after < 20.0 || stays).then(|| Player {
                body,
                velocity: direction(heading) * speed,
            })
        };
        let mut nearest = f64::INFINITY;
        play(&mut t, 60.0, me, |t, after| {
            assert!(
                !t.walker(id).is_some_and(|w| w.doing == Doing::Struck),
                "chạm lúc {after:.1} s"
            );
            if let (Some(w), Some(p)) = (t.walker(id), me(after)) {
                nearest = nearest.min(p.body.distance(w.at));
            }
        });
        assert!(
            nearest > RADIUS && nearest < 4.0,
            "{stays}: gần nhất {nearest:.2} m"
        );
        let s = |w: &Walker| net.locate(w.at, None).map_or(0.0, |p| p.s);
        assert!(
            t.walker(id).is_none_or(|w| s(w) > 112.0),
            "{stays}: không đi tiếp, {:?}",
            t.walker(id)
        );
    }
}

/// Xe người chơi chạm người đang qua đường trên vạch: lõi ghi đúng một sự kiện, người đứng lại rồi về mép đường.
#[test]
fn a_touch_is_recorded_and_the_person_goes_back_to_the_kerb() {
    let mut t = empty(HNHP);
    let red = when(&t.net, "pho_1", Turn::Straight, Light::Red, 20.0);
    t.clear(1, red);
    let c = zebra(&t, "pho_1", "nga_tu_1");
    let id = person(
        &mut t,
        "nguoi_ba",
        ("pho_1", 1, c.s),
        0.5,
        ("pho_1", -1, c.s - 40.0),
    );
    let net = t.net.clone();
    let (mut events, mut home) = (Vec::new(), false);
    let mut struck_at: Option<f64> = None;
    for i in 1..=600 {
        // Về tới bờ, đi tiếp rồi vào nhà: hết chuyện.
        if t.walker(id).is_none() {
            break;
        }
        let x = x_of(&t, id);
        // Khi người ở trước mũi xe thì xe đã sát họ, đang chạy 3 m/s; nửa giây sau khi chạm thì xe đi mất.
        let near = (1.2..2.6).contains(&x) && t.walker(id).unwrap().is_crossing();
        let s = net
            .locate(t.walker(id).unwrap().at, None)
            .map_or(0.0, |p| p.s);
        let me = (near && struck_at.is_none_or(|s| i as f64 * TICK < s + 0.5))
            .then(|| player_on(&net, ("pho_1", 1, s - 2.48 - 0.25), 0.0, 3.0));
        t.step(red + f64::from(i) * TICK, me);
        for e in t.events() {
            if let Event::Struck { .. } = e {
                struck_at.get_or_insert(f64::from(i) * TICK);
                events.push(e);
            }
        }
        if let Some(when) = struck_at
            && f64::from(i) * TICK < when + 1.0
        {
            assert_eq!(
                (doing(&t, id), t.walker(id).unwrap().v),
                (Doing::Struck, 0.0)
            );
        }
        home |= struck_at.is_some() && t.walker(id).is_some() && x_of(&t, id).abs() > 4.0;
    }
    let [
        Event::Struck {
            walker,
            at,
            speed,
            on_crosswalk,
            light,
        },
    ] = events[..]
    else {
        panic!("{events:?}")
    };
    assert_eq!((walker, on_crosswalk, light), (id, true, Some(Light::Red)));
    assert!((speed - 3.0).abs() < 0.01 && net.locate(at, None).unwrap().segment == c.segment);
    assert!(home, "vẫn ở lòng đường: {:?}", t.walker(id));
}

/// Người đứng trên vỉa hè cách bó vỉa một mét không làm xe nào chậm lại.
#[test]
fn cars_ignore_someone_standing_on_the_sidewalk() {
    let trip = |stand: bool| {
        let mut t = empty(HNHP);
        if stand {
            let at = segment(&t, "pho_2");
            t.place_walker(MAN, (at, 1, 200.0), 1.0).unwrap();
        }
        let id = car(&mut t, "sedan", ("pho_2", 1, 120.0), 10.0, "nb_tay");
        let mut speeds = Vec::new();
        play(
            &mut t,
            12.0,
            |_| None,
            |t, _| speeds.push(t.car(id).unwrap().v),
        );
        speeds
    };
    assert_eq!(trip(true), trip(false));
}

/// Hai người đi ngược nhau trên vỉa hè, đúng một đường, thì né nhau và cùng tới nơi; vật chắn giữa vỉa hè thì đi vòng.
#[test]
fn people_step_aside_for_each_other_and_for_posts() {
    let mut t = Traffic::new(network(HNHP), spec(), 1);
    let seg = segment(&t, "pho_2");
    let (road, border) = (
        &t.net.segments[seg],
        t.net.segments[seg].side_at(200.0, 1).edge,
    );
    // Một xe máy đỗ xiên và một gốc cây, chừa lối hẹp phía nhà và phía đường.
    let post = |s: f64, d: f64, half: (f64, f64)| Post {
        body: Body {
            at: road.curve.at(s, border + d),
            heading: road.curve.heading(s) + 1.2,
            half_length: half.0,
            half_width: half.1,
        },
        round: 0.05,
    };
    let posts = vec![
        post(190.0, 2.25, (0.93, 0.35)),
        post(196.0, 1.0, (0.2, 0.2)),
        post(203.0, 2.4, (0.93, 0.35)),
    ];
    invite(&mut t, &posts, 0);
    let a = person(&mut t, MAN, ("pho_2", 1, 180.0), 2.0, ("pho_2", 1, 222.0));
    let b = person(
        &mut t,
        "nguoi_ba",
        ("pho_2", 1, 215.0),
        2.0,
        ("pho_2", 1, 178.0),
    );
    let mut crowd = Crowd::new();
    crowd.watch(&posts);
    let start = t.time();
    let mut last = [0.0; 2];
    for i in 1..=1600 {
        t.step(start + f64::from(i) * TICK, None);
        crowd.look(&t, None);
        for (n, id) in [a, b].into_iter().enumerate() {
            if let Some(p) = t.walker(id).and_then(|w| t.net.locate(w.at, None)) {
                last[n] = p.s;
            }
        }
    }
    crowd.finish();
    assert!(
        (last[0] - 222.0).abs() < 1.0 && (last[1] - 178.0).abs() < 1.0,
        "{last:?}"
    );
}

/// Xe người chơi rẽ vào `dai_lo_3` rồi dừng ngay trước mặt một người đang qua, và đứng đó nhường: người ấy lùi một bước mà vòng qua đầu xe; xe chắn
/// hết vạch thì quay về bờ cũ. Không ai đứng mãi giữa đường. Chỗ xe và người lấy từ một lượt `drive-hnhp_guide`: họ đợi nhau hơn 300 giây.
#[test]
fn someone_cut_off_by_a_standing_player_does_not_wait_forever() {
    for (forward, gets_across) in [(0.0, true), (1.6, false)] {
        let mut t = empty(HNHP);
        let red = when(&t.net, "dai_lo_2", Turn::Straight, Light::Red, 15.0);
        t.clear(1, red);
        let c = zebra(&t, "dai_lo_3", "nga_tu_3");
        let id = person(
            &mut t,
            MAN,
            ("dai_lo_3", -1, c.s),
            0.5,
            ("dai_lo_3", 1, c.s + 40.0),
        );
        let heading = 0.9868_f64.atan2(0.1619);
        let (mut me, mut off_the_road) = (None, None);
        let mut crowd = Crowd::new();
        let start = t.time();
        for i in 1..=(60.0 / TICK) as usize {
            t.step(start + i as f64 * TICK, me);
            crowd.look(&t, me);
            let w = t.walker(id).unwrap();
            if me.is_none() && w.is_crossing() && w.at.z > 264.9 {
                let at = Vec3::new(941.777, 0.0, 266.756) + direction(heading) * forward;
                me = Some(player(at, heading, 0.0));
            } else if me.is_some() && !w.is_crossing() {
                off_the_road = Some(x_of(&t, id) > 0.0);
                break;
            }
        }
        assert_eq!(off_the_road, Some(gets_across), "xe tiến {forward} m");
        crowd.finish();
    }
}

/// Bốn người vừa sang đường lên bờ ở chỗ hẹp cạnh cột (`dai_lo_2`, bờ của vạch ở `nga_tu_2`), đứng sát nhau, người muốn đi lên kẻ muốn đi xuống: ai
/// cũng gỡ ra được. Chỗ đứng lấy đúng từ lượt sâu 43022, nơi họ đứng sững hơn 240 giây dù quanh đó trống.
#[test]
fn a_knot_on_the_kerb_comes_undone() {
    let mut t = Traffic::new(network(HNHP), spec(), 1);
    let posts = posts(HNHP);
    invite(&mut t, &posts, 0);
    let places = [
        (915.4005561472957, 269.5752200557646, 1),
        (915.1571994894689, 269.3256140440662, 1),
        (915.693571475445, 269.4353633959951, 1),
        (915.5151397209249, 269.1276037107421, -1),
    ];
    let ids = places.map(|(x, z, dir)| {
        let to = 255.0 - 25.0 * f64::from(dir);
        let id = person(
            &mut t,
            MAN,
            ("dai_lo_2", 1, 255.3),
            0.6,
            ("dai_lo_2", 1, to),
        );
        t.move_walker(id, Vec3::new(x, 0.15, z), 0.0);
        id
    });
    let mut crowd = Crowd::new();
    crowd.watch(&posts);
    for i in 1..=(60.0 / TICK) as usize {
        t.step(i as f64 * TICK, None);
        crowd.look(&t, None);
    }
    for (id, (x, z, _)) in ids.into_iter().zip(places) {
        let gone = t
            .walker(id)
            .is_none_or(|w| flat_distance(w.at, Vec3::new(x, 0.15, z)) > 3.0);
        assert!(gone, "{}", who(&t, t.walker(id).unwrap()));
    }
    crowd.finish();
}

/// Cùng seed thì cùng một buổi, từng người một.
#[test]
fn same_seed_same_people() {
    let day = |seed| {
        let mut t = Traffic::new(network(HNHP), spec(), seed);
        t.set_target(60);
        t.set_bikes(60);
        invite(&mut t, &[], 80);
        t.populate(None);
        let start = t.time();
        (1..=600).for_each(|i| t.step(start + f64::from(i) * TICK, None));
        t.walkers()
            .iter()
            .map(|w| (w.id, w.at.x, w.at.z))
            .collect::<Vec<_>>()
    };
    let first = day(5);
    assert!(first.len() > 70 && first == day(5) && first != day(6));
}

/// Người chơi đứng ở phố thì không ai hiện ra hay biến mất trong 60 m quanh họ.
#[test]
fn nobody_appears_or_vanishes_near_the_player() {
    let mut t = Traffic::new(network(HNHP), spec(), 4);
    invite(&mut t, &[], 150);
    let me = player_on(&t.net, ("pho_2", 1, 200.0), 0.0, 0.0);
    t.populate(Some(me));
    let start = t.time();
    let near = |t: &Traffic| -> Vec<u32> {
        let close = t
            .walkers()
            .iter()
            .filter(|w| flat_distance(w.at, me.body.at) < 58.0);
        close.map(|w| w.id).collect()
    };
    let mut everyone: Vec<u32> = t.walkers().iter().map(|w| w.id).collect();
    let mut before = near(&t);
    assert!(!before.is_empty());
    for i in 1..=2400 {
        t.step(start + f64::from(i) * TICK, Some(me));
        let now: Vec<u32> = t.walkers().iter().map(|w| w.id).collect();
        assert!(
            before.iter().all(|id| now.contains(id)),
            "biến mất trước mắt"
        );
        before = near(&t);
        assert!(
            before.iter().all(|id| everyone.contains(id)),
            "hiện ra trước mắt"
        );
        everyone = now;
    }
}

/// Mạng đang chơi khai số người, ở những khu có vỉa hè.
#[test]
fn the_playing_route_has_people() {
    let t = empty(HNHP);
    assert!(t.net.people.iter().map(|p| p.1).sum::<usize>() > 0);
    let none = carsml_core::traffic::walkers::zones_without_sidewalks(&t.net, &t.map);
    assert!(none.is_empty(), "không có vỉa hè ở {none:?}");
}

/// Ca âm: đặt người vào chỗ sai thì bộ kiểm phải kêu đúng lỗi đó.
#[test]
fn the_checker_catches_every_fault() {
    let blamed = |what: &str, set: &dyn Fn(&mut Traffic, &mut Crowd, u32, u32)| {
        let mut t = empty(HNHP);
        let green = when(&t.net, "pho_1", Turn::Straight, Light::Green, 12.0);
        t.clear(1, green);
        let seg = segment(&t, "pho_1");
        let a = t.place_walker(MAN, (seg, 1, 100.0), 1.0).unwrap();
        let b = t.place_walker(MAN, (seg, 1, 105.0), 1.0).unwrap();
        let mut crowd = Crowd::new();
        crowd.look(&t, None);
        assert_eq!(crowd.problems, Vec::<String>::new());
        set(&mut t, &mut crowd, a, b);
        crowd.look(&t, None);
        assert!(
            crowd.problems.iter().any(|p| p.contains(what)),
            "{what}: {:?}",
            crowd.problems
        );
    };
    let at = |t: &Traffic, s: f64, x: f64| t.net.segments[segment(t, "pho_1")].curve.at(s, x);
    blamed("dưới lòng đường", &|t, _, a, _| {
        t.move_walker(a, at(t, 100.0, 2.0), 0.0)
    });
    blamed("nhảy", &|t, _, a, _| {
        t.move_walker(a, at(t, 102.0, 5.0), 0.0)
    });
    blamed("chồng lên", &|t, _, a, b| {
        let there = t.walker(b).unwrap().at;
        t.move_walker(a, there + right_of(0.0) * (SHOULDERS - 0.05), 0.0);
    });
    blamed("chạm xe", &|t, _, a, _| {
        let id = car(t, "sedan", ("pho_1", 1, 60.0), 0.0, "n1_bac");
        let body = t.body(t.car(id).unwrap());
        t.move_walker(
            a,
            body.at + right_of(body.heading) * (body.half_width + 0.1),
            0.0,
        );
    });
    blamed("xuyên vật", &|t, crowd, a, _| {
        let at = t.walker(a).unwrap().at;
        let body = Body {
            at,
            heading: 0.0,
            half_length: 0.0,
            half_width: 0.0,
        };
        crowd.watch(&[Post { body, round: 0.2 }]);
    });
    blamed("xe đang có đèn xanh", &|t, _, a, _| {
        let c = zebra(t, "pho_1", "nga_tu_1");
        t.move_walker(a, at(t, c.s, 3.5), 0.0);
    });
    blamed("giữa nút giao", &|t, _, a, _| {
        let node = t.net.nodes.iter().find(|n| n.id == "nga_tu_1").unwrap().at;
        t.move_walker(a, node, 0.0);
    });
    // Kẹt: người muốn đi mà nhịp nào cũng bị đặt lại chỗ cũ.
    let mut t = empty(HNHP);
    let a = person(&mut t, MAN, ("pho_1", 1, 100.0), 1.0, ("pho_1", 1, 40.0));
    let (here, mut crowd) = (t.walker(a).unwrap().at, Crowd::new());
    let start = t.time();
    for i in 1..=(STUCK / TICK) as usize + 40 {
        t.step(start + i as f64 * TICK, None);
        if t.walker(a).is_some() {
            t.move_walker(a, here, 0.0);
        }
        crowd.look(&t, None);
    }
    assert!(
        crowd.problems.iter().any(|p| p.contains("kẹt")),
        "{:?}",
        crowd.problems
    );
}
