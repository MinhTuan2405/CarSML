//! Qua đường: lúc nào được bước xuống, xe phải thấy gì, và làm gì khi có xe tới quá gần.

use super::spawn::Avoid;
use super::ways::{ALONG, ASIDE, Cell, CrossLane, Crossing, RADIUS, Way, Ways};
use super::{Doing, Go, People, TOUCH, Walker, around};
use crate::road::curve::{direction, flat_distance, heading_of, right_of, wrap};
use crate::signals::Light;
use crate::traffic::Body;
use crate::traffic::bike::TURNING;
use crate::traffic::map::{PathId, PathKind};
use crate::traffic::sim::{Slot, TICK, Traffic, Who, Why};
use crate::vehicle::Vec3;

/// Xe do máy lái còn dừng được trước chỗ qua đường bằng lực phanh êm này (m/s²) thì mới bước xuống; người chơi thì đòi êm hơn, vì
/// không biết họ có phanh hay không. [ước]
const GENTLE: f64 = 2.0;
const GENTLE_PLAYER: f64 = 1.5;
/// Người lái cần chừng này giây mới đạp phanh [ước].
const REACTION: f64 = 0.3;
const REACTION_PLAYER: f64 = 1.0;
/// Dư ra chừng này giây khi tính giờ qua hết đường [ước].
const SPARE: f64 = 2.0;
/// Qua giữa đoạn thì phải qua khỏi làn trước khi xe tới chừng này giây [ước].
const GAP: f64 = 1.5;
/// Đứng chờ ở vạch lâu hơn mức này (giây) thì xe còn dừng êm được phải nhường [ước]: không có đèn, và có đèn mà vướng xe rẽ.
const ASK: f64 = 6.0;
const ASK_AT_LIGHTS: f64 = 1.5;
/// Chờ mãi không qua được thì đi đường khác, giây [ước]: giữa đoạn, và ở vạch (hơn một chu kỳ đèn).
const GIVE_UP: f64 = 40.0;
const GIVE_UP_AT_ZEBRA: f64 = 150.0;
/// Giữa đường mà xe đứng chắn trước mặt: sau chừng này giây thì lùi mà vòng, tìm lối cách nhiều nhất chừng ấy hàng; chừng này giây vẫn không có lối
/// thì quay về bờ cũ. [ước]
const BACK_OUT: f64 = 0.5;
const BACK_ROWS: i32 = 12;
const GIVE_UP_ON_THE_ROAD: f64 = 8.0;
/// Xe đang phanh hơn mức này (m/s²) mới dừng kịp thì người chưa vào phần đường nó sẽ quét qua sẽ không vào.
const TOO_HARD: f64 = 3.5;
/// Vạch đi bộ rộng nhất, m; dùng để tính xe qua hết vạch mất bao lâu.
const LONGEST_ZEBRA: f64 = 4.0;
/// Xe bị người qua đường chặn cộng lại lâu hơn mức này (giây) thì người mới tới nhường nó một lượt [ước].
const LET_CARS_GO: f64 = 8.0;
/// Xe đứng đầu hàng lỡ chừng này giây đèn xanh, vì bất cứ lý do gì, thì không theo phiên nữa: người ở lại tới khi nó đi [ước]. Pha xanh ngắn nhất là 18
/// giây, nên đây là trọn một pha.
const OVERDUE: f64 = 17.0;
/// Đang đứng chờ mà chỗ khác tốt hơn chừng này (tính như `waiting_spot`, m) thì mới dời sang [ước].
const WORTH_MOVING: f64 = 0.5;
/// Người đã qua khỏi mép làn chừng này, m, thì xe làn đó được đi.
const PAST: f64 = 0.35;
/// Nhìn xe tới từ xa nhất chừng này, m.
const FAR: f64 = 110.0;

impl Crossing {
    /// Lệch ngang so với tim đường của một điểm trên chỗ qua đường, dương là bên phải.
    fn x_of(&self, way: &Way, at: Vec3) -> f64 {
        let (a, b) = (&way.rows[0], &way.rows[way.rows.len() - 1]);
        a.s + (at - a.at).dot((b.at - a.at).normalized())
    }

    /// Hình chữ nhật của phần nằm trên lòng đường.
    fn area(&self, way: &Way) -> Body {
        let (a, b) = (&way.rows[0], &way.rows[way.rows.len() - 1]);
        let middle = (self.stages[0].0 + self.stages[self.stages.len() - 1].1) / 2.0;
        Body {
            at: a.at + (b.at - a.at).normalized() * (middle - a.s),
            heading: heading_of(a.out),
            half_length: self.half,
            half_width: self.width() / 2.0,
        }
    }
}

/// Quãng từ `x` tới hết quãng lòng đường `stage`, đi theo chiều `dir`.
fn until_far_side(c: &Crossing, x: f64, dir: i32, stage: usize) -> f64 {
    let (lo, hi) = c.stages[stage];
    if dir > 0 { hi - x } else { x - lo }
}

/// Người `w` bước tới `at` thì xe `body` chạy `v` m/s không dừng kịp, hoặc người đâm vào xe đang đứng.
fn would_hit(body: Body, v: f64, w: &Walker, at: Vec3) -> bool {
    let reach = v * REACTION + v * v / (2.0 * TOO_HARD);
    let swept = Body {
        at: body.at + direction(body.heading) * (reach / 2.0),
        half_length: body.half_length + reach / 2.0,
        ..body
    };
    let then = swept.distance(at);
    // Xe đang đứng thì đi sát qua được; `choose` đã chọn lối còn hở hơn mức này.
    let room = if v < 0.3 { TOUCH + 0.04 } else { 0.15 };
    then < RADIUS + room && then < swept.distance(w.at)
}

fn dir_from(side: usize) -> i32 {
    if side == 0 { 1 } else { -1 }
}

impl Traffic {
    /// Người đã tới bờ: đứng chờ, được thì bước xuống.
    pub(super) fn wait_to_cross(&self, ways: &Ways, people: &People, w: &mut Walker) {
        let Some(&(crossing, from)) = w.legs.first() else {
            return;
        };
        let c = &ways.crossings[crossing];
        let way = &ways.ways[c.way];
        let dir = dir_from(from);
        if w.doing != Doing::Wait {
            (w.doing, w.blocked) = (Doing::Wait, 0.0);
        }
        // Chỉ về 0 khi sang tới nơi hay đổi đường: trả lượt mãi (`step_back_from_kerb`) thì vẫn phải tới lúc đi đường khác.
        w.waited += TICK;
        let across = (way.rows[way.rows.len() - 1].at - way.rows[0].at) * f64::from(dir);
        let turn = wrap(heading_of(across) - w.heading);
        w.heading += turn.clamp(-4.0 * TICK, 4.0 * TICK);
        // Còn người đứng chờ ngay trước mặt thì chưa bước được, nên chưa giữ đường.
        let ahead = across.normalized();
        let behind_someone = around(people, w.id, w.at, 1.0).any(|o| {
            let to = o.at - w.at;
            let along = to.dot(ahead);
            o.doing == Doing::Wait && along > 0.1 && (to - ahead * along).length() < 2.0 * RADIUS
        });
        if !behind_someone
            && let Some(until) = self.may_cross(ways, people, w, crossing, dir, None)
            && let Some(cell) = ways.join(c.way, w.at)
        {
            let mut on = w.clone();
            (on.way, on.cell, on.dir) = (c.way, cell, dir);
            on.go = Some(Go {
                crossing,
                until: Some(until),
            });
            (on.doing, on.asks, on.blocked) = (Doing::Cross, false, 0.0);
            self.decide_on_the_road(ways, people, &mut on);
            // Có xe đứng chắn hết vạch thì ở lại trên vỉa hè.
            if on.next.is_some() {
                on.next = Some(cell);
                *w = on;
                return;
            }
        }
        let ask = if c.guards.is_empty() {
            ASK
        } else {
            ASK_AT_LIGHTS
        };
        w.asks = c.zebra.is_some()
            && w.waited > ask
            && self.lights_let(c, 0.0)
            && !self.lets_a_car_go(c, 0.0, w.waited);
        let patience = if c.zebra.is_some() {
            GIVE_UP_AT_ZEBRA
        } else {
            GIVE_UP
        };
        if w.waited > patience {
            (w.waited, w.asks) = (0.0, false);
            self.choose_other_way(ways, people, w, Avoid::Crossing(crossing));
        }
    }

