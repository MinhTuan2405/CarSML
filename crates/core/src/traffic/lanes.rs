//! Đổi làn: khi nào muốn (vào đúng làn trước chỗ rẽ, hết làn, vượt xe chậm, về làn ngoài), khi nào an toàn, và diễn ra thế nào.

use super::body::Body;
use super::follow::{self, Style};
use super::map::PathId;
use super::sim::{Ahead, Slot, TICK, Traffic, Who, Why};
use super::spawn::ROUND_THE_BLOCK;
use crate::road::curve::{direction, right_of, wrap};
use crate::road::data::Class;
use serde::{Deserialize, Serialize};

/// Mỗi xe nghĩ lại về làn sau chừng này nhịp.
const THINK: u64 = 10;
/// Bật xi nhan ít nhất chừng này giây rồi mới bắt đầu dịch sang, để người lái phía sau kịp thấy [ước]. Lõi không có kiểu đổi làn khẩn cấp
/// nào được bỏ qua mức này: gặp vật cản thì xe phanh, rồi mới xin sang như mọi lần. Thêm kiểu ấy thì phải ghi một `Event`.
const WARN: f64 = 3.0;
/// Xe khác phải phanh hơn mức này (m/s²) thì không chen vào.
const SAFE_BRAKE: f64 = 2.0;
const MUST_BRAKE: f64 = 2.6;
/// Lợi về gia tốc phải hơn mức này (m/s²) thì mới bõ đổi làn.
const WORTH: f64 = 0.35;
/// Trên đường cao tốc, xe thích về làn ngoài.
const KEEP_OUT: f64 = 0.3;
/// Trước chỗ rẽ chừng này mét thì không sang làn sai hướng nữa.
const STAY: f64 = 700.0;
/// Người chơi lái như một tài xế bình thường, khi tính xem có kịp phanh không.
pub(super) const PLAYER_STYLE: Style = Style {
    accel: 1.5,
    brake: 2.0,
    hard_brake: 7.0,
    headway: 1.2,
    gap: 3.0,
};

/// Một lần đổi làn đang diễn ra. Xe đã thuộc về làn mới, còn lệch ngang và trượt dần về tim làn.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Change {
    pub from: PathId,
    /// Lệch ngang của tim làn cũ so với tim làn mới.
    pub width: f64,
    done: f64,
    /// Mất ít nhất chừng này giây và chừng này mét.
    seconds: f64,
    metres: f64,
}

impl Change {
    pub fn offset(&self) -> f64 {
        self.width * (1.0 - ease(self.done))
    }

    /// Đi thêm `step` mét; trả true khi đã vào hẳn làn mới.
    pub fn go(&mut self, step: f64) -> bool {
        self.done += (step / self.metres).min(if step > 0.0 { TICK / self.seconds } else { 0.0 });
        self.done >= 1.0
    }

    /// Chạy tới tốc độ này thì vẫn đánh lái gắt nhất được; nhanh hơn thì quãng đổi làn dài ra.
    pub fn sharpest(&self) -> f64 {
        self.metres / self.seconds
    }

    /// Phần đổi làn xong được trên mỗi mét, ở tốc độ `v`.
    fn rate(&self, v: f64) -> f64 {
        (1.0 / (self.seconds * v.max(0.1))).min(1.0 / self.metres)
    }
}

/// Bậc năm: gia tốc ngang bằng 0 ở hai đầu, nên bánh lái không giật.
fn ease(t: f64) -> f64 {
    let t = t.clamp(0.0, 1.0);
    t * t * t * (10.0 - 15.0 * t + 6.0 * t * t)
}

/// Ý định đổi làn, đang bật xi nhan.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Wish {
    /// 0 trái, 1 phải.
    pub side: usize,
    since: f64,
    /// Phải đổi, không thì hết đường hoặc sai hướng.
    must: bool,
}

/// Sang làn bên thì thế nào.
struct Look {
    path: PathId,
    u: f64,
    /// Gia tốc của mình ở làn đó.
    mine: f64,
    /// Gia tốc mà xe sau ở làn đó mất đi.
    cost: f64,
    safe: bool,
}

impl Traffic {
    /// Quãng ngắn nhất để sang làn, khi chạy chậm.
    pub(super) fn change_distance(&self, i: usize) -> f64 {
        9.0 + 2.0 * self.half(i)
    }

