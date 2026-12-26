//! Bộ kiểm giao thông: nhìn từng nhịp từ bên ngoài, không dựa vào điều mà các xe tự nói về mình (trừ gốc của việc đứng chờ).
#![allow(dead_code)]

pub mod driver;
pub mod people;
pub mod scenes;

use carsml_core::road::Network;
use carsml_core::road::curve::{direction, flat_distance, wrap};
use carsml_core::road::data::Class;
use carsml_core::signals::Light;
use carsml_core::traffic::map::{Map, PathKind};
use carsml_core::traffic::{Body, Car, Density, Event, Player, Spec, TICK, Traffic, Why};
use carsml_core::vehicle::Vec3;
use std::collections::BTreeMap;
use std::sync::Arc;

/// "Kẹt vĩnh viễn" (Xong khi của v0.4 và V04-01) nghĩa là: một xe không dời khỏi chỗ quá nửa mét trong suốt chừng này giây, vì bất kỳ lý do
/// gì. Hơn ba chu kỳ của nút có đèn dài nhất (`stuck_is_longer_than_three_light_cycles`), nên đứng chờ đèn, chờ lượt, kể cả lỡ một hai lượt đều chưa
/// phải kẹt. Không đòi thêm "nút không có xe nào qua": một làn đứng mãi trong khi các hướng khác vẫn đi cũng là kẹt (lỗi seed 9113).
pub const STUCK: f64 = 240.0;
/// Không xe nào ở trên mạng lâu hơn mức này, giây `[ước]`: xe nhích từng chút mãi không tới nơi cũng là kẹt. Ở hai mức đông nhất của game
/// (`Audit::jammed`) thì đếm riêng cho từng làn: qua nhiều hàng chờ dài mới tới nơi là đúng ý mức ấy, còn một hàng dài hết phố ngang, chừng 25 xe, mà
/// mỗi chu kỳ đèn (56 giây) đi được một xe thì cũng phải hết trong chừng này.
const LONGEST_TRIP: f64 = 1500.0;

pub fn spec() -> Spec {
    let path = format!(
        "{}/../../data/traffic/vehicles.toml",
        env!("CARGO_MANIFEST_DIR")
    );
    Spec::from_toml(&std::fs::read_to_string(path).unwrap()).unwrap()
}

pub fn density() -> Density {
    let path = format!(
        "{}/../../data/traffic/density.toml",
        env!("CARGO_MANIFEST_DIR")
    );
    Density::from_toml(&std::fs::read_to_string(path).unwrap(), &spec()).unwrap()
}

pub fn network(id: &str) -> Arc<Network> {
    let path = format!("{}/../../data/roads/{id}.json", env!("CARGO_MANIFEST_DIR"));
    parse(&std::fs::read_to_string(path).unwrap())
}

pub fn parse(text: &str) -> Arc<Network> {
    Arc::new(
        Network::from_json(text).unwrap_or_else(|p| {
            panic!("{}", p.iter().map(|p| format!("{p}\n")).collect::<String>())
        }),
    )
}

struct Seen {
    at: Vec3,
    heading: f64,
    v: f64,
    path: usize,
    front: f64,
    since: f64,
    /// Chỗ và lúc bắt đầu đứng yên.
    rest: (Vec3, f64),
    /// Vừa qua vạch lúc này, chưa vào đường rẽ.
    crossed_line: Option<f64>,
    /// Xi nhan đang bật bên nào, và từ lúc nào.
    signal: (i32, f64),
}

/// Xi nhan phải bật trước khi bắt đầu sang làn ít nhất chừng này giây: ô tô, xe máy `[ước]`, đúng bằng luật chạy đã chốt (DECISIONS.md, V04-02).
pub const SIGNAL_FIRST: [f64; 2] = [3.0, 1.5];

