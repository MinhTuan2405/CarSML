//! Xe vào mạng ở các đầu cụt, và xếp xe khắp mạng lúc mở cảnh. Giữ mật độ theo khu, thả xe giữa đường và cho xe rời mạng: `flow.rs`.

use super::bike::Ride;
use super::follow;
use super::map::{PathId, PathKind, Trail};
use super::player::Player;
use super::sim::{Car, TICK, Traffic, Who};
use crate::road::LaneId;
use crate::road::curve::{direction, flat_distance, right_of};
use crate::signals::Light;
use crate::vehicle::Vec3;
use serde::{Deserialize, Serialize};

/// Thử thả xe mỗi chừng này giây.
const SPAWN_PERIOD: f64 = 0.4;
/// Riêng xe máy thì thử thường xuyên hơn, vì có nhiều xe hơn và mỗi xe chiếm ít chỗ.
const BIKE_PERIOD: f64 = 0.25;
/// Đi xa tới chừng này giây thì ít người đi: chọn đích theo hàm mũ giảm.
const TRIP: f64 = 300.0;
/// Đích phải đi lâu hơn hẳn đường chim bay là đích ở sau lưng, chỉ tới được bằng cách vòng quanh khu phố `[ước]`: quá `.0` giây cộng quãng chim bay chia
/// cho `.1` m/s. Hầu như không ai đi như vậy nên trọng số chỉ còn `.2`, đủ để xe không còn đích nào khác vẫn đi được.
pub(super) const ROUND_THE_BLOCK: (f64, f64, f64) = (30.0, 7.0, 0.01);
/// Thiếu xe nhiều (vừa tăng mức mật độ) thì thả nhanh gấp chừng này lần.
const HURRY: f64 = 4.0;
/// Lúc xếp xe quanh người chơi: khoảng trống phía trước và phía sau trên cùng đường, m.
const AHEAD_OF_PLAYER: f64 = 35.0;
const BEHIND_PLAYER: f64 = 30.0;

/// Bộ sinh số ngẫu nhiên nhỏ (SplitMix64), để kết quả không phụ thuộc thư viện nào.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Random(u64);

impl Random {
    pub fn new(seed: u64) -> Self {
        Self(seed.wrapping_mul(0x9e37_79b9_7f4a_7c15) ^ 0x5bd1_e995)
    }

    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        z ^ (z >> 31)
    }

    /// Đều trong [0, 1).
    pub fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }

    /// Số thứ tự chọn theo trọng số; không có khi mọi trọng số bằng 0.
    pub fn pick(&mut self, weights: impl Iterator<Item = f64> + Clone) -> Option<usize> {
        let total: f64 = weights.clone().sum();
        if total <= 0.0 {
            return None;
        }
        let mut at = self.unit() * total;
        let mut last = None;
        for (i, w) in weights.enumerate() {
            if w > 0.0 {
                last = Some(i);
                if at < w {
                    return last;
                }
                at -= w;
            }
        }
        last
    }
}

/// Một chuyến: loại xe, tài xế, làn vào mạng, đầu cụt sẽ ra.
struct Trip {
    kind: usize,
    driver: usize,
    lane: PathId,
    exit: usize,
}

impl Traffic {
    fn new_trip(&mut self) -> Option<Trip> {
        self.new_trip_of(false)
    }

    /// Chuyến của xe máy lấy số ngẫu nhiên từ dãy riêng.
    fn new_bike_trip(&mut self) -> Option<Trip> {
        std::mem::swap(&mut self.random, &mut self.bike_random);
        let trip = self.new_trip_of(true);
        std::mem::swap(&mut self.random, &mut self.bike_random);
        trip
    }