    pub(super) fn choose_lanes(&mut self) {
        for i in 0..self.cars.len() {
            if self.is_bike(i) {
                continue;
            }
            if (self.tick + u64::from(self.cars[i].id)).is_multiple_of(THINK) {
                self.choose_lane(i);
            }
        }
    }

    fn choose_lane(&mut self, i: usize) {
        let map = self.map.clone();
        let car = &self.cars[i];
        let path = &map.paths[car.path];
        if car.change.is_some() || car.grant.is_some() || car.why == Why::Hit || car.act.is_some() {
            return;
        }
        let wish = self.wish(i);
        if wish.is_none() {
            // Làn này không tới được đích cũ và cũng không còn chỗ đổi: đi theo làn, chọn đích khác.
            let lost = map.next(car.kind, car.exit, car.path).is_none();
            if !path.is_dead_end() && (lost || self.missed_the_turn(i)) {
                self.choose_other_exit(i);
            }
            self.cars[i].wish = None;
            return;
        }
        let (side, must) = wish.unwrap();
        let since = match car.wish {
            Some(w) if w.side == side => w.since,
            _ => self.time,
        };
        let car = &mut self.cars[i];
        car.wish = Some(Wish { side, since, must });
        car.signal = [-1, 1][side];
        if self.time - since >= WARN {
            self.begin_change(i, side, must);
        }
    }

    /// Không còn đủ chỗ sang làn phải sang, mà đi tiếp từ làn này thì phải vòng cả khối phố mới quay lại được: coi như lỡ chỗ rẽ. Giữ đích cũ thì xe vòng
    /// lại đúng đoạn ngắn ấy, lỡ lần nữa, có khi chạy vòng mãi và làm tắc luôn khối phố.
    pub(super) fn missed_the_turn(&self, i: usize) -> bool {
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        let (side, _, cost) = self.map.wanted_side(car.kind, car.exit, car.path);
        let stay = self.map.after(car.kind, car.exit, car.path);
        if side == 0 || stay - cost < ROUND_THE_BLOCK.0 {
            return false;
        }
        // Xe máy thì chỉ hỏi khi đã ở sát vạch.
        let beside = path.beside[usize::from(side > 0)];
        self.is_bike(i) || beside.is_none_or(|b| b.to - car.u <= self.change_distance(i))
    }

    /// Muốn sang bên nào, và có bắt buộc không.
    fn wish(&self, i: usize) -> Option<(usize, bool)> {
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        let half = self.half(i);
        let need = self.change_distance(i).max(car.v * 5.0);
        let (side, count, cost) = self.map.wanted_side(car.kind, car.exit, car.path);
        let stay = self.map.after(car.kind, car.exit, car.path);
        if side != 0 && stay - cost > 1.0 {
            let side = usize::from(side > 0);
            if let Some(beside) = path.beside[side] {
                let left = beside.to - car.u;
                let start = count as f64 * (250.0 + 14.0 * car.v);
                let fits = left > self.change_distance(i);
                if fits && (left < start || path.is_dead_end() || stay.is_infinite()) {
                    return Some((side, true));
                }
            }
        }
        if path.is_dead_end() || self.time < car.settled_at {
            return None;
        }
        // Người chơi hay xe hỏng đứng chắn làn thì ra khỏi làn đã, đúng hướng hay không tính sau.
        let blocked = car.still > 3.0 && matches!(self.root(car), Why::Player | Why::Scripted);
        let here = if blocked {
            0.0
        } else {
            self.lane_accel(i, car.path, car.u)
        };
        let mut best: Option<(f64, usize)> = None;
        for side in 0..2 {
            let Some(beside) = path.beside[side] else {
                continue;
            };
            let other = &self.map.paths[beside.path];
            let after = self.map.after(car.kind, car.exit, beside.path);
            let left = beside.to - car.u;
            if other.is_dead_end()
                || after.is_infinite()
                || left < if blocked { need } else { 2.0 * need + half }
                || (after > stay + 1.0 && left < STAY && !blocked)
            {
                continue;
            }
            let look = self.look(i, side, false, false)?;
            let bias = match (path.class, side) {
                (Class::Expressway, 0) => KEEP_OUT,
                (Class::Expressway, _) => -WORTH - KEEP_OUT / 2.0,
                _ => 0.0,
            };
            let politeness = self.spec.drivers[car.driver].politeness;
            let gain = look.mine - here - politeness * look.cost - WORTH - bias;
            if gain > 0.0 && look.mine > -0.3 && best.is_none_or(|b| gain > b.0) {
                best = Some((gain, side));
            }
        }
        best.map(|b| (b.1, false))
    }

