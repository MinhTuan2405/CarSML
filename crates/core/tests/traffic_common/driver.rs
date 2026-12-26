//! Người chơi giả lái xe thật sự dọc mạng đường: bám xe trước, dừng đèn đỏ, chờ người qua đường, sang làn khi trống. Đủ để chỗ nhìn, chỗ khuất và ba vùng đổi liên tục trong
//! các bài dài; không dùng luật nào của xe do máy lái, vì người chơi là vật cản đối với chúng.

use carsml_core::road::curve::{direction, flat_distance, wrap};
use carsml_core::signals::Light;
use carsml_core::traffic::map::{Trail, before};
use carsml_core::traffic::walkers::Doing;
use carsml_core::traffic::walkers::ways::RADIUS;
use carsml_core::traffic::{Body, Player, TICK, Traffic, follow};
use carsml_core::vehicle::Vec3;

const HALF: (f64, f64) = (2.48, 0.94);
/// Xe con trong bảng loại xe: dùng bảng tìm đường của nó.
const KIND: &str = "sedan";
/// Vướng một chỗ lâu hơn mức này, giây, thì rời đường và vào lại ở đầu khác, như người chơi về điểm đầu.
const GIVE_UP: f64 = 90.0;

/// Tới nơi là còn cách đầu cụt chừng này, m: đích của các tuyến cũng nằm trước chỗ hết đường, và xe khác chờ ở đó khi người chơi đang nhìn.
const SHORT: f64 = 60.0;

pub struct Driver {
    path: usize,
    u: f64,
    /// Lệch so với tim làn; khác 0 lúc đang sang làn.
    x: f64,
    v: f64,
    exit: usize,
    trail: Trail,
    still: f64,
    /// Còn chừng này giây nữa mới vào đường.
    away: f64,
    turn: usize,
    /// Đã ở trên đường bao lâu từ lần vào gần nhất, giây.
    pub present: f64,
    pub metres: f64,
    /// Số lần tới nơi, và số lần bỏ cuộc vì vướng.
    pub trips: (usize, usize),
}

impl Driver {
    pub fn new() -> Self {
        Self {
            path: 0,
            u: 0.0,
            x: 0.0,
            v: 0.0,
            exit: 0,
            trail: Trail::new(Vec3::ZERO, 0.0, 2.8),
            still: 0.0,
            away: 0.5,
            turn: 0,
            present: 0.0,
            metres: 0.0,
            trips: (0, 0),
        }
    }

    /// Dời đi một nhịp. Không có là đang ở ngoài đường.
    pub fn step(&mut self, t: &Traffic) -> Option<Player> {
        if self.away > 0.0 {
            self.away -= TICK;
            if self.away > 0.0 {
                return None;
            }
            if !self.enter(t) {
                self.away = 0.5;
                return None;
            }
            return Some(self.player());
        }
        self.present += TICK;
        let kind = t.spec.find(KIND).unwrap();
        let v = self.speed(t, kind);
        self.still = if v < 0.1 { self.still + TICK } else { 0.0 };
        let step = (self.v + v) / 2.0 * TICK;
        self.v = v;
        self.u += step;
        self.metres += step;
        self.x -= self.x.signum() * self.x.abs().min(0.12 * step);
        while self.u > t.map.paths[self.path].length() {
            let next = t.map.next(kind, self.exit, self.path);
            let Some(next) = next else {
                self.leave(true);
                return None;
            };
            self.u -= t.map.paths[self.path].length();
            self.path = next;
        }
        if self.still > GIVE_UP {
            if std::env::var_os("WHY").is_some() {
                self.explain(t);
            }
            self.leave(false);
            return None;
        }
        let here = &t.map.paths[self.path];
        if here.exit.is_some() && here.length() - self.u < SHORT {
            self.leave(true);
            return None;
        }
        self.change_lane(t, kind);
        if step > 0.0 {
            let at = t.map.paths[self.path].curve.at(self.u, self.x);
            self.trail.pull(at);
        }
        Some(self.player())
    }

