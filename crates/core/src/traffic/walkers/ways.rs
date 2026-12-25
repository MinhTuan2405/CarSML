//! Chỗ người đi bộ được đi, tính một lần từ mạng đường: các dải vỉa hè nối nhau qua góc phố, và các chỗ qua đường nối hai dải.
//!
//! Mỗi dải (`Way`) là một lưới ô: `Row` cách nhau `ALONG` mét dọc đường đi, mỗi hàng có các ô cách nhau `ASIDE` mét theo bề ngang. Ô nào có cây,
//! cột, xe máy đỗ thì bị bỏ; với mỗi ô còn lại tính sẵn giá đi tới cuối dải theo từng chiều, nên người chỉ cần nhìn vài mét trước mặt mà không
//! bao giờ rẽ vào chỗ cụt giữa hàng xe và gốc cây.

use crate::road::curve::{direction, flat_distance, right_of};
use crate::road::data::{Border, Class, MedianKind, Zone};
use crate::road::mesh::{KERB_HEIGHT, TOWN_KERB_HEIGHT};
use crate::road::{LEFT, LaneId, Network, NodeKind, RIGHT, Turn};
use crate::traffic::body::Body;
use crate::traffic::map::{Map, PathId};
use crate::vehicle::Vec3;
use std::collections::BTreeMap;

pub const ALONG: f64 = 0.3;
pub const ASIDE: f64 = 0.1;
/// Bán kính hình tròn thân người, m [ước]: vai rộng khoảng 0,45 m.
pub const RADIUS: f64 = 0.22;
/// Tâm hai người gần nhau nhất chừng này, m [ước]: bằng bề dày thân người, khi cả hai nghiêng vai.
pub const SHOULDERS: f64 = 2.0 * THICK;
/// Chỗ đặt tâm người hẹp hơn mức này (m) thì hai người không qua nhau được [ước].
const PASSING: f64 = SHOULDERS + 0.11;
/// Thân người thường cách cây, cột, tường ít nhất chừng này, m [ước].
const CLEAR: f64 = 0.05;
/// Chỗ hẹp thì nghiêng vai lách qua: tâm người cách vật ít nhất chừng này, m [ước]; thân người dày khoảng 0,3 m.
const SQUEEZE: f64 = 0.16;
/// Như trên ở giữa hai ô.
pub const THICK: f64 = 0.14;
/// Tâm người cách mép bó vỉa ít nhất chừng này, m [ước]: xe máy chạy cách bó vỉa 0,15 m, nên còn hở gần 0,3 m.
const KERB: f64 = 0.35;
/// Như trên ở góc phố, chỗ xe dài cắt góc.
const KERB_AT_CORNER: f64 = 0.6;
/// Vỉa hè hẹp hơn mức này (m) thì không ai đi.
const NARROWEST: f64 = 1.2;
/// Chỗ qua đường kéo dài lên vỉa hè mỗi bên chừng này, m: chỗ đứng chờ nằm trong đó.
pub const APRON: f64 = 1.5;
/// Dải phân cách rộng từ mức này (m) thì đứng chờ được ở giữa [ước].
const REFUGE: f64 = 1.2;
/// Chỗ qua đường không có vạch, ở giữa đoạn: cách nhau chừng này, và cách nút giao, đầu phố ít nhất chừng này, m [ước].
const INFORMAL_EVERY: f64 = 70.0;
const INFORMAL_AWAY: f64 = 35.0;
/// Nửa bề rộng chỗ qua đường không vạch, m: đủ cho hai người đi ngược nhau.
const INFORMAL_HALF: f64 = 1.1;
/// Bước lệch ngang nhiều nhất giữa hai hàng, ô; và giá của từng mức lệch, m.
pub const MOST_ASIDE: i32 = 3;
pub const SLANT_COST: [f32; 4] = [0.0, 0.005, 0.02, 0.08];
/// Đi sát vật cản, và phải nghiêng vai mà lách, thì kém dễ chịu chừng này, m mỗi hàng.
const TIGHT_COST: f32 = 0.06;
const SQUEEZE_COST: f32 = 0.5;

#[derive(Clone, Copy, Debug)]
pub struct Row {
    /// Điểm có lệch ngang 0: mép bó vỉa (vỉa hè) hoặc đường giữa chỗ qua đường. Ở độ cao mặt đường.
    pub at: Vec3,
    /// Hướng lệch ngang dương: từ đường vào nhà; ở chỗ qua đường là dọc theo đường xe chạy.
    pub out: Vec3,
    pub segment: usize,
    pub side: usize,
    /// Lý trình trong đoạn; ở chỗ qua đường là lệch ngang so với tim đường, dương là bên phải.
    pub s: f64,
    /// Cao hơn mặt đường bao nhiêu.
    pub lift: f64,
    width: f64,
    corner: bool,
}

/// Một vật trên vỉa hè: hình chữ nhật có mép bo tròn `round` mét. Gốc cây, cột là hình tròn: hai nửa cạnh bằng 0.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Post {
    pub body: Body,
    pub round: f64,
}