    /// Gia tốc của xe `i` nếu nó ở `path`, tâm ở `u`: chỉ tính đường trống và xe trước.
    fn lane_accel(&self, i: usize, path: PathId, u: f64) -> f64 {
        let car = &self.cars[i];
        let w = self.half_width(i);
        let want = self.cruise(i).max(0.1);
        match self.ahead(i, path, u, (-w, w), self.reach(car.v)) {
            None => follow::free(&car.style, car.v, want),
            Some(a) => follow::follow(&car.style, car.v, want, a.gap, a.slot.v, a.slot.slowing),
        }
    }

    /// `rude`: không xét người chơi ở phía sau, chỉ cho vai diễn (`cut_in`).
    fn look(&self, i: usize, side: usize, must: bool, rude: bool) -> Option<Look> {
        let car = &self.cars[i];
        let here = &self.map.paths[car.path];
        let beside = here.beside[side]?;
        let u = self.map.paths[beside.path].at_station(here.station(car.u));
        let (half, w) = (self.half(i), self.half_width(i));
        let mine = self.lane_accel(i, beside.path, u);
        let limit = if must {
            MUST_BRAKE + (car.still / 20.0).min(1.4)
        } else {
            SAFE_BRAKE
        };
        // Khoảng cách phải đủ rộng để sau đó không ai sát mức phải phanh gấp; chờ lâu thì chịu hẹp hơn.
        let calm = |style: Style| Style {
            hard_brake: style.hard_brake.min(5.0 + (car.still / 15.0).min(1.5)),
            ..style
        };
        let front = self.ahead(i, beside.path, u, (-w, w), self.reach(car.v));
        let mut safe = mine > -limit
            && front.is_none_or(|f| {
                f.gap > 0.6 * car.style.gap
                    && car.v <= follow::safe(&calm(car.style), f.gap, f.slot.v, car.dt)
            });
        // Không chui vào sau lưng người chơi đang đứng.
        safe &= front.is_none_or(|f| f.slot.who != Who::Player || f.slot.v > 1.0 || f.gap > 60.0);
        let mut cost: f64 = 0.0;
        // Xe gần nhất phía sau có thể đang sang làn khác: khi nó đi khỏi thì tới lượt xe sau nó, có khi là người chơi đang chạy nhanh.
        let nearest = self.behind(i, beside.path, u, false);
        let staying = self.behind(i, beside.path, u, true);
        let both = nearest
            .into_iter()
            .chain(staying.filter(|s| nearest.is_none_or(|n| n.0.who != s.0.who)))
            .filter(|s| !(rude && s.0.who == Who::Player));
        for (slot, distance) in both {
            let gap = distance - half - slot.half;
            let (style, now, dt) = match slot.who {
                Who::Car(k) => (self.cars[k].style, self.cars[k].a, self.cars[k].dt),
                Who::Player | Who::Walker { .. } => (PLAYER_STYLE, 0.0, TICK),
            };
            let want = slot.v.max(3.0);
            let then = follow::follow(&style, slot.v, want, gap, car.v, 0.0);
            cost = cost.max(now - then);
            // Người chơi không biết xe này đã chờ lâu, nên không bắt họ phanh hơn mức thường.
            let limit = if slot.who == Who::Player {
                SAFE_BRAKE
            } else {
                limit
            };
            safe &= gap > 0.8 * style.gap
                && then > -limit
                && slot.v <= follow::safe(&calm(style), gap, car.v, dt);
        }
        Some(Look {
            path: beside.path,
            u,
            mine,
            cost,
            safe,
        })
    }

