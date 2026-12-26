//! Giữ mật độ theo từng khu, và chỉ cho xe hiện ra, biến mất ở chỗ người chơi không thấy (`sight.rs`).
//!
//! - Xe vào ở đầu cụt, hoặc ở giữa một làn đang khuất, thẳng vào tốc độ của dòng xe. Chỗ đang thấy, hay sắp thấy trong `SOON` giây, thì không.
//! - Đầu cụt mà người chơi đang nhìn: xe chọn đích khác khi còn chọn được; xe đã tới sát thì đứng chờ ở cuối đường tới lúc khuất.
//! - Đổi mức: số muốn giữ đổi ngay, xe thêm bớt dần. Thừa thì bỏ xe ở chỗ khuất, không bao giờ bỏ xe đang nhìn thấy.

use super::body::Body;
use super::density::{Level, Region, lane_km};
use super::follow;
use super::map::{Map, PathId, PathKind};
use super::sight::Hidden;
use super::sim::{TICK, Traffic, Who};
use super::spec::Spec;
use crate::road::Network;
use crate::road::curve::{flat_distance, heading_of, wrap};
use serde::{Deserialize, Serialize};

/// Chỗ khuất phải còn khuất từ giờ tới chừng này giây nữa, nếu người chơi cứ chạy như đang chạy `[ước]`: đủ để xe vừa hiện ra đã hòa vào dòng xe.
const SOON: f64 = 4.0;
/// Không thả xe gần người chơi hơn mức này, m, dù có nhà che.
pub(super) const AWAY_FROM_PLAYER: f64 = 90.0;
/// Bỏ bớt một xe thừa mỗi chừng này giây.
const DROP_PERIOD: f64 = 0.2;
/// Khu thừa quá tỉ lệ này, và quá chừng này xe, thì bớt đi để khu khác được thêm, dù tổng số vẫn đúng.
const UNEVEN: (f64, f64) = (0.3, 3.0);
/// Mỗi lần thả xe thì thử nhiều nhất chừng này chỗ.
const TRIES: usize = 6;
/// Xe hiện ra giữa đường còn cách vạch dừng ít nhất chừng này, m, ngoài quãng phanh.
const BEFORE_LINE: f64 = 15.0;
/// Tới gần cuối đường chừng này, m, thì bắt đầu xem người chơi có đang nhìn đầu cụt không.
const NEAR_END: f64 = 70.0;
/// Đầu cụt đang bị nhìn mà còn cách dưới chừng này giây chạy thoáng thì mới tránh `[ước]`: khoảng hai ngã tư. Xa hơn thì lúc xe tới nơi người chơi thường
/// đã đi khỏi. Tránh cả những chỗ xa thì mọi xe trong phố dồn về vài đầu cụt khuất còn lại, qua một đường vòng nhỏ, và đi mãi không ra.
const CHANGE_OF_EXIT: f64 = 40.0;
/// Xe chờ ở cuối đường đứng cách chỗ rời mạng chừng này, m.
const SHORT_OF_END: f64 = 0.6;

/// Số xe muốn giữ ở từng khu: ô tô, xe máy.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub(super) struct Wanted {
    pub each: [[f64; Region::COUNT]; 2],
}

pub(super) struct Flow {
    pub wanted: Option<Wanted>,
    /// Tỉ lệ từng loại xe, theo `Spec::vehicles`.
    pub shares: Vec<f64>,
    /// Khu của từng đường; đường rẽ tính theo làn dẫn vào nó.
    region: Vec<Region>,
    /// Các làn của từng khu mà xe được thả vào giữa đường.
    lanes: Vec<Vec<PathId>>,
    /// Đầu cụt này đang bị nhìn.
    pub watched: Vec<bool>,
    pub next_drop: f64,
}

/// Một lần xe hiện ra hoặc biến mất.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Passage {
    pub time: f64,
    pub id: u32,
    pub kind: usize,
    pub entered: bool,
    pub body: Body,
    /// Ở đầu cụt, hay ở giữa đường.
    pub gate: bool,
    /// Vì sao người chơi không thấy; bỏ trống là có thể đã thấy.
    pub hidden: Option<Hidden>,
    /// Cách người chơi bao xa, m, và lệch bao nhiêu rad so với hướng xe người chơi. Không có người chơi thì bỏ trống.
    pub from_player: Option<(f64, f64)>,
}

