//! Bảo vệ: Xong khi của v0.4 ("chạy 30 phút không kẹt vĩnh viễn, không xuyên nhau"), V04-01 ("test 30 phút không có va chạm hoặc kẹt"), V04-02 ("xe máy
//! đi chung với ô tô không xuyên nhau"); mục 25: không vượt đèn đỏ, không đổi làn tức thời, không vào đường cấm, tránh vật cản
//! (người chơi dừng giữa đường). V04-03 ("người đi bộ qua đường tránh xe, không đi xuyên vật thể: test 30 phút"): các lượt có người, bộ kiểm ở
//! `traffic_common/people.rs`, ca âm của nó ở `traffic_walkers.rs`.
//!
//! V04-04: có người chơi lái dọc mạng thì xe chỉ hiện ra, biến mất ở chỗ khuất, và mọi điều trên đúng ở cả ba vùng.
//!
//! Hai phần. `mod long` là bài bắt buộc: 30 phút ở mức mật độ mặc định. `deep` chạy tay bằng `scripts/test-deep.sh
//! traffic`: nhiều seed, nhiều mật độ, đủ sáu mức của game. Thêm loại xe, người đi bộ hay mức mật độ thì thêm dòng vào `DEEP`; chỉ thêm vào `long!` khi một dòng Xong khi đòi.

mod traffic_common;

use carsml_core::road::curve::flat_distance;
use carsml_core::road::{LaneId, Turn};
use carsml_core::traffic::map::PathKind;
use carsml_core::traffic::scenario::margin::usable_brake;
use carsml_core::traffic::{Detail, Hidden, Player, TICK, Traffic};
use std::collections::BTreeMap;
use std::time::{Duration, Instant};
use traffic_common::driver::Driver;
use traffic_common::people::{Crowd, kinds, posts, shared_ways};
use traffic_common::*;

fn half_an_hour(road: &str, seed: u64, crowd: (usize, usize, usize)) {
    drive_on(30.0, road, seed, crowd);
}

