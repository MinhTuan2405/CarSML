//! Xe vào mạng ở các đầu cụt, và xếp xe khắp mạng lúc mở cảnh. Xe chỉ rời mạng ở đầu cụt (`sim.rs`).

use super::follow;
use super::map::{PathId, PathKind};
use super::player::Player;
use super::sim::{Car, TICK, Traffic, Who};
use crate::road::LaneId;
use crate::road::curve::{direction, flat_distance, right_of};
use crate::signals::Light;

/// Thử thả xe mỗi chừng này giây.
const SPAWN_PERIOD: f64 = 0.4;
/// Đi xa tới chừng này giây thì ít người đi: chọn đích theo hàm mũ giảm.
const TRIP: f64 = 300.0;
/// Không thả xe khi người chơi ở gần đầu cụt hơn mức này, m.
const AWAY_FROM_PLAYER: f64 = 90.0;
/// Lúc xếp xe quanh người chơi: khoảng trống phía trước và phía sau trên cùng đường, m.
const AHEAD_OF_PLAYER: f64 = 35.0;
const BEHIND_PLAYER: f64 = 30.0;

/// Bộ sinh số ngẫu nhiên nhỏ (SplitMix64), để kết quả không phụ thuộc thư viện nào.
#[derive(Clone, Debug, PartialEq, Eq)]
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
        let map = self.map.clone();
        let kind = self
            .random
            .pick(self.spec.vehicles.iter().map(|v| v.share))?;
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

    fn pick_exit(&mut self, kind: usize, lanes: &[PathId], from: Option<usize>) -> Option<usize> {
        let map = self.map.clone();
        let weight = |(exit, gate): (usize, &super::map::Gate)| {
            if !gate.leaves || Some(exit) == from {
                return 0.0;
            }
            let time = lanes
                .iter()
                .map(|&l| map.whole(kind, exit, l))
                .fold(f64::INFINITY, f64::min);
            gate.flow * (-time / TRIP).exp()
        };
        self.random.pick(map.gates.iter().enumerate().map(weight))
    }

    /// Đích cũ không còn tới được từ làn đang đi: chọn đích khác, để xe không đứng chờ mãi.
    pub(super) fn choose_other_exit(&mut self, i: usize) {
        let (kind, path) = (self.cars[i].kind, self.cars[i].path);
        let map = self.map.clone();
        let reachable =
            |exit: usize| map.gates[exit].leaves && map.after(kind, exit, path).is_finite();
        let weights = (0..map.gates.len()).map(|e| {
            let time = map.after(kind, e, path);
            if reachable(e) {
                map.gates[e].flow * (-time / TRIP).exp()
            } else {
                0.0
            }
        });
        if let Some(exit) = self.random.pick(weights) {
            self.cars[i].exit = exit;
        }
    }

    pub(super) fn spawn(&mut self) {
        if self.time < self.next_spawn || self.cars.len() >= self.target {
            return;
        }
        self.next_spawn = self.time + SPAWN_PERIOD;
        let Some(trip) = self.new_trip() else { return };
        let half = self.spec.vehicles[trip.kind].length / 2.0;
        let u = half + 0.2;
        let at = self.map.paths[trip.lane].curve.point(u);
        if self
            .player
            .is_some_and(|p| flat_distance(p.body.at, at) < AWAY_FROM_PLAYER)
        {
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
        self.entered += 1;
    }

    /// Tốc độ như đang chạy trong dòng xe: nhanh nhất mà chưa phải phanh vì xe trước.
    fn flowing_speed(&self, i: usize) -> f64 {
        let (car, w) = (&self.cars[i], self.half_width(i));
        let want = self.cruise(i);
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

    /// Xếp xe khắp mạng như thể dòng xe đã chạy từ lâu, cho tới đủ số muốn giữ. Không xe nào nằm sát hay ngay trước mũi người chơi.
    /// Chỉ gọi lúc mở cảnh hay đặt xe người chơi sang chỗ khác, khi người chơi chưa nhìn thấy đường.
    pub fn populate(&mut self, player: Option<Player>) {
        self.player = player;
        self.fill_slots();
        // Chuyến dài có mặt trên đường lâu hơn nên phải được chọn nhiều hơn.
        let mut longest = 1.0_f64;
        for _ in 0..self.target * 40 {
            if self.cars.len() >= self.target {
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
        self.set_starting_speeds();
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
                Who::Car(_) => gap > room,
                Who::Player if u > s.u => gap > AHEAD_OF_PLAYER.max(room),
                Who::Player => gap > BEHIND_PLAYER.max(room),
            }
        });
        clear
            && self.player.is_none_or(|player| {
                let to = p.curve.point(u) - player.body.at;
                let along = to.dot(direction(player.body.heading));
                let aside = to.dot(right_of(player.body.heading)).abs();
                let before_nose = aside < 4.0 && along > 0.0 && along < AHEAD_OF_PLAYER + half;
                !before_nose && to.length() > 14.0 + half
            })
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
        // Hai lượt: lượt sau thấy tốc độ của xe đầu ở đoạn kế.
        for _ in 0..2 {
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
                    if !open {
                        let room = line - car.u - half - car.style.gap;
                        v = v.min(follow::stoppable(room, 1.2, TICK));
                    }
                }
                self.cars[i].v = v;
            }
            self.fill_slots();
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
        let id = car.id;
        self.cars.push(car);
        self.entered += 1;
        Some(id)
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
