//! Người từ đâu ra, đi đâu, và biến mất ở đâu: cửa nhà và đầu phố, ngoài tầm nhìn gần của người chơi.

use super::cross::usable;
use super::ways::{ALONG, Cell, RADIUS, Way, WayKind, Ways};
use super::{Doing, People, Walker, around};
use crate::road::curve::{flat_distance, heading_of};
use crate::road::data::Zone;
use crate::road::{LEFT, Network, RIGHT};
use crate::traffic::sim::Traffic;
use crate::traffic::spawn::Random;
use crate::vehicle::Vec3;

/// Người chơi ở gần hơn mức này (m) thì không ai hiện ra hay biến mất [ước]: xa hơn nữa người chỉ còn cao chừng 25 điểm ảnh.
const NEAR_VIEW: f64 = 60.0;
/// Thử cho thêm người ra mỗi chừng này giây.
const PERIOD: f64 = 0.5;
/// Cách nhau chừng này hàng có một cửa.
const DOOR_EVERY: usize = 12;
/// Chuyến đi bộ dài trong khoảng này, m [ước].
const TRIP: (f64, f64) = (50.0, 600.0);
/// Qua đường thì ngại như đi thêm chừng này mét: ở vạch, và ở chỗ không có vạch [ước].
const ZEBRA_COST: f64 = 20.0;
const INFORMAL_COST: f64 = 70.0;

/// Điều phải tránh khi chọn đường khác.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Avoid {
    Nothing,
    Crossing(usize),
    /// Phải đi theo chiều `Walker::dir` trước.
    Ahead,
}

pub fn doors(net: &Network, ways: &Ways) -> Vec<(Zone, usize, usize)> {
    let mut out = Vec::new();
    for (w, way) in ways.ways.iter().enumerate() {
        if way.kind != WayKind::Sidewalk {
            continue;
        }
        for row in (0..way.rows.len()).step_by(DOOR_EVERY) {
            if door_cell(way, row).is_some() {
                out.push((Ways::zone(net, &way.rows[row]), w, row));
            }
        }
    }
    out
}

/// Ô sát nhà nhất ở hàng này mà đi được cả hai chiều.
pub fn door_cell(way: &Way, row: usize) -> Option<Cell> {
    let mut cells = (0..way.bins).rev().map(|b| (row, b));
    cells.find(|&c| reachable(way, c))
}

fn reachable(way: &Way, cell: Cell) -> bool {
    way.is_free(cell) && way.cost(1, cell).is_finite() && way.cost(-1, cell).is_finite()
}

/// Các chỗ qua đường để đi từ `from` tới `to`, mỗi bên là (dải, hàng), và độ dài kể cả giá qua đường, m.
fn route(
    ways: &Ways,
    open: &dyn Fn(usize) -> bool,
    from: (usize, usize),
    to: (usize, usize),
) -> Option<(Vec<(usize, usize)>, f64)> {
    let walk = |a: (usize, usize), b: (usize, usize)| {
        (a.0 == b.0).then(|| f64::from(ways.ways[a.0].rows_between(a.1, b.1).abs()) * ALONG)
    };
    let n = ways.crossings.len() * 2;
    let landing = |k: usize, far: usize| ways.crossings[k / 2].landings[(k % 2) ^ far];
    let price = |k: usize| {
        let c = &ways.crossings[k / 2];
        c.width()
            + if c.zebra.is_some() {
                ZEBRA_COST
            } else {
                INFORMAL_COST
            }
    };
    // Nút `k`: vừa qua chỗ `k / 2` từ bờ `k % 2`.
    let mut best: Vec<(f64, Option<usize>)> = (0..n)
        .map(|k| {
            let d = walk(from, landing(k, 0)).filter(|_| open(k / 2));
            (d.map_or(f64::INFINITY, |d| d + price(k)), None)
        })
        .collect();
    let mut done = vec![false; n];
    let mut end = (walk(from, to).unwrap_or(f64::INFINITY), None);
    loop {
        let waiting = (0..n).filter(|&k| !done[k] && best[k].0 < end.0);
        let Some(k) = waiting.min_by(|&a, &b| best[a].0.total_cmp(&best[b].0)) else {
            break;
        };
        done[k] = true;
        let (so_far, here) = (best[k].0, landing(k, 1));
        if let Some(d) = walk(here, to)
            && so_far + d < end.0
        {
            end = (so_far + d, Some(k));
        }
        for q in (0..n).filter(|q| q / 2 != k / 2 && open(q / 2)) {
            if let Some(d) = walk(here, landing(q, 0)) {
                let total = so_far + d + price(q);
                if total < best[q].0 {
                    best[q] = (total, Some(k));
                }
            }
        }
    }
    if end.0.is_infinite() {
        return None;
    }
    let mut legs = Vec::new();
    let mut at = end.1;
    while let Some(k) = at {
        legs.push((k / 2, k % 2));
        at = best[k].1;
    }
    legs.reverse();
    Some((legs, end.0))
}