/// `crowd`: số ô tô, xe máy, người đi bộ.
fn drive_on(minutes: f64, road: &str, seed: u64, crowd: (usize, usize, usize)) {
    let (cars, bikes, walkers) = crowd;
    let net = network(road);
    let started = Instant::now();
    let mut looking = Duration::ZERO;
    let mut t = Traffic::new(net.clone(), spec(), seed);
    t.set_target(cars);
    t.set_bikes(bikes);
    let mut people = invite_people(&mut t, road, walkers);
    t.populate(None);
    let placed = t.cars().len();
    let mut audit = Audit::default();
    let ticks = (minutes * 60.0 / TICK) as usize;
    // Số xe muốn đi từng đường rẽ, đếm lúc còn năm phút: đủ lâu để ai cũng phải qua được.
    let mut wanted = vec![0u32; t.map.paths.len()];
    let mut last_link: BTreeMap<u32, usize> = Default::default();
    for i in 1..=ticks {
        t.step(i as f64 * TICK, None);
        let began = Instant::now();
        audit.look(&mut t);
        if walkers > 0 {
            people.look(&t, None);
        }
        looking += began.elapsed();
        if i < ticks - 6000 && i % 20 == 0 {
            for car in t.cars() {
                if t.map.paths[car.path]
                    .stop
                    .is_some_and(|(_, line)| line - car.u < 30.0)
                    && let Some(link) = t.map.next(car.kind, car.exit, car.path)
                {
                    let before = last_link.insert(car.id, link);
                    if before == Some(link) {
                        continue;
                    }
                    // Tới gần vạch thì lỡ làn nên đi hướng khác: không còn là xe muốn đi hướng cũ.
                    if let Some(old) = before
                        && t.map.paths[old].previous[0] == car.path
                    {
                        wanted[old] = wanted[old].saturating_sub(1);
                    }
                    wanted[link] += 1;
                }
            }
        }
    }
    let trips = t.left;
    println!(
        "{road} seed {seed}, {minutes} phút, {cars} ô tô, {bikes} xe máy (xếp được {placed}, đông nhất {}): {:.1} s (bộ kiểm {:.1} s), {trips} xe tới nơi, {} lần đổi làn, \
         nhiều nhất {} xe đứng chờ, đứng lâu nhất {:.0} s ({}), {} lượt đứng quá 60 s không vì đèn, phanh gấp nhất {:.1} m/s², \
         {} xe máy từng đi cạnh ô tô, khe hẹp nhất dưới {:.2} m, xi nhan trước khi sang làn: ô tô {} lần ngắn nhất {:.2} s, xe máy {} lần ngắn nhất {:.2} s, đi theo mép {} lần; xe máy đi thẳng ở làn ngoài {:.0}%, đứng chờ mà nối đuôi ô tô {:.0}%",
        audit.most_cars,
        started.elapsed().as_secs_f64(),
        looking.as_secs_f64(),
        audit.lane_changes,
        audit.most_waiting,
        audit.longest_wait.0,
        audit.longest_wait.1,
        audit.slow.len(),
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
    if walkers > 0 {
        println!(
            "  người: {} trên đường lúc đông nhất, cả thảy {}, đi {:.1} km, qua đường ở đèn, ở vạch không đèn, giữa phố: {:?}; đứng lâu nhất {:.0} s ({}), gần xe nhất {:.2} m",
            people.most,
            people.everyone.len(),
            people.walked / 1000.0,
            people.crossings,
            people.longest_rest.0,
            people.longest_rest.1,
            people.closest
        );
        if people.crossings.iter().sum::<usize>() < walkers {
            people.blame("quá ít lượt qua đường".into());
        }
    }
    for line in audit.slow.iter().take(5) {
        println!("  đáng xem, chưa phải kẹt: {line}");
    }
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
    people.finish();
}

/// Người chơi dừng bừa giữa đường, mỗi phút một chỗ, mỗi chỗ 40 giây: không xe nào đâm vào, và đường thông lại sau đó. `skip` là số chỗ bỏ qua lúc đầu, để
/// hai lượt không dừng trùng chỗ. `count` là số ô tô, xe máy; bỏ trống là mức mật độ mặc định của game.
fn park_anywhere(road: &str, count: Option<(usize, usize)>, minutes: usize, skip: usize) {
    let mut t = Traffic::new(network(road), spec(), 3);
    let density = density();
    match count {
        Some((cars, bikes)) => {
            t.set_target(cars);
            t.set_bikes(bikes);
        }
        None => t.set_density(density.find(&density.default).unwrap()),
    }
    t.populate(None);
    let mut audit = Audit::default();
    let lanes: Vec<LaneId> = t.net.lane_ids().collect();
    let mut me: Option<Player> = None;
    let (mut stops, mut n) = (0, skip * 7);
    for i in 1..=(minutes * 60 * 20) {
        if i % 1200 == 0 {
            me = None;
        }
        // Hiện ra ở chỗ mà không xe nào tới gần trong vài giây.
        if i % 1200 > 400 && me.is_none() {
            n += 7;
            let id = lanes[n % lanes.len()];
            let length = t.net.segments[id.segment].length();
            let s = length * (0.05 + 0.9 * ((n * 37 % 100) as f64 / 100.0));
            let (a, b) = t.net.segments[id.segment].lane_range(id.lane);
            let name = t.net.segments[id.segment].id.clone();
            let x = [0.0, 0.8, -1.2, 1.7][n % 4];
            let here = player_on(&t.net, (&name, id.lane, s), x, 0.0);
            let clear = t.cars().iter().all(|c| {
                let away = flat_distance(t.body(c).at, here.body.at);
                away > 15.0 + c.v * 1.5 + c.v * c.v / 5.0
            });
            if clear && s > a && s < b {
                me = Some(here);
                stops += 1;
            }
        }
        t.step(i as f64 * TICK, me);
        audit.look(&mut t);
    }
    println!(
        "{road}, {count:?}: {stops} chỗ dừng, phanh gấp nhất {:.1}, {} xe tới nơi",
        audit.hardest_brake, t.left
    );
    assert!(stops > minutes / 2);
    audit.finish();
}

/// Ở mức mật độ `level` của bảng, người chơi giả lái xe từ đầu cụt này sang đầu cụt khác: ngoài mọi điều của `Audit`, không xe nào hiện ra hay
/// biến mất ở chỗ người chơi có thể thấy, và đổi vùng thì xe không nhảy chỗ, không đổi tốc độ đột ngột.
fn drive_among(minutes: f64, road: &str, seed: u64, level: &str) {
    let mut t = Traffic::new(network(road), spec(), seed);
    let density = density();
    t.set_density(density.find(level).unwrap());
    t.log_passages();
    let walkers = people_of_the_game(road);
    let mut people = invite_people(&mut t, road, walkers);
    // Như lúc chơi: mạng nào có tình huống bất ngờ thì bật.
    let book = scenes::book(road);
    if let Some(book) = &book {
        t.open_scenarios(book.clone(), usable_brake(&scenes::sedan()));
    }
    t.populate(None);
    let placed = t.cars().len();
    let (cars, bikes) = t.wanted();
    let mut audit = Audit::at_level(level);
    let mut driver = Driver::new();
    let mut tally = Tally::default();
    let started = Instant::now();
    let mut stepping = Duration::ZERO;
    for i in 1..=(minutes * 60.0 / TICK) as usize {
        let me = driver.step(&t);
        let began = Instant::now();
        t.step(i as f64 * TICK, me);
        stepping += began.elapsed();
        audit.look(&mut t);
        if walkers > 0 {
            people.look(&t, me);
        }
        // Người chơi giả vừa hiện ra giữa mạng, điều game không làm: xe sắp ra ở gần đó không kịp dừng.
        tally.look(&mut t, &mut audit, driver.present > 10.0);
    }
    println!(
        "{road} seed {seed}, mức {level}, {minutes} phút, muốn {cars} ô tô, {bikes} xe máy, {walkers} người (xếp được {placed}, lúc cuối {}): {:.1} s, mỗi nhịp {:.2} ms; \
         người chơi đi {:.1} km, tới nơi {} lần, bỏ cuộc {} lần; {tally:?}; đứng lâu nhất {:.0} s ({}), phanh gấp nhất {:.1}",
        t.cars().len(),
        started.elapsed().as_secs_f64(),
        stepping.as_secs_f64() * 1000.0 / (minutes * 60.0 / TICK),
        driver.metres / 1000.0,
        driver.trips.0,
        driver.trips.1,
        audit.longest_wait.0,
        audit.longest_wait.1,
        audit.hardest_brake,
    );
    println!("  theo khu: có {:?}", t.in_regions());
    if let Some(book) = &book {
        for (at, case) in &audit.scenarios {
            println!("  tình huống: {at:.0}s {}", book.cases[*case].id);
        }
    }
    for line in audit.hard.iter().take(5) {
        println!("  gấp: {line}");
    }
    audit.finish();
    people.finish();
}

/// Số người đi bộ mà game giữ trên mạng này, đọc từ file mạng đường.
fn people_of_the_game(road: &str) -> usize {
    network(road).people.iter().map(|p| p.1).sum()
}

/// Mở vỉa hè cho `walkers` người, vật cản lấy từ cảnh thật nếu có; trả bộ kiểm của họ.
fn invite_people(t: &mut Traffic, road: &str, walkers: usize) -> Crowd {
    let mut people = Crowd::new();
    if walkers > 0 {
        people.watch(&posts(road));
        t.share_sidewalks(kinds(), shared_ways(road, t));
        t.set_people(walkers);
    }
    people
}

/// Đếm các lần xe hiện ra, biến mất và đổi vùng.
#[derive(Debug, Default)]
struct Tally {
    entered: usize,
    left: usize,
    midway: usize,
    behind_houses: usize,
    nearest: Option<i64>,
    changes: usize,
    /// Vùng của từng xe ở nhịp trước.
    zones: Zones,
}

#[derive(Default)]
struct Zones(BTreeMap<u32, Detail>);

impl std::fmt::Debug for Zones {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        let of = |d: Detail| self.0.values().filter(|v| **v == d).count();
        write!(
            f,
            "gần {}, giữa {}, xa {}",
            of(Detail::Near),
            of(Detail::Middle),
            of(Detail::Far)
        )
    }
}

