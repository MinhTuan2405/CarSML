//! Vai diễn: chọn xe nào trong dòng xe, và làm từng việc của kịch bản.

use super::data::{Case, Do, Role};
use super::{Actor, Me, Run};
use crate::traffic::Player;
use crate::traffic::follow::Style;
use crate::traffic::map::PathKind;
use crate::traffic::sim::{Traffic, Who, Why};
use crate::traffic::walkers::stray::Leg;
use serde::{Deserialize, Serialize};

/// Xe do máy lái khác còn dừng được bằng lực phanh này, m/s², thì người mới bước xuống `[ước]`: gấp hơn mức nhường thường ngày, vẫn xa mức hết sức.
const OTHERS_BRAKE: f64 = 3.5;
/// Làn trống giữa sườn người chơi và xe máy sát lề, m: hẹp hơn thì hai xe đã sát nhau, chưa phải lúc tạt ra.
const BESIDE: f64 = 0.15;
/// Xe chờ vai lúc dựng sẵn tăng tốc được tới mức này, m/s² `[ước]`: người chơi xuất phát từ đứng yên và lên 60 km/h trong bốn giây, xe thường không theo kịp.
const EAGER: f64 = 6.0;
/// Dựng sẵn thì dọn làn của vai diễn tới cách người chơi chừng này, m `[ước]`.
const CLEAR_LANE: f64 = 150.0;
/// Giữ khoảng với người chơi lúc dựng sẵn: lệch một mét thì chỉnh chừng này m/s.
const KEEP: f64 = 0.4;

/// Điều một xe đang đóng vai phải làm thay cho ý của tài xế. Vẫn dừng sau xe trước và trước người như mọi xe.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Act {
    /// Phanh `.0` m/s² tới tốc độ `.1`, rồi không chạy nhanh hơn.
    brake: Option<(f64, f64)>,
    /// Hai xi nhan cùng nháy: xe hỏng.
    pub hazard: bool,
    /// Xe máy: chỗ phải dời tới, m lệch khỏi tim làn.
    pub(in crate::traffic) side: Option<f64>,
    /// Đang chờ tới lượt: giữ khoảng này với mũi xe người chơi, m.
    keep: Option<f64>,
}

impl crate::traffic::Car {
    /// Đang đóng vai trong một tình huống: được làm điều xe thường không làm.
    pub fn is_acting(&self) -> bool {
        self.act.is_some()
    }

    /// Cách chạy của xe này, kể cả khi có xe ở xa phía trước: xe đang chờ vai trong cảnh dựng sẵn thì theo kịp người chơi. Lúc chơi thường không có xe nào chờ vai như vậy.
    pub(in crate::traffic) fn eager(&self, style: Style) -> Style {
        match self.act {
            Some(Act { keep: Some(_), .. }) => Style {
                accel: EAGER,
                ..style
            },
            _ => style,
        }
    }

    /// Đang nháy đèn báo nguy.
    pub fn hazards(&self) -> bool {
        self.act.is_some_and(|a| a.hazard)
    }
}

impl Traffic {
    /// Tốc độ ở nhịp sau theo vai diễn.
    pub(in crate::traffic) fn acted_speed(&self, i: usize) -> Option<f64> {
        let car = &self.cars[i];
        let act = car.act?;
        if let Some((rate, to)) = act.brake {
            return Some((car.v - rate * car.dt).max(to));
        }
        let keep = act.keep?;
        let player = self.player?;
        let body = self.body(car);
        let ahead = crate::road::curve::direction(body.heading);
        let gap =
            (body.at - player.body.at).dot(ahead) - body.half_length - player.body.half_length;
        Some((player.velocity.dot(ahead) + KEEP * (keep - gap)).max(0.0))
    }

    /// Xe đóng vai xe hỏng đứng chắn làn.
    pub(in crate::traffic) fn is_broken_down(&self, who: Who) -> bool {
        matches!(who, Who::Car(k) if self.cars[k].hazards())
    }

    pub(super) fn cast(&mut self, id: u32) {
        if let Some(car) = self.car_mut(id) {
            car.act = Some(Act::default());
            car.wish = None;
        }
    }

