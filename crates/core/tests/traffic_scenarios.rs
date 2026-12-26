//! Bảo vệ: Xong khi của V04-05: mỗi tình huống có bài "người lái cẩn thận thoát được" và ca âm "không phản ứng thì va chạm"; tái hiện được bằng seed;
//! mục 41 "luôn có khoảng phản ứng" (máy từ chối khi không thể tránh), "trạng thái tình huống nằm trong snapshot".
//!
//! Tầng đầy đủ chạy mỗi cách diễn ra một seed, chỉ có vai diễn trên đường. `deep_` chạy tay: 20 seed mỗi cách, giữa dòng xe ở mức mặc định.

mod traffic_common;

use carsml_core::lights::CarLights;
use carsml_core::road::curve::direction;
use carsml_core::save::{Trip, decode, encode};
use carsml_core::traffic::scenario::margin::usable_brake;
use carsml_core::traffic::scenario::{Actor, Book, Case, Do};
use carsml_core::traffic::{TICK, Traffic, Why};
use carsml_core::vehicle::VehicleSim;
use traffic_common::scenes::{book, sedan, stage, stage_at_rest};
use traffic_common::*;

const ROAD: &str = "ha_noi_hai_phong_01";
/// Người lái cẩn thận trong ticket chậm 1,0 giây.
const DELAY: Option<f64> = Some(1.0);

fn cases() -> Vec<String> {
    book(ROAD)
        .unwrap()
        .cases
        .iter()
        .map(|c| c.id.clone())
        .collect()
}

/// Người lái máy tới chỗ khai đầu tiên bằng tốc độ giới hạn, phản ứng chậm 1 giây: tình huống bắt đầu, xong, không chạm ai. Cùng chỗ ấy mà không phản
/// ứng thì phải va chạm, không thì tình huống chẳng nguy hiểm gì và bài trên vô nghĩa.
#[test]
fn every_case_is_dangerous_and_can_be_handled() {
    let mut wrong = Vec::new();
    for id in cases() {
        let safe = stage(&id, 0, 1, None, DELAY).play(100.0);
        let blind = stage(&id, 0, 1, None, None).play(100.0);
        println!("{id}: phản ứng chậm 1 s {safe:?}; không phản ứng {blind:?}");
        if safe.began.is_none() || safe.hit || safe.ended.is_none() {
            wrong.push(format!("{id}: người lái cẩn thận: {safe:?}"));
        }
        if blind.began.is_none() || !blind.hit {
            wrong.push(format!("{id}: không phản ứng mà không va chạm: {blind:?}"));
        }
    }
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));
}

/// Mỗi tình huống có ít nhất hai chỗ xảy ra (ticket, Việc 2).
#[test]
fn four_scenarios_with_two_places_each() {
    let book = book(ROAD).unwrap();
    for id in ["phanh_gap", "cat_dau", "nguoi_bang_ngang", "xe_hong"] {
        let found = book.find(id);
        let places: usize = found.iter().map(|&c| book.cases[c].places.len()).sum();
        assert!(places >= 2, "{id}: {places} chỗ");
    }
}

fn trip(t: &Traffic) -> Trip {
    Trip {
        game_version: "0.4.0".into(),
        saved_at: 1_800_000_000,
        road: ROAD.into(),
        route: String::new(),
        route_id: String::new(),
        station: None,
        segments: Vec::new(),
        vehicle: "sedan_d".into(),
        seconds: 60.0,
        distance_m: 500.0,
        signal_seconds: Some(t.time()),
        density: density().default,
        car: VehicleSim::new(sedan()).snapshot(),
        lights: CarLights::new(),
        traffic: Some(t.snapshot()),
    }
}

/// Cùng seed và cùng cách lái thì mọi xe, mọi người đi đúng như nhau tới từng bit; lưu ở giữa tình huống rồi nạp vào một dòng xe khác thì chạy tiếp cũng
/// vậy.
#[test]
fn a_scenario_repeats_and_survives_saving_halfway() {
    let level = density().default;
    let make = || stage("nguoi_bang_ngang/sau_xe_do", 1, 5, Some(&level), DELAY);
    let mut one = make();
    let mut two = make();
    while one.outcome.began.is_none_or(|b| one.t.time() < b + 1.0) {
        assert!(one.step(), "chưa bắt đầu mà đã hết đường");
        two.step();
    }
    assert_eq!(one.outcome, two.outcome);
    // Qua đúng khuôn file lưu chuyến đi của game.
    let saved = decode(&encode(&trip(&one.t)).unwrap()).unwrap();
    let saved = saved.traffic.unwrap();
    let mut three = make();
    three.t.restore(&saved).unwrap();
    let mut three = three.at_the_tick_of(&one);
    assert_eq!(three.t.scenario(), one.t.scenario());
    assert!(one.t.scenario().is_some());
    for _ in 0..400 {
        one.step();
        three.step();
    }
    assert_eq!(one.outcome, three.outcome);
    assert!(one.outcome.ended.is_some(), "{:?}", one.outcome);
}