    /// Xe gần nhất phía sau chỗ `u` của `path`, kể cả ở các đường dẫn vào nó. `staying` thì không kể xe đang rời làn ấy.
    pub(super) fn behind(
        &self,
        i: usize,
        path: PathId,
        u: f64,
        staying: bool,
    ) -> Option<(Slot, f64)> {
        const FAR: f64 = 180.0;
        let mut open = vec![(path, 0.0)];
        let mut best: Option<(Slot, f64)> = None;
        while let Some((p, base)) = open.pop() {
            let found = self.slots[p].iter().rev().find(|s| {
                let leads_here = p == path
                    || match s.who {
                        Who::Car(k) => {
                            let next = &self.map.paths[p].next;
                            next.len() == 1
                                || self.next_path(k, p).is_some_and(|n| {
                                    n == path || self.map.paths[n].next.contains(&path)
                                })
                        }
                        Who::Player => true,
                        Who::Walker { .. } => false,
                    };
                let leaving = matches!(s.who, Who::Car(k) if self.cars[k].path != p);
                s.who != Who::Car(i)
                    && !matches!(s.who, Who::Walker { .. })
                    && !self.slot_is_bike(s)
                    && !(staying && leaving)
                    && leads_here
                    && (p != path || s.u <= u)
            });
            if let Some(slot) = found {
                let distance = base + u - slot.u;
                if best.is_none_or(|b| distance < b.1) {
                    best = Some((*slot, distance));
                }
            } else {
                for &q in &self.map.paths[p].previous {
                    let base = base + self.map.paths[q].length();
                    if base - self.map.paths[q].length() + u < FAR {
                        open.push((q, base));
                    }
                }
            }
        }
        best.filter(|b| b.1 < FAR)
    }

    fn begin_change(&mut self, i: usize, side: usize, must: bool) {
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        let beside = path.beside[side].unwrap();
        let seconds = self.spec.drivers[car.driver].change_seconds;
        let need = self.change_distance(i).max(car.v * seconds * 1.15 + 3.0);
        if car.u < beside.from || car.u + need > beside.to {
            return;
        }
        if let Some(look) = self.look(i, side, must, false).filter(|l| l.safe) {
            self.change_over(i, look, seconds);
        }
    }

    /// Bắt đầu sang làn `look`, mất `seconds` giây. False là vướng xe trước hay xe máy, chưa đi được.
    fn change_over(&mut self, i: usize, mut look: Look, seconds: f64) -> bool {
        let car = &self.cars[i];
        let metres = self.change_distance(i);
        let to = &self.map.paths[look.path].curve;
        // Ở chỗ làn vừa mở thêm, tim hai làn không song song: cùng lý trình mà lệch nhau tới vài chục cm theo chiều dọc. Lấy đúng chỗ ngang
        // thân xe, kẻo xe nhảy lên một đoạn.
        let along = (car.trail.at - to.point(look.u)).dot(direction(to.heading(look.u)));
        if along.abs() > 0.03 {
            look.u = to.project(car.trail.at, look.u - 2.0, look.u + 2.0).0;
        }
        let width = (car.trail.at - to.point(look.u)).dot(right_of(to.heading(look.u)));
        let change = Change {
            from: car.path,
            width,
            done: 0.0,
            seconds,
            metres,
        };
        let (half, w) = (self.half(i), self.half_width(i));
        let front = self.ahead(i, car.path, car.u, (-w, w), self.reach(car.v));
        if front.is_some_and(|f| !self.passes(i, &change, car.u, car.v, &f, 0.45)) {
            return false;
        }
        if !self.clear_of_bikes(i, look.path, look.u, width) {
            return false;
        }
        let wide = (width.min(0.0) - w - 0.2, width.max(0.0) + w + 0.2);
        let slot = Slot {
            u: look.u,
            half,
            lo: -1.6,
            hi: 1.6,
            wide,
            soon: wide,
            v: car.v,
            slowing: 0.0,
            who: Who::Car(i),
        };
        let slots = &mut self.slots[look.path];
        slots.insert(slots.partition_point(|s| s.u < slot.u), slot);
        let car = &mut self.cars[i];
        car.path = look.path;
        car.u = look.u;
        car.change = Some(change);
        car.wish = None;
        true
    }

    /// **Luật được nới có chủ ý, chỉ cho vai diễn của `scenario/`**: xe `i` tạt sang làn người chơi mà không báo đủ `WARN` giây và không xét người chơi có
    /// phải phanh hay không; `scenario` đã tính trước rằng họ còn tránh kịp. Với mọi xe khác thì vẫn phải đủ khoảng như một lần đổi làn thường.
    pub(super) fn cut_in(&mut self, i: usize, side: usize, seconds: f64) -> bool {
        match self.rude_look(i, side, seconds) {
            Some(look) => self.change_over(i, look, seconds),
            None => false,
        }
    }