    /// Xe hợp vai này nhất, và khoảng từ mũi xe người chơi tới đuôi nó.
    pub(super) fn find_car(&self, role: &Role, me: &Me) -> Option<(u32, f64)> {
        let nose = me.u + me.half;
        let ready = |k: usize| {
            let car = &self.cars[k];
            let waiting = car.act.is_none_or(|a| a.keep.is_some());
            waiting
                && car.change.is_none()
                && car.grant.is_none()
                && car.why != Why::Hit
                && car.v > 2.0
                && matches!(self.map.paths[car.path].kind, PathKind::Lane(_))
        };
        let first_ahead = |bike: bool| {
            self.slots[me.path].iter().find_map(|s| match s.who {
                Who::Car(k) if self.is_bike(k) == bike && s.u > me.u => {
                    let there = s.hi > me.x - me.half_width && s.lo < me.x + me.half_width;
                    (bike || there).then_some((k, s.u - s.half - nose))
                }
                _ => None,
            })
        };
        let within = |gap: f64, range: &[f64; 2]| (range[0]..=range[1]).contains(&gap);
        match role {
            Role::Person {} => None,
            Role::CarAhead { gap: range } => {
                let (k, gap) = first_ahead(false)?;
                (within(gap, range) && self.cars[k].path == me.path && ready(k))
                    .then_some((self.cars[k].id, gap))
            }
            Role::CarBeside { gap: range } => {
                let path = &self.map.paths[me.path];
                let blocked = first_ahead(false).map_or(f64::INFINITY, |f| f.1);
                let mut best: Option<(u32, f64)> = None;
                for beside in path.beside.iter().flatten() {
                    let there = &self.map.paths[beside.path];
                    let nose = there.at_station(path.station(nose));
                    for s in &self.slots[beside.path] {
                        let Who::Car(k) = s.who else { continue };
                        let gap = s.u - s.half - nose;
                        let suits = !self.is_bike(k)
                            && self.cars[k].path == beside.path
                            && within(gap, range)
                            && gap + 2.0 * s.half + 4.0 < blocked
                            && ready(k);
                        if suits && best.is_none_or(|b| gap < b.1) {
                            best = Some((self.cars[k].id, gap));
                        }
                    }
                }
                best
            }
            Role::BikeAtKerb { gap: range } => {
                let blocked = first_ahead(false).map_or(f64::INFINITY, |f| f.1);
                self.slots[me.path].iter().find_map(|s| {
                    let Who::Car(k) = s.who else { return None };
                    let gap = s.u - s.half - nose;
                    let suits = self.is_bike(k)
                        && self.cars[k].path == me.path
                        && within(gap, range)
                        && s.lo > me.x + me.half_width + BESIDE
                        && gap + 6.0 < blocked
                        && ready(k);
                    suits.then_some((self.cars[k].id, gap))
                })
            }
        }
    }

    /// Không có ô tô nào giữa mũi xe người chơi và chỗ `line` trên làn này.
    pub(super) fn is_clear_to(&self, me: &Me, line: f64) -> bool {
        !self.slots[me.path].iter().any(|s| {
            matches!(s.who, Who::Car(k) if !self.is_bike(k)) && s.u > me.u && s.u - s.half < line
        })
    }

    /// Tình huống bắt đầu bây giờ thì mọi xe do máy lái khác vẫn dừng êm được, và vai diễn tự làm được phần của nó.
    pub(super) fn others_have_room(&self, case: &Case, run: &Run, me: &Me) -> bool {
        for (actor, role) in run.actors.iter().zip(&case.roles) {
            match (actor, role) {
                (Some(Actor::Person(id)), _) => {
                    let beyond = case.steps.iter().find_map(|s| match s.act {
                        Do::Walk { beyond, .. } => Some(beyond),
                        _ => None,
                    });
                    let beyond = beyond.unwrap_or(0.0);
                    if !self.all_can_stop(*id, beyond, OTHERS_BRAKE, &run.actors) {
                        return false;
                    }
                }
                (Some(Actor::Car(id)), Role::CarBeside { .. }) => {
                    let Some(i) = self.index_of(*id) else {
                        return false;
                    };
                    let seconds = case.steps.iter().find_map(|s| match s.act {
                        Do::CutIn { seconds } => Some(seconds),
                        _ => None,
                    });
                    let may = |side| self.may_cut_in(i, side, seconds.unwrap_or(3.0));
                    if !self.side_toward(i, me.path).is_some_and(may) {
                        return false;
                    }
                }
                (Some(Actor::Car(id)), Role::BikeAtKerb { .. }) => {
                    let Some(i) = self.index_of(*id) else {
                        return false;
                    };
                    if !self.may_swerve(i, me.x) {
                        return false;
                    }
                }
                _ => {}
            }
        }
        true
    }