    /// In những gì quanh xe lúc bỏ cuộc, để sửa người lái này.
    fn explain(&self, t: &Traffic) {
        println!(
            "bỏ cuộc ở {:?} u={:.1} x={:.1}, giây {:.0}",
            t.map.paths[self.path].kind,
            self.u,
            self.x,
            t.time()
        );
        for c in t.cars() {
            let away = flat_distance(t.body(c).at, self.trail.at);
            if away < 15.0 {
                println!("  {away:.1} m: {}", super::place(t, c));
            }
        }
    }

    fn leave(&mut self, arrived: bool) {
        self.trips.0 += usize::from(arrived);
        self.trips.1 += usize::from(!arrived);
        self.away = 2.0;
    }

    fn player(&self) -> Player {
        Player {
            body: Body {
                at: self.trail.at,
                heading: self.trail.heading,
                half_length: HALF.0,
                half_width: HALF.1,
            },
            velocity: direction(self.trail.heading) * self.v,
        }
    }

    /// Lần lượt đi từ mọi đầu cụt tới mọi đầu cụt khác.
    fn enter(&mut self, t: &Traffic) -> bool {
        let kind = t.spec.find(KIND).unwrap();
        let gates = &t.map.gates;
        for _ in 0..gates.len() * gates.len() {
            self.turn += 7;
            let (from, to) = (
                self.turn / gates.len() % gates.len(),
                self.turn % gates.len(),
            );
            let Some(&lane) = gates[from].lanes.last() else {
                continue;
            };
            if from == to || !gates[to].leaves || !t.map.whole(kind, to, lane).is_finite() {
                continue;
            }
            let curve = &t.map.paths[lane].curve;
            let u = HALF.0 + 1.0;
            let clear = t
                .cars()
                .iter()
                .all(|c| flat_distance(t.body(c).at, curve.point(u)) > 12.0 + 2.5 * c.v);
            if !clear {
                return false;
            }
            (self.path, self.u, self.x, self.v) = (lane, u, 0.0, 0.0);
            (self.exit, self.still, self.present) = (to, 0.0, 0.0);
            self.trail = Trail::new(curve.point(u), curve.heading(u), 2.8);
            return true;
        }
        false
    }