impl Default for Audit {
    fn default() -> Self {
        Self {
            seen: BTreeMap::new(),
            problems: Vec::new(),
            count: 0,
            slow: Vec::new(),
            longest_wait: (0.0, String::new()),
            hardest_brake: 0.0,
            hard: Vec::new(),
            most_cars: 0,
            lane_changes: 0,
            most_waiting: 0,
            blind_spots: 0,
            scenarios: Vec::new(),
            touched: Vec::new(),
            beside: Default::default(),
            tightest: f64::INFINITY,
            signal_lead: [(0, f64::INFINITY); 2],
            along_edge: 0,
            outer: (0, 0),
            queued: (0, 0),
            jammed: false,
        }
    }
}

pub struct Audit {
    seen: BTreeMap<u32, Seen>,
    /// Tối đa vài chục lỗi đầu, đủ để tìm nguyên nhân.
    pub problems: Vec<String>,
    pub count: usize,
    /// Xe đứng quá 60 giây mà không phải vì đèn đỏ (sự kiện `Event::Stuck` của lõi). Đáng xem khi sửa luật chạy, nhưng chưa phải kẹt vĩnh viễn nên
    /// không tính là lỗi.
    pub slow: Vec<String>,
    /// Mọi xe từng đứng lâu nhất bao lâu, và vì sao.
    pub longest_wait: (f64, String),
    pub hardest_brake: f64,
    /// Các lần phanh gấp đầu tiên.
    pub hard: Vec<String>,
    pub most_cars: usize,
    pub lane_changes: usize,
    pub most_waiting: usize,
    pub blind_spots: usize,
    /// Tình huống đã bắt đầu: lúc nào, cách nào trong `Book::cases`.
    pub scenarios: Vec<(f64, usize)>,
    /// Những người đi bộ mà xe người chơi đã chạm.
    pub touched: Vec<u32>,
    /// Số xe máy từng đi ngang hông một ô tô cùng chiều, cách dưới 1 m.
    pub beside: std::collections::BTreeSet<u32>,
    /// Khe hở hẹp nhất từng có giữa hai thân xe mà có ít nhất một xe máy, m, dò theo các mức của `ROOMS`.
    pub tightest: f64,
    /// Số lần sang làn và lần báo trước ngắn nhất, giây: ô tô, xe máy.
    pub signal_lead: [(usize, f64); 2],
    /// Số lần xe máy đổi làn chỉ vì làn mở ra hay hết: đi theo mép, không cắt vạch, không xi nhan.
    pub along_edge: usize,
    /// Số nhịp xe máy đi thẳng ở đường nhiều làn, còn xa vạch: tất cả, và ở làn ngoài cùng.
    pub outer: (usize, usize),
    /// Số lượt xe máy đứng chờ trên đường nhiều làn, tính theo nhịp: tất cả, và đứng nối đuôi ngay sau một ô tô.
    pub queued: (usize, usize),
    /// Đang kiểm mức Giờ cao điểm hay Ùn tắc: `LONGEST_TRIP` tính cho từng làn, không cho cả chuyến.
    pub jammed: bool,
}

/// Các mức khe hở để dò `Audit::tightest`.
const ROOMS: [f64; 4] = [0.0, 0.05, 0.1, 0.2];

impl Audit {
    /// Bộ kiểm cho một mức mật độ của game.
    pub fn at_level(level: &str) -> Self {
        Self {
            jammed: matches!(level, "cao_diem" | "un_tac"),
            ..Self::default()
        }
    }

    pub fn blame(&mut self, what: String) {
        self.count += 1;
        if self.problems.len() < 30 {
            self.problems.push(what);
        }
    }