    /// Người bị đám đông chắn ở mép bờ. Bờ bên này: được bước xuống rồi mà đèn không còn đủ lâu nữa thì ở lại; phải hỏi mỗi nhịp, vì người bị chặn
    /// vẫn giữ ô kế đã chọn từ trước. Bờ bên kia: đã lên bờ là tới nơi, kẻo lách qua lách lại thì chân lại thò xuống lòng đường.
    pub(super) fn held_up_at_the_kerb(&self, ways: &Ways, people: &People, w: &mut Walker) {
        let (Some(go), Some(&(_, from))) = (w.go, w.legs.first()) else {
            return;
        };
        let c = &ways.crossings[go.crossing];
        let Some(until) = go.until.filter(|_| !c.guards.is_empty()) else {
            return;
        };
        let x = c.x_of(&ways.ways[c.way], w.at);
        let last = if from == 0 { c.stages.len() - 1 } else { 0 };
        if until_far_side(c, x, dir_from(from), last) < 0.0 {
            if w.blocked > 0.0 {
                arrive(ways, c, w);
            }
            return;
        }
        let time = until_far_side(c, x, dir_from(from), until) / crossing_speed(people, w, c);
        if !self.lights_let(c, time + SPARE / 2.0) {
            self.step_back_from_kerb(ways, w);
        }
    }

    /// Đã nhận lượt qua mà còn đứng trên vỉa hè vì bị người khác chặn: trả lượt, chờ lại.
    pub(super) fn step_back_from_kerb(&self, ways: &Ways, w: &mut Walker) -> bool {
        let (Some(go), Some(&(_, from))) = (w.go, w.legs.first()) else {
            return false;
        };
        let c = &ways.crossings[go.crossing];
        let x = c.x_of(&ways.ways[c.way], w.at);
        let last = c.stages.len() - 1;
        let on_kerb = if from == 0 {
            x < c.stages[0].0
        } else {
            x > c.stages[last].1
        };
        let way = c.landings[from].0;
        match ways.join(way, w.at) {
            Some(cell) if on_kerb => {
                (w.way, w.cell, w.next, w.go) = (way, cell, Some(cell), None);
                (w.doing, w.hurry) = (Doing::Wait, false);
                true
            }
            _ => false,
        }
    }

    /// Chỗ đứng chờ: sát bờ, nửa vạch bên tay phải mình để người đi ngược còn lối lên, chưa ai đứng.
    pub(super) fn waiting_spot(
        &self,
        ways: &Ways,
        people: &People,
        w: &Walker,
        crossing: usize,
        from: usize,
    ) -> (usize, usize) {
        let c = &ways.crossings[crossing];
        let (landing, over) = (&ways.ways[c.landings[from].0], &ways.ways[c.way]);
        let row = c.landings[from].1;
        let reach = over.aside(over.bins - 1);
        let wish = -f64::from(dir_from(from)) * reach * (0.25 + 0.6 * w.habit);
        let rows = (reach / ALONG).ceil() as i32;
        let discomfort =
            |r: usize, b: usize| (landing.rows[r].s - c.s - wish).abs() + 1.5 * landing.aside(b);
        let mut best = ((row, 0), f64::INFINITY);
        for r in (-rows..=rows).filter_map(|by| landing.step(row, by)) {
            let aside = landing.rows[r].s - c.s;
            if landing.rows[r].segment != c.segment || aside.abs() > reach + 0.01 {
                continue;
            }
            for b in 0..landing.bins.min((1.5 / ASIDE) as usize) {
                if !landing.is_free((r, b)) {
                    continue;
                }
                let p = landing.point((r, b));
                let taken = around(people, w.id, p, 2.0 * RADIUS + 0.1).any(|o| o.v < 0.3);
                let score = discomfort(r, b) + if taken { 10.0 } else { 0.0 };
                if score < best.1 {
                    best = ((r, b), score);
                }
            }
        }
        // Đang đứng chờ thì ô dưới chân là của mình, có ai sát bên cũng vậy. Coi nó là "có người" thì hai người đứng gần nhau cùng dời, rồi cứ đổi chỗ
        // cho nhau mãi. Chỗ khác phải hơn hẳn mới dời.
        let stays = w.doing == Doing::Wait
            && w.way == c.landings[from].0
            && discomfort(w.cell.0, w.cell.1) < best.1 + WORTH_MOVING;
        if stays { w.cell } else { best.0 }
    }

    /// Đang trên chỗ qua đường: chọn ô kế, dừng ở dải phân cách, hoặc đã sang tới bờ kia.
    pub(super) fn decide_on_the_road(&self, ways: &Ways, people: &People, w: &mut Walker) {
        let (Some(mut go), Some(&(_, from))) = (w.go, w.legs.first()) else {
            return;
        };
        let c = &ways.crossings[go.crossing];
        let way = &ways.ways[c.way];
        let dir = dir_from(from);
        w.dir = dir;
        let kerb = if dir > 0 {
            c.stages[c.stages.len() - 1].1
        } else {
            -c.stages[0].0
        };
        let x = way.rows[w.cell.0].s * f64::from(dir);
        let left = ((kerb + 0.6 - x) / ALONG).ceil();
        if left <= 0.0 {
            if !arrive(ways, c, w) {
                w.next = way_ashore(ways, c, w);
            }
            return;
        }
        let soon = way.rows[w.cell.0].s + f64::from(dir) * 2.0 * ALONG;
        let entering = c.stages.iter().position(|s| soon > s.0 && soon < s.1);
        let beyond = |stage: usize| {
            go.until
                .is_none_or(|u| if dir > 0 { stage > u } else { stage < u })
        };
        if let Some(stage) = entering.filter(|&s| beyond(s)) {
            go.until = self.may_cross(ways, people, w, go.crossing, dir, Some(stage));
            w.go = Some(go);
            if go.until.is_none() {
                if w.doing != Doing::Refuge {
                    (w.doing, w.waited) = (Doing::Refuge, 0.0);
                }
                w.waited += TICK;
                let ask = if c.guards.is_empty() {
                    ASK
                } else {
                    ASK_AT_LIGHTS
                };
                w.asks = w.waited > ask && self.lights_let(c, 0.0);
                w.next = None;
                return;
            }
            w.asks = false;
        }
        w.doing = Doing::Cross;
        w.hurry = !c.guards.is_empty() || self.someone_comes(ways, people, c, w, dir);
        let area = c.area(way).grown(3.0);
        let still = |b: &Body, v: f64| v < 0.3 && b.overlaps(&area);
        let mut walls: Vec<Body> = self.near_bodies(area.at, 25.0, &still);
        walls.dedup();
        let side = -f64::from(dir) * way.aside(way.bins - 1) * 0.5;
        w.next = self.choose(way, people, w, left as usize, None, side, &walls);
        if w.next.is_none() {
            w.blocked += TICK;
            if w.blocked > BACK_OUT {
                w.next = self.back_out(way, people, w, left as usize, side, &walls);
            }
            // Xe nhường mình mà mình đợi xe thì hai bên đợi nhau mãi. Lùi một bước thì hết thấy xe chắn ở cuối tầm nhìn, bước lên lại thấy: nhích qua
            // nhích lại như thế cũng là đứng.
            let paces = self.time - w.mark.1 > GIVE_UP_ON_THE_ROAD;
            if w.next.is_none() && (w.blocked > GIVE_UP_ON_THE_ROAD || paces) {
                (w.blocked, w.mark) = (0.0, (w.at, self.time));
                self.head_for(ways, w, from);
            }
        }
    }

