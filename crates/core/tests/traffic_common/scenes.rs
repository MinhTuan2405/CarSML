//! Diễn thử một tình huống: người lái máy vào chỗ xảy ra bằng tốc độ giới hạn, phản ứng chậm 1 giây hoặc không phản ứng.

use super::people::{kinds, shared_ways};
use super::*;
use carsml_core::traffic::map::beside_path;
use carsml_core::traffic::scenario::margin::usable_brake;
use carsml_core::traffic::scenario::{Book, Case};
use carsml_core::traffic::walkers::Doing;
use carsml_core::traffic::walkers::ways::RADIUS;
use carsml_core::vehicle::VehicleSpec;

fn data(path: &str) -> Option<String> {
    let root = env!("CARGO_MANIFEST_DIR");
    std::fs::read_to_string(format!("{root}/../../data/{path}")).ok()
}

/// Bảng tình huống của mạng này, nếu có.
pub fn book(road: &str) -> Option<Arc<Book>> {
    let text = data(&format!("scenarios/{road}.json"))?;
    let book = Book::read(&text, &network(road), &spec());
    Some(Arc::new(book.unwrap_or_else(|e| panic!("{road}: {e}"))))
}

/// Thông số xe người chơi, cho mức phanh mà bộ tình huống dùng để tính.
pub fn sedan() -> VehicleSpec {
    VehicleSpec::from_toml(&data("vehicles/sedan_d.toml").unwrap()).unwrap()
}

/// Người lái đi giữa một làn, giữ tốc độ, và phanh khi có gì chắn trước mặt.
#[derive(Clone)]
pub struct Pilot {
    path: usize,
    pub u: f64,
    pub v: f64,
    pub cruise: f64,
    /// Tăng tốc bao nhiêu khi đường trống, m/s².
    pub pull: f64,
    /// Thấy rồi bao lâu mới đạp phanh, giây; trống là không bao giờ.
    delay: Option<f64>,
    /// Thấy phải phanh từ lúc nào.
    alert: Option<f64>,
    /// Đã phanh gấp nhất bao nhiêu, m/s².
    pub hardest: f64,
}

/// Nửa dài, nửa rộng xe người chơi như game khai.
const HALF: (f64, f64) = (2.48, 0.94);
/// Phải phanh hơn mức này, m/s², mới coi là có chuyện.
const NOTICE: f64 = 1.0;
/// Dừng cách vật phía trước chừng này, m.
const SHORT: f64 = 1.8;

impl Pilot {
    pub fn player(&self, t: &Traffic) -> Player {
        let curve = &t.map.paths[self.path].curve;
        let heading = curve.heading(self.u);
        super::player(curve.point(self.u), heading, self.v)
    }

    /// Vật gần nhất trước mũi xe, dọc theo làn: (khoảng trống, tốc độ của nó, nó đang phanh bao nhiêu). Người vừa ra tới lòng đường ở nửa bên này
    /// là đã phải để ý.
    fn front(&self, t: &Traffic) -> Option<(f64, f64, f64)> {
        let path = &t.map.paths[self.path];
        let me = path.curve.point(self.u);
        let near = |p: Vec3| flat_distance(p, me) < 120.0;
        let cars = t
            .cars()
            .iter()
            .filter(|c| near(t.body(c).at))
            .filter_map(|c| {
                let body = t.body(c);
                let (u, x) = beside_path(path, body.at, 8.0)?;
                let (deep, wide) = body.extents(path.curve.heading(self.u));
                let v = c.v * (body.heading - path.curve.heading(u.max(0.0))).cos();
                let slowing = if c.v > 0.0 { (-c.a).max(0.0) } else { 0.0 };
                // Đang lấn dần về phía mình thì nhìn ra được trước khi nó chắn hẳn.
                let drift = c.v * (body.heading - path.curve.heading(u.max(0.0))).sin();
                let soon = x + 0.8 * drift;
                let nearest = if x * soon <= 0.0 {
                    0.0
                } else {
                    x.abs().min(soon.abs())
                };
                (nearest < HALF.1 + wide + 0.2).then_some((u - deep - HALF.0 - self.u, v, slowing))
            });
        let people = t
            .walkers()
            .iter()
            .filter(|w| (w.is_crossing() || w.doing == Doing::Cross) && near(w.at));
        let people = people.filter_map(|w| {
            let (u, x) = beside_path(path, w.at, 8.0)?;
            (x.abs() < 2.4).then_some((u - RADIUS - HALF.0 - self.u, 0.0, 0.0))
        });
        let ahead = cars.chain(people).filter(|f| f.0 > -1.0);
        ahead.min_by(|a, b| a.0.total_cmp(&b.0))
    }