impl Post {
    /// Từ một điểm tới mép vật; âm là ở trong phần bo.
    pub fn distance(&self, at: Vec3) -> f64 {
        self.body.distance(at) - self.round
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WayKind {
    Sidewalk,
    /// Số thứ tự trong `Ways::crossings`.
    Crossing(usize),
}

#[derive(Clone, Debug)]
pub struct Way {
    pub kind: WayKind,
    pub rows: Vec<Row>,
    /// Lệch ngang của ô 0.
    first: f64,
    pub bins: usize,
    /// Vòng quanh một khối nhà: hàng cuối nối lại hàng đầu.
    pub closed: bool,
    /// Hai đầu dải có phải đầu phố thật, nơi người vào ra được không.
    pub ends: [bool; 2],
    free: Vec<bool>,
    /// Ô phải nghiêng vai mới qua được.
    tight: Vec<bool>,
    /// Từ ô này bước sang ô lệch `by` của hàng sau có vướng gì không: bit `by + MOST_ASIDE`.
    steps: Vec<u8>,
    /// Bề rộng liền nhau quanh từng ô (`room`), và chỗ rộng nhất của từng hàng.
    room: Vec<f32>,
    widest: Vec<f32>,
    neck: Vec<u32>,
    /// Giá đi tới cuối dải theo chiều tăng và chiều giảm của hàng; vô cực là không tới được.
    cost: [Vec<f32>; 2],
}

/// Một ô: (hàng, ô ngang).
pub type Cell = (usize, usize);

impl Way {
    pub fn aside(&self, bin: usize) -> f64 {
        self.first + bin as f64 * ASIDE
    }

    pub fn bin_at(&self, aside: f64) -> usize {
        let n = ((aside - self.first) / ASIDE).round();
        n.clamp(0.0, (self.bins - 1) as f64) as usize
    }

    pub fn point(&self, (row, bin): Cell) -> Vec3 {
        let r = &self.rows[row];
        r.at + r.out * self.aside(bin) + Vec3::UP * r.lift
    }

    pub fn is_free(&self, (row, bin): Cell) -> bool {
        self.free[row * self.bins + bin]
    }

    /// Giá tới cuối dải theo chiều `way` (1 hoặc -1).
    pub fn cost(&self, way: i32, (row, bin): Cell) -> f32 {
        self.cost[usize::from(way < 0)][row * self.bins + bin]
    }

    /// Hàng gần chỗ này nhất, tìm quanh hàng `row`.
    pub fn nearest_row(&self, at: Vec3, row: usize) -> usize {
        let near = (-2..=2).filter_map(|by| self.step(row, by));
        let away = |r: usize| {
            let r = &self.rows[r];
            flat_distance(r.at + r.out * (at - r.at).dot(r.out), at)
        };
        near.min_by(|&a, &b| away(a).total_cmp(&away(b)))
            .unwrap_or(row)
    }

    /// Hàng cách `row` chừng `by` hàng; hết dải thì không có.
    pub fn step(&self, row: usize, by: i32) -> Option<usize> {
        let n = self.rows.len() as i64;
        let to = row as i64 + i64::from(by);
        if self.closed {
            Some(to.rem_euclid(n) as usize)
        } else {
            (0..n).contains(&to).then_some(to as usize)
        }
    }

    /// Từ hàng `a` tới hàng `b`: số hàng theo chiều ngắn hơn, có dấu.
    pub fn rows_between(&self, a: usize, b: usize) -> i32 {
        let n = self.rows.len() as i32;
        let d = b as i32 - a as i32;
        if !self.closed {
            return d;
        }
        let d = d.rem_euclid(n);
        if d > n / 2 { d - n } else { d }
    }

    /// Bề rộng liền nhau, tính theo chỗ đặt tâm người, quanh ô này.
    pub fn room(&self, (row, bin): Cell) -> f64 {
        f64::from(self.room[row * self.bins + bin])
    }

    /// Chỗ rộng nhất của một hàng.
    pub fn widest(&self, row: usize) -> f64 {
        f64::from(self.widest[row])
    }

    fn measure(&self, (row, bin): Cell) -> f64 {
        let free = |b: &usize| self.is_free((row, *b));
        let right = (bin..self.bins).take_while(free).count();
        let left = (0..bin).rev().take_while(free).count();
        (left + right).saturating_sub(1) as f64 * ASIDE
    }

    /// Ô trống gần chỗ này nhất trong các ô có tâm mà `ok` cho qua.
    fn nearest(&self, at: Vec3, ok: impl Fn(Vec3) -> bool) -> Option<Cell> {
        let away = |c: Cell| flat_distance(self.point(c), at);
        let row = (0..self.rows.len()).min_by(|&a, &b| {
            let d = |r: usize| {
                let r = &self.rows[r];
                let to = at - r.at;
                let aside = to.dot(r.out).clamp(self.first, self.aside(self.bins - 1));
                flat_distance(r.at + r.out * aside, at)
            };
            d(a).total_cmp(&d(b))
        })?;
        let near = (-3..=3).filter_map(|by| self.step(row, by));
        near.flat_map(|r| (0..self.bins).map(move |b| (r, b)))
            .filter(|&c| self.is_free(c) && ok(self.point(c)))
            .min_by(|&a, &b| away(a).total_cmp(&away(b)))
    }

    fn new(kind: WayKind, rows: Vec<Row>, first: f64, bins: usize, closed: bool) -> Self {
        Self {
            kind,
            free: vec![true; rows.len() * bins],
            tight: vec![false; rows.len() * bins],
            steps: vec![0; rows.len() * bins],
            rows,
            first,
            bins,
            closed,
            ends: [false; 2],
            room: Vec::new(),
            widest: Vec::new(),
            neck: Vec::new(),
            cost: [Vec::new(), Vec::new()],
        }
    }

    /// Bỏ các ô mà đuôi hay mũi xe dài văng lên vỉa hè khi ôm cua. `swept`: tâm nút giao và các chỗ thân xe quét qua ở đó.
    fn keep_off_the_curves(&mut self, swept: &[(Vec3, Vec<Body>)]) {
        /// Nửa xe dài nhất và bề rộng vỉa hè.
        const REACH: f64 = 14.0;
        // Thân xe chỉ được xét ở từng nửa mét, góc xe văng ra giữa hai chỗ đó thêm vài phân.
        const KEEP: f64 = RADIUS + CLEAR + 0.08;
        for row in 0..self.rows.len() {
            let at = self.rows[row].at;
            for (_, bodies) in swept
                .iter()
                .filter(|(node, _)| flat_distance(*node, at) < 60.0)
            {
                for body in bodies.iter().filter(|b| flat_distance(b.at, at) < REACH) {
                    // Xe tới từ phía lòng đường, nên ô sát đường không vướng thì các ô trong cũng không.
                    let hit = |&bin: &usize| body.distance(self.point((row, bin))) < KEEP;
                    let deep = (0..self.bins).take_while(hit).count();
                    self.free[row * self.bins..][..deep].fill(false);
                }
            }
        }
    }

    fn block(&mut self, posts: &Posts, swept: &[(Vec3, Vec<Body>)]) {
        let half = (self.bins - 1) as f64 * ASIDE / 2.0;
        let beside: Vec<Vec<Post>> = (0..self.rows.len())
            .map(|row| {
                let middle = (self.point((row, 0)) + self.point((row, self.bins - 1))) * 0.5;
                // Thêm một bước xiên sang hàng kế.
                posts.around(middle, half + 0.6)
            })
            .collect();
        let gap = |row: usize, at: Vec3| {
            beside[row]
                .iter()
                .map(|p| p.distance(at))
                .fold(0.5, f64::min)
        };
        let mut gaps = vec![0.0; self.free.len()];
        for row in 0..self.rows.len() {
            for bin in 0..self.bins {
                let r = self.rows[row];
                let d = self.aside(bin);
                let fits = self.kind != WayKind::Sidewalk || {
                    let kerb = if r.corner { KERB_AT_CORNER } else { KERB };
                    d >= kerb - 1e-9 && d <= r.width - SQUEEZE
                };
                let k = row * self.bins + bin;
                if !fits {
                    self.free[k] = false;
                    continue;
                }
                let gap = gap(row, self.point((row, bin)));
                gaps[k] = gap;
                self.free[k] = gap > SQUEEZE;
                self.tight[k] = gap < RADIUS + CLEAR;
            }
        }
        self.keep_off_the_curves(swept);
        for row in 0..self.rows.len() {
            let Some(next) = self.step(row, 1) else {
                continue;
            };
            for bin in 0..self.bins {
                if !self.is_free((row, bin)) {
                    continue;
                }
                let from = self.point((row, bin));
                let mut open = 0;
                for by in -MOST_ASIDE..=MOST_ASIDE {
                    let to = bin as i32 + by;
                    if to < 0 || to >= self.bins as i32 || !self.is_free((next, to as usize)) {
                        continue;
                    }
                    let along = self.point((next, to as usize)) - from;
                    // Giữa hai điểm đều cách vật hơn nửa bước thì không thể có vật nào.
                    let ends = f64::min(
                        gaps[row * self.bins + bin],
                        gaps[next * self.bins + to as usize],
                    );
                    let open_road = ends > THICK + along.length() / 2.0;
                    if open_road
                        || [0.25, 0.5, 0.75]
                            .iter()
                            .all(|&part| gap(row, from + along * part) > THICK)
                    {
                        open |= 1 << (by + MOST_ASIDE);
                    }
                }
                self.steps[row * self.bins + bin] = open;
            }
        }
    }

    /// Từ ô này bước theo chiều `way` sang ô lệch `by` của hàng kế: có trống và không quệt vào vật nào giữa đường không.
    pub fn can_step(&self, (row, bin): Cell, way: i32, by: i32) -> bool {
        let to = bin as i32 + by;
        if to < 0 || to >= self.bins as i32 || !self.is_free((row, bin)) {
            return false;
        }
        // Ô kế có thể đã bị bỏ sau khi tính `steps`, vì là góc cụt.
        let bit = |cell: Cell, by: i32| {
            self.steps[cell.0 * self.bins + cell.1] >> (by + MOST_ASIDE) & 1 == 1
        };
        if way > 0 {
            bit((row, bin), by)
                && self
                    .step(row, 1)
                    .is_some_and(|r| self.is_free((r, to as usize)))
        } else {
            self.step(row, -1)
                .is_some_and(|r| self.is_free((r, to as usize)) && bit((r, to as usize), -by))
        }
    }

    /// Các hàng `from..to`, thành một dải riêng.
    fn part(&self, from: usize, to: usize) -> Self {
        let cells = from * self.bins..to * self.bins;
        let mut steps = self.steps[cells.clone()].to_vec();
        steps[(to - from - 1) * self.bins..].fill(0);
        Self {
            free: self.free[cells.clone()].to_vec(),
            tight: self.tight[cells].to_vec(),
            steps,
            ..Self::new(
                self.kind,
                self.rows[from..to].to_vec(),
                self.first,
                self.bins,
                false,
            )
        }
    }

    /// Hàng đầu tiên mà không ai đi từ hàng `from` tới được.
    fn barrier(&self, from: usize) -> Option<usize> {
        let mut reached: Vec<bool> = (0..self.bins).map(|b| self.is_free((from, b))).collect();
        for row in from + 1..self.rows.len() {
            if !reached.contains(&true) {
                return Some(row - 1);
            }
            reached = (0..self.bins)
                .map(|b| {
                    (-MOST_ASIDE..=MOST_ASIDE).any(|by| {
                        let from = b as i32 - by;
                        (0..self.bins as i32).contains(&from)
                            && reached[from as usize]
                            && self.can_step((row - 1, from as usize), 1, by)
                    })
                })
                .collect();
        }
        (!reached.contains(&true)).then_some(self.rows.len() - 1)
    }

    /// Đánh số các khúc mà hai người không qua nhau được. Hai khúc cách nhau vài bước thì tính là một: đứng chờ ở giữa là chắn cả hai đầu.
    fn find_necks(&mut self) {
        const JOIN: usize = 8;
        let n = self.rows.len();
        self.neck = vec![0; n];
        let mut last: Option<usize> = None;
        let mut id = 0;
        for row in (0..n).filter(|&r| f64::from(self.widest[r]) < PASSING) {
            match last {
                Some(before) if row - before <= JOIN => self.neck[before + 1..row].fill(id),
                _ => id += 1,
            }
            self.neck[row] = id;
            last = Some(row);
        }
    }

    /// Khúc hẹp mà hàng này thuộc về; 0 là chỗ hai người qua nhau được.
    pub fn neck(&self, row: usize) -> u32 {
        self.neck[row]
    }

    fn price(&mut self) {
        let n = self.rows.len();
        for (k, way) in [1, -1].into_iter().enumerate() {
            let mut cost = vec![f32::INFINITY; n * self.bins];
            // Vòng kín không có đầu cuối: đi ngược hai vòng, chỉ hiệu giữa các ô cùng hàng là có nghĩa.
            let laps = if self.closed { 2 } else { 1 };
            let mut after: Option<Vec<f32>> = None;
            for i in 0..n * laps {
                let i = i % n;
                let row = if way > 0 { n - 1 - i } else { i };
                let mut here = vec![f32::INFINITY; self.bins];
                for (bin, cost) in here.iter_mut().enumerate() {
                    if !self.is_free((row, bin)) {
                        continue;
                    }
                    let beside = |by: i32| {
                        usize::try_from(bin as i32 + by)
                            .is_ok_and(|b| b < self.bins && self.is_free((row, b)))
                    };
                    let tight = !beside(-1) || !beside(1);
                    let onward = after.as_ref().map_or(0.0, |after| {
                        (-MOST_ASIDE..=MOST_ASIDE)
                            .filter(|&by| self.can_step((row, bin), way, by))
                            .filter_map(|by| {
                                let to = usize::try_from(bin as i32 + by).ok()?;
                                Some(after.get(to)? + SLANT_COST[by.unsigned_abs() as usize])
                            })
                            .fold(f32::INFINITY, f32::min)
                    });
                    let squeeze = self.tight[row * self.bins + bin];
                    *cost = onward
                        + ALONG as f32
                        + if tight { TIGHT_COST } else { 0.0 }
                        + if squeeze { SQUEEZE_COST } else { 0.0 };
                }
                cost[row * self.bins..(row + 1) * self.bins].copy_from_slice(&here);
                after = Some(here);
            }
            self.cost[k] = cost;
        }
        // Góc cụt sau hàng xe, sau bàn ghế: vào được mà không ra được đầu kia thì coi như không trống. Bước đi thì đi ngược lại được, nên bỏ các ô đó
        // không làm hỏng đường của ô nào còn lại.
        for k in 0..self.free.len() {
            self.free[k] &= self.cost.iter().all(|c| c[k].is_finite());
        }
        let cells = (0..n).flat_map(|r| (0..self.bins).map(move |b| (r, b)));
        self.room = cells
            .map(|c| {
                if self.is_free(c) {
                    self.measure(c) as f32
                } else {
                    0.0
                }
            })
            .collect();
        let rows = self.room.chunks(self.bins);
        self.widest = rows
            .map(|r| r.iter().copied().fold(0.0, f32::max))
            .collect();
        self.find_necks();
    }
}

/// Một làn xe mà chỗ qua đường cắt ngang.
#[derive(Clone, Copy, Debug)]
pub struct CrossLane {
    pub path: PathId,
    /// Chỗ qua đường nằm từ đâu tới đâu trên đường xe chạy.
    pub near: f64,
    pub far: f64,
    /// Phần đường xe chạy của làn này, theo lệch ngang so với tim đường; làn ngoài cùng tính tới bó vỉa, làn trong cùng tới tim đường.
    pub lo: f64,
    pub hi: f64,
    pub stage: usize,
}

#[derive(Clone, Debug)]
pub struct Crossing {
    pub way: usize,
    /// Có vạch kẻ cho người đi bộ, ở nút giao này của `Network::nodes`; không có là chỗ qua giữa đoạn.
    pub zebra: Option<usize>,
    pub segment: usize,
    pub s: f64,
    /// Nửa bề rộng dọc theo đường xe chạy.
    pub half: f64,
    /// Dải vỉa hè và hàng ở hai bờ: hàng 0 của chỗ qua đường, rồi hàng cuối.
    pub landings: [(usize, usize); 2],
    pub lanes: Vec<CrossLane>,
    /// Các quãng lòng đường phải qua một mạch, theo lệch ngang so với tim đường; giữa hai quãng là chỗ đứng chờ.
    pub stages: Vec<(f64, f64)>,
    /// Các đường rẽ mà xe chạy ra vạch này khi có đèn xanh, trừ xe rẽ vào (xe rẽ thì phải nhường).
    pub guards: Vec<PathId>,
    /// Quãng lâu nhất trong chu kỳ mà mọi `guards` cùng đỏ, giây; vô cực khi không có đèn.
    pub window: f64,
}

impl Crossing {
    /// Bề rộng lòng đường.
    pub fn width(&self) -> f64 {
        self.stages[self.stages.len() - 1].1 - self.stages[0].0
    }
}

#[derive(Clone, Debug, Default)]
pub struct Ways {
    posts: Posts,
    pub ways: Vec<Way>,
    pub crossings: Vec<Crossing>,
}

/// Các vật trên vỉa hè, xếp theo ô vuông để hỏi nhanh.
#[derive(Clone, Debug, Default)]
struct Posts {
    cells: BTreeMap<(i32, i32), Vec<Post>>,
}

impl Posts {
    const CELL: f64 = 4.0;

    fn new(posts: &[Post]) -> Self {
        let mut cells: BTreeMap<(i32, i32), Vec<Post>> = BTreeMap::new();
        for post in posts {
            let body = &post.body;
            let reach = body.half_length.hypot(body.half_width) + post.round + 0.5;
            let range = |v: f64| {
                let cell = |v: f64| (v / Self::CELL).floor() as i32;
                cell(v - reach)..=cell(v + reach)
            };
            for x in range(body.at.x) {
                for z in range(body.at.z) {
                    cells.entry((x, z)).or_default().push(*post);
                }
            }
        }
        Self { cells }
    }

    /// Từ điểm này tới vật gần nhất, trong tầm nửa mét.
    fn gap(&self, at: Vec3) -> f64 {
        let cell = |v: f64| (v / Self::CELL).floor() as i32;
        let near = self.cells.get(&(cell(at.x), cell(at.z)));
        near.into_iter()
            .flatten()
            .map(|p| p.distance(at))
            .fold(0.5, f64::min)
    }

    /// Các vật mà điểm nào trong vòng `radius` quanh đây cũng chỉ cần xét tới. Hỏi một lần cho cả hàng, khỏi tra bảng ở từng ô.
    fn around(&self, at: Vec3, radius: f64) -> Vec<Post> {
        let cell = |v: f64| (v / Self::CELL).floor() as i32;
        let mut out: Vec<Post> = Vec::new();
        for x in cell(at.x - radius)..=cell(at.x + radius) {
            for post in (cell(at.z - radius)..=cell(at.z + radius))
                .filter_map(|z| self.cells.get(&(x, z)))
                .flatten()
            {
                let near = post.distance(at) < radius + 0.5;
                if near && !out.iter().any(|p| p.body.at == post.body.at) {
                    out.push(*post);
                }
            }
        }
        out
    }
}

/// Một bên của một đoạn, và nó nối sang đâu ở từng đầu: (đoạn, bên, đầu, góc phố ở giữa).
type Half = (usize, usize);
type Edge = Vec<(Vec3, Vec3)>;
type Joint = (Half, usize, Edge);

fn walkable(net: &Network, (segment, side): Half) -> bool {
    let seg = &net.segments[segment];
    let at = seg.side_at(seg.length() / 2.0, side);
    seg.class == Class::Street
        && matches!(seg.sides[side].own.border, Border::Kerb | Border::Town)
        && at.walk - at.edge >= NARROWEST
}

fn joints(net: &Network) -> BTreeMap<(Half, usize), Joint> {
    let mut out = BTreeMap::new();
    for node in &net.nodes {
        let n = node.arms.len();
        let edges: Vec<Edge> = match &node.kind {
            NodeKind::Junction(shape) => shape.corners.iter().map(|c| c.edge.clone()).collect(),
            NodeKind::Join if n == 2 => vec![Vec::new(); 2],
            _ => continue,
        };
        for (k, edge) in edges.into_iter().enumerate() {
            let (a, b) = (node.arms[k], node.arms[(k + 1) % n]);
            let from = ((a.segment, a.right_side()), a.end);
            let to = ((b.segment, 1 - b.right_side()), b.end);
            if !walkable(net, from.0) || !walkable(net, to.0) {
                continue;
            }
            let back = edge.iter().rev().copied().collect();
            out.insert(from, (to.0, to.1, edge));
            out.insert(to, (from.0, from.1, back));
        }
    }
    out
}

fn lift_of(net: &Network, (segment, side): Half) -> f64 {
    match net.segments[segment].sides[side].own.border {
        Border::Town => TOWN_KERB_HEIGHT,
        _ => KERB_HEIGHT,
    }
}

/// Các hàng của một bên đoạn, đi từ đầu `end`.
fn side_rows(net: &Network, half: Half, end: usize) -> Vec<Row> {
    let (segment, side) = half;
    let seg = &net.segments[segment];
    let sign = if side == RIGHT { 1.0 } else { -1.0 };
    let limit = |e: usize| seg.from_end(e, seg.ends[e].cut);
    let (a, b) = (limit(end), limit(1 - end));
    let n = ((b - a).abs() / ALONG).round().max(1.0) as usize;
    (0..n)
        .map(|i| {
            let s = a + (b - a) * (i as f64 + 0.5) / n as f64;
            let at = seg.side_at(s, side);
            Row {
                at: seg.curve.at(s, sign * at.edge),
                out: right_of(seg.curve.heading(s)) * sign,
                segment,
                side,
                s,
                lift: lift_of(net, half),
                width: at.walk - at.edge,
                corner: false,
            }
        })
        .collect()
}

/// Các hàng quanh một góc phố, theo mép nhựa `edge`.
fn corner_rows(net: &Network, edge: &Edge, from: (Half, usize), to: (Half, usize)) -> Vec<Row> {
    let mut marks = vec![0.0];
    for pair in edge.windows(2) {
        marks.push(marks[marks.len() - 1] + flat_distance(pair[0].0, pair[1].0));
    }
    let long = marks[marks.len() - 1];
    if long < 1e-6 {
        return Vec::new();
    }
    let place = |((segment, side), end): (Half, usize)| {
        let seg = &net.segments[segment];
        let s = seg.from_end(end, seg.ends[end].cut);
        let at = seg.side_at(s, side);
        (
            segment,
            side,
            s,
            at.walk - at.edge,
            lift_of(net, (segment, side)),
        )
    };
    let (a, b) = (place(from), place(to));
    let n = (long / ALONG).round().max(1.0) as usize;
    (0..n)
        .map(|i| {
            let part = (i as f64 + 0.5) / n as f64;
            let at = part * long;
            let k = marks
                .partition_point(|m| *m <= at)
                .clamp(1, marks.len() - 1);
            let f = (at - marks[k - 1]) / (marks[k] - marks[k - 1]).max(1e-9);
            let mix = |x: Vec3, y: Vec3| x + (y - x) * f;
            let near = if part < 0.5 { a } else { b };
            Row {
                at: mix(edge[k - 1].0, edge[k].0),
                out: mix(edge[k - 1].1, edge[k].1).normalized(),
                segment: near.0,
                side: near.1,
                s: near.2,
                lift: a.4 + (b.4 - a.4) * part,
                width: a.3 + (b.3 - a.3) * part,
                corner: true,
            }
        })
        .collect()
}

/// Mọi dải vỉa hè liền nhau.
fn sidewalks(net: &Network, map: &Map, posts: &Posts) -> Vec<Way> {
    let nodes = map.junctions.iter().enumerate();
    let swept: Vec<_> = nodes
        .map(|(j, junction)| (junction.at, map.swept(j)))
        .collect();
    let joints = joints(net);
    let halves: Vec<Half> = (0..net.segments.len())
        .flat_map(|s| [(s, RIGHT), (s, LEFT)])
        .filter(|&h| walkable(net, h))
        .collect();
    let mut done: Vec<Half> = Vec::new();
    let mut out = Vec::new();
    // Dải có đầu trước, vòng kín sau.
    for looking_for_ends in [true, false] {
        for &half in &halves {
            if done.contains(&half) {
                continue;
            }
            let open = (0..2).find(|&e| !joints.contains_key(&(half, e)));
            let Some(start) = open.or((!looking_for_ends).then_some(0)) else {
                continue;
            };
            let (mut at, mut end) = (half, start);
            let mut rows = Vec::new();
            let mut closed = false;
            loop {
                done.push(at);
                rows.extend(side_rows(net, at, end));
                let Some((next, its_end, edge)) = joints.get(&(at, 1 - end)) else {
                    break;
                };
                rows.extend(corner_rows(net, edge, (at, 1 - end), (*next, *its_end)));
                (at, end) = (*next, *its_end);
                if at == half {
                    closed = true;
                    break;
                }
            }
            add_sidewalk(&mut out, rows, closed, posts, &swept);
        }
    }
    out
}

/// Cắt dải ở chỗ bị chắn kín, rồi tính giá đường đi.
fn add_sidewalk(
    out: &mut Vec<Way>,
    mut rows: Vec<Row>,
    closed: bool,
    posts: &Posts,
    swept: &[(Vec3, Vec<Body>)],
) {
    /// Khúc ngắn hơn mức này (hàng) giữa hai chỗ bị chắn thì bỏ.
    const SHORTEST: usize = 20;
    let make = |rows: Vec<Row>, closed: bool| {
        let widest = rows.iter().map(|r| r.width).fold(0.0, f64::max);
        let bins = ((widest - KERB) / ASIDE) as usize + 1;
        let mut way = Way::new(WayKind::Sidewalk, rows, KERB, bins, closed);
        way.block(posts, swept);
        way
    };
    let mut whole = make(rows.clone(), closed);
    if closed {
        let Some(shut) = whole.barrier(0) else {
            whole.price();
            out.push(whole);
            return;
        };
        // Vòng bị chắn ở một chỗ thì thành dải hở, bắt đầu từ sau chỗ đó.
        let n = rows.len();
        rows.rotate_left((shut + 1) % n);
        whole = make(rows, false);
    }
    let (mut from, n) = (0, whole.rows.len());
    while from < n {
        let shut = whole.barrier(from);
        // Bỏ các hàng cuối mà không ai tới được, để hàng cuối còn chỗ đứng.
        let to = shut.unwrap_or(n);
        if to >= from + SHORTEST {
            let mut way = whole.part(from, to);
            way.ends = [from == 0 && !closed, to == n && !closed];
            way.price();
            out.push(way);
        }
        from = shut.map_or(n, |k| k + 1);
    }
}

impl Ways {
    pub fn new(net: &Network, map: &Map, posts: &[Post]) -> Self {
        let posts = Posts::new(posts);
        let mut out = Self {
            ways: sidewalks(net, map, &posts),
            crossings: Vec::new(),
            posts: Posts::default(),
        };
        for (segment, seg) in net.segments.iter().enumerate() {
            if !walkable(net, (segment, LEFT)) || !walkable(net, (segment, RIGHT)) {
                continue;
            }
            for end in 0..2 {
                if let Some((a, b)) = seg.ends[end].crosswalk {
                    let node = [seg.from, seg.to][end];
                    let s = seg.from_end(end, (a + b) / 2.0);
                    out.add_crossing(
                        net,
                        map,
                        &posts,
                        segment,
                        s,
                        (b - a) / 2.0,
                        Some((node, end)),
                    );
                }
            }
            let parked = net.parkings.iter().any(|p| p.segment == segment);
            let narrow = [LEFT, RIGHT]
                .iter()
                .all(|&side| seg.sides[side].lanes() == 1);
            if parked || !narrow || seg.median.is_some() {
                continue;
            }
            let (from, to) = (INFORMAL_AWAY, seg.length() - INFORMAL_AWAY);
            let count = ((to - from) / INFORMAL_EVERY).floor() as i32 + 1;
            for i in 0..count.max(0) {
                let middle = from + (to - from) * (f64::from(i) + 0.5) / f64::from(count);
                // Dịch tới chỗ hai bờ đều không vướng cây, xe đỗ.
                for by in [0.0, 1.2, -1.2, 2.4, -2.4, 3.6, -3.6, 5.0, -5.0, 7.0, -7.0] {
                    if out.add_crossing(net, map, &posts, segment, middle + by, INFORMAL_HALF, None)
                    {
                        break;
                    }
                }
            }
        }
        out.posts = posts;
        out
    }

    /// Đi thẳng từ chỗ này tới chỗ kia có quệt vào vật nào không. Dùng khi không đi theo lưới: tránh nhau, bước lên bước xuống chỗ qua đường.
    pub fn is_clear(&self, from: Vec3, to: Vec3) -> bool {
        let n = (flat_distance(from, to) / 0.08).ceil().max(1.0) as usize;
        (1..=n).all(|i| self.posts.gap(from + (to - from) * (i as f64 / n as f64)) > THICK)
    }

    /// Ô trống gần chỗ này nhất trên dải `way` mà đi thẳng tới được.
    pub fn join(&self, way: usize, at: Vec3) -> Option<Cell> {
        self.ways[way].nearest(at, |p| self.is_clear(at, p))
    }

    /// Thêm một chỗ qua đường; trả false khi hai bờ không có chỗ bước xuống.
    #[allow(clippy::too_many_arguments)]
    fn add_crossing(
        &mut self,
        net: &Network,
        map: &Map,
        posts: &Posts,
        segment: usize,
        s: f64,
        half: f64,
        zebra: Option<(usize, usize)>,
    ) -> bool {
        let seg = &net.segments[segment];
        let sides = [LEFT, RIGHT].map(|side| seg.side_at(s, side));
        let edges = [-sides[0].edge, sides[1].edge];
        let (from, to) = (edges[0] - APRON, edges[1] + APRON);
        let n = ((to - from) / ALONG).round() as usize;
        let heading = seg.curve.heading(s);
        let lifts = [LEFT, RIGHT].map(|side| lift_of(net, (segment, side)));
        let median = match seg.median {
            Some(MedianKind::Kerb) => Some((-sides[0].median, sides[1].median)),
            Some(_) => return false,
            None => None,
        };
        let rows = (0..=n)
            .map(|i| {
                let x = from + (to - from) * i as f64 / n as f64;
                // Bước lên, xuống bó vỉa trong khoảng một hàng.
                let kerb = |beyond: f64, lift: f64| (beyond / ALONG + 0.5).clamp(0.0, 1.0) * lift;
                Row {
                    at: seg.curve.at(s, x),
                    out: direction(heading),
                    segment,
                    side: if x < 0.0 { LEFT } else { RIGHT },
                    s: x,
                    lift: kerb(edges[0] - x, lifts[0]).max(kerb(x - edges[1], lifts[1])),
                    width: 0.0,
                    corner: false,
                }
            })
            .collect();
        let reach = half - RADIUS - CLEAR;
        let bins = 2 * (reach / ASIDE) as usize + 1;
        let first = -((bins / 2) as f64) * ASIDE;
        let index = self.crossings.len();
        let mut way = Way::new(WayKind::Crossing(index), rows, first, bins, false);
        way.block(posts, &[]);
        if way.barrier(0).is_some() {
            return false;
        }
        way.price();
        let landing = |side: usize| {
            let near = |r: &Row| r.segment == segment && r.side == side && !r.corner;
            let of = |(w, way): (usize, &Way)| {
                let rows = way.rows.iter().enumerate();
                rows.filter(|(_, r)| near(r) && (r.s - s).abs() < ALONG)
                    .map(|(k, r)| (w, k, (r.s - s).abs()))
                    .min_by(|a, b| a.2.total_cmp(&b.2))
            };
            let ways = self.ways.iter().enumerate();
            ways.filter(|(_, w)| w.kind == WayKind::Sidewalk)
                .filter_map(of)
                .min_by(|a, b| a.2.total_cmp(&b.2))
                .map(|(w, k, _)| (w, k))
        };
        let (Some(a), Some(b)) = (landing(LEFT), landing(RIGHT)) else {
            return false;
        };
        let refuge = median.filter(|m| m.1 - m.0 >= REFUGE);
        let stages = match refuge {
            Some((lo, hi)) => vec![(edges[0], lo), (hi, edges[1])],
            None => vec![(edges[0], edges[1])],
        };
        let mut lanes = Vec::new();
        for (side, sign) in [(LEFT, -1), (RIGHT, 1)] {
            let count = seg.sides[side].lanes() as i32;
            for lane in 1..=count {
                let Some(path) = map.lane(LaneId {
                    segment,
                    lane: lane * sign,
                }) else {
                    continue;
                };
                let at = &sides[side];
                let inner = if lane == 1 {
                    at.median
                } else {
                    at.bound(lane as usize - 1)
                };
                let outer = if lane == count {
                    at.edge
                } else {
                    at.bound(lane as usize)
                };
                let ends = [inner * f64::from(sign), outer * f64::from(sign)];
                let u = map.paths[path].at_station(s);
                lanes.push(CrossLane {
                    path,
                    near: u - half,
                    far: u + half,
                    lo: ends[0].min(ends[1]),
                    hi: ends[0].max(ends[1]),
                    stage: usize::from(refuge.is_some() && sign > 0),
                });
            }
        }
        let guards = zebra.map_or(Vec::new(), |(node, _)| guards(net, map, &lanes, node));
        let window = zebra.map_or(f64::INFINITY, |(node, _)| window(net, map, &guards, node));
        self.ways.push(way);
        self.crossings.push(Crossing {
            way: self.ways.len() - 1,
            zebra: zebra.map(|z| z.0),
            segment,
            s,
            half,
            landings: [a, b],
            lanes,
            stages,
            guards,
            window,
        });
        true
    }

    /// Khu của một hàng trên vỉa hè.
    pub fn zone(net: &Network, row: &Row) -> Zone {
        net.segments[row.segment].zone
    }
}

/// Các đường rẽ mang xe tới vạch: mọi hướng của xe đi vào nút từ nhánh này, và xe đi thẳng qua nút vào nhánh này.
fn guards(net: &Network, map: &Map, lanes: &[CrossLane], node: usize) -> Vec<PathId> {
    if net.nodes[node].signals.is_none() {
        return Vec::new();
    }
    let mut out = Vec::new();
    for lane in lanes {
        let path = &map.paths[lane.path];
        if path
            .stop
            .is_some_and(|(j, _)| map.junctions[j].node == node)
        {
            out.extend(path.next.iter().copied());
        }
        let straight = |&&p: &&PathId| map.paths[p].turn == Turn::Straight;
        let arriving = path.previous.iter().filter(straight).copied();
        let here = |p: &PathId| {
            map.junctions
                .iter()
                .any(|j| j.node == node && j.links.contains(p))
        };
        out.extend(arriving.filter(here));
    }
    out.sort_unstable();
    out.dedup();
    out
}

fn window(net: &Network, map: &Map, guards: &[PathId], node: usize) -> f64 {
    use crate::signals::Light;
    let Some(junction) = map.junctions.iter().find(|j| j.node == node) else {
        return f64::INFINITY;
    };
    let Some(plan) = &junction.plan else {
        return f64::INFINITY;
    };
    let mut best = 0.0_f64;
    let mut time = 0.0;
    while time < plan.cycle() + 1.0 {
        let states = guards.iter().map(|&g| junction.light(net, map, g, time));
        let left = states.fold(f64::INFINITY, |left, (light, until)| {
            if light == Light::Red {
                left.min(until)
            } else {
                0.0
            }
        });
        best = best.max(left);
        time += 0.5;
    }
    best
}