    /// Xe dừng sát trước mặt thì từ ô đang đứng không bước chéo qua đầu hay đuôi nó được nữa: lùi một hàng, nếu lùi vài hàng thì có lối vòng.
    fn back_out(
        &self,
        way: &Way,
        people: &People,
        w: &Walker,
        left: usize,
        habit: f64,
        walls: &[Body],
    ) -> Option<Cell> {
        let mut from = w.clone();
        let mut first = None;
        for n in 1..=BACK_ROWS {
            from.cell.0 = way.step(w.cell.0, -w.dir * n)?;
            from.at = way.point(from.cell);
            let blocked = |b: &Body| b.distance(from.at) < RADIUS + TOUCH;
            if !way.is_free(from.cell) || walls.iter().any(blocked) {
                return None;
            }
            let first = *first.get_or_insert(from.cell);
            let rows = left + n as usize;
            if self
                .choose(way, people, &from, rows, None, habit, walls)
                .is_some()
            {
                return Some(first);
            }
        }
        None
    }

    /// Thân các xe, kể cả người chơi, quanh một chỗ mà `counts(thân, tốc độ)` cho qua.
    fn near_bodies(&self, at: Vec3, reach: f64, counts: &dyn Fn(&Body, f64) -> bool) -> Vec<Body> {
        let cars = self
            .cars
            .iter()
            .filter(|c| flat_distance(c.trail.at, at) < reach);
        let cars = cars.map(|c| (self.body(c), c.v));
        let player = self.player.map(|p| (p.body, p.velocity.length()));
        let player = player.filter(|p| flat_distance(p.0.at, at) < reach);
        cars.chain(player)
            .filter(|(b, v)| counts(b, *v))
            .map(|b| b.0)
            .collect()
    }

    /// Bước vào chỗ này thì một xe đang tới sẽ không dừng kịp, hoặc đâm vào xe đang đứng. Người đã ở trong phần đường đó thì cứ đi cho qua. Trên vỉa hè
    /// thì chỉ xét xe người chơi: xe máy lái không bao giờ lên đó.
    pub(super) fn is_run_over(&self, w: &Walker, at: Vec3) -> bool {
        self.player.is_some_and(|p| {
            self.is_near(p.body.at, w) && would_hit(p.body, p.velocity.length(), w, at)
        }) || ((w.go.is_some() || w.is_stray()) && self.cars_run_over(w, at))
    }

    fn is_near(&self, p: Vec3, w: &Walker) -> bool {
        flat_distance(p, w.at) < 60.0 && (p.y - w.at.y).abs() < 3.0
    }

    /// Như trên, chỉ xét xe do máy lái.
    pub(super) fn cars_run_over(&self, w: &Walker, at: Vec3) -> bool {
        let mut near = self.cars.iter().filter(|c| self.is_near(c.trail.at, w));
        near.any(|c| would_hit(self.body(c), c.v, w, at))
    }

    /// Có xe đang chạy tới mà mình đi thong thả thì chưa qua hết.
    fn someone_comes(
        &self,
        ways: &Ways,
        people: &People,
        c: &Crossing,
        w: &Walker,
        dir: i32,
    ) -> bool {
        let way = &ways.ways[c.way];
        let kind = &people.kinds[w.kind];
        let x = c.x_of(way, w.at);
        let last = if dir > 0 { c.stages.len() - 1 } else { 0 };
        let time = until_far_side(c, x, dir, last) / (kind.slow * w.pace);
        let lanes = c.lanes.iter().filter(|l| !passed(l, x, dir));
        let cars = lanes
            .flat_map(|l| self.oncoming(l))
            .any(|(d, v)| v > 1.0 && d < v * (time + 1.0));
        cars || self.player.is_some_and(|p| {
            let v = p.velocity.length();
            let area = c.area(way);
            let closer = area.distance(p.body.at + p.velocity * 0.5) < area.distance(p.body.at);
            v > 1.0 && closer && area.distance(p.body.at) < v * (time + 1.0) + p.body.half_length
        })
    }

    /// Các xe do máy lái sắp tới chỗ qua đường trên làn này: (từ mũi xe tới mép gần, tốc độ). Âm là mũi đã vào.
    fn oncoming(&self, lane: &CrossLane) -> Vec<(f64, f64)> {
        let mut out = Vec::new();
        let mut open: Vec<(PathId, f64)> = vec![(lane.path, lane.near)];
        while let Some((path, near)) = open.pop() {
            for slot in &self.slots[path] {
                let Who::Car(k) = slot.who else { continue };
                if path == lane.path && slot.u - slot.half > lane.far + 0.1 {
                    continue;
                }
                let leads_here = path == lane.path
                    || match self.map.paths[path].kind {
                        PathKind::Link(_) => true,
                        PathKind::Lane(_) => self
                            .next_path(k, path)
                            .is_some_and(|n| self.leads(n, lane.path)),
                    };
                // Chưa có quyền vào nút thì xe còn dừng ở vạch của nó.
                let held = self.map.paths[path].stop.is_some_and(|_| path != lane.path)
                    && self.cars[k].grant.is_none();
                if leads_here && !held {
                    out.push((near - slot.u - slot.half, slot.v));
                }
            }
            if near < FAR {
                for &p in &self.map.paths[path].previous {
                    open.push((p, near + self.map.paths[p].length()));
                }
            }
        }
        out
    }

    fn leads(&self, path: PathId, to: PathId) -> bool {
        path == to || self.map.paths[path].next.contains(&to)
    }

    /// Mọi hướng xe chạy ra vạch cùng đỏ, và còn đỏ thêm ít nhất `need` giây. Không có đèn thì luôn được.
    fn lights_let(&self, c: &Crossing, need: f64) -> bool {
        c.guards.iter().all(|&g| {
            let (light, until) = self.lights[g];
            light == Light::Red && until - self.time > need
        })
    }

    /// Bước xuống bây giờ có được không; được thì trả quãng lòng đường cuối cùng được qua một mạch. `from` là quãng sắp vào khi đang đứng giữa
    /// đường.
    fn may_cross(
        &self,
        ways: &Ways,
        people: &People,
        w: &Walker,
        crossing: usize,
        dir: i32,
        from: Option<usize>,
    ) -> Option<usize> {
        let c = &ways.crossings[crossing];
        let way = &ways.ways[c.way];
        let last = if dir > 0 { c.stages.len() - 1 } else { 0 };
        let first = from.unwrap_or(c.stages.len() - 1 - last);
        // Chỗ qua giữa đoạn hẹp: đợi người đi ngược lên bờ đã.
        let against = |o: &Walker| {
            o.go.is_some_and(|g| g.crossing == crossing)
                && o.legs.first().is_some_and(|l| dir_from(l.1) != dir)
        };
        if c.zebra.is_none() && from.is_none() && people.list.iter().any(against) {
            return None;
        }
        let speed = crossing_speed(people, w, c);
        let x = c.x_of(way, w.at);
        let need = |until: usize| until_far_side(c, x, dir, until) / speed + SPARE;
        if from.is_none() && self.lets_a_car_go(c, need(last), w.waited) {
            return None;
        }
        let try_until = |until: usize| {
            if !c.guards.is_empty() {
                // Đợi được một lần đỏ đủ dài để qua hết thì không dừng giữa chừng.
                if until != last && from.is_none() && c.window > need(last) {
                    return false;
                }
                if !self.lights_let(c, need(until)) {
                    return false;
                }
            }
            let (a, b) = (first.min(until), first.max(until));
            let mut lanes = c.lanes.iter().filter(|l| (a..=b).contains(&l.stage));
            lanes.all(|lane| {
                let far = if dir > 0 { lane.hi - x } else { x - lane.lo };
                self.lane_lets(c, lane, far / speed)
            }) && self.player_lets(c, way, need(until) - SPARE)
        };
        if try_until(last) {
            Some(last)
        } else {
            (first != last && try_until(first)).then_some(first)
        }
    }