    /// Từ làn của xe `i` sang làn `path` là bên nào.
    fn side_toward(&self, i: usize, path: usize) -> Option<usize> {
        let beside = &self.map.paths[self.cars[i].path].beside;
        (0..2).find(|&s| beside[s].as_ref().is_some_and(|b| b.path == path))
    }

    /// Làn của người chơi so với xe `i`: bên nào.
    fn side_of_player(&self, i: usize) -> Option<usize> {
        let on = |p: usize| self.slots[p].iter().any(|s| s.who == Who::Player);
        let beside = &self.map.paths[self.cars[i].path].beside;
        (0..2).find(|&s| beside[s].as_ref().is_some_and(|b| on(b.path)))
    }

    /// Làm một việc. False là chưa làm được, thử lại ở nhịp sau.
    pub(super) fn act(&mut self, actor: Actor, act: Do, speed: f64) -> bool {
        let id = match actor {
            Actor::Person(id) => {
                let (leg, speed) = match act {
                    Do::Walk { beyond, speed } => (Leg::Out(beyond), speed),
                    Do::Back { speed } => (Leg::Back, speed),
                    Do::Cross { speed } => (Leg::Over, speed),
                    _ => return true,
                };
                self.send_stray(id, leg, speed);
                return true;
            }
            Actor::Car(id) => id,
        };
        // Xe đã rời mạng thì bỏ qua các việc còn lại của nó.
        let Some(i) = self.index_of(id) else {
            return true;
        };
        match act {
            Do::CutIn { seconds } => {
                if self.is_bike(i) {
                    let x = self.player.and_then(|p| self.aside_of(i, p.body.at));
                    self.edit(i, |a| a.side = x);
                    return true;
                }
                return self
                    .side_of_player(i)
                    .is_none_or(|side| self.cut_in(i, side, seconds));
            }
            Do::Signal {} => {
                let side = if self.is_bike(i) {
                    Some(0)
                } else {
                    self.side_of_player(i)
                };
                if let Some(side) = side {
                    self.show_signal(i, side);
                }
            }
            Do::Hazard {} => self.edit(i, |a| a.hazard = true),
            Do::Brake { rate, share } => self.edit(i, |a| a.brake = Some((rate, share * speed))),
            Do::Go {} => self.set_free(i),
            Do::Walk { .. } | Do::Back { .. } | Do::Cross { .. } => {}
        }
        true
    }

    fn edit(&mut self, i: usize, change: impl FnOnce(&mut Act)) {
        change(self.cars[i].act.get_or_insert_default());
    }

    fn set_free(&mut self, i: usize) {
        let time = self.time;
        let car = &mut self.cars[i];
        car.act = None;
        car.wish = None;
        car.settled_at = car.settled_at.max(time + 3.0);
        car.hold.wake();
    }

    /// Trả mọi vai về dòng xe và vỉa hè.
    pub(super) fn release(&mut self, run: &Run) {
        for actor in run.actors.iter().flatten() {
            match actor {
                Actor::Car(id) => {
                    if let Some(i) = self.index_of(*id) {
                        self.set_free(i);
                    }
                }
                Actor::Person(id) => self.free_stray(*id),
            }
        }
    }

    /// Người chơi nên bắt đầu ở đâu để gặp cách `case` ở chỗ `place`: đường của xe, chỗ dọc theo nó, và tốc độ gần mức giới hạn.
    pub fn scenario_start(&self, case: usize, place: usize) -> Option<(usize, f64, f64)> {
        let case = self.scene.book.as_ref()?.cases.get(case)?;
        let there = case.places.get(place)?;
        let path = self.map.lane(there.lane)?;
        let road = &self.map.paths[path];
        let out_of_junction = |u: &f64| {
            let at = self
                .net
                .locate(road.curve.point(*u), Some(road.curve.heading(*u)));
            at.is_some_and(|p| p.junction.is_none() && p.lane == Some(there.lane))
        };
        let (from, to) = (road.at_station(there.from), road.at_station(there.to));
        let mut stations = (0..).map(|i| from + 1.0 + f64::from(i));
        let u = stations.find(|u| *u >= to || out_of_junction(u))?;
        let most = case.trigger.speed_kmh[1] / 3.6 - 0.1;
        (u < to).then(|| (path, u, (0.95 * road.speed_at(u + 60.0)).min(most)))
    }