impl Flow {
    pub fn new(net: &Network, map: &Map, spec: &Spec) -> Self {
        let region: Vec<Region> = (0..map.paths.len())
            .map(|p| {
                let mut p = p;
                loop {
                    match map.paths[p].kind {
                        PathKind::Lane(id) => {
                            let seg = &net.segments[id.segment];
                            break Region::of(seg.class, seg.zone);
                        }
                        PathKind::Link(_) => p = map.paths[p].previous[0],
                    }
                }
            })
            .collect();
        let mut lanes = vec![Vec::new(); Region::COUNT];
        for (p, path) in map.paths.iter().enumerate() {
            if matches!(path.kind, PathKind::Lane(_)) {
                lanes[region[p] as usize].push(p);
            }
        }
        Self {
            wanted: None,
            shares: spec.vehicles.iter().map(|v| v.share).collect(),
            region,
            lanes,
            watched: vec![false; map.gates.len()],
            next_drop: 0.0,
        }
    }
}

impl Traffic {
    /// Đổi mức mật độ. Xe thêm bớt dần ở chỗ khuất; muốn đủ xe ngay thì gọi `populate` sau đó.
    pub fn set_density(&mut self, level: &Level) {
        let each = self.each_at(level);
        self.target = each[0].iter().sum::<f64>().round() as usize;
        self.bike_target = each[1].iter().sum::<f64>().round() as usize;
        self.flow.wanted = Some(Wanted { each });
        let share = |v: &super::VehicleKind| level.shares.get(&v.model).copied().unwrap_or(0.0);
        self.flow.shares = self.spec.vehicles.iter().map(share).collect();
    }

    /// Số ô tô, số xe máy của từng khu ở mức này.
    fn each_at(&self, level: &Level) -> [[f64; Region::COUNT]; 2] {
        let km = lane_km(&self.net);
        let of = |per_km: [f64; Region::COUNT]| std::array::from_fn(|r| per_km[r] * km[r]);
        [of(level.cars.each()), of(level.bikes.each())]
    }

    /// Cả ô tô và xe máy mà mức này giữ trên mạng.
    pub fn wanted_at(&self, level: &Level) -> usize {
        let each = self.each_at(level);
        each.iter()
            .map(|e| e.iter().sum::<f64>().round() as usize)
            .sum()
    }

    /// Số ô tô và số xe máy đang muốn giữ.
    pub fn wanted(&self) -> (usize, usize) {
        (self.target, self.bike_target)
    }

    /// Bắt đầu ghi nhật ký xe hiện ra và biến mất; lấy ra bằng `passages`.
    pub fn log_passages(&mut self) {
        self.passages.get_or_insert_default();
    }

    /// Nhật ký từ lần hỏi trước.
    pub fn passages(&mut self) -> Vec<Passage> {
        self.passages.as_mut().map_or(Vec::new(), std::mem::take)
    }

    fn note(&mut self, i: usize, entered: bool, gate: bool) {
        if self.passages.is_none() {
            return;
        }
        let car = &self.cars[i];
        let body = self.body(car);
        let from_player = self.player.map(|p| {
            let to = body.at - p.body.at;
            let angle = wrap(heading_of(to) - p.body.heading);
            (flat_distance(body.at, p.body.at), angle)
        });
        let passage = Passage {
            time: self.time,
            id: car.id,
            kind: car.kind,
            entered,
            body,
            gate,
            hidden: self.hidden(&body, car.ride.is_some(), 0.0),
            from_player,
        };
        if let Some(log) = &mut self.passages {
            log.push(passage);
        }
    }

    pub(super) fn note_entry(&mut self, i: usize, gate: bool) {
        self.entered += 1;
        self.note(i, true, gate);
    }

    /// Chỗ này được thả xe hay bỏ xe: khuất từ giờ tới `SOON` giây nữa, và không ở sát người chơi.
    pub(super) fn out_of_sight(&self, body: &Body, bike: bool) -> bool {
        let near = |p: &super::Player| flat_distance(p.body.at, body.at) < AWAY_FROM_PLAYER;
        !self.player.as_ref().is_some_and(near) && self.hidden(body, bike, SOON).is_some()
    }

    fn body_on(&self, kind: usize, path: PathId, u: f64) -> Body {
        let (curve, k) = (&self.map.paths[path].curve, &self.spec.vehicles[kind]);
        Body {
            at: curve.point(u),
            heading: curve.heading(u),
            half_length: k.length / 2.0,
            half_width: k.width / 2.0,
        }
    }

    pub(super) fn may_enter(&self, kind: usize, path: PathId, u: f64) -> bool {
        let bike = self.spec.vehicles[kind].bike.is_some();
        self.out_of_sight(&self.body_on(kind, path, u), bike)
    }