    /// Mọi xe do máy lái trên làn này còn dừng êm được trước chỗ qua đường; ở giữa đoạn thì phải tới sau khi mình đã qua khỏi làn, `clear` giây
    /// nữa.
    fn lane_lets(&self, c: &Crossing, lane: &CrossLane, clear: f64) -> bool {
        self.oncoming(lane).into_iter().all(|(away, v)| {
            let stops =
                away > 0.2 && v * REACTION + v * v / (2.0 * GENTLE) + 0.7 * v.min(1.0) < away;
            let later = c.zebra.is_some() || v < 0.5 || away / v > clear + GAP;
            stops && later
        })
    }

    /// Như trên với xe người chơi, tính theo tốc độ thật. Xe đang đứng thì đi vòng quanh nó.
    fn player_lets(&self, c: &Crossing, way: &Way, clear: f64) -> bool {
        let Some(player) = self.player else {
            return true;
        };
        let (area, v) = (c.area(way), player.velocity.length());
        if v < 0.3 || (player.body.at.y - area.at.y).abs() > 3.0 {
            return true;
        }
        if area.grown(0.5).overlaps(&player.body) {
            return false;
        }
        let nose = player.body.at + player.velocity * (player.body.half_length / v);
        let away = area.distance(nose);
        let closer = area.distance(nose + player.velocity * 0.5) < away;
        let stops = v * REACTION_PLAYER + v * v / (2.0 * GENTLE_PLAYER) + 1.0 < away;
        let later = c.zebra.is_some() || away / v > clear + GAP;
        !closer || (stops && later)
    }

    /// Bị chạm giữa đường thì quay về bờ gần hơn, tới đó mới tính đi đâu tiếp; đang trên vỉa hè thì lùi vào phía nhà.
    pub(super) fn turn_to_nearer_side(&self, ways: &Ways, w: &mut Walker) {
        w.habit = 1.0;
        let Some(go) = w.go else { return };
        let c = &ways.crossings[go.crossing];
        let x = c.x_of(&ways.ways[c.way], w.at);
        let to_left = x - c.stages[0].0 < c.stages[c.stages.len() - 1].1 - x;
        self.head_for(ways, w, usize::from(!to_left));
    }

    /// Đang giữa đường: đi về bờ `side`, tới đó mới tính đi đâu tiếp.
    fn head_for(&self, ways: &Ways, w: &mut Walker, side: usize) {
        let Some(go) = &mut w.go else { return };
        let c = &ways.crossings[go.crossing];
        go.until = Some(if side == 0 { 0 } else { c.stages.len() - 1 });
        w.legs = vec![(go.crossing, 1 - side)];
        let (way, row) = c.landings[side];
        w.goal = (
            way,
            super::spawn::door_cell(&ways.ways[way], row).unwrap_or((row, 0)),
        );
    }

    /// Xe phải thấy người: mỗi làn mà người đang qua chưa đi khỏi có một chỗ bị chiếm ngang cả làn. Người chờ lâu ở vạch cũng đặt một chỗ, xe nào
    /// còn dừng êm được thì nhường.
    pub(in crate::traffic) fn place_walkers(&mut self) {
        if self.people.list.is_empty() {
            return;
        }
        let ways = self.people.ways.clone();
        for w in &self.people.list {
            let (crossing, dir) = match (w.go, w.legs.first()) {
                (Some(go), Some(leg)) => (go.crossing, dir_from(leg.1)),
                (None, Some(leg)) if w.asks => (leg.0, dir_from(leg.1)),
                _ => continue,
            };
            let c = &ways.crossings[crossing];
            let x = c.x_of(&ways.ways[c.way], w.at);
            let until = w.go.and_then(|g| g.until);
            for lane in &c.lanes {
                let allowed = until.is_some_and(|u| {
                    if dir > 0 {
                        lane.stage <= u
                    } else {
                        lane.stage >= u
                    }
                });
                // Đang đứng ngay trong làn, dù chiều nào, thì làn đó luôn bị chắn.
                let inside = w.go.is_some() && x > lane.lo - PAST && x < lane.hi + PAST;
                if !inside && (passed(lane, x, dir) || !(allowed || w.asks)) {
                    continue;
                }
                let slot = Slot {
                    u: (lane.near + lane.far) / 2.0,
                    half: c.half,
                    lo: -6.0,
                    hi: 6.0,
                    wide: (-6.0, 6.0),
                    soon: (-6.0, 6.0),
                    v: 0.0,
                    slowing: 0.0,
                    who: Who::Walker {
                        asks: !allowed && !inside,
                        soon: if inside || !allowed {
                            0
                        } else {
                            let away = if dir > 0 {
                                lane.lo - PAST - x
                            } else {
                                x - lane.hi - PAST
                            };
                            let speed = crossing_speed(&self.people, w, c).max(w.v);
                            (away.max(0.0) / speed / TICK) as u32
                        },
                    },
                };
                let slots = &mut self.slots[lane.path];
                let same = |s: &&mut Slot| {
                    (s.u - slot.u).abs() < 0.01 && matches!(s.who, Who::Walker { .. })
                };
                if let Some(there) = slots.iter_mut().find(same) {
                    if let (Who::Walker { asks: a, soon: m }, Who::Walker { asks: b, soon: n }) =
                        (there.who, slot.who)
                    {
                        // Người đã bước xuống được tính trước người còn xin; cùng loại thì ai tới sớm hơn.
                        there.who = match (a, b) {
                            (true, false) => slot.who,
                            (false, true) => there.who,
                            _ => Who::Walker {
                                asks: a,
                                soon: m.min(n),
                            },
                        };
                    }
                    continue;
                }
                let at = slots.partition_point(|s| s.u < slot.u);
                slots.insert(at, slot);
            }
        }
    }

    /// Xe này còn cách chỗ người qua đường `gap` mét có phải dừng không. Mũi đã vào, hay qua hết trước khi người tới làn này, thì đi cho qua; người
    /// mới chỉ xin nhường thì chỉ xe dừng êm được mới nhường.
    pub(in crate::traffic) fn heeds(&self, car: usize, who: Who, gap: f64) -> bool {
        let Who::Walker { asks, soon } = who else {
            return true;
        };
        let v = self.cars[car].v;
        let hardest = if asks { 1.2 * GENTLE } else { 7.0 };
        if gap <= 0.0 || v * v >= 2.0 * hardest * gap {
            return false;
        }
        // Đang đứng hay bò thì tính như đi 4 m/s sau một giây lấy đà.
        let through = gap + LONGEST_ZEBRA + 2.0 * self.half(car);
        let time = if v < 4.0 {
            1.0 + through / 4.0
        } else {
            through / v
        };
        time + GAP > f64::from(soon) * TICK
    }

    /// Người đang ở dưới lòng đường ngay trước đầu xe, theo hướng xe đang ôm: còn cách bao nhiêu mét. Chốt cuối cho xe đã vào quá vạch, khi chỗ chắn
    /// ngang làn của `place_walkers` không còn giữ nó lại nữa.
    pub(in crate::traffic) fn someone_before(&self, i: usize) -> Option<f64> {
        /// Dừng cách người chừng này, m [ước].
        const SHORT: f64 = 0.4;
        let car = &self.cars[i];
        let (half, wide) = (self.half(i), self.half_width(i) + RADIUS + 0.15);
        let ahead = direction(car.trail.heading);
        let reach = half + SHORT + 1.0 + car.v * car.v / 6.0;
        let gaps = self
            .people
            .list
            .iter()
            .filter(|w| w.go.is_some() || w.is_stray() || self.sticks_out(w))
            .filter_map(|w| {
                let to = w.at - car.trail.at;
                let along = to.dot(ahead);
                let aside = to.dot(right_of(car.trail.heading)) - car.bend * along * along / 2.0;
                let before =
                    along > half - 0.2 && along < reach && aside.abs() < wide && to.y.abs() < 2.0;
                before.then_some((along - half - RADIUS - SHORT).max(0.0))
            });
        gaps.chain(self.someone_under_the_nose(i))
            .min_by(f64::total_cmp)
    }