impl Tally {
    fn look(&mut self, t: &mut Traffic, audit: &mut Audit, settled: bool) {
        for p in t.passages() {
            self.entered += usize::from(p.entered);
            self.left += usize::from(!p.entered);
            self.midway += usize::from(!p.gate);
            self.behind_houses += usize::from(p.hidden == Some(Hidden::Houses));
            if let Some((away, _)) = p.from_player {
                let away = away as i64;
                self.nearest = Some(self.nearest.map_or(away, |n| n.min(away)));
            }
            if p.hidden.is_none() && settled {
                audit.blame(format!(
                    "xe hiện ra hoặc biến mất trước mắt người chơi: {p:?}"
                ));
            }
        }
        let now: BTreeMap<u32, Detail> = t.cars().iter().map(|c| (c.id, c.detail)).collect();
        for (id, detail) in &now {
            self.changes += usize::from(self.zones.0.get(id).is_some_and(|old| old != detail));
        }
        self.zones = Zones(now);
    }
}

const HNHP: &str = "ha_noi_hai_phong_01";

/// Bài bắt buộc. Tên bắt đầu bằng `long::` để `scripts/test.sh --quick` bỏ qua được.
mod long {
    use super::*;

    #[test]
    fn playing_route_at_the_usual_level() {
        drive_among(30.0, HNHP, 1, &density().default);
    }