    /// Dựng sẵn cảnh cho cách `case` ở chỗ `place`, người chơi đứng ở `scenario_start`: đặt vai, rải dòng xe, rồi dọn xe chen giữa họ và chỗ xảy ra. Chỉ gọi
    /// lúc mở cảnh. False là không đặt được.
    pub fn rehearse(&mut self, case: usize, place: usize, player: Player) -> bool {
        if !self.stage_actors(case, player) {
            return false;
        }
        self.populate(Some(player));
        let there = self.scene.book.as_ref();
        let there = there.and_then(|b| b.cases.get(case)?.places.get(place).copied());
        let (Some(there), Some(me)) = (there, self.me()) else {
            return false;
        };
        let road = &self.map.paths[me.path];
        let end = road.at_station(there.at.unwrap_or(there.from + 60.0)) + 15.0;
        let path = |c: &crate::traffic::Car| c.act.is_some().then_some(c.path);
        let theirs: Vec<_> = self.cars.iter().filter_map(path).collect();
        let between = |c: &crate::traffic::Car| {
            // Vai diễn ở làn bên cũng cần đường trống để giữ khoảng với người chơi, không thì nối đuôi xe trước và bị vượt mất.
            let end = if c.path == me.path {
                end
            } else if theirs.contains(&c.path) {
                me.u + CLEAR_LANE
            } else {
                return false;
            };
            c.act.is_none() && c.u > me.u - 5.0 && c.u < end
        };
        self.cars.retain(|c| !between(c));
        // `populate` cho mọi xe chạy đều theo làn của nó, còn vai diễn thì đi cùng người chơi, cả khi họ đang đứng yên.
        for car in self.cars.iter_mut().filter(|c| c.act.is_some()) {
            car.v = me.v;
        }
        self.bikes = self.cars.iter().filter(|c| c.ride.is_some()).count();
        self.dirty = true;
        self.force_scenario(vec![case]);
        true
    }

    /// Đặt sẵn xe cho vai của cách `case`, quanh người chơi đang đứng ở đầu quãng, và giữ khoảng với họ tới lúc bắt đầu. Chỉ gọi khi dựng cảnh, trước khi
    /// người chơi nhìn thấy đường. False là không đặt được.
    fn stage_actors(&mut self, case: usize, player: Player) -> bool {
        self.player = Some(player);
        let Some(book) = self.scene.book.clone() else {
            return false;
        };
        let (Some(me), Some(case)) = (self.me(), book.cases.get(case)) else {
            return false;
        };
        for role in &case.roles {
            let (gap, bike, beside) = match role {
                Role::Person {} => continue,
                Role::CarAhead { gap } => (gap, false, false),
                Role::CarBeside { gap } => (gap, false, true),
                Role::BikeAtKerb { gap } => (gap, true, false),
            };
            // Xe máy không quá 50 km/h, người chơi có thể nhanh hơn: đặt xa để lúc họ thôi tăng tốc vẫn còn đủ khoảng.
            let gap = gap[0] + if bike { 0.8 } else { 0.3 } * (gap[1] - gap[0]);
            let mut lane = me.lane;
            if beside {
                let path = &self.map.paths[me.path];
                let other = path.beside.iter().flatten().next().map(|b| b.path);
                let Some(PathKind::Lane(id)) = other.map(|p| self.map.paths[p].kind) else {
                    return false;
                };
                lane = id;
            }
            let model = if bike { "xe_so" } else { "sedan" };
            let half = self
                .spec
                .find(model)
                .map_or(2.2, |k| self.spec.vehicles[k].length / 2.0);
            let path = &self.map.paths[me.path];
            let s = path.station(me.u + me.half + gap + half);
            let Some(id) = self.place(model, lane, s, me.v) else {
                return false;
            };
            let quickest = |a: &usize, b: &usize| {
                let speed = |d: usize| self.spec.drivers[d].speed;
                speed(*a).total_cmp(&speed(*b))
            };
            let driver = (0..self.spec.drivers.len()).max_by(quickest);
            if let Some(car) = self.car_mut(id) {
                car.driver = driver.unwrap_or(car.driver);
                car.act = Some(Act {
                    keep: Some(gap),
                    ..Act::default()
                });
            }
        }
        true
    }
}
