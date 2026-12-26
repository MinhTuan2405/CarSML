//! Chọn ô kế tiếp và bước: né người khác, né vật cản, giữ khoảng với người đi trước.

use super::ways::{ALONG, Cell, MOST_ASIDE, RADIUS, SHOULDERS, SLANT_COST, Way, Ways};
use super::{Doing, People, TOUCH, Walker, around, is_road};
use crate::road::curve::{direction, flat_distance, heading_of, right_of, wrap};
use crate::traffic::Body;
use crate::traffic::sim::{TICK, Traffic};
use crate::vehicle::Vec3;

/// Nhìn trước chừng này hàng khi có người gần, và khi không có ai.
const FAR: usize = 16;
const NEAR: usize = 6;
/// Người trong tầm này (m) thì phải tính tới.
const AWARE: f64 = 6.0;
/// Hai người cách nhau ít nhất chừng này, tính giữa hai tâm, m [ước]: chỗ hẹp thì cả hai nghiêng vai mà lách, thân người dày khoảng 0,3 m. Chỗ rộng
/// thì `choose` giữ khoảng thoải mái hơn nhiều.
const APART: f64 = SHOULDERS + 0.01;
/// Đi sau người cùng chiều thì giữ chừng này, m [ước].
const BEHIND: f64 = 0.75;
/// Tăng tốc, giảm tốc khi đi bộ, m/s² [ước].
const SPEED_UP: f64 = 1.5;
const SLOW_DOWN: f64 = 3.0;
/// Xoay người nhanh nhất, rad/s [ước].
const TURN: f64 = 4.0;
/// Lệch khỏi chỗ thích đi một mét thì kém dễ chịu chừng này, m mỗi hàng.
const HABIT: f32 = 0.05;
/// Bị chặn chừng này giây thì bước sang bên; chừng này thì quay lại tìm đường khác.
const SIDESTEP: f64 = 0.5;
const TURN_BACK: f64 = 4.0;
const GIVE_WAY: f64 = 15.0;
/// Hai tốp gặp nhau ở chỗ hẹp: mỗi chiều được ưu tiên chừng này giây rồi đổi, chiều kia lùi ra [ước]. Ưu tiên theo từng người thì một đám lẫn lộn
/// không ai chịu ai, kẹt mãi.
const TURNS: f64 = 20.0;
/// Lùi ra tới hàng rộng ít nhất chừng này, m.
const LAY_BY: f64 = 1.0;
/// Đã được qua đường mà chừng này giây chưa bước khỏi vỉa hè thì trả lượt.
const GIVE_UP_KERB: f64 = 2.0;
/// Nhìn vào khúc hẹp xa chừng này hàng.
const LOOK_THROUGH: i32 = 100;

fn own_speed(people: &People, w: &Walker) -> f64 {
    let kind = &people.kinds[w.kind];
    w.pace * if w.hurry { kind.fast } else { kind.slow }
}

impl Traffic {
    pub(super) fn walk_one(&self, ways: &Ways, people: &People, w: &mut Walker) {
        self.held_up_at_the_kerb(ways, people, w);
        if w.next.is_none() {
            self.decide(ways, people, w);
        }
        let usual = own_speed(people, w);
        let Some(next) = w.next else {
            w.v = (w.v - SLOW_DOWN * TICK).max(0.0);
            if w.v < 0.2 {
                w.v = 0.0;
            }
            return;
        };
        let target = ways.ways[w.way].point(next);
        let to = Vec3::new(target.x - w.at.x, 0.0, target.z - w.at.z);
        let left = to.length();
        if left < 1e-6 {
            (w.cell, w.next) = (next, None);
            return;
        }
        let ahead = to * (1.0 / left);
        let mut want = usual;
        for o in around(people, w.id, w.at, 2.5) {
            let gap = o.at - w.at;
            let along = gap.dot(ahead);
            let aside = (gap - ahead * along).length();
            if along > 0.0 && aside < APART {
                // Đã bị chặn mà tới được ô kế trước khi chạm người này thì cứ bước: `way_round` chỉ chọn ô như thế, đứng lại là cả đám đứng mãi.
                let touch = along - (APART * APART - aside * aside).sqrt();
                if w.blocked >= SIDESTEP && touch > left {
                    continue;
                }
                let same_way = o.velocity().dot(ahead) > 0.1;
                let room = along - if same_way { BEHIND } else { APART + 0.05 };
                want = want.min((o.velocity().dot(ahead).max(0.0) + room / 0.6).max(0.0));
            }
        }
        w.v = want.clamp(w.v - SLOW_DOWN * TICK, w.v + SPEED_UP * TICK);
        let step = (w.v * TICK).min(left);
        let mut at = w.at + ahead * step;
        let part = if step >= left { 1.0 } else { step / left };
        at.y = w.at.y + (target.y - w.at.y) * part;
        let pushes = |o: &Walker| {
            let now = flat_distance(o.at, at);
            now < APART && now < flat_distance(o.at, w.at)
        };
        let blocker = around(people, w.id, at, APART)
            .find(|o| pushes(o))
            .map(|o| o.id);
        let car_ahead = self.is_run_over(w, at);
        let stopped = blocker.is_some() || car_ahead || w.v < 0.05;
        if blocker.is_some() || car_ahead {
            w.v = 0.0;
        } else {
            w.at = at;
            if step >= left {
                (w.cell, w.next) = (next, None);
            }
        }
        if stopped {
            w.blocked += TICK;
            self.give_way(ways, people, w);
        } else {
            w.blocked = (w.blocked - TICK).max(0.0);
        }
        let turn = wrap(heading_of(ahead) - w.heading);
        w.heading += turn.clamp(-TURN * TICK, TURN * TICK);
    }

