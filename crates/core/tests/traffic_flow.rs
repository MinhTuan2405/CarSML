//! Bảo vệ: V04-04 "không thấy xe xuất hiện hoặc biến mất ngay trước người chơi", "vật thể ở xa cập nhật thưa hơn"; mục 26: các mức mật độ.
//! Ca nhỏ, mỗi ca một điều. Chạy 30 phút có người chơi lái dọc tuyến ở `traffic_long.rs`.

mod traffic_common;

use carsml_core::road::curve::flat_distance;
use carsml_core::traffic::{Detail, Passage, Player, Sight, TICK, Traffic, Why, Zones};
use traffic_common::people::{kinds, shared_ways};
use traffic_common::*;

const HNHP: &str = "ha_noi_hai_phong_01";

fn at_level(level: &str, seed: u64) -> Traffic {
    let mut t = Traffic::new(network(HNHP), spec(), seed);
    t.set_density(density().find(level).unwrap());
    t
}

fn put(t: &mut Traffic, model: &str, at: (&str, i32, f64), v: f64, exit: &str) -> u32 {
    let segment = t.net.segment_index(at.0).unwrap();
    let lane = carsml_core::road::LaneId {
        segment,
        lane: at.1,
    };
    let car = t.place(model, lane, at.2, v).unwrap();
    let node = t.net.nodes.iter().position(|n| n.id == exit).unwrap();
    let gate = t.map.gates.iter().position(|g| g.node == node).unwrap();
    t.car_mut(car).unwrap().exit = gate;
    car
}

/// Ranh giới vùng quét qua cả dòng xe: người chơi chạy dọc đại lộ với vùng hẹp lại, nên xe đổi vùng liên tục ngay cạnh nút giao. Mọi điều của
/// `Audit` (không nhảy chỗ quá 1,25 lần quãng đi được, không xoay quá 0,3 rad/m, không chồng nhau, không vượt đỏ) phải đúng ở mọi nhịp, kể cả nhịp vừa
/// đổi vùng; tốc độ ở nhịp ấy không đổi hơn mức phanh gấp nhất của loại xe cho phép.
#[test]
fn changing_zones_moves_nothing() {
    let mut t = at_level("dong", 4);
    t.set_zones(Zones {
        middle: 40.0,
        far: 90.0,
    });
    t.populate(None);
    let mut audit = Audit::default();
    let mut old: std::collections::BTreeMap<u32, (Detail, f64, f64)> = Default::default();
    let (mut changes, mut hardest) = ([0; 2], 0.0_f64);
    for i in 1..=1800 {
        let time = f64::from(i) * TICK;
        // Bay trên đường, không chắn ai: bài này chỉ hỏi về ranh giới vùng.
        let mut me = player_on(
            &t.net,
            ("dai_lo_1", 1, 5.0 + (time * 20.0) % 235.0),
            0.0,
            20.0,
        );
        me.body.at.y += 500.0;
        me.body.half_length = 0.01;
        t.step(time, Some(me));
        audit.look(&mut t);
        let mut now = std::collections::BTreeMap::new();
        for car in t.cars() {
            if let Some((detail, v, _)) = old.get(&car.id)
                && *detail != car.detail
            {
                changes[usize::from(car.detail > *detail)] += 1;
                hardest = hardest.max((v - car.v) / TICK);
                assert!((car.v - v) / TICK < 5.0, "xe {} vọt lên", car.id);
            }
            now.insert(car.id, (car.detail, car.v, car.u));
        }
        old = now;
    }
    println!(
        "đổi vùng: gần lại {} lần, xa ra {} lần; giảm tốc nhiều nhất ở nhịp đó {hardest:.1}",
        changes[0], changes[1]
    );
    assert!(changes[0] > 500 && changes[1] > 500);
    audit.finish();
}

/// Người chơi đứng ở vạch của ngã tư 1, nhìn thấy cuối phố ngang phía nam: xe đang ra đó dừng lại chờ, không biến mất; người chơi đi khỏi thì nó mới ra.
#[test]
fn a_watched_dead_end_keeps_its_cars_until_the_player_leaves() {
    let mut t = Traffic::new(network(HNHP), spec(), 1);
    t.log_passages();
    let car = put(&mut t, "sedan", ("ngang_1_nam", 1, 30.0), 8.0, "n1_nam");
    let junction = t.net.nodes.iter().find(|n| n.id == "nga_tu_1").unwrap().at;
    let me = player(junction, 0.0, 0.0);
    // Đứng trên cao một chút để không chắn đường ai, vẫn nhìn dọc phố ngang.
    for i in 1..=600 {
        t.step(f64::from(i) * TICK, Some(me));
    }
    let waiting = t.car(car).expect("xe biến mất trước mắt người chơi");
    assert_eq!((waiting.v, waiting.why), (0.0, Why::Seen));
    let away = player_on(&t.net, ("ct_2", 1, 900.0), 0.0, 0.0);
    for i in 601..=800 {
        t.step(f64::from(i) * TICK, Some(away));
    }
    assert!(t.car(car).is_none());
    let log = t.passages();
    assert!(
        log.len() == 1 && !log[0].entered && log[0].hidden.is_some(),
        "{log:?}"
    );
}