fn pick(random: &mut Random, count: usize) -> usize {
    ((random.unit() * count as f64) as usize).min(count.saturating_sub(1))
}

impl Traffic {
    /// Chọn nơi đến và đường đi mới từ chỗ đang đứng trên vỉa hè. Trả false khi không tìm được.
    fn choose_trip(
        &self,
        ways: &Ways,
        people: &People,
        w: &mut Walker,
        random: &mut Random,
        avoid: Avoid,
    ) -> bool {
        if people.doors.is_empty() {
            return false;
        }
        let open = |c: usize| avoid != Avoid::Crossing(c) && usable(people, w, &ways.crossings[c]);
        for attempt in 0..16 {
            let (_, way, row) = people.doors[pick(random, people.doors.len())];
            // Phần lớn chuyến là quanh đây: vài lần đầu chỉ nhận nơi gần theo đường chim bay.
            let there = ways.ways[way].rows[row].at;
            if attempt < 12 && flat_distance(there, w.at) > TRIP.1 * 0.6 {
                continue;
            }
            let Some((legs, length)) = route(ways, &open, (w.way, w.cell.0), (way, row)) else {
                continue;
            };
            let first = legs
                .first()
                .map_or(row, |l| ways.crossings[l.0].landings[l.1].1);
            let toward = ways.ways[w.way].rows_between(w.cell.0, first).signum();
            if length < TRIP.0 || length > TRIP.1 || (avoid == Avoid::Ahead && toward != w.dir) {
                continue;
            }
            let Some(cell) = door_cell(&ways.ways[way], row) else {
                continue;
            };
            (w.legs, w.goal, w.next) = (legs, (way, cell), None);
            return true;
        }
        false
    }

    /// Dãy ngẫu nhiên riêng cho một người ở nhịp này, để người này đổi ý không làm đổi chuyến của người khác.
    fn whim(&self, w: &Walker) -> Random {
        Random::new((u64::from(w.id) << 32) ^ self.tick)
    }

    pub(super) fn choose_other_way(
        &self,
        ways: &Ways,
        people: &People,
        w: &mut Walker,
        avoid: Avoid,
    ) {
        let mut random = self.whim(w);
        w.doing = Doing::Walk;
        if self.choose_trip(ways, people, w, &mut random, avoid) {
            return;
        }
        // Đi dọc phố một quãng rồi tính tiếp. Hết phía đang quay mặt rồi mới tới phía kia: vỉa hè ngắn mà lấy quãng dài nhất ở cả hai phía thì người vừa
        // quay lưng lại chỗ tắc lại đi vào đúng chỗ ấy.
        let way = &ways.ways[w.way];
        let dir = if w.dir == 0 { 1 } else { w.dir };
        let far = (10..=60).rev().step_by(5);
        for by in far.clone().map(|n| dir * n).chain(far.map(|n| -dir * n)) {
            if let Some(cell) = way.step(w.cell.0, by).and_then(|row| door_cell(way, row)) {
                (w.legs, w.goal, w.next) = (Vec::new(), (w.way, cell), None);
                return;
            }
        }
    }

    pub(super) fn choose_way_back(&self, ways: &Ways, people: &People, w: &mut Walker) {
        w.back = None;
        w.mark = (w.at, self.time);
        self.choose_other_way(ways, people, w, Avoid::Ahead);
    }