    /// Chiều này đang được ưu tiên ở chỗ hẹp.
    fn has_the_turn(&self, party: i32) -> bool {
        ((self.time / TURNS) as i64 % 2 == 0) == (party > 0)
    }

    /// Có người đi ngược trong vài mét trước mặt.
    fn faces_someone(&self, way: &Way, people: &People, w: &Walker) -> bool {
        let party = w.party();
        around(people, w.id, w.at, 5.0).any(|o| {
            o.way == w.way
                && o.doing == Doing::Walk
                && o.party() != party
                && way.rows_between(w.cell.0, o.cell.0) * party >= -1
        })
    }

    /// Hàng rộng gần nhất phía sau để lùi ra; mỗi người lùi một quãng khác nhau cho khỏi dồn một chỗ.
    fn lay_by(&self, way: &Way, w: &Walker) -> Option<usize> {
        let start = 4 + (w.id % 4) as i32 * 3;
        let behind = (start..start + 40).map_while(|n| way.step(w.cell.0, -w.dir * n));
        behind.into_iter().find(|&row| way.widest(row) >= LAY_BY)
    }

    /// Bị chặn: bước sang bên phải mình, lâu hơn thì lùi ra hay quay lại.
    fn give_way(&self, ways: &Ways, people: &People, w: &mut Walker) {
        if w.blocked < SIDESTEP {
            return;
        }
        if w.blocked > GIVE_UP_KERB && self.step_back_from_kerb(ways, w) {
            w.blocked = 0.0;
            return;
        }
        let way = &ways.ways[w.way];
        let stuck = self.time - w.mark.1;
        if stuck > TURN_BACK
            && w.back.is_none()
            && !is_road(ways, w.way)
            && !self.has_the_turn(w.dir)
            && self.faces_someone(way, people, w)
            && let (Some(row), Some(cell)) = (self.lay_by(way, w), ways.join(w.way, w.at))
        {
            w.back = Some((row, self.time + 1.5 * TURNS));
            w.mark = (w.at, self.time);
            (w.blocked, w.cell, w.next, w.dir) = (0.0, cell, Some(cell), -w.dir);
            return;
        }
        if stuck > GIVE_WAY
            && !is_road(ways, w.way)
            && let Some(cell) = ways.join(w.way, w.at)
        {
            (w.blocked, w.cell) = (0.0, cell);
            w.dir = -w.dir;
            self.choose_way_back(ways, people, w);
            w.next = Some(cell);
            return;
        }
        w.next = self.way_round(ways, people, w).or(w.next);
        if let Some(cell) = w.next {
            w.cell = cell;
        }
    }

    /// Một ô quanh đây mà đi thẳng tới được, không ai đứng và không tiến gần ai hơn: ưu tiên bên phải mình, rồi tới phía trước.
    fn way_round(&self, ways: &Ways, people: &People, w: &Walker) -> Option<Cell> {
        let way = &ways.ways[w.way];
        let center = way.nearest_row(w.at, w.cell.0);
        let bin = way.bin_at((w.at - way.rows[center].at).dot(way.rows[center].out)) as i32;
        let (ahead, right) = (direction(w.heading), right_of(w.heading));
        let others: Vec<Vec3> = around(people, w.id, w.at, 1.5).map(|o| o.at).collect();
        let mut best: Option<(f64, Cell)> = None;
        for row in (-1..=1).filter_map(|by| way.step(center, by)) {
            for to in (bin - 4..=bin + 4).filter(|b| (0..way.bins as i32).contains(b)) {
                let cell = (row, to as usize);
                if !way.is_free(cell) {
                    continue;
                }
                let (at, step) = (way.point(cell), way.point(cell) - w.at);
                let long = flat_distance(way.point(cell), w.at);
                // Đi một quãng mà không lúc nào tiến lại gần ai trong tầm chạm.
                let free = others.iter().all(|&o| {
                    let part = ((o - w.at).dot(step) / (long * long).max(1e-9)).clamp(0.0, 1.0);
                    flat_distance(w.at + step * part, o) >= APART.min(flat_distance(w.at, o)) - 1e-9
                        && flat_distance(at, o) >= APART
                });
                let score = step.dot(right) + 0.6 * step.dot(ahead) - 0.3 * long;
                if long > 0.05
                    && free
                    && best.is_none_or(|b| score > b.0)
                    && ways.is_clear(w.at, at)
                {
                    best = Some((score, cell));
                }
            }
        }
        best.map(|b| b.1)
    }