    /// Mỗi nửa giây xem lại người chơi đang thấy những đầu cụt nào.
    pub(super) fn watch_gates(&mut self) {
        if !self.tick.is_multiple_of(10) {
            return;
        }
        let map = self.map.clone();
        for (g, gate) in map.gates.iter().enumerate() {
            // Thân xe buýt đứng ngang đầu đường.
            let body = Body {
                at: self.net.nodes[gate.node].at,
                heading: 0.0,
                half_length: 6.0,
                half_width: 6.0,
            };
            self.flow.watched[g] = self.hidden(&body, false, SOON).is_none();
        }
        if !self.flow.watched.iter().any(|w| *w) {
            return;
        }
        for i in 0..self.cars.len() {
            let car = &self.cars[i];
            let path = &map.paths[car.path];
            let free = car.grant.is_none() && car.change.is_none() && path.exit.is_none();
            // Còn đủ đường để chậm lại và báo rẽ theo hướng mới.
            let end = path.stop.map_or(path.length(), |s| s.1);
            let settled = end - car.u > super::map::preview(car.v) + 40.0;
            let seen = self.avoided(car.exit, map.after(car.kind, car.exit, car.path));
            if free && settled && seen {
                self.choose_hidden_exit(i);
            }
        }
    }

    /// Có nên tránh đầu cụt này không, khi còn `time` giây nữa mới tới.
    pub(super) fn avoided(&self, exit: usize, time: f64) -> bool {
        self.flow.watched[exit] && time < CHANGE_OF_EXIT
    }

    /// Người chơi còn nhìn thấy đầu cụt mà xe `i` sắp ra: còn bao xa thì phải dừng.
    pub(super) fn room_before_the_end(&self, i: usize) -> Option<f64> {
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        path.exit?;
        let (end, half) = (path.length(), self.half(i));
        let room = end - SHORT_OF_END - half - car.u;
        if self.player.is_none() || room > NEAR_END {
            return None;
        }
        // Xe máy ra ở đúng hàng nó đang đi, không phải ở tim làn.
        let mut there = self.body_on(car.kind, car.path, end - half);
        there.at = path.curve.at(end - half, car.ride.map_or(0.0, |r| r.x));
        // Phải còn khuất tới lúc xe ra tới nơi.
        let soon = (room.max(0.0) / car.v.max(2.0) + 1.0).clamp(1.0, 12.0);
        // Đang lộ thì cũng phải sẵn sàng dừng, dù cuối đường đang khuất: xe chỉ rời mạng lúc chính nó khuất (`remove_arrived`).
        let bike = car.ride.is_some();
        let watched = self.hidden(&there, bike, soon).is_none()
            || self.hidden(&self.body(car), bike, 0.0).is_none();
        watched.then_some(room)
    }

    /// Bỏ các xe đã tới cuối đường ở đầu cụt, và bớt xe thừa ở chỗ khuất.
    pub(super) fn remove_arrived(&mut self) {
        let mut gone: Vec<(usize, bool)> = Vec::new();
        for (i, car) in self.cars.iter().enumerate() {
            let path = &self.map.paths[car.path];
            if path.exit.is_none() {
                continue;
            }
            let room = path.length() - self.half(i) - car.u;
            // Có người chơi thì xe đi luôn khi đang khuất mà sắp không kịp dừng nữa: tới tận cuối đường thì người chơi có thể vừa kịp nhìn thấy.
            let last_chance = room < car.v * car.v / 4.0 + car.v + SHORT_OF_END + 1.0
                && self.player.is_some()
                && self
                    .hidden(&self.body(car), car.ride.is_some(), 0.0)
                    .is_some();
            if room <= 0.0 || last_chance {
                gone.push((i, true));
            }
        }
        if let Some(i) = self.one_too_many()
            && gone.iter().all(|g| g.0 != i)
        {
            gone.push((i, false));
        }
        for &(i, gate) in &gone {
            self.note(i, false, gate);
        }
        gone.sort_unstable();
        for &(i, _) in gone.iter().rev() {
            self.cars.remove(i);
        }
        self.left += gone.len() as u32;
        self.bikes = self.cars.iter().filter(|c| c.ride.is_some()).count();
    }

    /// Số xe đang có ở từng khu: ô tô, xe máy.
    pub fn in_regions(&self) -> [[usize; Region::COUNT]; 2] {
        let mut out = [[0; Region::COUNT]; 2];
        for car in &self.cars {
            out[usize::from(car.ride.is_some())][self.flow.region[car.path] as usize] += 1;
        }
        out
    }