    /// Đi một nhịp. False là đã hết đường để thử.
    pub fn step(&mut self, t: &Traffic) -> bool {
        let front = self.front(t);
        let mut a = self.pull;
        let mut need: f64 = 0.0;
        if let Some((gap, v, slowing)) = front {
            // Phanh vừa đủ để dừng sau nó, tính cả quãng nó còn chạy khi đang phanh; và giữ khoảng cách như khi bám xe (IDM).
            let room = (gap - SHORT).max(0.1);
            let closing = (self.v - v).max(0.0);
            let still = if slowing > 0.5 {
                v * v / (2.0 * slowing)
            } else {
                f64::INFINITY
            };
            need = (closing * closing / (2.0 * room)).max(self.v * self.v / (2.0 * (room + still)));
            let want = SHORT + 1.0 * self.v + self.v * (self.v - v) / 4.0;
            a = (self.pull * (1.0 - (want.max(0.0) / room).powi(2))).max(-5.0);
            if gap < SHORT && self.v > v {
                need = need.max(4.0);
            }
        }
        if need > NOTICE || a < -NOTICE {
            self.alert.get_or_insert(t.time());
        } else if front.is_none_or(|f| f.0 > 3.0 * self.v + 10.0) {
            self.alert = None;
        }
        let acts = self
            .delay
            .zip(self.alert)
            .is_some_and(|(d, s)| t.time() - s >= d);
        let a = match (acts, self.alert) {
            (true, _) => a
                .min(if need > NOTICE {
                    -1.15 * need
                } else {
                    self.pull
                })
                .max(-9.0),
            (false, None) => self.pull,
            (false, Some(_)) => 0.0,
        };
        let was = self.v;
        self.v = (self.v + a * TICK).clamp(0.0, self.cruise);
        self.hardest = self.hardest.max((was - self.v) / TICK);
        self.u += (was + self.v) / 2.0 * TICK;
        self.u < t.map.paths[self.path].length() - 25.0
    }
}

/// Điều đã xảy ra trong một lượt diễn.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Outcome {
    pub began: Option<f64>,
    pub ended: Option<f64>,
    pub hit: bool,
    pub hardest: f64,
    /// Dấu của chỗ mọi xe và mọi người ở mọi nhịp.
    pub print: u64,
}

/// Người lái máy và dòng xe đã sẵn sàng ở đầu quãng của chỗ `place`.
pub struct Stage {
    pub t: Traffic,
    pub pilot: Pilot,
    pub case: Case,
    tick: usize,
    pub outcome: Outcome,
}

const ROAD: &str = "ha_noi_hai_phong_01";

/// `crowd`: mức mật độ của game, trống là chỉ có vai diễn.
pub fn stage(id: &str, place: usize, seed: u64, crowd: Option<&str>, delay: Option<f64>) -> Stage {
    stage_from(id, place, seed, crowd, delay, false)
}

/// Như `--scenario`: người chơi đứng yên lúc dựng cảnh, rồi đạp ga mạnh.
pub fn stage_at_rest(
    id: &str,
    place: usize,
    seed: u64,
    crowd: Option<&str>,
    delay: Option<f64>,
) -> Stage {
    stage_from(id, place, seed, crowd, delay, true)
}

fn stage_from(
    id: &str,
    place: usize,
    seed: u64,
    crowd: Option<&str>,
    delay: Option<f64>,
    at_rest: bool,
) -> Stage {
    let net = network(ROAD);
    let mut t = Traffic::with_map(net.clone(), shared_map(&net), spec(), seed);
    let book = book(ROAD).unwrap();
    t.open_scenarios(book.clone(), usable_brake(&sedan()));
    t.share_sidewalks(kinds(), shared_ways(ROAD, &t));
    t.clear(seed, 0.0);
    if let Some(level) = crowd {
        t.set_density(density().find(level).unwrap());
        t.set_people(100);
    }
    let [number] = book.find(id)[..] else {
        panic!("{id}: không phải đúng một cách");
    };
    let case = book.cases[number].clone();
    let (path, u, cruise) = t.scenario_start(number, place).unwrap();
    let pilot = Pilot {
        path,
        u,
        v: if at_rest { 0.0 } else { cruise },
        cruise,
        pull: if at_rest { 5.0 } else { 1.5 },
        delay,
        alert: None,
        hardest: 0.0,
    };
    let me = pilot.player(&t);
    assert!(t.rehearse(number, place, me), "{id}: không đặt được vai");
    Stage {
        t,
        pilot,
        case,
        tick: 0,
        outcome: Outcome::default(),
    }
}

impl Stage {
    /// Cùng nhịp với lượt kia, sau khi nạp ảnh chụp của nó.
    pub fn at_the_tick_of(self, other: &Self) -> Self {
        Self {
            tick: other.tick,
            pilot: other.pilot.clone(),
            outcome: other.outcome.clone(),
            ..self
        }
    }

    /// Chạy một nhịp; false là đã hết đường.
    pub fn step(&mut self) -> bool {
        let more = self.pilot.step(&self.t);
        let me = self.pilot.player(&self.t);
        self.tick += 1;
        self.t.step(self.tick as f64 * TICK, Some(me));
        for e in self.t.events() {
            match e {
                Event::Scenario { ended: false, .. } => self.outcome.began = Some(self.t.time()),
                Event::Scenario { ended: true, .. } => self.outcome.ended = Some(self.t.time()),
                Event::Hit { .. } | Event::Struck { .. } => self.outcome.hit = true,
                _ => {}
            }
        }
        self.outcome.hardest = self.pilot.hardest;
        self.outcome.print = self.print();
        more
    }

    fn print(&self) -> u64 {
        let at = |p: Vec3| [p.x.to_bits(), p.z.to_bits()];
        let cars = self.t.cars().iter().flat_map(|c| at(self.t.body(c).at));
        let people = self.t.walkers().iter().flat_map(|w| at(w.at));
        cars.chain(people).fold(self.outcome.print, |h, b| {
            (h ^ b).wrapping_mul(0x0100_0000_01b3).rotate_left(17)
        })
    }

    /// Tới khi tình huống xong, va chạm, hay hết đường.
    pub fn play(mut self, seconds: f64) -> Outcome {
        for _ in 0..(seconds / TICK) as usize {
            if !self.step() || self.outcome.hit || self.outcome.ended.is_some() {
                break;
            }
        }
        self.outcome
    }
}