    /// Tới một ô: đã tới nơi, tới chỗ qua đường, hay đi tiếp ô nào.
    pub(super) fn decide(&self, ways: &Ways, people: &People, w: &mut Walker) {
        if is_road(ways, w.way) {
            self.decide_on_the_road(ways, people, w);
            return;
        }
        if let Some((row, until)) = w.back {
            let way = &ways.ways[w.way];
            let there = way.rows_between(w.cell.0, row) == 0;
            let clear = self.has_the_turn(w.party()) || !self.faces_someone(way, people, w);
            if self.time > until || (there && clear) {
                w.back = None;
            } else if there {
                return;
            }
        }
        // Đã đứng chờ thì đứng yên đó: chọn lại chỗ theo người bên cạnh thì hai người cứ đổi chỗ cho nhau, và đồng hồ chờ không chạy.
        if w.doing == Doing::Wait && w.back.is_none() && !w.legs.is_empty() {
            self.wait_to_cross(ways, people, w);
            return;
        }
        let goal = match w.legs.first() {
            _ if w.back.is_some() => (w.back.map_or(0, |b| b.0), None),
            Some(&(crossing, from)) => {
                let landing = ways.crossings[crossing].landings[from];
                let away = ways.ways[landing.0].rows_between(w.cell.0, landing.1);
                if away.abs() > 14 {
                    (landing.1, None)
                } else {
                    let spot = self.waiting_spot(ways, people, w, crossing, from);
                    (spot.0, Some(spot.1))
                }
            }
            None => (w.goal.1.0, Some(w.goal.1.1)),
        };
        let way = &ways.ways[w.way];
        let rows = way.rows_between(w.cell.0, goal.0);
        if rows == 0 {
            let bin = goal.1.unwrap_or(w.cell.1);
            let beside = (bin as i32 - w.cell.1 as i32).signum();
            let to = (w.cell.0, (w.cell.1 as i32 + beside) as usize);
            // Không tới được đúng ô thì đứng đây cũng được, miễn là ở sát bờ khi chờ qua đường.
            if beside != 0 && way.is_free(to) && w.blocked < TURN_BACK / 2.0 {
                w.next = Some(to);
                return;
            }
            if w.legs.is_empty() {
                w.done = true;
            } else {
                self.wait_to_cross(ways, people, w);
            }
            return;
        }
        w.doing = Doing::Walk;
        w.asks = false;
        w.dir = rows.signum();
        if self.waits_at_the_mouth(way, people, w) {
            if self.time - w.mark.1 > 2.5 * TURNS {
                self.choose_way_back(ways, people, w);
            }
            return;
        }
        let habit = way.aside(0) + w.habit * (way.bins - 1) as f64 * super::ways::ASIDE;
        // Xe người chơi đỗ trên vỉa hè thì đi vòng.
        let parked = self
            .player
            .filter(|p| p.velocity.length() < 0.3 && flat_distance(p.body.at, w.at) < 12.0);
        let walls: Vec<Body> = parked.iter().map(|p| p.body).collect();
        w.next = self.choose(
            way,
            people,
            w,
            rows.unsigned_abs() as usize,
            goal.1,
            habit,
            &walls,
        );
        if w.next.is_none() {
            w.blocked += TICK;
            if w.blocked > TURN_BACK {
                w.blocked = 0.0;
                self.choose_way_back(ways, people, w);
            }
        }
    }