/// Không thể tránh thì không bắt đầu: xe định tạt đầu đang chậm hơn người chơi nhiều nên dù người chơi phanh sau 1,5 giây vẫn đâm. Cũng cặp xe ấy mà
/// chạy gần bằng nhau thì bắt đầu, nên phép thử không xanh chỉ vì điều kiện khác.
#[test]
fn refuses_what_the_player_could_not_avoid() {
    let tried = |speed: f64| {
        let mut s = stage("cat_dau/khong_xi_nhan", 2, 1, None, None);
        let id = s.t.cars()[0].id;
        s.t.car_mut(id).unwrap().v = speed;
        s.t.car_mut(id).unwrap().limit = speed;
        for _ in 0..60 {
            s.step();
        }
        s.outcome.began.is_some()
    };
    assert!(!tried(14.0), "người chơi chạy hơn 25 m/s");
    assert!(tried(26.0));
}

/// Gọi tình huống bằng `--scenario`: người chơi xuất phát từ đứng yên, đạp ga mạnh. Cách nào cũng phải diễn ra, và người lái chậm 1 giây phải thoát được.
/// Trước khi phép tính "còn kịp" xét tới gia tốc thì xe bên tạt vào lúc người chơi mới 30 km/h, hai giây sau họ đã 60 km/h và đâm vào đuôi nó.
#[test]
fn can_be_handled_after_a_hard_start_from_a_standstill() {
    let mut wrong = Vec::new();
    for id in cases() {
        let mut s = stage_at_rest(&id, 0, 1, None, DELAY);
        let full = s.pilot.cruise;
        while s.outcome.began.is_none() && s.step() {}
        let speed = s.pilot.v;
        let safe = s.play(100.0);
        println!("{id}: bắt đầu lúc {speed:.1} m/s, {safe:?}");
        if safe.began.is_none() || safe.hit || safe.ended.is_none() {
            wrong.push(format!("{id}: {safe:?}"));
        }
        // Xe bên tạt vào cách mũi xe chừng 18 m: chỉ kịp khi người chơi đã thôi tăng tốc.
        if id == "cat_dau/co_xi_nhan" && speed < 0.9 * full {
            wrong.push(format!(
                "{id}: bắt đầu lúc mới {speed:.1} m/s, đang lên {full:.1}"
            ));
        }
    }
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));
}

/// Mức phanh dùng để tính không được lạc quan hơn xe thật trong game: phanh hết sức từ 100 km/h phải dừng ngắn hơn quãng tính.
#[test]
fn the_brake_in_the_sum_is_one_the_real_car_has() {
    // 100-0 km/h của xe này đo ở driving.rs, `brakes_from_100_in_a_realistic_distance`, phải dưới 40 m.
    let brake = usable_brake(&sedan());
    let distance = (100.0_f64 / 3.6).powi(2) / (2.0 * brake);
    assert!(distance > 40.0, "{distance:.1} m với {brake:.1} m/s²");
}