    /// Tạt sang ngay bây giờ có được không, không kể người chơi.
    pub(super) fn may_cut_in(&self, i: usize, side: usize, seconds: f64) -> bool {
        self.rude_look(i, side, seconds).is_some_and(|look| {
            let to = &self.map.paths[look.path].curve;
            let width =
                (self.cars[i].trail.at - to.point(look.u)).dot(right_of(to.heading(look.u)));
            self.clear_of_bikes(i, look.path, look.u, width)
        })
    }

    fn rude_look(&self, i: usize, side: usize, seconds: f64) -> Option<Look> {
        let car = &self.cars[i];
        let beside = self.map.paths[car.path].beside[side]?;
        let need = self.change_distance(i).max(car.v * seconds * 1.15 + 3.0);
        let fits = car.u >= beside.from && car.u + need <= beside.to;
        self.look(i, side, false, true).filter(|l| fits && l.safe)
    }

    /// Bật xi nhan của vai diễn, giữ tới khi sang xong.
    pub(super) fn show_signal(&mut self, i: usize, side: usize) {
        let since = self.time;
        let must = false;
        let car = &mut self.cars[i];
        car.wish = Some(Wish { side, since, must });
        car.signal = [-1, 1][side];
    }

    /// Xe `i` đang sang làn thì có lách qua được `front` ở làn cũ không, kể cả khi xe đó phanh êm tới dừng. Cho thân xe đi thử tới khi
    /// qua khỏi, trên đúng đường cong của làn cũ.
    pub(super) fn passes(
        &self,
        i: usize,
        change: &Change,
        u: f64,
        v: f64,
        front: &Ahead,
        room: f64,
    ) -> bool {
        const STEP: f64 = 0.4;
        let car = &self.cars[i];
        let half = self.half(i);
        let gap = front.gap + front.slot.v.max(0.0).powi(2) / (2.0 * SAFE_BRAKE);
        let from = &self.map.paths[change.from].curve;
        let heading = |along: f64| from.heading((u + along).min(from.length()));
        // Quá cuối làn thì coi như đường đi thẳng tiếp.
        let at = |x: f64, along: f64| {
            let beyond = (u + along - from.length()).max(0.0);
            let on = from.point(u + along - beyond);
            on + direction(heading(along)) * beyond + right_of(heading(along)) * x
        };
        let slot = &front.slot;
        let there = gap + half + slot.half;
        // Xe dài ở khúc cong nằm chéo so với làn. Xe đang sang làn thì `lo`, `hi` đã tính cả phần chéo.
        let askew = match slot.who {
            Who::Car(k) if self.cars[k].change.is_none() => {
                wrap(self.cars[k].trail.heading - heading(front.gap + half + slot.half))
            }
            _ => 0.0,
        };
        let obstacle = Body {
            at: at((slot.lo + slot.hi) / 2.0, there),
            heading: heading(there) + askew,
            half_length: slot.half + room,
            half_width: (slot.hi - slot.lo) / 2.0 + room,
        };
        let mut change = *change;
        let rate = change.rate(v);
        let side = |c: &Change| c.offset() - c.width;
        let mut trail = car.trail;
        let mut along = 0.0;
        while along < gap + 2.0 * (half + slot.half) && change.done < 1.0 {
            along += STEP;
            change.done += STEP * rate;
            trail.pull(at(side(&change), along));
            let body = Body {
                at: trail.at,
                heading: trail.heading,
                half_length: half,
                half_width: self.half_width(i),
            };
            if body.overlaps(&obstacle) {
                return false;
            }
        }
        true
    }

    /// Chọn xe sẽ nhường cho từng xe đang ở cuối làn tăng tốc.
    pub(super) fn find_helpers(&mut self) {
        self.helps.clear();
        self.helps.resize(self.cars.len(), None);
        for i in 0..self.cars.len() {
            let car = &self.cars[i];
            if car.ride.is_some() {
                continue;
            }
            let path = &self.map.paths[car.path];
            let Some(wish) = car.wish.filter(|w| w.must && path.is_dead_end()) else {
                continue;
            };
            let Some(beside) = path.beside[wish.side] else {
                continue;
            };
            let u = self.map.paths[beside.path].at_station(path.station(car.u));
            let slots = &self.slots[beside.path];
            let helper = slots.iter().rev().find_map(|s| {
                let Who::Car(k) = s.who else { return None };
                if self.is_bike(k) {
                    return None;
                }
                let gap = u - s.u - s.half - self.half(i);
                let brake = (s.v * s.v - 25.0) / (2.0 * gap.max(0.1));
                // Đã đứng sát bên hông thì không nhường được nữa: đi tiếp, để xe sau nhường.
                let room = gap > 0.9 * self.cars[k].style.gap;
                (room && gap < 320.0 && brake < self.help_brake(i)).then_some(k)
            });
            if let Some(k) = helper {
                self.helps[k] = Some(i);
            }
        }
    }