    fn speed(&self, t: &Traffic, kind: usize) -> f64 {
        let map = &t.map;
        let (mut path, mut base) = (self.path, -self.u);
        let mut want = map.paths[path].speed_at(self.u);
        let reach = 20.0 + self.v * self.v / 3.0 + self.v;
        let mut room = f64::INFINITY;
        // Dừng sau xe đang chạy cùng chiều thì được tính cả quãng nó còn đi.
        let mut most = f64::INFINITY;
        let near: Vec<(Body, f64)> = t
            .cars()
            .iter()
            .filter(|c| flat_distance(t.body(c).at, self.trail.at) < reach + 40.0)
            .map(|c| (t.body(c), c.v))
            .collect();
        let crossing: Vec<(Vec3, Vec3)> = t
            .walkers()
            .iter()
            .filter(|w| w.is_crossing() || (w.is_stray() && w.doing == Doing::Cross))
            .filter(|w| flat_distance(w.at, self.trail.at) < reach + 10.0)
            .map(|w| (w.at, direction(w.heading) * w.v))
            .collect();
        // Thân xe đi theo đường nhưng quay chậm hơn nó: tính theo tim đường thì sượt đuôi xe đang đứng ở chỗ rẽ.
        let mut trail = self.trail;
        let mut d = 1.0_f64;
        while d < reach {
            while d - base > map.paths[path].length() {
                base += map.paths[path].length();
                let Some(next) = map.next(kind, self.exit, path) else {
                    // Hết làn mà chưa sang được làn bên thì dừng ở cuối làn; ở đầu cụt thì cứ đi ra.
                    if map.paths[path].exit.is_none() {
                        room = room.min(base - HALF.0 - 2.0);
                    }
                    return self.limited(want, room, most);
                };
                path = next;
                want = want.min(before(map.paths[path].speed_at(0.0), d));
            }
            let p = &map.paths[path];
            let u = d - base;
            if let Some((j, line)) = p.stop
                && base + line > HALF.0 + 0.2
                && let Some(link) = map.next(kind, self.exit, path)
            {
                let junction = &map.junctions[j];
                let light = junction.light(&t.net, map, link, t.time()).0;
                let braking = self.v * self.v / 6.0;
                let stop = base + line - HALF.0 - 0.5;
                // Tính tới chính vạch: dừng lố điểm định dừng vài phân thì vẫn là đang dừng, không phải là "không kịp nữa" rồi vượt đèn.
                let before = stop + 0.5 > braking;
                if junction.plan.is_some() && light != Light::Green && before {
                    room = room.min(stop);
                }
            }
            let x = (self.x.abs() - 0.12 * d).max(0.0) * self.x.signum();
            trail.pull(p.curve.at(u, x));
            let mine = Body {
                at: trail.at,
                heading: trail.heading,
                half_length: HALF.0,
                half_width: HALF.1 + 0.35,
            };
            // Người qua đường: chỗ họ đang đứng, và chỗ họ tới khi mình tới đó.
            let soon = (d / self.v.max(3.0)).min(4.0);
            let clear = |at: Vec3| mine.distance(at) > RADIUS + 0.5;
            if crossing
                .iter()
                .any(|(at, v)| !clear(*at) || !clear(*at + *v * soon))
            {
                room = room.min(d - HALF.0 - 1.5);
            }
            for (body, v) in &near {
                // Đang rẽ thì xe chạy thẳng ngay bên cạnh cũng là xe cắt ngang.
                let turning = matches!(p.kind, carsml_core::traffic::map::PathKind::Link(_));
                let same = if turning { 0.12 } else { 0.6 };
                let same_way = wrap(body.heading - mine.heading).abs() < same;
                // Xe cắt ngang: tính cả chỗ nó sẽ tới khi mình tới đó.
                let ahead = if same_way {
                    0.0
                } else {
                    v * (d / self.v.max(3.0)).min(2.5)
                };
                let there = Body {
                    at: body.at + direction(body.heading) * ahead,
                    ..*body
                };
                if mine.overlaps(body) || mine.overlaps(&there) {
                    if same_way {
                        most = most.min(follow::safe(&style(), d - 2.0, *v, TICK));
                    } else {
                        room = room.min(d - 3.0);
                    }
                }
            }
            d += 1.0;
        }
        self.limited(want, room, most)
    }

    fn limited(&self, want: f64, room: f64, most: f64) -> f64 {
        let soft = follow::stop_within(self.v, room, 2.5, TICK);
        let v = (self.v + 1.8 * TICK).min(0.95 * want).min(soft).min(most);
        let v = v.max(self.v - 7.0 * TICK).max(0.0);
        if v < 0.1 && v <= self.v { 0.0 } else { v }
    }

    fn change_lane(&mut self, t: &Traffic, kind: usize) {
        if self.x != 0.0 || self.v < 1.0 {
            return;
        }
        let (side, count, _) = t.map.wanted_side(kind, self.exit, self.path);
        if count == 0 || side == 0 {
            return;
        }
        let here = &t.map.paths[self.path];
        let Some(beside) = here.beside[usize::from(side > 0)] else {
            return;
        };
        if self.u < beside.from || self.u > beside.to - 5.0 {
            return;
        }
        let other = &t.map.paths[beside.path];
        let u = other.at_station(here.station(self.u));
        let (at, heading) = (other.curve.point(u), other.curve.heading(u));
        let clear = t.cars().iter().all(|c| {
            let to = t.body(c).at - at;
            let along = to.dot(direction(heading));
            let aside = to.dot(carsml_core::road::curve::right_of(heading));
            let behind = 12.0 + (c.v - self.v).max(0.0) * 4.0 + c.v;
            aside.abs() > 2.6 || along > 14.0 + (self.v - c.v).max(0.0) * 3.0 || along < -behind
        });
        if !clear {
            return;
        }
        let x = (self.trail.at - at).dot(carsml_core::road::curve::right_of(heading));
        (self.path, self.u, self.x) = (beside.path, u, x);
    }
}

fn style() -> follow::Style {
    follow::Style {
        accel: 1.8,
        brake: 2.5,
        hard_brake: 6.0,
        headway: 1.4,
        gap: 3.0,
    }
}