/// Dữ liệu sai thì báo ngay lúc đọc, trong đó có thời tiết (chưa có) và khoảng phản ứng ngắn hơn mức dự án cho phép.
#[test]
fn bad_data_is_refused() {
    let root = env!("CARGO_MANIFEST_DIR");
    let good = std::fs::read_to_string(format!("{root}/../../data/scenarios/{ROAD}.json")).unwrap();
    let (net, spec) = (network(ROAD), spec());
    let read = |from: &str, to: &str| {
        let text = good.replacen(from, to, 1);
        assert_ne!(text, good, "{from}");
        Book::read(&text, &net, &spec).map(|_| ()).unwrap_err()
    };
    let weather = read(r#""chance": 0.7}"#, r#""chance": 0.7, "weather": "mua"}"#);
    assert!(weather.contains("chưa có"), "{weather}");
    assert!(read(r#""reaction": 1.5"#, r#""reaction": 0.8"#).contains("reaction"));
    assert!(read(r#""apart": 120"#, r#""apart": 20"#).contains("apart"));
    assert!(read(r#""do": "brake", "rate""#, r#""do": "brake", "rte""#).contains("steps"));
    assert!(read(r#""lane": 1, "at": 229.6"#, r#""lane": 1, "at": 224.0"#).contains("xe đỗ"));
    assert!(read(r#""model": "postvan""#, r#""model": "xe_tang""#).contains("xe_tang"));
}

/// Điều kiện theo việc người chơi vừa làm: chưa xi nhan thì không bắt đầu.
#[test]
fn waits_for_what_the_player_does() {
    let root = env!("CARGO_MANIFEST_DIR");
    let text = std::fs::read_to_string(format!("{root}/../../data/scenarios/{ROAD}.json")).unwrap();
    let from = text.find(r#""id": "khong_xi_nhan""#).unwrap();
    let there = from + text[from..].find(r#""trigger": {"#).unwrap() + r#""trigger": {"#.len();
    let text = format!(
        r#"{}"action": "signal_left", {}"#,
        &text[..there],
        &text[there..]
    );
    let mut s = stage("cat_dau/khong_xi_nhan", 2, 1, None, None);
    let book = Book::read(&text, &s.t.net, &s.t.spec).unwrap();
    let case = book.find("cat_dau/khong_xi_nhan")[0];
    s.t.open_scenarios(book.into(), usable_brake(&sedan()));
    s.t.force_scenario(vec![case]);
    for _ in 0..60 {
        s.step();
    }
    assert_eq!(s.outcome.began, None);
    s.t.set_player_signal(-1);
    for _ in 0..20 {
        s.step();
    }
    assert!(s.outcome.began.is_some());
}

/// Xe hỏng đứng giữa làn, người chơi đứng chờ sau nó mãi: xe do máy lái phía sau lách sang làn bên mà đi, và xe hỏng cũng đi tiếp khi hết giờ, nên không
/// ai kẹt mãi.
#[test]
fn cars_go_round_a_broken_down_car() {
    let level = density().default;
    let mut s = stage("xe_hong/chet_may", 2, 3, Some(&level), DELAY);
    let mut audit = Audit::default();
    let (mut broken, mut round) = (None, std::collections::BTreeSet::new());
    let mut behind = std::collections::BTreeSet::new();
    for _ in 0..(110.0 / TICK) as usize {
        s.step();
        audit.look(&mut s.t);
        if let Some(run) = s.t.scenario().filter(|r| r.began.is_some())
            && let Some(Actor::Car(id)) = run.actors[0]
        {
            broken = Some(id);
        }
        let Some(car) = broken.and_then(|id| s.t.car(id)).filter(|c| c.hazards()) else {
            continue;
        };
        let (at, ahead) = (s.t.body(car).at, direction(s.t.body(car).heading));
        for c in s.t.cars().iter().filter(|c| c.id != car.id) {
            let body = s.t.body(c);
            let to = body.at - at;
            // Cùng chiều, trên cùng nửa đường.
            let same_road = to.length() < 90.0 && direction(body.heading).dot(ahead) > 0.95;
            if same_road && to.dot(ahead) < -8.0 {
                behind.insert(c.id);
            } else if same_road && to.dot(ahead) > 8.0 && behind.contains(&c.id) {
                round.insert(c.id);
            }
        }
    }
    let car = s.t.car(broken.expect("xe phải hỏng"));
    assert!(car.is_none_or(|c| !c.is_acting() && c.v > 0.0 || c.why != Why::Scripted));
    println!("{} xe đi vòng qua xe hỏng", round.len());
    assert!(!round.is_empty());
    audit.finish();
}

/// Người chơi giả lái đi lái lại một đoạn đường giữa dòng xe thường, không ép và không dựng sẵn gì, tới khi có `wanted` hoặc hết giờ. Trả các tình
/// huống đã xong theo thứ tự.
fn play_normally(id: &str, place: usize, on: bool, seconds: f64, wanted: &str) -> Vec<String> {
    let mut s = stage(id, place, 1, Some("thua"), DELAY);
    let me = s.pilot.player(&s.t);
    s.t.clear(2, 0.0);
    s.t.set_scenarios(on);
    s.t.populate(Some(me));
    let start = s.pilot.clone();
    let book = book(ROAD).unwrap();
    let mut last_end = f64::NEG_INFINITY;
    let mut done = Vec::new();
    for _ in 0..(seconds / TICK) as usize {
        if !s.step() {
            s.pilot = start.clone();
        }
        if let (Some(b), None) = (s.outcome.began, s.outcome.ended) {
            assert!(b - last_end >= 120.0 - TICK, "{b} sau {last_end}");
        }
        if let Some(e) = s.outcome.ended.take() {
            last_end = e;
            s.outcome.began = None;
            let &(case, _) = s.t.scenarios_played().last().unwrap();
            done.push(book.cases[case].scenario.clone());
            if done.last().is_some_and(|d| d == wanted) {
                break;
            }
        }
    }
    done
}

/// Chơi bình thường: tình huống tự xảy ra, cách nhau ít nhất hai phút, không bao giờ hai cái cùng lúc; tắt đi thì không có gì.
#[test]
fn comes_by_itself_and_not_too_often() {
    let seen = play_normally("nguoi_bang_ngang/sau_xe_do", 1, true, 420.0, "");
    println!("trong 7 phút: {seen:?}");
    assert!((2..=4).contains(&seen.len()), "{seen:?}");
    let off = play_normally("nguoi_bang_ngang/sau_xe_do", 1, false, 150.0, "");
    assert!(off.is_empty(), "{off:?}");
}

/// Cả bốn tình huống đều tự xảy ra khi chơi, không cái nào chỉ có được bằng cách gọi (ticket, Xong khi).
#[test]
fn each_of_the_four_comes_by_itself() {
    let places = [
        ("phanh_gap/nguoi_buoc_xuong", 1),
        ("cat_dau/co_xi_nhan", 3),
        ("nguoi_bang_ngang/sau_xe_do", 0),
        ("xe_hong/chet_may", 0),
    ];
    std::thread::scope(|s| {
        for (id, place) in places {
            s.spawn(move || {
                let wanted = id.split('/').next().unwrap();
                let seen = play_normally(id, place, true, 1500.0, wanted);
                println!("{id}: {seen:?}");
                assert!(
                    seen.iter().any(|s| s == wanted),
                    "{wanted}: chỉ có {seen:?}"
                );
            });
        }
    });
}

/// Tầng sâu, chạy tay một lần (`scripts/test-deep.sh scenarios`): 20 seed mỗi cách, mọi chỗ khai, giữa dòng xe ở mức mặc định; người chơi đang chạy, và
/// người chơi xuất phát từ đứng yên như `--scenario`.
#[test]
#[ignore = "tầng sâu"]
fn deep_twenty_seeds_each() {
    let level = density().default;
    let book = book(ROAD).unwrap();
    let one = |(case, at_rest): (&Case, bool)| {
        let stage = if at_rest { stage_at_rest } else { stage };
        let how = if at_rest {
            "từ đứng yên"
        } else {
            "đang chạy"
        };
        let (mut began, mut hits, mut harmless) = (0, 0, 0);
        let mut wrong = Vec::new();
        for seed in 1..=20 {
            let place = seed as usize % case.places.len();
            let safe = stage(&case.id, place, seed, Some(&level), DELAY).play(100.0);
            began += usize::from(safe.began.is_some());
            if safe.hit {
                hits += 1;
                wrong.push(format!(
                    "{} {how}, chỗ {place} seed {seed}: {safe:?}",
                    case.id
                ));
            }
            let blind = stage(&case.id, place, seed, Some(&level), None).play(100.0);
            harmless += usize::from(blind.began.is_some() && !blind.hit);
        }
        println!(
            "{} {how}: bắt đầu {began}/20, người lái cẩn thận va chạm {hits}, không phản ứng mà vẫn thoát {harmless}",
            case.id
        );
        if began < 10 {
            wrong.push(format!("{} {how}: chỉ bắt đầu {began}/20", case.id));
        }
        wrong
    };
    let wrong: Vec<String> = std::thread::scope(|s| {
        let both = book.cases.iter().flat_map(|c| [(c, false), (c, true)]);
        let runs: Vec<_> = both.map(|what| s.spawn(move || one(what))).collect();
        let ends = runs.into_iter().flat_map(|r| r.join().unwrap());
        ends.collect()
    });
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));
}

/// Vai diễn phanh không quá sức xe của nó: gấp nhất trong dữ liệu vẫn dưới mức phanh của loại xe yếu nhất.
#[test]
fn actors_brake_within_their_grip() {
    let weakest = spec()
        .vehicles
        .iter()
        .map(|v| v.hard_brake)
        .fold(f64::MAX, f64::min);
    for case in &book(ROAD).unwrap().cases {
        for step in &case.steps {
            if let Do::Brake { rate, .. } = step.act {
                assert!(rate <= weakest, "{}: {rate} > {weakest}", case.id);
            }
        }
    }
}
