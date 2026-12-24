//! 30 phút giao thông trên từng mạng, nhiều seed, hai mật độ: không xe nào chồng nhau, vượt đèn đỏ, kẹt hay nhảy chỗ.

mod traffic_common;

use carsml_core::road::Turn;
use carsml_core::traffic::map::PathKind;
use carsml_core::traffic::{TICK, Traffic};
use std::time::Instant;
use traffic_common::*;

const MINUTES: f64 = 30.0;

fn half_an_hour(road: &str, seed: u64, cars: usize, bikes: usize) {
    let net = network(road);
    let started = Instant::now();
    let mut t = Traffic::new(net.clone(), spec(), seed);
    t.set_target(cars);
    t.set_bikes(bikes);
    t.populate(None);
    let placed = t.cars().len();
    let mut audit = Audit::default();
    let ticks = (MINUTES * 60.0 / TICK) as usize;
    // Số xe muốn đi từng đường rẽ, đếm lúc còn năm phút: đủ lâu để ai cũng phải qua được.
    let mut wanted = vec![0u32; t.map.paths.len()];
    let mut last_link: std::collections::BTreeMap<u32, usize> = Default::default();
    for i in 1..=ticks {
        t.step(i as f64 * TICK, None);
        audit.look(&mut t);
        if i < ticks - 6000 && i % 20 == 0 {
            for car in t.cars() {
                if t.map.paths[car.path]
                    .stop
                    .is_some_and(|(_, line)| line - car.u < 30.0)
                    && let Some(link) = t.map.next(car.kind, car.exit, car.path)
                    && last_link.insert(car.id, link) != Some(link)
                {
                    wanted[link] += 1;
                }
            }
        }
    }
    let seconds = started.elapsed().as_secs_f64();
    let trips = t.left;
    println!(
        "{road} seed {seed}, {cars} ô tô, {bikes} xe máy (xếp được {placed}, đông nhất {}): {seconds:.1} s, {trips} xe tới nơi, {} lần đổi làn, \
         nhiều nhất {} xe đứng chờ, đứng lâu nhất {:.0} s ({}), phanh gấp nhất {:.1} m/s², \
         {} xe máy từng đi cạnh ô tô, khe hẹp nhất dưới {:.2} m, xi nhan trước khi sang làn: ô tô {} lần ngắn nhất {:.2} s, xe máy {} lần ngắn nhất {:.2} s, đi theo mép {} lần; xe máy đi thẳng ở làn ngoài {:.0}%, đứng chờ mà nối đuôi ô tô {:.0}%",
        audit.most_cars,
        audit.lane_changes,
        audit.most_waiting,
        audit.longest_wait.0,
        audit.longest_wait.1,
        audit.hardest_brake,
        audit.beside.len(),
        audit.tightest,
        audit.signal_lead[0].0,
        audit.signal_lead[0].1,
        audit.signal_lead[1].0,
        audit.signal_lead[1].1,
        audit.along_edge,
        100.0 * audit.outer.1 as f64 / audit.outer.0.max(1) as f64,
        100.0 * audit.queued.1 as f64 / audit.queued.0.max(1) as f64
    );
    for (p, path) in t.map.paths.iter().enumerate() {
        let PathKind::Link(l) = path.kind else {
            continue;
        };
        let link = &net.links[l];
        if wanted[p] > 0 && t.crossed()[p] == 0 {
            audit.blame(format!(
                "nút \"{}\": {} xe muốn đi {} {} mà không xe nào qua",
                net.nodes[link.node].id,
                wanted[p],
                net.segments[link.from.segment].id,
                link.turn.name()
            ));
        }
        assert_ne!(link.turn, Turn::Through);
    }
    if t.entered - t.left != t.cars().len() as u32 {
        audit.blame("có xe biến mất ngoài đầu cụt".into());
    }
    if trips < (cars + bikes) as u32 {
        audit.blame(format!("chỉ {trips} xe tới nơi"));
    }
    for line in &audit.hard {
        println!("  gấp: {line}");
    }
    audit.finish();
}

macro_rules! long {
    ($($name:ident: $road:literal, $cars:literal, $bikes:literal;)+) => {
        $(mod $name {
            #[test]
            fn seed_1() {
                super::half_an_hour($road, 1, $cars, $bikes);
            }
            #[test]
            fn seed_2() {
                super::half_an_hour($road, 2, $cars, $bikes);
            }
            #[test]
            fn seed_3() {
                super::half_an_hour($road, 3, $cars, $bikes);
            }
        })+
    };
}

long! {
    playing_route: "ha_noi_hai_phong_01", 80, 0;
    playing_route_crowded: "ha_noi_hai_phong_01", 200, 0;
    junctions: "thu_nut_giao", 40, 0;
    junctions_crowded: "thu_nut_giao", 110, 0;
    no_lights: "thu_chi_duong", 45, 0;
    no_lights_crowded: "thu_chi_duong", 120, 0;
    playing_route_bikes: "ha_noi_hai_phong_01", 80, 130;
    playing_route_bikes_crowded: "ha_noi_hai_phong_01", 130, 210;
    junctions_bikes: "thu_nut_giao", 30, 45;
    junctions_bikes_crowded: "thu_nut_giao", 80, 120;
    no_lights_bikes: "thu_chi_duong", 35, 50;
}