    /// Gọi sau mỗi nhịp.
    pub fn look(&mut self, t: &mut Traffic) {
        let time = t.time() + TICK;
        for event in t.events() {
            match event {
                Event::Stuck { id, why, seconds } => {
                    let place = t.car(id).map(|c| place(t, c)).unwrap_or_default();
                    self.slow.push(format!(
                        "{time:.1}s: xe {id} đứng {seconds:.0} s vì {why:?}, {place}"
                    ));
                }
                Event::Hit { id, .. } => self.blame(format!("{time:.1}s: xe {id} chạm người chơi")),
                Event::BlindSpot { .. } => self.blind_spots += 1,
                Event::Struck { walker, .. } => self.touched.push(walker),
                Event::Scenario { case, ended, .. } => {
                    if !ended {
                        self.scenarios.push((time, case));
                    }
                }
            }
        }
        self.overlaps(t, time);
        let mut waiting = 0;
        let mut now = BTreeMap::new();
        for car in t.cars() {
            waiting += usize::from(car.v < 0.1);
            let seen = self.follow(t, car, time);
            self.habits(t, car);
            now.insert(car.id, seen);
        }
        self.seen = now;
        self.most_cars = self.most_cars.max(t.cars().len());
        self.most_waiting = self.most_waiting.max(waiting);
    }

    /// Xe máy có đi sát lề, và có luồn lên khi đường đông không.
    fn habits(&mut self, t: &Traffic, car: &Car) {
        let path = &t.map.paths[car.path];
        if car.ride.is_none() || (path.near[0].is_none() && path.near[1].is_none()) {
            return;
        }
        let Some((_, line)) = path.stop else { return };
        let straight = t
            .map
            .next(car.kind, car.exit, car.path)
            .is_some_and(|l| t.map.paths[l].bearing.abs() < 0.6);
        if straight && line - car.u > 80.0 {
            self.outer.0 += 1;
            self.outer.1 += usize::from(path.near[1].is_none());
        }
        if car.v < 0.1 {
            self.queued.0 += 1;
            let behind = |id: u32| t.car(id).is_some_and(|c| c.ride.is_none());
            self.queued.1 += usize::from(matches!(car.why, Why::Behind(id) if behind(id)));
        }
    }

    fn overlaps(&mut self, t: &Traffic, time: f64) {
        let mut bodies: Vec<(u32, Body)> = t.cars().iter().map(|c| (c.id, t.body(c))).collect();
        bodies.sort_by(|a, b| a.1.at.x.total_cmp(&b.1.at.x));
        let bike = |id: u32| t.car(id).unwrap().ride.is_some();
        for (i, (id, body)) in bodies.iter().enumerate() {
            for (other, there) in &bodies[i + 1..] {
                if there.at.x - body.at.x > 12.0 {
                    break;
                }
                let bikes = [bike(*id), bike(*other)];
                if bikes != [false, false] && flat_distance(body.at, there.at) < 8.0 {
                    for room in ROOMS {
                        if room < self.tightest && body.grown(room).overlaps(there) {
                            self.tightest = room;
                        }
                    }
                    let same_way = wrap(body.heading - there.heading).abs() < 0.3;
                    let to = there.at - body.at;
                    let along = to.dot(direction(body.heading)).abs();
                    if bikes[0] != bikes[1]
                        && same_way
                        && along < 1.5
                        && body.grown(1.0).overlaps(there)
                    {
                        self.beside.insert(if bikes[0] { *id } else { *other });
                    }
                }
                if body.overlaps(there) {
                    let at = |id: u32| place(t, t.car(id).unwrap());
                    self.blame(format!(
                        "{time:.2}s: xe {id} ({}) chồng lên xe {other} ({})",
                        at(*id),
                        at(*other)
                    ));
                }
            }
        }
    }