    fn new_trip_of(&mut self, bike: bool) -> Option<Trip> {
        let map = self.map.clone();
        let shares = self.spec.vehicles.iter().zip(&self.flow.shares);
        let shares = shares.map(|(v, share)| {
            if v.bike.is_some() == bike {
                *share
            } else {
                0.0
            }
        });
        let kind = self.random.pick(shares)?;
        let driver = self
            .random
            .pick(self.spec.drivers.iter().map(|d| d.share))?;
        let roads = self.spec.vehicles[kind].roads.clone();
        let open = |lane: &&PathId| roads.contains(&map.paths[**lane].class);
        let gate = self.random.pick(map.gates.iter().map(|g| {
            let usable = g.lanes.iter().any(|l| open(&l));
            if usable { g.flow } else { 0.0 }
        }))?;
        let lanes: Vec<PathId> = map.gates[gate].lanes.iter().filter(open).copied().collect();
        let exit = self.pick_exit(kind, &lanes, Some(gate))?;
        // Vào làn hợp với đường sẽ đi; các làn gần như nhau thì chọn bừa.
        let costs: Vec<f64> = lanes.iter().map(|&l| map.whole(kind, exit, l)).collect();
        let best = costs.iter().copied().fold(f64::INFINITY, f64::min);
        let lane = self
            .random
            .pick(costs.iter().map(|c| f64::from(u8::from(*c < best + 12.0))))?;
        Some(Trip {
            kind,
            driver,
            lane: lanes[lane],
            exit,
        })
    }

    pub(super) fn pick_exit(
        &mut self,
        kind: usize,
        lanes: &[PathId],
        from: Option<usize>,
    ) -> Option<usize> {
        let map = self.map.clone();
        let time = |exit: usize| {
            let times = lanes.iter().map(|&l| map.whole(kind, exit, l));
            times.fold(f64::INFINITY, f64::min)
        };
        let from_here = lanes.first().map(|&l| map.paths[l].curve.point(0.0))?;
        let open: Vec<(f64, bool)> = (0..map.gates.len())
            .map(|e| {
                let t = time(e);
                let leads = map.gates[e].leaves && Some(e) != from && t.is_finite();
                let weight = if leads {
                    self.pull(e, t, from_here)
                } else {
                    0.0
                };
                (weight, self.avoided(e, t))
            })
            .collect();
        // Đầu cụt đang bị người chơi nhìn thì tránh, trừ khi chỉ còn những chỗ ấy.
        let choice = open.iter().any(|(w, seen)| *w > 0.0 && !seen);
        let weights = open
            .iter()
            .map(|&(w, seen)| if choice && seen { 0.0 } else { w });
        self.random.pick(weights)
    }

    /// Đầu cụt `exit` hút xe mạnh tới đâu, khi đứng ở `here` và còn `time` giây mới tới.
    fn pull(&self, exit: usize, time: f64, here: Vec3) -> f64 {
        let gate = &self.map.gates[exit];
        let straight = flat_distance(here, self.net.nodes[gate.node].at);
        let (extra, speed, share) = ROUND_THE_BLOCK;
        let around = time > extra + straight / speed;
        gate.flow * (-time / TRIP).exp() * if around { share } else { 1.0 }
    }

    /// Như `pull`, cho xe đang chạy trên `path` phải đổi đích. Đích ở sau lưng cũng là phải vòng quanh khối phố, dù tính theo giờ thì chưa tới mức
    /// `ROUND_THE_BLOCK`.
    fn pull_from(&self, path: PathId, exit: usize, time: f64) -> f64 {
        let curve = &self.map.paths[path].curve;
        let (here, along) = (
            curve.point(curve.length()),
            direction(curve.heading(curve.length())),
        );
        let behind = (self.net.nodes[self.map.gates[exit].node].at - here).dot(along) < 0.0;
        self.pull(exit, time, here) * if behind { ROUND_THE_BLOCK.2 } else { 1.0 }
    }