/// Đứng yên giữa phố và đổi mức mười lần: số xe về đúng mức mới, không xe nào thêm bớt ở chỗ thấy được, kể cả với tầm vẽ ngắn của mức đồ họa thấp.
#[test]
fn changing_the_level_adds_and_removes_only_out_of_sight() {
    let mut t = at_level("vang", 6);
    t.set_sight(Sight {
        cars: 540.0,
        bikes: 300.0,
    });
    t.log_passages();
    // Đậu sát lề, để dòng xe còn đi qua được.
    let me = player_on(&t.net, ("dai_lo_2", 2, 120.0), 1.0, 0.0);
    t.populate(Some(me));
    let mut log: Vec<Passage> = Vec::new();
    let mut time = 0.0;
    for (n, level) in [
        "cao_diem",
        "vang",
        "dong",
        "thua",
        "binh_thuong",
        "vang",
        "dong",
        "thua",
        "cao_diem",
        "binh_thuong",
    ]
    .into_iter()
    .enumerate()
    {
        t.set_density(density().find(level).unwrap());
        // Mức cuối thì chờ cho bớt xong.
        let seconds = if n == 9 { 100.0 } else { 20.0 };
        for _ in 0..(seconds / TICK) as usize {
            time += TICK;
            t.step(time, Some(me));
        }
        log.extend(t.passages());
        assert!(
            t.events()
                .iter()
                .all(|e| !matches!(e, carsml_core::traffic::Event::Hit { .. }))
        );
    }
    let seen: Vec<_> = log.iter().filter(|p| p.hidden.is_none()).collect();
    assert!(seen.is_empty(), "{} lần, thí dụ {:?}", seen.len(), seen[0]);
    let near = log
        .iter()
        .filter(|p| flat_distance(p.body.at, me.body.at) < 90.0);
    assert_eq!(near.count(), 0);
    let (cars, bikes) = t.wanted();
    let have = t.cars().len();
    println!(
        "{} lần xe ra vào; muốn {}, đang có {have}",
        log.len(),
        cars + bikes
    );
    assert!(have.abs_diff(cars + bikes) <= (cars + bikes) / 8);
}

/// Mỗi mức cho đúng số xe của bảng, khu nào ra khu ấy, không xe máy trên đường cấm, và tỉ lệ loại xe theo mức.
#[test]
fn a_level_fills_each_region_as_its_table_says() {
    let km = carsml_core::traffic::lane_km(&network(HNHP));
    for level in &density().levels {
        let mut t = at_level(&level.id, 2);
        t.populate(None);
        let have = t.in_regions();
        for (bike, per_km) in [(0, level.cars.each()), (1, level.bikes.each())] {
            for r in 0..km.len() {
                let want = per_km[r] * km[r];
                let off = (have[bike][r] as f64 - want).abs();
                assert!(
                    off <= 1.0 + 0.1 * want,
                    "{}, khu {r}: có {}, muốn {want:.1}",
                    level.id,
                    have[bike][r]
                );
            }
        }
    }
}

/// Lỗi V04-04, dải sâu 83000 (`cao_diem 83002`): xe máy xếp sẵn chạy 10,8 m/s ngay sau một xe phải dừng nhường ở vạch, và đâm vào nó ở giây 1,5.
#[test]
fn everyone_starts_slow_enough_to_stop_behind_the_one_ahead() {
    for seed in [83002, 83003, 83004] {
        let mut t = at_level("cao_diem", seed);
        t.populate(None);
        let mut audit = Audit::default();
        run(&mut t, 5.0, &mut audit);
        audit.finish();
    }
}

/// Hai lượt cùng seed, cùng đường đi của người chơi thì giống nhau tới từng bit, kể cả khi có đổi vùng, thêm bớt xe và đổi mức.
#[test]
fn the_same_drive_gives_the_same_traffic_to_the_last_bit() {
    let run = || {
        let mut t = at_level("binh_thuong", 9);
        let me = |t: &Traffic, time: f64| -> Player {
            player_on(
                &t.net,
                ("dai_lo_2", 1, 5.0 + (time * 12.0) % 220.0),
                0.0,
                12.0,
            )
        };
        let first = me(&t, 0.0);
        t.populate(Some(first));
        for i in 1..=800 {
            if i == 400 {
                t.set_density(density().find("dong").unwrap());
            }
            let here = me(&t, f64::from(i) * TICK);
            t.step(f64::from(i) * TICK, Some(here));
        }
        let state = |c: &carsml_core::traffic::Car| (c.id, c.u.to_bits(), c.v.to_bits());
        t.cars().iter().map(state).collect::<Vec<_>>()
    };
    assert_eq!(run(), run());
}

/// Chụp giữa chừng (có người đi bộ, người chơi đang chạy), ghi ra JSON, nạp vào một dòng xe mới mở rồi chạy tiếp: giống lượt không dừng tới từng bit.
#[test]
fn a_saved_moment_goes_on_to_the_last_bit() {
    let open = |seed: u64| {
        let mut t = at_level("binh_thuong", seed);
        t.share_sidewalks(kinds(), shared_ways(HNHP, &t));
        t.set_people(100);
        t
    };
    let mut whole = open(9);
    whole.populate(None);
    let drive = |t: &mut Traffic, ticks: std::ops::Range<i32>| {
        for i in ticks {
            let time = f64::from(i) * TICK;
            let me = player_on(&t.net, ("dai_lo_2", 1, 5.0 + time * 6.0 % 220.0), 0.0, 6.0);
            t.step(time, Some(me));
        }
    };
    drive(&mut whole, 1..600);
    let text = serde_json::to_string(&whole.snapshot()).unwrap();
    println!("ảnh chụp: {} KB", text.len() / 1024);
    let mut resumed = open(1);
    resumed.populate(None);
    resumed
        .restore(&serde_json::from_str(&text).unwrap())
        .unwrap();
    for until in [601, 610, 1200] {
        let from = if until == 601 {
            600
        } else if until == 610 {
            601
        } else {
            610
        };
        drive(&mut whole, from..until);
        drive(&mut resumed, from..until);
        let now = |t: &Traffic| serde_json::to_string(&t.snapshot()).unwrap();
        assert!(now(&whole) == now(&resumed), "khác nhau ở nhịp {until}");
    }
}