#[test]
fn paths_join_without_a_step() {
    for road in [
        "ha_noi_hai_phong_01",
        "thu_nut_giao",
        "thu_chi_duong",
        "cao_toc_mau",
    ] {
        let map = shared_map(&network(road));
        for a in &map.paths {
            for &n in &a.next {
                let b = &map.paths[n];
                let gap = (a.curve.points[a.curve.points.len() - 1] - b.curve.points[0]).length();
                let turn = carsml_core::road::curve::wrap(
                    a.curve.headings[a.curve.headings.len() - 1] - b.curve.headings[0],
                )
                .to_degrees();
                assert!(
                    gap < 0.05 && turn.abs() < 2.0,
                    "{road}: {:?} -> {:?} hở {gap:.2} m, gãy {turn:.1} độ",
                    a.kind,
                    b.kind
                );
            }
        }
    }
}

/// Dò ca hiếm khi sửa luật chạy: 28 seed khác (`SEEDS` để đổi), đủ mạng và mật độ. Chạy tay, `FIRST` là seed đầu:
/// `FIRST=500 cargo test -p carsml-core --test traffic_long many -- --ignored --nocapture`.
#[test]
#[ignore = "308 lượt 30 phút, khoảng ba phút, chỉ chạy khi sửa luật chạy"]
fn many_more_seeds() {
    let number = |name: &str, usual: u64| std::env::var(name).map_or(usual, |v| v.parse().unwrap());
    let (first, seeds) = (number("FIRST", 100), number("SEEDS", 28));
    let failed = std::sync::atomic::AtomicUsize::new(0);
    let jobs: Vec<(&str, usize, usize, u64)> = (first..first + seeds)
        .flat_map(|s| {
            [
                ("ha_noi_hai_phong_01", 80, 0, s),
                ("ha_noi_hai_phong_01", 200, 0, s),
                ("thu_nut_giao", 40, 0, s),
                ("thu_nut_giao", 110, 0, s),
                ("thu_chi_duong", 45, 0, s),
                ("thu_chi_duong", 120, 0, s),
                ("ha_noi_hai_phong_01", 80, 130, s),
                ("ha_noi_hai_phong_01", 130, 210, s),
                ("thu_nut_giao", 30, 45, s),
                ("thu_nut_giao", 80, 120, s),
                ("thu_chi_duong", 35, 50, s),
            ]
        })
        .collect();
    let next = std::sync::atomic::AtomicUsize::new(0);
    std::thread::scope(|scope| {
        for _ in 0..number("THREADS", 12) {
            scope.spawn(|| {
                loop {
                    let n = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                    let Some(&(road, cars, bikes, seed)) = jobs.get(n) else {
                        break;
                    };
                    if std::panic::catch_unwind(|| half_an_hour(road, seed, cars, bikes)).is_err() {
                        failed.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                        println!("LỖI Ở: {road} {cars} {bikes} {seed}");
                    }
                }
            });
        }
    });
    assert_eq!(failed.into_inner(), 0);
}

/// Một lượt 30 phút: `ONE="mạng ô_tô xe_máy seed"`, để chạy lại ca mà `many_more_seeds` báo lỗi.
#[test]
#[ignore = "chạy tay"]
fn one_run() {
    let Ok(what) = std::env::var("ONE") else {
        return;
    };
    let parts: Vec<&str> = what.split(' ').collect();
    let n = |k: usize| parts[k].parse::<usize>().unwrap();
    half_an_hour(parts[0], n(3) as u64, n(1), n(2));
}

/// Diễn biến quanh một xe: `LOOK="thu_nut_giao 30 45 1 200 210 516" cargo test ... look_at_one -- --ignored --nocapture` in các xe trong 25 m quanh
/// xe 516 từ giây 200 tới 210 của lượt 30 ô tô, 45 xe máy, seed 1.
#[test]
#[ignore = "chỉ chạy khi tìm nguyên nhân một lỗi"]
fn look_at_one() {
    let Ok(what) = std::env::var("LOOK") else {
        return;
    };
    let mut parts = what.split(' ');
    let road = parts.next().unwrap().to_string();
    let n: Vec<f64> = parts.map(|p| p.parse().unwrap()).collect();
    let mut t = Traffic::new(network(&road), spec(), n[2] as u64);
    t.set_target(n[0] as usize);
    t.set_bikes(n[1] as usize);
    t.populate(None);
    for i in 1..=(n[4] / TICK) as usize {
        t.step(i as f64 * TICK, None);
        let time = i as f64 * TICK;
        if time < n[3] || i % n.get(6).map_or(4, |e| *e as usize) != 0 {
            continue;
        }
        let Some(me) = t.car(n[5] as u32) else {
            println!("{time:.2}: không có xe này");
            continue;
        };
        let at = t.body(me).at;
        println!("--- {time:.2}");
        for car in t.cars() {
            let away = carsml_core::road::curve::flat_distance(t.body(car).at, at);
            if away < n.get(7).copied().unwrap_or(25.0) {
                let link = t.map.next(car.kind, car.exit, car.path);
                println!(
                    "{} {} a={:.1} quyền {:?} đi tiếp {:?} cách {away:.1} {}",
                    car.id,
                    place(&t, car),
                    car.a,
                    car.grant_order(),
                    link.map(|l| t.map.paths[l].turn),
                    t.explain(t.cars().iter().position(|c| c.id == car.id).unwrap())
                );
            }
        }
    }
}