    /// Ô tô `i` đang rẽ mà đầu xe sẽ văng qua bó vỉa, tới chỗ có người đứng trên vỉa hè: còn đi được bao nhiêu mét. Tính bằng thân xe thật, vì đầu
    /// xe buýt chỉ thò ra ngoài lòng đường vài tấc ở vài mét cuối của đường rẽ.
    fn someone_under_the_nose(&self, i: usize) -> Option<f64> {
        /// Hở ít nhất chừng này, m `[ước]`, và dừng trước chỗ chạm chừng này: hơn một bước dò của `bodies_beyond`, kẻo xe nhích mãi tới khi chạm.
        const CLEAR: f64 = 0.05;
        const SHORT: f64 = 0.6;
        let car = &self.cars[i];
        if self.is_bike(i) {
            return None;
        }
        let grant = car.grant?;
        let position = grant.position(&self.map, car);
        if self.map.paths[grant.link].bearing.abs() < TURNING || position < -self.half(i) {
            return None;
        }
        let far = 2.0 + car.v * car.v / (2.0 * car.style.brake) + car.v;
        let near = |w: &&Walker| {
            w.go.is_none()
                && (w.at.y - car.trail.at.y).abs() < 2.0
                && flat_distance(w.at, car.trail.at) < self.half(i) + far + 2.0
        };
        let people: Vec<Vec3> = self.people.list.iter().filter(near).map(|w| w.at).collect();
        if people.is_empty() {
            return None;
        }
        let ours = self.bodies_beyond(i, position + far, self.half(i));
        let (here, first) = ours.first()?;
        let touches = |b: &Body, p: Vec3| b.distance(p) < RADIUS + CLEAR;
        // Đã sát người ấy rồi thì dừng không ích gì.
        let stands = |p: &Vec3| !touches(first, *p);
        let people: Vec<Vec3> = people.into_iter().filter(stands).collect();
        let touch = ours
            .iter()
            .find(|(_, b)| people.iter().any(|&p| touches(b, p)))?;
        Some((touch.0 - here - SHORT).max(0.0))
    }

    /// Vừa lên bờ mà bị đám đông chặn ngay ở mép: lượt qua đường đã hết nhưng thân người còn thò ra ngoài bó vỉa.
    fn sticks_out(&self, w: &Walker) -> bool {
        let way = &self.people.ways.ways[w.way];
        let row = &way.rows[w.cell.0];
        w.at.y - row.at.y < 2.0 && (w.at - row.at).dot(row.out) < RADIUS + 0.02
    }

    /// Có xe đứng đã lâu chỉ vì hết người này tới người khác qua chỗ này: để nó đi trước. Ở chỗ có đèn, xe rẽ và người qua đường được đi cùng một
    /// lúc trong chu kỳ, nên hai bên thay phiên: một chu kỳ người giữ lại cho xe, chu kỳ sau người đi. Ở phố tắc, chu kỳ của xe có thể rơi đúng lúc
    /// bên kia nút đầy, nên xe đã lỡ quá lâu thì được đi trước ở chu kỳ nào bên kia có chỗ, miễn là nó tới đây trước mình: ở phố tắc lúc nào cũng có
    /// một xe quá hạn, nhường hết thì không ai qua được. `need` là giây mình cần để qua hết, `waited` là mình đã chờ bao lâu.
    fn lets_a_car_go(&self, c: &Crossing, need: f64, waited: f64) -> bool {
        let leads_here = |k: usize| {
            let path = self.cars[k].path;
            let next = self.next_path(k, path);
            let over = c
                .lanes
                .iter()
                .any(|l| l.path == path || next.is_some_and(|n| self.leads(n, l.path)));
            over.then_some((path, next))
        };
        let Some(&guard) = c.guards.first() else {
            return (0..self.cars.len()).any(|k| {
                let car = &self.cars[k];
                car.why == Why::Walker && car.blocked > LET_CARS_GO && leads_here(k).is_some()
            });
        };
        let plan = c.zebra.and_then(|n| self.net.nodes[n].signals.as_ref());
        // Đèn xe chạy thẳng ra vạch đỏ tới lúc nào thì không đổi trong suốt lượt này, nên đánh số lượt theo lúc đó.
        let turn = plan.map_or(0, |p| {
            (self.lights[guard].1 / p.cycle() + 1e-6).floor() as i64
        });
        (0..self.cars.len()).any(|k| {
            let car = &self.cars[k];
            let kept = turn % 2 == 0 && car.kept > LET_CARS_GO;
            let overdue = car.held_up > OVERDUE
                && car.held_since < self.time - waited
                && !matches!(car.why, Why::Room(_));
            (kept || overdue)
                && leads_here(k).is_some_and(|(path, next)| {
                    // Xe đang đỏ ở chính vạch này thì người qua trước mũi nó không làm nó chậm thêm.
                    if c.lanes.iter().any(|l| l.path == path) {
                        return false;
                    }
                    next.is_none_or(|n| match self.lights[n] {
                        (Light::Green, _) => true,
                        (Light::Red, until) => until - self.time < need,
                        (Light::Yellow, _) => false,
                    })
                })
        })
    }
}

/// Đã lên bờ bên kia: đi tiếp trên vỉa hè. Trả false khi từ đây không bước sang ô nào của vỉa hè được.
fn arrive(ways: &Ways, c: &Crossing, w: &mut Walker) -> bool {
    let landing = c.landings[1 - w.legs[0].1].0;
    let Some(cell) = ways.join(landing, w.at) else {
        return false;
    };
    (w.way, w.cell, w.next, w.go) = (landing, cell, Some(cell), None);
    (w.doing, w.waited, w.hurry) = (Doing::Walk, 0.0, false);
    w.legs.remove(0);
    true
}

/// Đã lên bờ mà vật cản chắn mất lối sang vỉa hè: ô gần nhất trên chỗ qua đường đi thẳng tới được và có lối sang.
fn way_ashore(ways: &Ways, c: &Crossing, w: &Walker) -> Option<Cell> {
    let landing = c.landings[1 - w.legs[0].1].0;
    let way = &ways.ways[c.way];
    let rows = (-2..=2).filter_map(|by| way.step(w.cell.0, by));
    let cells = rows.flat_map(|r| (0..way.bins).map(move |b| (r, b)));
    let away = |cell: &Cell| flat_distance(way.point(*cell), w.at);
    cells
        .filter(|&cell| {
            let p = way.point(cell);
            way.is_free(cell) && ways.is_clear(w.at, p) && ways.join(landing, p).is_some()
        })
        .min_by(|a, b| away(a).total_cmp(&away(b)))
}

/// Người ở `x`, đi theo chiều `dir`, đã qua khỏi làn này.
fn passed(lane: &CrossLane, x: f64, dir: i32) -> bool {
    if dir > 0 {
        x > lane.hi + RADIUS + PAST
    } else {
        x < lane.lo - RADIUS - PAST
    }
}

/// Qua chỗ có đèn thì ai cũng đi nhanh hơn thường ngày.
pub(super) fn crossing_speed(people: &People, w: &Walker, c: &Crossing) -> f64 {
    let kind = &people.kinds[w.kind];
    w.pace
        * if c.guards.is_empty() {
            kind.slow
        } else {
            kind.fast
        }
}