    pub(super) fn player_is_near(&self, at: Vec3) -> bool {
        self.player
            .is_some_and(|p| flat_distance(p.body.at, at) < NEAR_VIEW)
    }

    /// Đã tới nơi: vào nhà, hoặc đi tiếp nơi khác khi người chơi đang ở gần.
    pub(super) fn arrive(&self, ways: &Ways, people: &mut People, w: &mut Walker) {
        if self.player_is_near(w.at) {
            w.done = false;
            self.choose_other_way(ways, people, w, Avoid::Nothing);
        }
    }

    pub(super) fn new_walker(
        &self,
        ways: &Ways,
        people: &mut People,
        way: usize,
        cell: Cell,
    ) -> Walker {
        let kinds = people.kinds.len();
        let random = people.random();
        let kind = pick(random, kinds);
        let (pace, habit) = (0.92 + 0.16 * random.unit(), random.unit());
        let dir = if random.unit() < 0.5 { 1 } else { -1 };
        let id = people.next_id;
        people.next_id += 1;
        Walker {
            id,
            kind,
            at: ways.ways[way].point(cell),
            heading: heading_of(ways.ways[way].rows[cell.0].out * -1.0),
            v: 0.0,
            doing: Doing::Walk,
            still: 0.0,
            pace,
            habit,
            way,
            cell,
            next: None,
            dir,
            legs: Vec::new(),
            goal: (way, cell),
            go: None,
            waited: 0.0,
            asks: false,
            blocked: 0.0,
            back: None,
            mark: (ways.ways[way].point(cell), self.time),
            hurry: false,
            touching: false,
            struck_until: f64::NEG_INFINITY,
            zone: None,
            done: false,
            stray: None,
        }
    }

    /// Thêm một người ở khu này, nếu còn thiếu và tìm được chỗ. `anywhere`: rải khắp vỉa hè, không chỉ ở cửa.
    fn add_person(&self, ways: &Ways, people: &mut People, target: usize, anywhere: bool) -> bool {
        let zone = people.targets[target].0;
        let fits = |d: &&(Zone, usize, usize)| zone.is_none_or(|z| z == d.0);
        let count = people.doors.iter().filter(fits).count();
        if count == 0 || people.kinds.is_empty() {
            return false;
        }
        let n = pick(people.random(), count);
        let Some(&(_, way, row)) = people.doors.iter().filter(fits).nth(n) else {
            return false;
        };
        let line = &ways.ways[way];
        let cell = if anywhere {
            let row = line.step(row, pick(people.random(), DOOR_EVERY) as i32);
            let bin = pick(people.random(), line.bins);
            row.map(|r| (r, bin)).filter(|&c| reachable(line, c))
        } else {
            door_cell(line, row)
        };
        let Some(cell) = cell else { return false };
        let at = line.point(cell);
        let taken = around(people, 0, at, 2.0 * RADIUS + 0.4).next().is_some();
        let in_sight = if anywhere {
            self.player.is_some_and(|p| p.body.distance(at) < 1.5)
        } else {
            self.player_is_near(at)
        };
        if taken || in_sight {
            return false;
        }
        let mut w = self.new_walker(ways, people, way, cell);
        w.zone = zone;
        let mut random = people.random().clone();
        let going = self.choose_trip(ways, people, &mut w, &mut random, Avoid::Nothing);
        *people.random() = random;
        if going {
            people.list.push(w);
        }
        going
    }

    pub(super) fn spawn_people(&self, ways: &Ways, people: &mut People) {
        if self.time < people.next_spawn {
            return;
        }
        people.next_spawn = self.time + PERIOD;
        for target in 0..people.targets.len() {
            let (zone, wanted) = people.targets[target];
            if people.list.iter().filter(|w| w.zone == zone).count() < wanted {
                self.add_person(ways, people, target, false);
            }
        }
    }

    /// Rải người khắp vỉa hè cho tới đủ số, như thể phố đã đông từ lâu. Gọi cuối `populate`.
    pub(in crate::traffic) fn populate_people(&mut self) {
        let mut people = std::mem::take(&mut self.people);
        let ways = people.ways.clone();
        for target in 0..people.targets.len() {
            let (zone, wanted) = people.targets[target];
            for _ in 0..wanted * 20 {
                if people.list.iter().filter(|w| w.zone == zone).count() >= wanted {
                    break;
                }
                self.add_person(&ways, &mut people, target, true);
            }
        }
        self.people = people;
    }