    fn follow(&mut self, t: &Traffic, car: &Car, time: f64) -> Seen {
        let map = &t.map;
        let path = &map.paths[car.path];
        let front = car.u + t.spec.vehicles[car.kind].length / 2.0;
        let at = t.body(car).at;
        let heading = t.body(car).heading;
        self.hardest_brake = self.hardest_brake.max(-car.a);
        if car.ride.is_some() && path.class != Class::Street {
            self.blame(format!(
                "{time:.1}s: xe máy {} ở đường cấm, {}",
                car.id,
                place(t, car)
            ));
        }
        let Some(old) = self.seen.remove(&car.id) else {
            return Seen {
                at,
                heading,
                v: car.v,
                path: car.path,
                front,
                since: time,
                rest: (at, time),
                crossed_line: None,
                signal: (car.signal, time),
            };
        };
        let signal = if car.signal == old.signal.0 {
            old.signal
        } else {
            (car.signal, time)
        };
        let moved = flat_distance(at, old.at);
        if car.a < -4.5 && old.v > 2.0 && time > 1.0 && self.hard.len() < 40 {
            self.hard.push(format!(
                "{time:.2}s: xe {} a={:.1}, {}",
                car.id,
                car.a,
                place(t, car)
            ));
        }
        // Sang làn thì đi chéo, và trong cua hẹp tâm xe đi nhanh hơn tim đường một chút.
        if moved > old.v.max(car.v) * TICK * 1.25 + 0.01 {
            self.blame(format!(
                "{time:.2}s: xe {} nhảy {moved:.2} m trong một nhịp ở {:.1} m/s, {}",
                car.id,
                car.v,
                place(t, car)
            ));
        }
        let turned = wrap(heading - old.heading).abs();
        if turned > 0.3 * moved + 0.002 {
            self.blame(format!(
                "{time:.2}s: xe {} xoay {:.1} độ khi đi {moved:.2} m, {}",
                car.id,
                turned.to_degrees(),
                place(t, car)
            ));
        }
        let mut crossed_line = old.crossed_line;
        if let Some((_, line)) = path.stop
            && old.path == car.path
            && old.front <= line
            && front > line
        {
            crossed_line = Some(t.time());
        }
        if let (PathKind::Link(link), Some(when)) = (path.kind, crossed_line) {
            crossed_line = None;
            let link = &t.net.links[link];
            if let Some(plan) = &t.net.nodes[link.node].signals {
                let light = plan.state((link.from.segment, link.turn), when).light;
                if light == Light::Red {
                    self.blame(format!(
                        "{when:.2}s: xe {} vượt đèn đỏ ở \"{}\"",
                        car.id, t.net.nodes[link.node].id
                    ));
                }
            }
        }
        if let (PathKind::Lane(a), PathKind::Lane(b)) = (map.paths[old.path].kind, path.kind)
            && a.segment == b.segment
            && a != b
        {
            self.lane_changes += 1;
            // Ô tô: nhịp này là lúc bắt đầu dịch ngang. Xe máy: nhịp này là lúc tâm xe qua vạch, sau khi đã dịch một quãng.
            let bike = usize::from(car.ride.is_some());
            let side = if b.lane.abs() > a.lane.abs() { 1 } else { -1 };
            let lead = if signal.0 == side {
                time - signal.1
            } else {
                0.0
            };
            // Làn đang đi hết thì xe máy chỉ đổi cách tính, bánh không qua vạch nào.
            // Làn vừa mở thêm ở bên phải cũng vậy: xe đi theo mép đường đang rộng ra.
            let opened = car.u < 15.0 && old.front - front > 5.0;
            let edge = map.paths[old.path].is_dead_end() || opened;
            if bike == 1 && edge {
                self.along_edge += 1;
            } else if !car.is_acting() {
                // Vai diễn của tình huống tạt đầu không báo đủ sớm là có chủ ý; mọi xe khác vẫn phải báo.

                let least = &mut self.signal_lead[bike];
                *least = (least.0 + 1, least.1.min(lead));
                if lead < SIGNAL_FIRST[bike] - 1e-6 {
                    self.blame(format!(
                        "{time:.2}s: xe {} sang làn mà xi nhan mới bật {lead:.2} s, {}",
                        car.id,
                        place(t, car)
                    ));
                }
            }
        }
        let limit = path
            .speed_at(car.u)
            .max(path.speed_at((car.u - 40.0).max(0.0)));
        let limit = if matches!(path.kind, PathKind::Lane(_)) {
            limit
        } else {
            100.0
        };
        if car.v > limit * 1.02 + 0.3 && car.a > -0.3 {
            self.blame(format!(
                "{time:.1}s: xe {} chạy {:.1} m/s ở chỗ chỉ nên {limit:.1}, {}",
                car.id,
                car.v,
                place(t, car)
            ));
        }
        // Đứng chờ ở cuối mạng cho tới khi người chơi thôi nhìn: người chơi đỗ bao lâu thì nó đứng bấy lâu, không phải kẹt.
        let rest = if flat_distance(at, old.rest.0) > 0.5 || t.root(car) == Why::Seen {
            (at, time)
        } else {
            old.rest
        };
        let still = time - rest.1;
        if still > self.longest_wait.0 {
            self.longest_wait = (still, format!("{:?}, {}", t.root(car), place(t, car)));
        }
        if still > STUCK && still - TICK <= STUCK {
            self.blame(format!(
                "{time:.1}s: xe {} kẹt một chỗ {still:.0} s, {}",
                car.id,
                place(t, car)
            ));
        }
        let since = if self.jammed && car.path != old.path {
            time
        } else {
            old.since
        };
        if time - since > LONGEST_TRIP && time - TICK - since <= LONGEST_TRIP {
            self.blame(format!(
                "{time:.1}s: xe {} đi mãi không tới, {}",
                car.id,
                place(t, car)
            ));
        }
        Seen {
            at,
            heading,
            v: car.v,
            path: car.path,
            front,
            since,
            rest,
            crossed_line,
            signal,
        }
    }