    /// Đích cũ không còn tới được từ làn đang đi: chọn đích khác, để xe không đứng chờ mãi.
    pub(super) fn choose_other_exit(&mut self, i: usize) {
        let (kind, path) = (self.cars[i].kind, self.cars[i].path);
        let map = self.map.clone();
        // Xe máy hỏi khi đã ở sát vạch, không còn chỗ sang làn khác: phải đi được từ chính làn này.
        let bike = self.is_bike(i);
        let reachable = |exit: usize| {
            map.gates[exit].leaves
                && map.after(kind, exit, path).is_finite()
                && (!bike || map.next(kind, exit, path).is_some())
        };
        let weights: Vec<f64> = (0..map.gates.len())
            .map(|e| {
                let time = map.after(kind, e, path);
                if reachable(e) {
                    self.pull_from(path, e, time)
                } else {
                    0.0
                }
            })
            .collect();
        if let Some(exit) = self.random.pick(weights.into_iter()) {
            self.cars[i].exit = exit;
        }
    }

    /// Đích của xe `i` đang bị người chơi nhìn: đổi sang đích khuất cũng đi được từ chính làn này. Không có thì thôi.
    pub(super) fn choose_hidden_exit(&mut self, i: usize) {
        let (kind, path) = (self.cars[i].kind, self.cars[i].path);
        let map = self.map.clone();
        let weights: Vec<f64> = (0..map.gates.len())
            .map(|e| {
                let time = map.after(kind, e, path);
                let open = map.gates[e].leaves
                    && !self.avoided(e, time)
                    && map.next(kind, e, path).is_some();
                if open {
                    self.pull_from(path, e, time)
                } else {
                    0.0
                }
            })
            .collect();
        if let Some(exit) = self.random.pick(weights.into_iter()) {
            self.cars[i].exit = exit;
        }
    }

    /// Làn ngoài cùng ở cạnh `lane`: xe máy vào mạng ở đó.
    pub(super) fn outermost(&self, lane: PathId) -> PathId {
        let mut lane = lane;
        while let Some(right) = &self.map.paths[lane].near[1] {
            lane = right.path;
        }
        lane
    }

    fn spawn_bike(&mut self) {
        if self.time < self.next_bike || self.bikes >= self.bike_target {
            return;
        }
        let hurry = self.hurry(self.bikes, self.bike_target);
        self.next_bike = self.time + BIKE_PERIOD / hurry;
        // Theo mật độ từng khu thì một nửa số xe hiện ra giữa đường ở chỗ khuất, nửa kia vào từ đầu cụt.
        if self.flow.wanted.is_some() && self.random.unit() < 0.5 && self.spawn_midway(true) {
            return;
        }
        let Some(trip) = self.new_bike_trip() else {
            return;
        };
        let lane = self.outermost(trip.lane);
        let u = self.spec.vehicles[trip.kind].length / 2.0 + 0.2;
        if !self.may_enter(trip.kind, lane, u) {
            return;
        }
        let car = self.new_car(trip.kind, trip.driver, lane, u, 0.0, trip.exit);
        let i = self.add_bike(car, 0.0);
        if !self.bike_fits(i, 3.0) || !self.out_of_sight(&self.body(&self.cars[i]), true) {
            self.drop_last_bike();
            return;
        }
        self.cars[i].v = self.flowing_speed(i);
        self.reslot(i);
        self.note_entry(i, true);
    }

    fn hurry(&self, have: usize, want: usize) -> f64 {
        if self.flow.wanted.is_some() && (want - have) * 8 > want {
            HURRY
        } else {
            1.0
        }
    }

    /// Thêm xe máy vào cuối danh sách, đứng cách chỗ sát lề `inward` mét về bên trái. Trả số thứ tự.
    pub(super) fn add_bike(&mut self, mut car: Car, inward: f64) -> usize {
        let habit = self.bike_random.unit();
        let path = &self.map.paths[car.path];
        let w = self.spec.vehicles[car.kind].width / 2.0;
        let (lo, hi) = path.room(car.u);
        let edge = hi - w - super::bike::off_the_edge(habit, hi - w);
        let x = (edge - inward).max(lo + w);
        let heading = path.curve.heading(car.u);
        let wheelbase = self.spec.vehicles[car.kind].wheelbase;
        car.trail = Trail::new(path.curve.at(car.u, x), heading, wheelbase);
        car.ride = Some(Ride {
            x,
            target: x,
            wish: x,
            slant: 0.0,
            leaving: None,
            habit,
            hidden: 0.0,
        });
        self.cars.push(car);
        self.bikes += 1;
        self.cars.len() - 1
    }