    /// Một xe thừa bỏ được ngay bây giờ mà người chơi không thấy.
    fn one_too_many(&mut self) -> Option<usize> {
        if self.time < self.flow.next_drop {
            return None;
        }
        let wanted = self.flow.wanted.as_ref()?.each;
        self.flow.next_drop = self.time + DROP_PERIOD;
        let now = self.in_regions();
        let mut worst: Option<(f64, bool, usize)> = None;
        for bike in [false, true] {
            let (have, want) = (&now[usize::from(bike)], &wanted[usize::from(bike)]);
            let total: usize = have.iter().sum();
            let limit = [self.target, self.bike_target][usize::from(bike)];
            for r in 0..Region::COUNT {
                let extra = have[r] as f64 - want[r];
                let uneven = extra > want[r] * UNEVEN.0 + UNEVEN.1;
                if (total > limit && extra > 0.0 || uneven) && worst.is_none_or(|w| extra > w.0) {
                    worst = Some((extra, bike, r));
                }
            }
        }
        let (_, bike, region) = worst?;
        let start = (self.random.unit() * self.cars.len() as f64) as usize;
        let n = self.cars.len();
        (0..n).map(|k| (start + k) % n).find(|&i| {
            let car = &self.cars[i];
            car.ride.is_some() == bike
                && self.flow.region[car.path] as usize == region
                && matches!(self.map.paths[car.path].kind, PathKind::Lane(_))
                && car.grant.is_none()
                && car.change.is_none()
                && car.act.is_none()
                && self.out_of_sight(&self.body(car), bike)
        })
    }

    /// Khu đang thiếu xe nhất so với mức muốn giữ.
    fn neediest(&self, bike: bool) -> Option<usize> {
        let wanted = &self.flow.wanted.as_ref()?.each[usize::from(bike)];
        let now = &self.in_regions()[usize::from(bike)];
        let lack = |r: usize| (wanted[r] - now[r] as f64) / wanted[r].max(1.0);
        (0..Region::COUNT)
            .filter(|&r| wanted[r] - now[r] as f64 >= 0.5)
            .max_by(|&a, &b| lack(a).total_cmp(&lack(b)))
    }

    /// Loại xe được lên đường này, chọn theo tỉ lệ của mức mật độ.
    fn kind_for(&mut self, bike: bool, path: PathId) -> Option<usize> {
        let class = self.map.paths[path].class;
        let vehicles = &self.spec.vehicles;
        let shares = vehicles.iter().zip(&self.flow.shares).map(|(v, share)| {
            if v.bike.is_some() == bike && v.roads.contains(&class) {
                *share
            } else {
                0.0
            }
        });
        self.random.pick(shares)
    }

    /// Một chỗ bất kỳ trên các làn của khu, cho loại xe hợp với làn ấy: (loại xe, đường, vị trí tâm).
    pub(super) fn somewhere_in(
        &mut self,
        region: usize,
        bike: bool,
    ) -> Option<(usize, PathId, f64)> {
        let map = self.map.clone();
        let lanes = &self.flow.lanes[region];
        let lengths = lanes.iter().map(|&p| {
            if bike && !map.paths[p].is_street() {
                0.0
            } else {
                map.paths[p].length()
            }
        });
        let path = lanes[self.random.pick(lengths)?];
        // Xe máy đi làn ngoài cùng.
        let path = if bike { self.outermost(path) } else { path };
        let kind = self.kind_for(bike, path)?;
        let p = &map.paths[path];
        if p.is_dead_end() {
            return None;
        }
        let half = self.spec.vehicles[kind].length / 2.0;
        // Sát đầu cụt thì xe không kịp dừng nếu người chơi đang nhìn chỗ đó.
        let short = match (p.exit, &self.player) {
            (Some(_), Some(_)) => super::map::preview(p.speed_at(p.length())),
            _ => 1.0,
        };
        let end = p.stop.map_or(p.length() - short, |s| s.1 - 1.5) - half;
        let u = half + 1.0 + self.random.unit() * (end - half - 1.0);
        (end > half + 1.0).then_some((kind, path, u))
    }

    /// Thả một xe vào giữa làn đang khuất của khu thiếu xe nhất. Trả false khi các chỗ đã thử đều không được.
    pub(super) fn spawn_midway(&mut self, bike: bool) -> bool {
        let Some(region) = self.neediest(bike) else {
            return false;
        };
        for _ in 0..TRIES {
            let Some((kind, path, u)) = self.somewhere_in(region, bike) else {
                continue;
            };
            if self.joins_smoothly(kind, path, u)
                && self.may_enter(kind, path, u)
                && self.enter_midway(kind, path, u)
            {
                return true;
            }
        }
        false
    }