    // Hai mạng thử không nằm trong game nên không khai mật độ; số xe chọn `[ước]` để phố của chúng đông ngang tuyến đang chơi. Chúng có thứ tuyến kia
    // không có: pha rẽ trái riêng, nhiều nút không đèn, hai lối ra cao tốc.

    #[test]
    fn junctions() {
        half_an_hour("thu_nut_giao", 1, (30, 45, 0));
    }

    #[test]
    fn no_lights() {
        half_an_hour("thu_chi_duong", 1, (35, 50, 0));
    }

    #[test]
    fn player_parked_on_the_route() {
        park_anywhere(HNHP, None, 10, 0);
    }

    #[test]
    fn player_parked_elsewhere_on_the_route() {
        park_anywhere(HNHP, None, 10, 10);
    }

    #[test]
    fn player_parked_in_the_test_junctions() {
        park_anywhere("thu_nut_giao", Some((30, 45)), 20, 0);
    }

    #[test]
    fn player_parked_where_no_lights_are() {
        park_anywhere("thu_chi_duong", Some((35, 50)), 20, 0);
    }
}

#[test]
fn stuck_is_longer_than_three_light_cycles() {
    for road in [HNHP, "thu_nut_giao", "thu_chi_duong"] {
        for node in &network(road).nodes {
            let cycle = node.signals.as_ref().map_or(0.0, |plan| plan.cycle());
            assert!(3.0 * cycle < STUCK, "{road}, {}: {cycle} s", node.id);
        }
    }
}