    fn drop_last_bike(&mut self) {
        self.cars.pop();
        self.bikes -= 1;
    }

    /// Quanh xe máy vừa thêm có trống không: trước sau `room` mét, và hai bên đủ khe hở.
    fn bike_fits(&self, i: usize, room: f64) -> bool {
        let car = &self.cars[i];
        let half = self.half(i);
        let (lo, hi) = self.band(i);
        self.view(i, car.path, car.u, 40.0, 40.0).iter().all(|t| {
            let clear = t.from > half + room || t.to < -half - room.max(0.35 * t.v);
            clear || t.lo > hi + 0.3 || t.hi < lo - 0.3
        })
    }

    pub(super) fn spawn(&mut self) {
        self.spawn_bike();
        if self.time < self.next_spawn || self.cars.len() - self.bikes >= self.target {
            return;
        }
        let hurry = self.hurry(self.cars.len() - self.bikes, self.target);
        self.next_spawn = self.time + SPAWN_PERIOD / hurry;
        if self.flow.wanted.is_some() && self.random.unit() < 0.5 && self.spawn_midway(false) {
            return;
        }
        let Some(trip) = self.new_trip() else { return };
        let half = self.spec.vehicles[trip.kind].length / 2.0;
        let u = half + 0.2;
        if !self.may_enter(trip.kind, trip.lane, u) {
            return;
        }
        let car = self.new_car(trip.kind, trip.driver, trip.lane, u, 0.0, trip.exit);
        self.enter(car);
    }

    /// Cho xe vào ở tốc độ hợp với xe trước; không đủ chỗ thì thôi.
    fn enter(&mut self, car: Car) {
        let nose = car.u + self.spec.vehicles[car.kind].length / 2.0;
        let room = nose + car.style.gap + 4.0;
        if self.slots[car.path].iter().any(|s| s.u - s.half < room) {
            return;
        }
        self.cars.push(car);
        let i = self.cars.len() - 1;
        self.cars[i].v = self.flowing_speed(i);
        self.note_entry(i, true);
    }

    /// Tốc độ như đang chạy trong dòng xe: nhanh nhất mà chưa phải phanh vì xe trước.
    pub(super) fn flowing_speed(&self, i: usize) -> f64 {
        let (car, w) = (&self.cars[i], self.half_width(i));
        let want = self.cruise(i);
        let want = if self.bikes > 0 {
            self.speed_among_bikes(i, want)
        } else {
            want
        };
        if self.is_bike(i) {
            return want;
        }
        let Some(front) = self.ahead(i, car.path, car.u, (-w, w), 250.0) else {
            return want;
        };
        let mut v = want;
        while v > 0.0
            && follow::follow(&car.style, v, want.max(0.1), front.gap, front.slot.v, 0.0) < -0.3
        {
            v -= 0.25;
        }
        v.max(0.0)
    }

    /// Như `flowing_speed`: ô tô thì chỉ xét xe máy phía trước, xe máy thì xét mọi vật.
    fn speed_among_bikes(&self, i: usize, want: f64) -> f64 {
        let (car, half, band) = (&self.cars[i], self.half(i), self.band(i));
        let things = self.view(i, car.path, car.u, 3.0, 120.0);
        let fronts = things.iter().filter(|t| {
            (t.bike || self.is_bike(i))
                && t.from > 0.0
                && t.lo < band.1 + 0.25
                && t.hi > band.0 - 0.25
        });
        fronts.fold(want, |mut v, t| {
            while v > 0.0
                && follow::follow(&car.style, v, want.max(0.1), t.from - half, t.v, 0.0) < -0.3
            {
                v -= 0.25;
            }
            v.max(0.0)
        })
    }