    /// Còn đủ đường ở hai đầu làn để không hiện ra ngay trước mũi xe vừa ra khỏi nút, hay ngay ở vạch.
    fn joins_smoothly(&self, kind: usize, path: PathId, u: f64) -> bool {
        let p = &self.map.paths[path];
        let half = self.spec.vehicles[kind].length / 2.0;
        let v = p.speed_at(u);
        let run = v * v / 4.0 + half;
        let after = p.stop.map_or(f64::INFINITY, |(_, line)| line - u);
        (p.previous.is_empty() || u > run + 5.0) && after > run + BEFORE_LINE
    }

    /// Đích cho xe bắt đầu ở giữa làn: phải còn đủ đường để sang làn đúng trước chỗ rẽ.
    pub(super) fn exit_from(&mut self, kind: usize, path: PathId, u: f64) -> Option<usize> {
        let exit = self.pick_exit(kind, &[path], None)?;
        let p = &self.map.paths[path];
        let (_, changes, _) = self.map.wanted_side(kind, exit, path);
        let need = changes as f64 * (60.0 + 8.0 * p.speed_at(u));
        let end = p.stop.map_or(p.length(), |s| s.1);
        (end - u >= need).then_some(exit)
    }

    fn enter_midway(&mut self, kind: usize, path: PathId, u: f64) -> bool {
        let Some(driver) = self.random.pick(self.spec.drivers.iter().map(|d| d.share)) else {
            return false;
        };
        let Some(exit) = self.exit_from(kind, path, u) else {
            return false;
        };
        let bike = self.spec.vehicles[kind].bike.is_some();
        let car = self.new_car(kind, driver, path, u, 0.0, exit);
        let i = if bike {
            self.add_bike(car, 0.0)
        } else {
            self.cars.push(car);
            self.cars.len() - 1
        };
        self.cars[i].v = self.flowing_speed(i);
        // Xem lại ở đúng chỗ thân xe: xe máy đi sát lề, cách tim làn gần hai mét.
        if !self.has_room(i) || !self.out_of_sight(&self.body(&self.cars[i]), bike) {
            self.cars.pop();
            self.bikes -= usize::from(bike);
            return false;
        }
        self.add_slot(i);
        self.note_entry(i, false);
        true
    }

    /// Ghi chỗ của xe vừa thêm vào danh sách.
    pub(super) fn add_slot(&mut self, i: usize) {
        if self.is_bike(i) {
            self.reslot(i);
            return;
        }
        self.add_slots(i);
        self.slots[self.cars[i].path].sort_by(|a, b| a.u.total_cmp(&b.u));
    }

    /// Không đè lên ai, xe trước còn cách đủ và xe sau chỉ phải nhả ga. Trước mũi có người đang qua đường thì phải còn đủ chỗ phanh êm.
    pub(super) fn has_room(&self, i: usize) -> bool {
        let car = &self.cars[i];
        let (half, half_width) = (self.half(i), self.half_width(i));
        // Xét riêng: `view` bỏ qua người mà xe không còn dừng kịp, trong khi chính chỗ ấy là chỗ không được hiện ra.
        let stop = car.v * car.v / (2.0 * car.style.brake) + car.v + 3.0;
        let crossed = self.slots[car.path].iter().any(|s| {
            matches!(s.who, Who::Walker { asks: false, .. })
                && s.u + s.half > car.u - half - 0.5
                && s.u - s.half < car.u + half + stop
        });
        if crossed {
            return false;
        }
        let band = if self.is_bike(i) {
            self.band(i)
        } else {
            (-half_width.max(1.2), half_width.max(1.2))
        };
        let back = 60.0 + car.v * 3.0;
        self.view(i, car.path, car.u, back, 60.0).iter().all(|t| {
            if t.lo > band.1 + 0.3 || t.hi < band.0 - 0.3 {
                return true;
            }
            if t.from > half {
                return t.from - half > 3.0 + 0.35 * car.v;
            }
            let gap = -half - t.to;
            let (style, dt) = match t.who {
                Who::Car(k) => (self.cars[k].style, self.cars[k].dt),
                Who::Player | Who::Walker { .. } => (super::lanes::PLAYER_STYLE, TICK),
            };
            gap > 3.0 + 0.35 * t.v
                && follow::follow(&style, t.v, t.v.max(3.0), gap, car.v, 0.0) > -1.0
                && t.v <= follow::safe(&style, gap, car.v, dt)
        })
    }
}