#[test]
fn paths_join_without_a_step() {
    for road in [HNHP, "thu_nut_giao", "thu_chi_duong", "cao_toc_mau"] {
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

/// Biến môi trường là số, hoặc `usual`.
fn number(name: &str, usual: u64) -> u64 {
    std::env::var(name).map_or(usual, |v| v.parse().unwrap())
}

/// Các mức mật độ của game, chạy ở tầng sâu có người đi bộ và người chơi lái dọc tuyến; mỗi mức hai phần năm số seed, vì mức đông tốn gấp nhiều lần.
const DEEP_LEVELS: [&str; 6] = ["vang", "thua", "binh_thuong", "dong", "cao_diem", "un_tac"];

/// Một lượt của tầng sâu: "mạng ô_tô xe_máy người" không có người chơi, hoặc "mạng mức" có người chơi.
fn deep_run(what: &str, seed: u64) {
    let parts: Vec<&str> = what.split_whitespace().collect();
    let n = |text: &str| text.parse::<usize>().unwrap();
    match parts[..] {
        [road, cars, bikes, people] => half_an_hour(road, seed, (n(cars), n(bikes), n(people))),
        [road, level] => drive_among(number("MINUTES", 30) as f64, road, seed, level),
        _ => panic!("cần \"mạng ô_tô xe_máy người\" hoặc \"mạng mức\", đang là {what:?}"),
    }
}

/// Mạng, số ô tô, xe máy, người đi bộ của tầng sâu. Có mật độ ngoài game, để tìm ca hiếm.
const DEEP: [(&str, usize, usize, usize); 17] = [
    (HNHP, 90, 0, 0),
    (HNHP, 200, 0, 0),
    ("thu_nut_giao", 40, 0, 0),
    ("thu_nut_giao", 110, 0, 0),
    ("thu_chi_duong", 45, 0, 0),
    ("thu_chi_duong", 120, 0, 0),
    (HNHP, 90, 130, 0),
    (HNHP, 130, 210, 0),
    ("thu_nut_giao", 30, 45, 0),
    ("thu_nut_giao", 80, 120, 0),
    ("thu_chi_duong", 35, 50, 0),
    ("thu_chi_duong", 90, 130, 0),
    (HNHP, 90, 130, 150),
    (HNHP, 130, 210, 250),
    ("thu_nut_giao", 30, 45, 60),
    ("thu_nut_giao", 80, 120, 120),
    ("thu_chi_duong", 35, 50, 60),
];

/// Dò ca hiếm khi sửa luật chạy; `scripts/test-deep.sh traffic` đặt các biến: `FIRST` seed đầu, `SEEDS` số seed, `THREADS` số luồng, `MIX` là
/// "mạng ô_tô xe_máy người" hoặc "mạng mức" thay cho cả bảng `DEEP`, nhiều mục cách nhau bằng dấu phẩy.
#[test]
#[ignore = "tầng sâu, chạy bằng scripts/test-deep.sh traffic"]
fn deep() {
    let (first, seeds) = (number("FIRST", 100), number("SEEDS", 25));
    let mix = std::env::var("MIX").unwrap_or_default();
    let named = mix.split(',').map(str::trim).filter(|m| !m.is_empty());
    let mut runs: Vec<(String, u64)> = named.map(|m| (m.to_string(), seeds)).collect();
    if runs.is_empty() {
        runs.extend(
            DEEP.map(|(road, cars, bikes, people)| {
                (format!("{road} {cars} {bikes} {people}"), seeds)
            }),
        );
        runs.extend(DEEP_LEVELS.map(|level| (format!("{HNHP} {level}"), seeds * 2 / 5)));
    }
    // Lượt dài nhất trước, để cuối cùng các luồng cùng xong.
    let jobs: Vec<_> = runs
        .iter()
        .rev()
        .flat_map(|(what, seeds)| (first..first + seeds).map(move |seed| (what, seed)))
        .collect();
    let failed = std::sync::Mutex::new(Vec::new());
    let next = std::sync::atomic::AtomicUsize::new(0);
    std::thread::scope(|scope| {
        for _ in 0..number("THREADS", 8) {
            scope.spawn(|| {
                loop {
                    let n = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                    let Some(&(what, seed)) = jobs.get(n) else {
                        break;
                    };
                    if std::panic::catch_unwind(|| deep_run(what, seed)).is_err() {
                        failed.lock().unwrap().push(format!("{what} {seed}"));
                    }
                }
            });
        }
    });
    let failed = failed.into_inner().unwrap();
    println!(
        "[DEEP] {} lượt 30 phút, {} lượt hỏng",
        jobs.len(),
        failed.len()
    );
    for run in &failed {
        println!("[DEEP] HỎNG, chạy lại bằng: scripts/test-deep.sh one {run}");
    }
    assert!(failed.is_empty());
}

/// Một lượt 30 phút: `ONE="mạng ô_tô xe_máy người seed"` hoặc `ONE="mạng mức seed"`, để chạy lại ca mà `deep` báo lỗi.
#[test]
#[ignore = "tầng sâu, chạy bằng scripts/test-deep.sh one <mạng> (<ô tô> <xe máy> <người> | <mức>) <seed>"]
fn one_run() {
    let Ok(what) = std::env::var("ONE") else {
        return;
    };
    let (run, seed) = what.rsplit_once(' ').unwrap();
    deep_run(run, seed.parse().unwrap());
}