    /// Xếp xe máy khắp phố cho tới đủ số muốn giữ, sau khi đã xếp ô tô.
    fn populate_bikes(&mut self) {
        let mut longest = 1.0_f64;
        for _ in 0..self.bike_target * 40 {
            if self.bikes >= self.bike_target {
                break;
            }
            let Some(trip) = self.new_bike_trip() else {
                return;
            };
            let route = self.route(&trip);
            let total: f64 = route.iter().map(|&p| self.map.time(p)).sum();
            longest = longest.max(total);
            if self.bike_random.unit() * longest > total {
                continue;
            }
            let mut at = self.bike_random.unit() * total;
            let Some(&path) = route.iter().find(|&&p| {
                let time = self.map.time(p);
                let here = at < time;
                if !here {
                    at -= time;
                }
                here
            }) else {
                continue;
            };
            let part = at / self.map.time(path);
            let path = self.outermost(path);
            let p = &self.map.paths[path];
            if matches!(p.kind, PathKind::Link(_)) || p.is_dead_end() {
                continue;
            }
            let half = self.spec.vehicles[trip.kind].length / 2.0;
            let end = p.stop.map_or(p.length() - 1.0, |s| s.1 - 1.5) - half;
            let u = half + 1.0 + part * (end - half - 1.0);
            let room = 2.0 + 0.25 * p.speed_at(u);
            // Hai trên ba xe đi sát lề, số còn lại đi hàng thứ hai.
            let inward = if self.bike_random.unit() < 0.67 {
                0.0
            } else {
                1.05
            };
            if end <= half + 1.0 || self.near_player(p.curve.point(u), half) {
                continue;
            }
            let car = self.new_car(trip.kind, trip.driver, path, u, 0.0, trip.exit);
            let i = self.add_bike(car, inward);
            if !self.bike_fits(i, room) {
                self.drop_last_bike();
                continue;
            }
            self.entered += 1;
            self.fill_slots();
        }
    }

    /// Ngay trước mũi hay sát bên người chơi.
    fn near_player(&self, at: Vec3, half: f64) -> bool {
        self.player.is_some_and(|player| {
            let to = at - player.body.at;
            let along = to.dot(direction(player.body.heading));
            let aside = to.dot(right_of(player.body.heading)).abs();
            let before_nose = aside < 4.0 && along > 0.0 && along < AHEAD_OF_PLAYER + half;
            before_nose || to.length() <= 14.0 + half
        })
    }

    /// Xếp xe khắp mạng như thể dòng xe đã chạy từ lâu, cho tới đủ số muốn giữ. Không xe nào nằm sát hay ngay trước mũi người chơi.
    /// Chỉ gọi lúc mở cảnh hay đặt xe người chơi sang chỗ khác, khi người chơi chưa nhìn thấy đường.
    pub fn populate(&mut self, player: Option<Player>) {
        self.player = player;
        self.dirty = true;
        self.fill_slots();
        if let Some(wanted) = &self.flow.wanted {
            let each = wanted.each;
            self.populate_regions(&each);
            self.set_starting_speeds();
            return;
        }
        // Chuyến dài có mặt trên đường lâu hơn nên phải được chọn nhiều hơn.
        let mut longest = 1.0_f64;
        for _ in 0..self.target * 40 {
            if self.cars.len() - self.bikes >= self.target {
                break;
            }
            let Some(trip) = self.new_trip() else {
                continue;
            };
            let route = self.route(&trip);
            let total: f64 = route.iter().map(|&p| self.map.time(p)).sum();
            longest = longest.max(total);
            if self.random.unit() * longest > total {
                continue;
            }
            let mut at = self.random.unit() * total;
            let Some(&path) = route.iter().find(|&&p| {
                let time = self.map.time(p);
                let here = at < time;
                if !here {
                    at -= time;
                }
                here
            }) else {
                continue;
            };
            let p = &self.map.paths[path];
            if matches!(p.kind, PathKind::Link(_)) || p.is_dead_end() {
                continue;
            }
            let half = self.spec.vehicles[trip.kind].length / 2.0;
            let end = p.stop.map_or(p.length() - 1.0, |s| s.1 - 1.5);
            let (from, to) = (half + 1.0, end - half);
            let u = from + (at / self.map.time(path)) * (to - from);
            if to <= from || !self.is_free(path, u, half) {
                continue;
            }
            let car = self.new_car(trip.kind, trip.driver, path, u, 0.0, trip.exit);
            self.cars.push(car);
            self.entered += 1;
            self.fill_slots();
        }
        self.populate_bikes();
        self.set_starting_speeds();
        self.populate_people();
    }