    pub fn finish(self) {
        if self.count > 0 {
            panic!(
                "{} lỗi, các lỗi đầu:\n{}",
                self.count,
                self.problems.join("\n")
            );
        }
    }
}

pub fn place(t: &Traffic, car: &Car) -> String {
    let path = &t.map.paths[car.path];
    let name = match path.kind {
        PathKind::Lane(l) => format!("{} làn {}", t.net.segments[l.segment].id, l.lane),
        PathKind::Link(l) => {
            let l = &t.net.links[l];
            let id = |s: usize| &t.net.segments[s].id;
            format!(
                "{} -> {} {:?}",
                id(l.from.segment),
                id(l.to.segment),
                l.turn
            )
        }
    };
    let kind = &t.spec.vehicles[car.kind].model;
    format!(
        "{kind} ở {name} u={:.1}/{:.0} v={:.1} {:?}",
        car.u,
        path.length(),
        car.v,
        car.why
    ) + &car
        .ride
        .map_or(String::new(), |r| format!(" x={:.2}>{:.2}", r.x, r.target))
}

/// Người chơi đứng hay chạy thẳng ở một chỗ trên mặt bằng.
pub fn player(at: Vec3, heading: f64, v: f64) -> Player {
    Player {
        body: Body {
            at,
            heading,
            half_length: 2.48,
            half_width: 0.94,
        },
        velocity: carsml_core::road::curve::direction(heading) * v,
    }
}

/// Người chơi trên làn (mã đoạn, làn, lý trình), lệch `x` khỏi tim làn, chạy dọc làn.
pub fn player_on(net: &Network, at: (&str, i32, f64), x: f64, v: f64) -> Player {
    let seg = &net.segments[net.segment_index(at.0).unwrap()];
    let way = f64::from(at.1.signum());
    let center = seg.curve.at(at.2, seg.lane_center(at.2, at.1) + x * way);
    let turn = if at.1 < 0 { std::f64::consts::PI } else { 0.0 };
    player(center, seg.curve.heading(at.2) + turn, v)
}

pub fn run(t: &mut Traffic, seconds: f64, audit: &mut Audit) {
    let start = t.time();
    for i in 1..=(seconds / TICK).round() as usize {
        t.step(start + i as f64 * TICK, None);
        audit.look(t);
    }
}

pub fn stuck_reasons(events: &[Event]) -> Vec<Why> {
    events
        .iter()
        .filter_map(|e| match e {
            Event::Stuck { why, .. } => Some(*why),
            _ => None,
        })
        .collect()
}

pub fn shared_map(net: &Arc<Network>) -> Arc<Map> {
    Arc::new(Map::new(net, &spec()))
}