    /// Xe trên làn chính chịu phanh tới mức nào để nhường; càng chờ lâu càng được nhường nhiều.
    fn help_brake(&self, waiting: usize) -> f64 {
        1.1 + (self.cars[waiting].still / 15.0).min(1.4)
    }

    pub(super) fn speed_to_help(&self, i: usize, helped: usize, want: f64) -> f64 {
        let (car, other) = (&self.cars[i], &self.cars[helped]);
        let from = &self.map.paths[other.path];
        let u = self.map.paths[car.path].at_station(from.station(other.u));
        let gap = u - self.half(helped) - car.u - self.half(i);
        // Còn xa thì cứ lăn tới; tới gần thì dừng hẳn sau nó nếu nó đang đứng.
        let speed = other.v.max(if gap > 25.0 { 4.0 } else { 0.0 });
        let a = follow::follow(&car.style, car.v, want.max(0.1), gap, speed, 0.0);
        car.v + a.max(-self.help_brake(helped)) * car.dt
    }

    /// Đang ở làn tăng tốc: giữ khoảng với xe sẽ ở trước mình bên làn chính.
    pub(super) fn speed_to_merge(&self, i: usize, want: f64) -> Option<f64> {
        let car = &self.cars[i];
        let wish = car.wish?;
        let path = &self.map.paths[car.path];
        let beside = path.beside[wish.side]?;
        if beside.to - car.u > 250.0 || car.v < 3.0 {
            return None;
        }
        let u = self.map.paths[beside.path].at_station(path.station(car.u));
        let w = self.half_width(i);
        let front = self.ahead(i, beside.path, u, (-w, w), 80.0)?;
        let a = follow::follow(
            &car.style,
            car.v,
            want.max(0.1),
            front.gap.max(0.5),
            front.slot.v,
            front.slot.slowing,
        );
        Some(car.v + a.max(-1.0) * car.dt)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::road::{LaneId, Network};
    use crate::traffic::spec::Spec;
    use crate::traffic::{Body, Player};
    use std::sync::Arc;

    fn read(path: &str) -> String {
        let root = env!("CARGO_MANIFEST_DIR");
        std::fs::read_to_string(format!("{root}/../../data/{path}")).unwrap()
    }

    /// Lỗi V04-04: xe đứng ở cuối làn nhập chỉ xét chiếc gần nhất phía sau. Chiếc ấy đang sang làn trong, và ngay sau nó người chơi chạy 75 km/h: xe
    /// tách ra đúng lúc người chơi tới.
    #[test]
    fn sees_the_player_behind_a_car_that_is_leaving_the_lane() {
        let net = Arc::new(Network::from_json(&read("roads/ha_noi_hai_phong_01.json")).unwrap());
        let spec = Spec::from_toml(&read("traffic/vehicles.toml")).unwrap();
        let mut t = Traffic::new(net, spec, 1);
        let segment = t.net.segment_index("ct_1").unwrap();
        let lane = |lane| LaneId { segment, lane };
        t.place("postvan", lane(3), 308.0, 0.0).unwrap();
        t.place("suv", lane(2), 298.0, 2.4).unwrap();
        let (van, leaving) = (0, 1);
        let middle = t.cars[leaving].path;
        t.fill_slots();
        t.begin_change(leaving, 0, true);
        assert_ne!(t.cars[leaving].path, middle, "xe này phải đang rời làn");
        let curve = t.map.paths[middle].curve.clone();
        let mut safe = |player: Option<(f64, f64)>| {
            t.player = player.map(|(u, v)| Player {
                body: Body {
                    at: curve.point(u),
                    heading: curve.heading(u),
                    half_length: 2.48,
                    half_width: 0.94,
                },
                velocity: direction(curve.heading(u)) * v,
            });
            t.fill_slots();
            t.look(van, 0, true, false).unwrap().safe
        };
        assert!(safe(None), "không có ai phía sau thì được sang");
        assert!(
            !safe(Some((251.0, 20.8))),
            "người chơi tới nơi trong ba giây"
        );
        assert!(safe(Some((120.0, 8.0))), "người chơi còn xa và chậm");
    }
}