    /// Xếp xe đều trên các làn của từng khu, đúng số của mức mật độ; khu nào không còn chỗ thì thôi.
    fn populate_regions(&mut self, each: &[[f64; super::Region::COUNT]; 2]) {
        for bike in [false, true] {
            for (region, want) in each[usize::from(bike)].iter().enumerate() {
                let want = want.round() as usize;
                let (mut placed, mut tries) = (0, 0);
                while placed < want && tries < want * 30 {
                    tries += 1;
                    let Some((kind, path, u)) = self.somewhere_in(region, bike) else {
                        continue;
                    };
                    let half = self.spec.vehicles[kind].length / 2.0;
                    let room = 2.0 + 0.25 * self.map.paths[path].speed_at(u);
                    let clear = if bike {
                        !self.near_player(self.map.paths[path].curve.point(u), half)
                    } else {
                        self.is_free(path, u, half)
                    };
                    if !clear {
                        continue;
                    }
                    let Some(driver) = self.random.pick(self.spec.drivers.iter().map(|d| d.share))
                    else {
                        continue;
                    };
                    let Some(exit) = self.exit_from(kind, path, u) else {
                        continue;
                    };
                    let car = self.new_car(kind, driver, path, u, 0.0, exit);
                    if bike {
                        let inward = if self.random.unit() < 0.67 { 0.0 } else { 1.05 };
                        let i = self.add_bike(car, inward);
                        if !self.bike_fits(i, room) {
                            self.drop_last_bike();
                            continue;
                        }
                    } else {
                        self.cars.push(car);
                    }
                    self.add_slot(self.cars.len() - 1);
                    self.entered += 1;
                    placed += 1;
                }
            }
        }
        self.fill_slots();
    }

    /// Các đường mà chuyến này đi qua, không kể chỗ đổi làn.
    fn route(&self, trip: &Trip) -> Vec<PathId> {
        let mut out = vec![];
        let mut path = trip.lane;
        while out.len() < 200 {
            // Đi ở làn nên đi lúc hết đoạn.
            let (side, count, _) = self.map.wanted_side(trip.kind, trip.exit, path);
            for _ in 0..count {
                let beside = self.map.paths[path].beside[usize::from(side > 0)];
                path = beside.map_or(path, |b| b.path);
            }
            out.push(path);
            match self.map.next(trip.kind, trip.exit, path) {
                Some(next) => path = next,
                None => break,
            }
        }
        out
    }

    fn is_free(&self, path: PathId, u: f64, half: f64) -> bool {
        let p = &self.map.paths[path];
        // Khoảng cách tối thiểu theo tốc độ ở đó, để dòng xe không phải phanh gấp ngay nhịp đầu.
        let room = 3.0 + 0.35 * p.speed_at(u);
        let clear = self.slots[path].iter().all(|s| {
            let gap = (s.u - u).abs() - s.half - half;
            match s.who {
                Who::Car(_) | Who::Walker { .. } => gap > room,
                Who::Player if u > s.u => gap > AHEAD_OF_PLAYER.max(room),
                Who::Player => gap > BEHIND_PLAYER.max(room),
            }
        });
        clear && !self.near_player(p.curve.point(u), half)
    }