    /// Đặt một người lên vỉa hè cạnh lý trình `s` của đoạn; `side` 1 là bên phải, -1 bên trái, `aside` là số mét từ bó vỉa vào. Cho bài thử và cảnh
    /// dựng sẵn. Trả id.
    pub fn place_walker(&mut self, model: &str, at: (usize, i32, f64), aside: f64) -> Option<u32> {
        let kind = self.people.kinds.iter().position(|k| k.model == model)?;
        let mut people = std::mem::take(&mut self.people);
        let ways = people.ways.clone();
        let placed = sidewalk_cell(&ways, at, aside).map(|(way, cell)| {
            let mut w = self.new_walker(&ways, &mut people, way, cell);
            (w.kind, w.pace, w.habit) = (kind, 1.0, 0.5);
            let id = w.id;
            people.list.push(w);
            id
        });
        self.people = people;
        placed
    }

    /// Cho người này đi tới vỉa hè cạnh lý trình `s` của đoạn, qua đường ở đâu thì tự chọn. Trả false khi không có đường.
    pub fn send_walker(&mut self, id: u32, to: (usize, i32, f64)) -> bool {
        let people = std::mem::take(&mut self.people);
        let ways = people.ways.clone();
        let going = (|| {
            let w = people.list.iter().find(|w| w.id == id)?;
            let (way, cell) = sidewalk_cell(&ways, to, 3.0)?;
            let open = |c: usize| usable(&people, w, &ways.crossings[c]);
            let (legs, _) = route(&ways, &open, (w.way, w.cell.0), (way, cell.0))?;
            Some((legs, (way, cell)))
        })();
        self.people = people;
        let found = going.is_some();
        if let (Some((legs, goal)), Some(w)) =
            (going, self.people.list.iter_mut().find(|w| w.id == id))
        {
            (w.legs, w.goal, w.next, w.done) = (legs, goal, None, false);
            let ahead = ways.ways[w.way].rows_between(w.cell.0, goal.1.0).signum();
            w.heading = heading_of(ways.ways[w.way].rows[w.cell.0].out) + f64::from(ahead) * 1.57;
        }
        found
    }

    /// Bỏ người này khỏi mạng.
    pub fn remove_walker(&mut self, id: u32) {
        self.people.list.retain(|w| w.id != id);
    }

    /// Đặt người này đứng đúng chỗ `at`, hướng về `heading`, để thử bộ kiểm. Trên vỉa hè thì vào lưới như lúc vừa lên bờ.
    pub fn move_walker(&mut self, id: u32, at: Vec3, heading: f64) {
        let ways = self.people.ways.clone();
        if let Some(w) = self.people.list.iter_mut().find(|w| w.id == id) {
            (w.at, w.heading, w.next) = (at, heading, ways.join(w.way, at));
            w.cell = w.next.unwrap_or(w.cell);
        }
    }
}

/// Ô trống trên vỉa hè gần chỗ này nhất.
pub(super) fn sidewalk_cell(
    ways: &Ways,
    (segment, side, s): (usize, i32, f64),
    aside: f64,
) -> Option<(usize, Cell)> {
    let side = if side > 0 { RIGHT } else { LEFT };
    let mut best: Option<(usize, usize, f64)> = None;
    for (w, way) in ways.ways.iter().enumerate() {
        if way.kind != WayKind::Sidewalk {
            continue;
        }
        for (k, row) in way.rows.iter().enumerate() {
            let away = (row.s - s).abs();
            if row.segment == segment && row.side == side && best.is_none_or(|b| away < b.2) {
                best = Some((w, k, away));
            }
        }
    }
    let (w, row, _) = best?;
    let way = &ways.ways[w];
    let free = (0..way.bins).filter(|&b| reachable(way, (row, b)));
    let off = |b: &usize| (way.aside(*b) - aside).abs();
    let bin = free.min_by(|a, b| off(a).total_cmp(&off(b)))?;
    Some((w, (row, bin)))
}
