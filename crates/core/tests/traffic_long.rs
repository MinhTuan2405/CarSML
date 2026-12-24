//! 30 phút giao thông trên từng mạng, nhiều seed, hai mật độ: không xe nào chồng nhau, vượt đèn đỏ, kẹt hay nhảy chỗ.

mod traffic_common;

use carsml_core::road::Turn;
use carsml_core::traffic::map::PathKind;
use carsml_core::traffic::{TICK, Traffic};
use std::time::Instant;
use traffic_common::*;

const MINUTES: f64 = 30.0;

fn half_an_hour(road: &str, seed: u64, cars: usize) {
    let net = network(road);
    let started = Instant::now();
    let mut t = Traffic::new(net.clone(), spec(), seed);
    t.set_target(cars);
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
        "{road} seed {seed}, {cars} xe (xếp được {placed}, đông nhất {}): {seconds:.1} s, {trips} xe tới nơi, {} lần đổi làn, \
         nhiều nhất {} xe đứng chờ, đứng lâu nhất {:.0} s ({}), phanh gấp nhất {:.1} m/s²",
        audit.most_cars,
        audit.lane_changes,
        audit.most_waiting,
        audit.longest_wait.0,
        audit.longest_wait.1,
        audit.hardest_brake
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
    if trips < cars as u32 {
        audit.blame(format!("chỉ {trips} xe tới nơi"));
    }
    for line in &audit.hard {
        println!("  gấp: {line}");
    }
    audit.finish();
}

macro_rules! long {
    ($($name:ident: $road:literal, $cars:literal;)+) => {
        $(mod $name {
            #[test]
            fn seed_1() {
                super::half_an_hour($road, 1, $cars);
            }
            #[test]
            fn seed_2() {
                super::half_an_hour($road, 2, $cars);
            }
            #[test]
            fn seed_3() {
                super::half_an_hour($road, 3, $cars);
            }
        })+
    };
}

long! {
    playing_route: "ha_noi_hai_phong_01", 80;
    playing_route_crowded: "ha_noi_hai_phong_01", 200;
    junctions: "thu_nut_giao", 40;
    junctions_crowded: "thu_nut_giao", 110;
    no_lights: "thu_chi_duong", 45;
    no_lights_crowded: "thu_chi_duong", 120;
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

/// Dò ca hiếm khi sửa luật chạy: 25 seed khác, đủ mạng và mật độ. Chạy tay, `FIRST` là seed đầu:
/// `FIRST=500 cargo test -p carsml-core --test traffic_long many -- --ignored --nocapture`.
#[test]
#[ignore = "150 lượt 30 phút, chỉ chạy khi sửa luật chạy"]
fn many_more_seeds() {
    let first: u64 = std::env::var("FIRST").map_or(100, |v| v.parse().unwrap());
    let failed = std::sync::atomic::AtomicUsize::new(0);
    let jobs: Vec<(&str, usize, u64)> = (first..first + 25)
        .flat_map(|s| {
            [
                ("ha_noi_hai_phong_01", 80, s),
                ("ha_noi_hai_phong_01", 200, s),
                ("thu_nut_giao", 40, s),
                ("thu_nut_giao", 110, s),
                ("thu_chi_duong", 45, s),
                ("thu_chi_duong", 120, s),
            ]
        })
        .collect();
    let next = std::sync::atomic::AtomicUsize::new(0);
    std::thread::scope(|scope| {
        for _ in 0..12 {
            scope.spawn(|| {
                loop {
                    let n = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                    let Some(&(road, cars, seed)) = jobs.get(n) else {
                        break;
                    };
                    if std::panic::catch_unwind(|| half_an_hour(road, seed, cars)).is_err() {
                        failed.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                    }
                }
            });
        }
    });
    assert_eq!(failed.into_inner(), 0);
}