    /// Tốc độ lúc bắt đầu: như đang chạy, nhưng kịp dừng êm sau xe trước và trước đèn đỏ. Xếp từ xe đầu hàng về sau.
    fn set_starting_speeds(&mut self) {
        let mut order: Vec<usize> = (0..self.cars.len()).collect();
        order.sort_by(|&a, &b| {
            let (a, b) = (&self.cars[a], &self.cars[b]);
            (a.path, b.u).partial_cmp(&(b.path, a.u)).unwrap()
        });
        for &i in &order {
            self.cars[i].v = 0.0;
        }
        self.fill_slots();
        // Lặp tới khi không ai đổi nữa: xe đầu đoạn này nhìn xe cuối đoạn kế, mà xe ấy có thể vừa bị hạ tốc độ.
        for _ in 0..6 {
            let mut settled = true;
            for &i in &order {
                let half = self.half(i);
                let car = &self.cars[i];
                let mut v = self.flowing_speed(i);
                if let Some((j, line)) = self.map.paths[car.path].stop {
                    let link = self.map.next(car.kind, car.exit, car.path);
                    let junction = &self.map.junctions[j];
                    let open = link.is_some_and(|l| {
                        junction.light(&self.net, &self.map, l, self.time).0 == Light::Green
                            && junction.plan.is_some()
                    });
                    // Đèn xanh cũng phải còn dừng được: chưa ai có quyền vào nút, có thể còn phải nhường.
                    let brake = if open { 2.0 } else { 1.2 };
                    let room = line - car.u - half - car.style.gap;
                    v = v.min(follow::stoppable(room, brake, TICK));
                }
                settled &= (v - car.v).abs() < 0.1;
                self.cars[i].v = v;
                // Xe sau trong cùng hàng phải thấy tốc độ vừa đặt, không phải của lượt trước.
                let path = self.cars[i].path;
                let near = self.map.paths[path].near.each_ref();
                let near = near.map(|n| n.as_ref().map(|n| n.path));
                for p in near.into_iter().flatten().chain([path]) {
                    for slot in &mut self.slots[p] {
                        if slot.who == Who::Car(i) {
                            slot.v = v;
                        }
                    }
                }
            }
            self.fill_slots();
            if settled {
                break;
            }
        }
    }

    /// Đặt một xe vào chỗ định sẵn, không kiểm có đè lên xe khác không. `exit` bỏ trống thì chọn đích tới được. Trả id.
    pub fn place(&mut self, model: &str, lane: LaneId, s: f64, v: f64) -> Option<u32> {
        let kind = self.spec.find(model)?;
        let path = self.map.lane(lane)?;
        let u = self.map.paths[path].at_station(s);
        let normal = (0..self.spec.drivers.len()).max_by(|&a, &b| {
            let share = |d: usize| self.spec.drivers[d].share;
            share(a).total_cmp(&share(b))
        })?;
        let exit = self.pick_exit(kind, &[path], None)?;
        let car = self.new_car(kind, normal, path, u, v, exit);
        self.dirty = true;
        let id = car.id;
        if self.spec.vehicles[kind].bike.is_some() {
            self.add_bike(car, 0.0);
        } else {
            self.cars.push(car);
        }
        self.entered += 1;
        Some(id)
    }
}

impl Traffic {
    /// Dời xe máy đã đặt sang chỗ lệch tim làn `x` mét. Cho bài thử và tình huống có chủ đích, trước khi chạy.
    pub fn shift_bike(&mut self, id: u32, x: f64) {
        let Some(i) = self.cars.iter().position(|c| c.id == id) else {
            return;
        };
        self.dirty = true;
        let at = self.map.paths[self.cars[i].path]
            .curve
            .at(self.cars[i].u, x);
        let car = &mut self.cars[i];
        if let Some(ride) = &mut car.ride {
            (ride.x, ride.target, ride.wish) = (x, x, x);
            car.trail.at = at;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn random_numbers_follow_the_weights_and_the_seed() {
        let mut r = Random::new(7);
        let mut count = [0; 3];
        for _ in 0..30_000 {
            count[r.pick([1.0, 0.0, 3.0].into_iter()).unwrap()] += 1;
        }
        assert_eq!(count[1], 0);
        assert!((f64::from(count[2]) / f64::from(count[0]) - 3.0).abs() < 0.15);
        assert_eq!(Random::new(1).pick([0.0, 0.0].into_iter()), None);
        assert_eq!(Random::new(9).next(), Random::new(9).next());
        assert_ne!(Random::new(9).next(), Random::new(10).next());
    }
}