/// Người kiểu này có lúc nào qua được chỗ này không.
pub(super) fn usable(people: &People, w: &Walker, c: &Crossing) -> bool {
    let longest = c.stages.iter().map(|s| s.1 - s.0 + 1.0).fold(0.0, f64::max);
    c.window > longest / crossing_speed(people, w, c) + SPARE + 1.0
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::road::Network;
    use crate::traffic::spec::Spec;
    use crate::traffic::walkers::WalkerKind;
    use std::sync::Arc;

    /// Tuyến đang chơi, không có ai; trả chỗ qua đường của `segment` ở nút `node`.
    fn empty(segment: &str, node: &str) -> (Traffic, usize) {
        let read = |path: &str| {
            let root = env!("CARGO_MANIFEST_DIR");
            std::fs::read_to_string(format!("{root}/../../data/{path}")).unwrap()
        };
        let net = Network::from_json(&read("roads/ha_noi_hai_phong_01.json")).unwrap();
        let spec = Spec::from_toml(&read("traffic/vehicles.toml")).unwrap();
        let mut t = Traffic::new(Arc::new(net), spec, 1);
        t.open_sidewalks(WalkerKind::read(&read("people/models.json")).unwrap(), &[]);
        t.set_people(0);
        let segment = t.net.segment_index(segment).unwrap();
        let node = t.net.nodes.iter().position(|n| n.id == node);
        let here = |c: &Crossing| c.segment == segment && c.zebra == node;
        let crossing = t.people.ways.crossings.iter().position(here).unwrap();
        (t, crossing)
    }

    /// Một người đứng cạnh chỗ qua đường này, sắp sang bờ bên kia.
    fn someone_at(t: &mut Traffic, crossing: usize) {
        let ways = t.people.ways.clone();
        let c = &ways.crossings[crossing];
        let id = t
            .place_walker("nguoi_nam_tre", (c.segment, 1, c.s), 0.5)
            .unwrap();
        let there = if c.s > 60.0 { c.s - 40.0 } else { c.s + 40.0 };
        assert!(t.send_walker(id, (c.segment, -1, there)));
    }

    /// Lỗi V04-04, mức Ùn tắc seed 14: xe được thả vào giữa làn khuất, 8,7 m/s, ngay trước người đang qua đường. Chỗ chắn của người ấy bị bỏ qua vì
    /// "không còn dừng kịp".
    #[test]
    fn no_car_appears_right_before_someone_crossing() {
        let (mut t, crossing) = empty("pho_1", "nga_tu_1");
        someone_at(&mut t, crossing);
        for i in 1..=2400 {
            t.step(f64::from(i) * TICK, None);
            if t.people.list[0].go.is_some() {
                break;
            }
        }
        t.fill_slots();
        let ways = t.people.ways.clone();
        let mut lanes = ways.crossings[crossing].lanes.iter();
        let lane = lanes.find(|l| l.near > 60.0).unwrap();
        let crate::traffic::map::PathKind::Lane(id) = t.map.paths[lane.path].kind else {
            panic!("chỗ qua đường phải ở trên làn");
        };
        let mut room = |before: f64| {
            let u = t.map.paths[lane.path].station(lane.near - before);
            t.place("hatchback", id, u, 8.7).unwrap();
            let room = t.has_room(0);
            t.cars.clear();
            room
        };
        assert!(!room(6.0), "ngay trước mũi xe");
        assert!(room(50.0), "còn xa thì vẫn vào được");
    }

    /// Lỗi seed 43003: phố ngang chỉ có 18 giây xanh mỗi chu kỳ, đúng lúc ấy ai chờ qua đại lộ cũng bước xuống, nên xe rẽ đứng mãi. Xe đã đứng lâu vì
    /// người thì một chu kỳ người ở lại, chu kỳ sau người đi, dù xe còn đó.
    #[test]
    fn people_and_a_turning_car_take_turns() {
        let stepped = turns_people_take(|car| car.kept = LET_CARS_GO + 1.0);
        assert!(stepped.len() >= 2, "{stepped:?}");
        assert!(stepped.iter().all(|turn| turn % 2 != 0), "{stepped:?}");
    }

    /// Lỗi V04-04, mức Ùn tắc seed 10 và 15: chu kỳ dành cho xe luôn rơi vào lúc bên kia nút đầy, chu kỳ bên kia có chỗ thì lại tới phiên người. Xe đã lỡ
    /// trọn một pha xanh thì phiên nào người cũng ở lại, trừ khi bên kia nút vẫn đầy: giữ người lại cũng không giúp gì cho nó.
    #[test]
    fn a_car_long_overdue_goes_before_people_in_any_turn() {
        let overdue = |since: f64| {
            move |car: &mut crate::traffic::Car| {
                (car.held_up, car.held_since) = (OVERDUE + 1.0, since);
            }
        };
        let stepped = turns_people_take(overdue(-1.0));
        assert!(stepped.is_empty(), "{stepped:?}");
        // Lỗi V04-09, `un_tac 21`: ở phố tắc lúc nào cũng có một xe quá hạn, nên xe tới sau người mà vẫn được nhường thì người đứng mãi.
        let stepped = turns_people_take(overdue(f64::INFINITY));
        assert!(!stepped.is_empty(), "xe tới sau mà người vẫn phải nhường");
        let (mut t, crossing) = turning_car();
        let ways = t.people.ways.clone();
        let c = &ways.crossings[crossing];
        let cycle = t.net.nodes[c.zebra.unwrap()].signals.as_ref().unwrap();
        let steps = (2.0 * cycle.cycle() / TICK) as usize;
        for i in 1..=steps {
            t.step(i as f64 * TICK, None);
            (t.cars[0].held_up, t.cars[0].held_since) = (OVERDUE + 1.0, -1.0);
            t.cars[0].why = Why::Room(0);
            assert!(!t.lets_a_car_go(c, 0.0, 0.0), "bên kia nút đầy, nhịp {i}");
        }
    }

    /// Một xe tải nhỏ đứng ở phố ngang, sắp rẽ vào đại lộ qua chỗ qua đường trả về, và không bao giờ đi.
    fn turning_car() -> (Traffic, usize) {
        let (mut t, crossing) = empty("dai_lo_2", "nga_tu_2");
        let ways = t.people.ways.clone();
        let c = &ways.crossings[crossing];
        let side = t.net.segment_index("ngang_2_bac").unwrap();
        let lane = crate::road::LaneId {
            segment: side,
            lane: -1,
        };
        t.place("postvan", lane, 60.0, 0.0).unwrap();
        // Đầu cụt mà từ phố ngang phải rẽ vào đại lộ mới tới.
        let turns = |t: &Traffic| {
            let next = t.next_path(0, t.cars[0].path);
            next.is_some_and(|n| c.lanes.iter().any(|l| t.leads(n, l.path)))
        };
        let exit = (0..t.map.gates.len()).find(|&e| {
            t.cars[0].exit = e;
            turns(&t)
        });
        t.cars[0].exit = exit.unwrap();
        t.cars[0].limit = 0.0;
        (t, crossing)
    }

    /// Xe rẽ từ phố ngang đứng mãi trước vạch, mỗi nhịp được gán lại bằng `set`. Trả các phiên đèn có người bước xuống trong bốn chu kỳ.
    fn turns_people_take(set: impl Fn(&mut crate::traffic::Car)) -> Vec<i64> {
        let (mut t, crossing) = turning_car();
        let ways = t.people.ways.clone();
        let c = &ways.crossings[crossing];
        let node = c.zebra.unwrap();
        let cycle = t.net.nodes[node].signals.as_ref().unwrap().cycle();
        // Lượt nào có người bước xuống, khi xe cứ đứng đó mãi.
        let mut stepped = Vec::new();
        for i in 1..=(4.0 * cycle / TICK) as usize {
            t.step(i as f64 * TICK, None);
            set(&mut t.cars[0]);
            if t.people.list.is_empty() {
                someone_at(&mut t, crossing);
            }
            if t.people.list[0].go.is_some() {
                stepped.push((t.lights[c.guards[0]].1 / cycle + 1e-6).floor() as i64);
                t.people.list.clear();
            }
        }
        stepped.dedup();
        stepped
    }

    /// Lỗi seed 43004: được bước xuống lúc đèn cho đi, bị đám đông chắn ở mép bờ 17 giây, tới khi trống lối thì bước ra giữa lúc xe đang xanh.
    #[test]
    fn someone_held_up_at_the_kerb_asks_the_lights_again() {
        let (mut t, crossing) = empty("pho_1", "nga_tu_1");
        someone_at(&mut t, crossing);
        let ways = t.people.ways.clone();
        let c = &ways.crossings[crossing];
        let kerb = c.stages[c.stages.len() - 1].1;
        let (mut held, mut released) = (None, false);
        for i in 1..=2400 {
            t.step(f64::from(i) * TICK, None);
            let green = c.guards.iter().any(|&g| t.lights[g].0 == Light::Green);
            let w = &mut t.people.list[0];
            if held.is_none() && w.go.is_some() {
                held = Some((w.at, w.cell));
            }
            if let Some((at, cell)) = held
                && !released
            {
                // Có người chắn ngay trước mặt: không nhích được, tới lúc xe xanh lại thì lối mới trống.
                if w.go.is_some() {
                    (w.at, w.cell, w.next, w.v, w.blocked) = (at, cell, Some(cell), 0.0, 0.0);
                }
                released = green || w.go.is_none();
            }
            let x = c.x_of(&ways.ways[c.way], w.at);
            let on_road = x > c.stages[0].0 && x < kerb;
            assert!(!(released && green && on_road), "bước xuống lúc xe xanh");
        }
        assert!(released);
    }

    /// Lỗi seed 61023: người đi chậm mỗi lần được bước xuống lại bị chắn ở mép bờ rồi phải trả lượt, và mỗi lần trả lượt thì đồng hồ chờ về 0, nên đứng
    /// hơn 240 giây mà không bao giờ tới lúc đi đường khác.
    #[test]
    fn someone_turned_back_at_the_kerb_every_time_goes_another_way() {
        let (mut t, crossing) = empty("pho_1", "nga_tu_1");
        someone_at(&mut t, crossing);
        let mut turns = 0;
        let mut held = None;
        for i in 1..=(1.6 * GIVE_UP_AT_ZEBRA / TICK) as usize {
            t.step(i as f64 * TICK, None);
            let w = &mut t.people.list[0];
            if w.legs.first().is_none_or(|l| l.0 != crossing) {
                assert!(turns >= 2, "mới trả lượt {turns} lần");
                return;
            }
            // Mỗi lần được bước thì có người chắn ngay trước mặt.
            if w.go.is_some() {
                let (at, cell) = *held.get_or_insert((w.at, w.cell));
                (w.at, w.cell, w.next, w.v) = (at, cell, Some(cell), 0.0);
            } else if held.take().is_some() {
                turns += 1;
            }
        }
        panic!("vẫn chờ ở đó sau {turns} lần trả lượt");
    }

    /// Lỗi V04-04, dải sâu 105000 (`thu_chi_duong 35 50 60 105012`): xe đứng chắn hết vạch ở cuối tầm nhìn của người đang qua. Lùi một bước thì không
    /// thấy nó nữa, bước lên lại thấy: người nhích qua nhích lại giữa đường 240 giây, xe thì chờ người.
    #[test]
    fn someone_pacing_before_a_blocked_crosswalk_turns_back() {
        let (mut t, crossing) = empty("dai_lo_2", "nga_tu_2");
        someone_at(&mut t, crossing);
        let ways = t.people.ways.clone();
        let c = &ways.crossings[crossing];
        let mut stood = None;
        for i in 1..=6000 {
            t.step(f64::from(i) * TICK, None);
            let w = &t.people.list[0];
            if stood.is_none() && w.go.is_some() {
                // Làn xa nhất phải đi qua trong lượt này; đuôi và đầu xe thò ra hai bên vạch.
                let until = w.go.and_then(|g| g.until).unwrap();
                let x = c.x_of(&ways.ways[c.way], w.at);
                let lanes = c.lanes.iter().filter(|l| l.stage == until);
                let away = |l: &&CrossLane| ((l.lo + l.hi) / 2.0 - x).abs();
                let lane = lanes.max_by(|a, b| away(a).total_cmp(&away(b))).unwrap();
                let PathKind::Lane(id) = t.map.paths[lane.path].kind else {
                    unreachable!()
                };
                let u = t.map.paths[lane.path].station((lane.near + lane.far) / 2.0);
                t.place("citybus", id, u, 0.0).unwrap();
                t.cars[0].limit = 0.0;
                stood = Some(t.time);
            } else if stood.is_some() && w.go.is_none() {
                return;
            }
            assert!(
                stood.is_none_or(|since| t.time - since < 60.0),
                "vẫn ở giữa đường sau 60 giây"
            );
        }
        panic!("không ai bước xuống");
    }

    fn real_sidewalks(t: &mut Traffic) {
        let root = env!("CARGO_MANIFEST_DIR");
        let file = "data/people/sidewalk_ha_noi_hai_phong_01.json";
        let text = std::fs::read_to_string(format!("{root}/../../{file}")).unwrap();
        let posts = crate::traffic::walkers::read_posts(&text).unwrap();
        t.open_sidewalks(t.people.kinds.clone(), &posts);
    }

    /// Lỗi V04-09, `un_tac 131005` và `dong 131022`: hai người chờ ở một bờ, người này nhích đi thì chỗ tốt nhất của người kia đổi, cứ thế đổi chỗ cho
    /// nhau 240 giây (75 lần), mà đồng hồ chờ chỉ chạy lúc đứng. Đúng góc phố ấy, hai ô ấy, xe đang xanh.
    #[test]
    fn people_waiting_at_the_kerb_do_not_keep_swapping_places() {
        let (mut t, crossing) = empty("ngang_1_bac", "nga_tu_1");
        real_sidewalks(&mut t);
        let ways = t.people.ways.clone();
        let c = &ways.crossings[crossing];
        while !c.guards.iter().all(|&g| t.lights[g].0 == Light::Green) {
            t.step(t.time + TICK, None);
        }
        let (landing, row) = c.landings[1];
        let mut most = (0, 0, 0);
        for (a, b) in (0..=10).flat_map(|a| (0..=10).map(move |b| (a, b))) {
            t.people.list.clear();
            // Hai ô mà người 223 và 158 đã đứng.
            for (habit, by, bin) in [(a, -2, 6), (b, 0, 7)] {
                someone_at(&mut t, crossing);
                let w = t.people.list.last_mut().unwrap();
                let cell = (ways.ways[landing].step(row, by).unwrap(), bin);
                (w.way, w.cell, w.at) = (landing, cell, ways.ways[landing].point(cell));
                (w.legs, w.next) = (vec![(crossing, 1)], None);
                w.habit = f64::from(habit) / 10.0;
            }
            let mut moves = [0; 2];
            let mut was = [Doing::Walk; 2];
            // Đèn đứng yên nên không ai được bước xuống.
            for _ in 0..400 {
                t.walk();
                for (n, w) in t.people.list.iter().enumerate() {
                    moves[n] += i32::from(was[n] == Doing::Wait && w.doing == Doing::Walk);
                    was[n] = w.doing;
                }
            }
            most = most.max((moves[0].max(moves[1]), a, b));
        }
        assert!(
            most.0 <= 2,
            "đổi chỗ {} lần trong 20 giây, thói quen {} và {}",
            most.0,
            most.1,
            most.2
        );
    }

    /// Lỗi V04-09, `dong 151004`: một người đã được qua đường và một người đi dọc vỉa hè gặp nhau ở khe chỉ lọt một người. Người đi dọc quay lưng lại
    /// rồi chọn đúng phía vừa bị chặn, nên hai người đứng đó, và xe nhường người kia, 240 giây.
    #[test]
    fn someone_who_turns_back_from_a_blocked_gap_walks_away_from_it() {
        let (mut t, elsewhere) = empty("pho_1", "nga_tu_1");
        real_sidewalks(&mut t);
        let ways = t.people.ways.clone();
        let vong_nam = t.net.segment_index("pho_vong_nam").unwrap();
        let here = |c: &Crossing| c.segment == vong_nam && (c.s - 125.0).abs() < 2.0;
        let crossing = ways.crossings.iter().position(here).unwrap();
        let (landing, row) = ways.crossings[crossing].landings[1];
        let way = &ways.ways[landing];
        someone_at(&mut t, elsewhere);
        someone_at(&mut t, elsewhere);
        let [across, along] = &mut t.people.list[..] else {
            unreachable!()
        };
        // Trạng thái của người 584 và 552 ở giây 884 của lượt ấy: người thứ nhất vừa được qua đường, còn đứng trên vỉa hè.
        let c = &ways.crossings[crossing];
        let over = c.landings[0];
        let door = crate::traffic::walkers::spawn::door_cell(&ways.ways[over.0], over.1);
        across.goal = (over.0, door.unwrap());
        across.at = Vec3::new(735.307, 0.15, 435.229);
        (across.pace, across.habit, across.heading) = (1.079, 0.199, -0.335);
        (across.doing, across.legs, across.dir) = (Doing::Cross, vec![(crossing, 1)], -1);
        across.go = Some(Go {
            crossing,
            until: Some(0),
        });
        (across.way, across.cell, across.next) = (c.way, (36, 13), Some((36, 13)));
        along.at = Vec3::new(735.576, 0.15, 434.988);
        (along.pace, along.habit, along.heading) = (1.009, 0.767, -2.356);
        (along.way, along.cell, along.dir) = (landing, (way.step(row, 3).unwrap(), 6), -1);
        (along.legs, along.next) = (Vec::new(), Some((way.step(row, 2).unwrap(), 9)));
        along.goal = (landing, (24, 30));
        let id = across.id;
        let mut time = 0.0;
        while time < 100.0 && t.people.list.iter().any(|w| w.id == id && w.at.z > 433.0) {
            t.step(t.time + TICK, None);
            time += TICK;
        }
        println!("đứng ở khe {time:.0} giây");
        assert!(time < 60.0, "người qua đường đứng ở khe {time:.0} giây");
    }

    /// Lỗi V04-09, `130 210 250 83005`: người vừa lên bờ bị đám đông chặn sát mép bó vỉa 26 giây, xe máy đi sát lề quẹt vào vai.
    #[test]
    fn a_bike_stops_for_someone_stuck_at_the_very_edge_of_the_kerb() {
        let (mut t, crossing) = empty("pho_1", "nga_tu_1");
        let ways = t.people.ways.clone();
        let c = &ways.crossings[crossing];
        let lane = c.lanes.iter().max_by(|a, b| a.hi.total_cmp(&b.hi)).unwrap();
        let PathKind::Lane(id) = t.map.paths[lane.path].kind else {
            unreachable!()
        };
        let (landing, row) = c.landings[1];
        for (inside, stops) in [(0.05, true), (0.6, false)] {
            t.cars.clear();
            t.people.list.clear();
            someone_at(&mut t, crossing);
            let row_at = &ways.ways[landing].rows[row];
            let there = row_at.at + row_at.out * inside;
            let w = &mut t.people.list[0];
            (w.way, w.cell, w.at, w.legs) = (landing, (row, 0), there, Vec::new());
            let u = t.map.paths[lane.path].station(lane.near - 12.0);
            t.place("xe_so", id, u, 3.0).unwrap();
            // Đi sát lề, thân chạm mép làn.
            let edge = (lane.hi - lane.lo) / 2.0 - t.half_width(0);
            let ride = t.cars[0].ride.as_mut().unwrap();
            (ride.x, ride.target, ride.wish) = (edge, edge, edge);
            let mut closest = f64::INFINITY;
            for _ in 0..160 {
                t.step(t.time + TICK, None);
                let w = &mut t.people.list[0];
                (w.at, w.v, w.next, w.done) = (there, 0.0, None, false);
                let Some(car) = t.cars.first() else { break };
                closest = closest.min(t.body(car).distance(there) - RADIUS);
            }
            assert!(closest > 0.0, "cách mép {inside} m: quẹt, {closest:.2} m");
            assert_eq!(
                t.cars.first().is_some_and(|c| c.v < 0.1),
                stops,
                "cách mép {inside} m"
            );
        }
    }

    /// Lỗi V04-09, `130 210 250 151002`: xe buýt rẽ trái, mũi văng qua bó vỉa 0,4 m và quẹt người đứng cách mép 0,6 m. Người đứng sâu hơn thì xe cứ đi.
    #[test]
    fn a_turning_bus_stops_for_someone_its_nose_would_sweep() {
        for (aside, stops) in [(0.5, true), (1.2, false)] {
            let (mut t, _) = empty("pho_1", "nga_tu_1");
            let [from, to] = ["ngang_1_nam", "pho_1"].map(|id| t.net.segment_index(id).unwrap());
            let there = t.net.segments[to].curve.at(160.0, -4.0 - aside);
            let lane = crate::road::LaneId {
                segment: from,
                lane: -1,
            };
            let person = t.place_walker("nguoi_co", (to, -1, 160.0), 1.0).unwrap();
            assert!(t.send_walker(person, (to, -1, 60.0)));
            let bus = t.place("citybus", lane, 20.0, 0.0).unwrap();
            let node = t.net.nodes.iter().position(|n| n.id == "dau_pho").unwrap();
            t.car_mut(bus).unwrap().exit = t.map.gates.iter().position(|g| g.node == node).unwrap();
            let mut closest = f64::INFINITY;
            for _ in 0..1600 {
                t.step(t.time + TICK, None);
                let w = &mut t.people.list[0];
                (w.at, w.v, w.next, w.done) = (there, 0.0, None, false);
                let Some(car) = t.car(bus) else { break };
                closest = closest.min(t.body(car).distance(there) - RADIUS);
            }
            assert!(closest > 0.0, "cách mép {aside} m: quẹt, {closest:.2} m");
            let waits = t
                .car(bus)
                .is_some_and(|c| c.v < 0.1 && c.why == Why::Walker);
            assert_eq!(waits, stops, "cách mép {aside} m, gần nhất {closest:.2} m");
        }
    }

    /// Lỗi V04-04, `binh_thuong 131024`: người quay về bờ lên đúng chỗ có vật cản, không bước sang vỉa hè được nên đứng đó mãi.
    #[test]
    fn someone_who_lands_beside_an_obstacle_still_gets_off_the_crossing() {
        let (mut t, _) = empty("pho_2", "nga_ba");
        real_sidewalks(&mut t);
        let ways = t.people.ways.clone();
        let mut tried = 0;
        for (n, c) in ways.crossings.iter().enumerate() {
            let way = &ways.ways[c.way];
            for side in [0, 1] {
                let kerb = if side == 0 {
                    -c.stages[0].0
                } else {
                    c.stages[c.stages.len() - 1].1
                };
                let dir = f64::from(if side == 0 { -1 } else { 1 });
                for (r, row) in way.rows.iter().enumerate() {
                    // Hàng đầu tiên tính là đã lên bờ.
                    let x = row.s * dir;
                    if x < kerb + 0.6 || x > kerb + 0.6 + ALONG {
                        continue;
                    }
                    for b in (0..way.bins).filter(|&b| way.is_free((r, b))) {
                        let at = way.point((r, b));
                        if ways.join(c.landings[side].0, at).is_some() {
                            continue;
                        }
                        tried += 1;
                        t.people.list.clear();
                        someone_at(&mut t, n);
                        let w = &mut t.people.list[0];
                        (w.way, w.cell, w.next, w.at) = (c.way, (r, b), None, at);
                        (w.doing, w.legs) = (Doing::Cross, vec![(n, 1 - side)]);
                        w.go = Some(Go {
                            crossing: n,
                            until: Some(if side == 0 { 0 } else { c.stages.len() - 1 }),
                        });
                        for _ in 0..400 {
                            t.step(t.time + TICK, None);
                        }
                        let stuck = t
                            .people
                            .list
                            .iter()
                            .any(|w| w.go.is_some_and(|g| g.crossing == n) && w.still > 10.0);
                        assert!(!stuck, "chỗ qua {n}, bờ {side}, ô {:?}: đứng mãi", (r, b));
                    }
                }
            }
        }
        assert!(tried > 0, "không có ô nào như thế");
    }
}