    /// Trước mặt là khúc chỉ lọt một người: đứng ngoài chờ khi có người đang đi ngược ra, hay khi đến lượt người chờ ở đầu kia.
    fn waits_at_the_mouth(&self, way: &Way, people: &People, w: &Walker) -> bool {
        if way.neck(w.cell.0) != 0 {
            return false;
        }
        let row = |n: i32| way.step(w.cell.0, w.dir * n);
        let Some(start) = (1..=4).find(|&n| row(n).is_some_and(|r| way.neck(r) != 0)) else {
            return false;
        };
        let neck = row(start).map_or(0, |r| way.neck(r));
        let inside = |n: &i32| row(*n).is_some_and(|r| way.neck(r) == neck);
        let end = start + (start..start + LOOK_THROUGH).take_while(inside).count() as i32;
        let reach = f64::from(end + 5) * ALONG;
        around(people, w.id, w.at, reach).any(|o| {
            if o.way != w.way || o.dir == w.dir || o.doing != Doing::Walk {
                return false;
            }
            let ahead = way.rows_between(w.cell.0, o.cell.0) * w.dir;
            let waiting = (end..end + 5).contains(&ahead) && o.back.is_none();
            (start..end).contains(&ahead) || (waiting && self.has_the_turn(o.dir))
        })
    }

    /// Ô kế tiếp trên đường dễ đi nhất trong vài mét tới. `rows` là số hàng còn lại tới đích, `bin` là ô ngang của đích; `walls` là các xe đứng
    /// chắn. Không có đường thì trả không.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn choose(
        &self,
        way: &Way,
        people: &People,
        w: &Walker,
        rows: usize,
        bin: Option<usize>,
        habit: f64,
        walls: &[Body],
    ) -> Option<Cell> {
        let speed = own_speed(people, w);
        let others: Vec<(Vec3, Vec3)> = around(people, w.id, w.at, AWARE)
            .map(|o| (o.at, o.velocity()))
            .collect();
        let look = if others.is_empty() && walls.is_empty() {
            NEAR
        } else {
            FAR
        };
        let look = look.min(rows);
        const NONE: f32 = f32::INFINITY;
        let mut cost = vec![NONE; way.bins];
        let mut first = vec![w.cell.1; way.bins];
        cost[w.cell.1] = 0.0;
        let mut last = w.cell.0;
        for n in 1..=look {
            let Some(row) = way.step(w.cell.0, w.dir * n as i32) else {
                break;
            };
            let from_row = last;
            last = row;
            let mut next = vec![NONE; way.bins];
            let mut from = first.clone();
            let time = n as f64 * ALONG / speed;
            let reach = n * MOST_ASIDE as usize;
            for b in w.cell.1.saturating_sub(reach)..(w.cell.1 + reach + 1).min(way.bins) {
                if !way.is_free((row, b)) {
                    continue;
                }
                let mut best = (NONE, w.cell.1);
                for by in -MOST_ASIDE..=MOST_ASIDE {
                    let Some(&before) = usize::try_from(b as i32 + by)
                        .ok()
                        .and_then(|f| cost.get(f))
                    else {
                        continue;
                    };
                    if before == NONE
                        || !way.can_step((from_row, (b as i32 + by) as usize), w.dir, -by)
                    {
                        continue;
                    }
                    let c = before + SLANT_COST[by.unsigned_abs() as usize];
                    if c < best.0 {
                        best = (
                            c,
                            if n == 1 {
                                b
                            } else {
                                first[(b as i32 + by) as usize]
                            },
                        );
                    }
                }
                if best.0 == NONE {
                    continue;
                }
                let at = way.point((row, b));
                // Đang đứng sát xe thì cho đi dọc theo hay ra xa.
                let too_near = |wall: &Body| {
                    wall.distance(at) < (RADIUS + TOUCH + 0.08).min(wall.distance(w.at) - 0.01)
                };
                if walls.iter().any(too_near) {
                    continue;
                }
                let mut here = HABIT * (way.aside(b) - habit).abs() as f32;
                for (there, velocity) in &others {
                    // Đoán người kia đi thẳng tiếp; đoán xa quá thì không còn tin được.
                    let away = flat_distance(*there + *velocity * time.min(4.0), at);
                    here += match away {
                        d if d < APART + 0.03 => 3.0,
                        d if d < 2.0 * RADIUS + 0.05 => 0.8,
                        d if d < 0.7 => 0.4,
                        d if d < 0.95 => 0.08,
                        _ => 0.0,
                    };
                }
                next[b] = best.0 + here;
                from[b] = best.1;
            }
            (cost, first) = (next, from);
        }
        let end = |b: usize| {
            cost[b]
                + if look == rows && bin.is_some() {
                    0.5 * (b as f32 - bin.unwrap_or(b) as f32).abs()
                } else {
                    way.cost(w.dir, (last, b))
                }
        };
        let best = (0..way.bins).min_by(|&a, &b| end(a).total_cmp(&end(b)))?;
        let row = way.step(w.cell.0, w.dir)?;
        (end(best) < NONE).then_some((row, first[best]))
    }
}
