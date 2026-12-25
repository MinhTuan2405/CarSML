//! Lưới tam giác của đường, sinh hoàn toàn từ `Network`: mặt đường, nút giao, vạch, bó vỉa, hộ lan, taluy và va chạm.
//! Godot chỉ đổi sang `ArrayMesh`. Tam giác xếp theo chiều kim đồng hồ khi nhìn vào mặt trước, như Godot.
//!
//! Mặt đường ghép từ các mảnh chung đỉnh nên không có khe và không chồng nhau; `tests/road_mesh.rs` kiểm điều đó.

use super::curve::flat_distance;
use super::data::{Border, MedianKind, Surface};
use super::markings::{self, Stripe};
use super::network::{Arm, JunctionShape, Network, NodeKind, RampLine, ramp_offset, sign_of};
use super::shape::{LEFT, RIGHT};
use super::yard::PaintColor;
use crate::vehicle::Vec3;
use std::collections::{BTreeMap, HashMap};

/// Chiều dài một đoạn lưới. Dài hơn thì ít lệnh vẽ hơn nhưng vẽ thừa nhiều hơn phần khuất.
const CHUNK: f64 = 400.0;
/// Cột hộ lan tắt theo tầm nhìn nên chia ngắn hơn.
const POST_CHUNK: f64 = 200.0;
/// Cạnh ô vuông chia lưới va chạm, để game chỉ giữ phần quanh xe.
pub const SOLID_CELL: f64 = 120.0;
const STEP: f64 = 4.0;
const POST_SPACING: f64 = 4.0;
/// Vạch cao hơn mặt đường chừng này.
const PAINT: f64 = 0.012;
const RAIL_TOP: f64 = 0.8;
/// Tôn sóng nhô ra khỏi lưng tôn chừng này.
const RAIL_BULGE: f64 = 0.085;
/// Lưng cột hộ lan.
const RAIL_DEPTH: f64 = 0.12;
pub const KERB_HEIGHT: f64 = 0.12;
/// Vỉa hè do cảnh khu phố dựng, bằng `CURB` của game/world/town/strip.gd.
pub const TOWN_KERB_HEIGHT: f64 = 0.15;
/// Bề dày dầm cầu, tính từ mặt đường xuống đáy dầm.
pub const DECK: f64 = 1.1;
/// Trụ cầu: bán kính cột, và cột cách tim cầu bằng chừng này phần nửa bề rộng.
pub const PIER_RADIUS: f64 = 0.45;
const PIER_SPREAD: f64 = 0.55;
const PIER_SIDES: usize = 12;
const KERB_SLOPE: f64 = 0.03;
const MEDIAN_KERB: f64 = 0.2;
/// Mặt cắt tôn sóng hai gân: (nhô về phía xe, độ cao).
const W_BEAM: [(f64, f64); 11] = [
    (0.0, 0.46),
    (0.02, 0.49),
    (0.075, 0.51),
    (0.085, 0.55),
    (0.02, 0.6),
    (0.0, 0.62),
    (0.02, 0.64),
    (0.085, 0.69),
    (0.075, 0.73),
    (0.02, 0.76),
    (0.0, 0.79),
];

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Material {
    Asphalt,
    /// Mặt đường bê tông.
    Slab,
    /// Vạch sơn trắng, vàng.
    White,
    Yellow,
    /// Dải phân cách, bó vỉa.
    Concrete,
    Sidewalk,
    Grass,
    Rail,
    /// Dải phẳng sau lưng tôn, chỉ để đổ bóng.
    RailShade,
}

impl Material {
    pub fn name(self) -> &'static str {
        match self {
            Self::Asphalt => "asphalt",
            Self::Slab => "slab",
            Self::White => "white",
            Self::Yellow => "yellow",
            Self::Concrete => "concrete",
            Self::Sidewalk => "sidewalk",
            Self::Grass => "grass",
            Self::Rail => "rail",
            Self::RailShade => "rail_shade",
        }
    }
}

/// Các tam giác chung một vật liệu trong một khúc. Cứ ba đỉnh là một tam giác.
#[derive(Clone, Debug, Default)]
pub struct Soup {
    pub vertices: Vec<Vec3>,
    pub normals: Vec<Vec3>,
}

#[derive(Clone, Debug, Default)]
pub struct Model {
    /// Khóa là (khúc, vật liệu). Mỗi khúc là một vùng khoảng 400 m, để vẽ và để nạp dần theo khúc.
    pub parts: BTreeMap<(usize, Material), Soup>,
    /// Cột hộ lan theo từng cụm: (chân cột trên mặt đường, hướng).
    pub posts: BTreeMap<usize, Vec<(Vec3, f64)>>,
    /// Va chạm: mặt đường, taluy, vỉa hè.
    pub ground: Vec<Vec3>,
    /// Va chạm: hộ lan, dải phân cách có hộ lan.
    pub walls: Vec<Vec3>,
}

/// Va chạm của một ô `SOLID_CELL`. Tam giác thuộc ô chứa trọng tâm của nó nên có thể thò ra ngoài ô.
#[derive(Clone, Debug, Default)]
pub struct SolidCell {
    pub ground: Vec<Vec3>,
    pub walls: Vec<Vec3>,
}

/// Hình chữ nhật trên mặt bằng: góc nhỏ, góc lớn (x, z).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Bounds {
    pub low: [f64; 2],
    pub high: [f64; 2],
}

impl Bounds {
    /// Khung bao các điểm; không có điểm nào thì trả None.
    pub fn of(points: &[Vec3]) -> Option<Self> {
        let first = points.first()?;
        let mut b = Self {
            low: [first.x, first.z],
            high: [first.x, first.z],
        };
        for p in points {
            for (i, v) in [p.x, p.z].into_iter().enumerate() {
                b.low[i] = b.low[i].min(v);
                b.high[i] = b.high[i].max(v);
            }
        }
        Some(b)
    }
}

impl Model {
    /// Chia `ground` và `walls` theo ô. Gộp mọi ô lại thì được đúng các tam giác ban đầu, không thiếu, không trùng.
    pub fn solid_cells(&self) -> BTreeMap<(i64, i64), SolidCell> {
        let mut cells: BTreeMap<(i64, i64), SolidCell> = BTreeMap::new();
        for t in self.ground.as_chunks::<3>().0 {
            cells.entry(cell_of(t)).or_default().ground.extend(t);
        }
        for t in self.walls.as_chunks::<3>().0 {
            cells.entry(cell_of(t)).or_default().walls.extend(t);
        }
        cells
    }
}

fn cell_of(t: &[Vec3]) -> (i64, i64) {
    let axis = |f: fn(&Vec3) -> f64| {
        (t.iter().map(f).sum::<f64>() / t.len() as f64 / SOLID_CELL).floor() as i64
    };
    (axis(|p| p.x), axis(|p| p.z))
}

/// Một hàng của dải lưới. `right` có thể khác 1 mét ở hàng chéo.
#[derive(Clone, Copy, Debug)]
struct Row {
    s: f64,
    origin: Vec3,
    right: Vec3,
    up: Vec3,
}

impl Row {
    fn at(&self, x: f64, y: f64) -> Vec3 {
        self.origin + self.right * x + self.up * y
    }
}

type Profile = Vec<(f64, f64)>;

pub fn build(net: &Network) -> Model {
    let mut b = Builder {
        net,
        model: Model::default(),
        chunks: HashMap::new(),
        clumps: HashMap::new(),
        stations: (0..net.segments.len()).map(|i| stations(net, i)).collect(),
    };
    for i in 0..net.segments.len() {
        b.surface(i);
        b.median(i);
        for side in [RIGHT, LEFT] {
            b.border(i, side);
        }
        b.lines(i);
        b.arm_paint(i);
        b.bridges(i);
    }
    for (i, node) in net.nodes.iter().enumerate() {
        match &node.kind {
            NodeKind::Junction(shape) => b.junction(i, shape),
            NodeKind::Join | NodeKind::Ramps => b.joint(i),
            NodeKind::End => {}
        }
    }
    for i in 0..net.gores.len() {
        b.gore(i);
    }
    for i in 0..net.parkings.len() {
        b.parking(i);
    }
    b.yard();
    b.model
}

/// Các lý trình có hàng đỉnh: cách nhau tối đa `STEP`, dày hơn ở chỗ cong gắt, và có đủ mọi chỗ mặt cắt đổi đột ngột.
fn stations(net: &Network, i: usize) -> Vec<f64> {
    let seg = &net.segments[i];
    let length = seg.length();
    let n = seg.curve.points.len() - 1;
    let sharpest = |a: f64, b: f64| {
        let (a, b) = (
            (a / seg.curve.step) as usize,
            (b / seg.curve.step).ceil() as usize,
        );
        (a..b.min(n))
            .map(|j| ((seg.curve.headings[j + 1] - seg.curve.headings[j]) / seg.curve.step).abs())
            .fold(0.0, f64::max)
    };
    let pitch = if sharpest(0.0, length) < 1.0 / 400.0 {
        CHUNK
    } else {
        20.0
    };
    let mut breaks = vec![0.0, length];
    let mut s = pitch;
    while s < length {
        breaks.push(s);
        s += pitch;
    }
    let (from, to) = seg.surface_range();
    breaks.extend([from, to]);
    for (end, e) in seg.ends.iter().enumerate() {
        breaks.push(seg.from_end(end, e.mark));
        if let Some(skew) = e.skew {
            breaks.extend([skew.left, skew.right]);
        }
    }
    for side in [RIGHT, LEFT] {
        for (g, a, b) in net.gores_of(i, side) {
            breaks.push(if g.main.end == 0 { b } else { a });
        }
    }
    for b in &seg.bridges {
        breaks.extend(b.s);
        breaks.extend(&b.piers);
    }
    for p in net.parkings.iter().filter(|p| p.segment == i) {
        breaks.extend(p.s);
        breaks.extend(p.gate);
    }
    breaks.retain(|s| (0.0..=length).contains(s));
    breaks.sort_by(f64::total_cmp);
    breaks.dedup_by(|a, b| (*a - *b).abs() < 1e-6);
    let mut out = vec![0.0];
    for w in breaks.windows(2) {
        // Dây cung lệch khỏi cung dưới 5 mm.
        let step = STEP.min((0.04 / sharpest(w[0], w[1]).max(1e-9)).sqrt());
        let n = ((w[1] - w[0]) / step - 1e-3).ceil().max(1.0) as usize;
        out.extend((1..=n).map(|j| w[0] + (w[1] - w[0]) * j as f64 / n as f64));
    }
    out
}

struct Builder<'a> {
    net: &'a Network,
    model: Model,
    chunks: HashMap<(usize, i64, i64), usize>,
    clumps: HashMap<(usize, i64, i64), usize>,
    stations: Vec<Vec<f64>>,
}

impl Builder<'_> {
    /// Đoạn dài chia theo lý trình; đoạn ngắn và nút giao gộp theo ô trên mặt bằng để đỡ lệnh vẽ.
    fn chunk_key(&self, segment: usize, s: f64, size: f64) -> (usize, i64, i64) {
        let seg = &self.net.segments[segment];
        if seg.length() > CHUNK {
            let last = (seg.length() / size - 1e-6).floor();
            (segment + 1, (s / size).floor().min(last) as i64, 0)
        } else {
            cell_key(seg.curve.point(s), size)
        }
    }

    fn chunk(&mut self, segment: usize, s: f64) -> usize {
        let key = self.chunk_key(segment, s, CHUNK);
        self.chunk_id(key)
    }

    fn chunk_id(&mut self, key: (usize, i64, i64)) -> usize {
        let next = self.chunks.len();
        *self.chunks.entry(key).or_insert(next)
    }

    fn part(&mut self, chunk: usize, material: Material) -> &mut Soup {
        self.model.parts.entry((chunk, material)).or_default()
    }

    /// Cắt khoảng `from..to` theo khúc lưới.
    fn split(&mut self, i: usize, from: f64, to: f64) -> Vec<(usize, f64, f64)> {
        let long = self.net.segments[i].length() > CHUNK;
        let mut out = Vec::new();
        let mut a = from;
        while a < to - 1e-6 {
            let b = if long {
                (((a + 1e-6) / CHUNK).floor() * CHUNK + CHUNK).min(to)
            } else {
                to
            };
            out.push((self.chunk(i, (a + b) / 2.0), a, b));
            a = b;
        }
        out
    }

    fn row(&self, i: usize, s: f64) -> Row {
        let f = self.net.segments[i].curve.frame(s);
        Row {
            s,
            origin: f.origin,
            right: f.right,
            up: f.up,
        }
    }

    fn rows(&self, i: usize, from: f64, to: f64) -> Vec<Row> {
        let mut out = vec![self.row(i, from)];
        out.extend(
            self.stations[i]
                .iter()
                .filter(|s| **s > from + 1e-4 && **s < to - 1e-4)
                .map(|&s| self.row(i, s)),
        );
        out.push(self.row(i, to));
        out
    }

    /// Dải lưới dọc đoạn, tự chia khúc.
    fn strip(
        &mut self,
        i: usize,
        material: Material,
        (from, to): (f64, f64),
        profile: &dyn Fn(f64) -> Profile,
    ) {
        for (chunk, a, b) in self.split(i, from, to) {
            let rows = self.rows(i, a, b);
            let profiles: Vec<Profile> = rows.iter().map(|r| profile(r.s)).collect();
            ribbon(self.part(chunk, material), &rows, &profiles);
        }
    }

    fn collide(&mut self, i: usize, (from, to): (f64, f64), profile: &dyn Fn(f64) -> Profile) {
        let rows = self.rows(i, from, to);
        let profiles: Vec<Profile> = rows.iter().map(|r| profile(r.s)).collect();
        faces(&mut self.model.ground, &rows, &profiles);
    }

    fn wall(&mut self, i: usize, (from, to): (f64, f64), profile: &dyn Fn(f64) -> Profile) {
        let rows = self.rows(i, from, to);
        let profiles: Vec<Profile> = rows.iter().map(|r| profile(r.s)).collect();
        faces(&mut self.model.walls, &rows, &profiles);
    }

    fn surface_material(&self, i: usize) -> Material {
        match self.net.segments[i].surface {
            Surface::Asphalt => Material::Asphalt,
            Surface::Concrete => Material::Slab,
        }
    }

    /// Mặt đường: hai đỉnh mỗi hàng, ở hai mép nhựa. Đầu đường dẫn có thêm một hàng chéo trùng với mặt cắt đường chính.
    fn surface(&mut self, i: usize) {
        let net = self.net;
        let seg = &net.segments[i];
        let range = seg.surface_range();
        let material = self.surface_material(i);
        let edges = |s: f64| {
            vec![
                (-seg.side_at(s, LEFT).edge, 0.0),
                (seg.side_at(s, RIGHT).edge, 0.0),
            ]
        };
        self.strip(i, material, range, &edges);
        self.collide(i, range, &edges);
        // Tia dò của bánh xe thỉnh thoảng lọt đúng khe giữa hai tam giác. Lớp thứ hai cùng độ cao, lệch nửa nhịp, bịt các khe đó.
        let rows = between(&self.rows(i, range.0, range.1), |s| self.row(i, s));
        let profiles: Vec<Profile> = rows
            .iter()
            .map(|r| {
                let e = edges(r.s);
                vec![e[0], (0.3, 0.0), e[1]]
            })
            .collect();
        faces(&mut self.model.ground, &rows, &profiles);
        for end in [0, 1] {
            let Some(skew) = self.skew_row(i, end) else {
                continue;
            };
            let cut = seg.from_end(end, seg.ends[end].cut);
            let mut rows = vec![self.row(i, cut), skew];
            if end == 0 {
                rows.reverse();
            }
            let profiles: Vec<Profile> = rows.iter().map(|r| edges(r.s)).collect();
            let chunk = self.chunk(i, cut);
            ribbon(self.part(chunk, material), &rows, &profiles);
            faces(&mut self.model.ground, &rows, &profiles);
        }
    }

    /// Hàng cuối của đường dẫn, nằm chéo trên đường vuông góc với đường chính.
    fn skew_row(&self, i: usize, end: usize) -> Option<Row> {
        let seg = &self.net.segments[i];
        let skew = seg.ends[end].skew?;
        let cut = seg.from_end(end, seg.ends[end].cut);
        let (l, r) = (
            seg.side_at(skew.left, LEFT).edge,
            seg.side_at(skew.right, RIGHT).edge,
        );
        let mut a = seg.curve.at(skew.left, -l);
        let mut b = seg.curve.at(skew.right, r);
        a.y = skew.height;
        b.y = skew.height;
        // Mặt cắt tại `cut` có thể khác vài mm so với tại hai mép; chia tỉ lệ theo nó để hai đầu trùng khít.
        let (l, r) = (seg.side_at(cut, LEFT).edge, seg.side_at(cut, RIGHT).edge);
        Some(Row {
            s: cut,
            origin: a + (b - a) * (l / (l + r)),
            right: (b - a) * (1.0 / (l + r)),
            up: Vec3::UP,
        })
    }

    /// Khoảng có dải phân cách: dừng trước vạch dừng và vạch người đi bộ ở nút giao.
    fn median_range(&self, i: usize) -> (f64, f64) {
        let seg = &self.net.segments[i];
        (seg.ends[0].mark, seg.length() - seg.ends[1].mark)
    }

    fn median(&mut self, i: usize) {
        let net = self.net;
        let seg = &net.segments[i];
        let Some(kind) = seg.median else { return };
        let range = self.median_range(i);
        let half = |s: f64| seg.side_at(s, RIGHT).median;
        match kind {
            MedianKind::Barrier => {
                self.strip(i, Material::Concrete, range, &|s| {
                    let w = half(s) - 0.12;
                    vec![
                        (-w, 0.0),
                        (-w, 0.22),
                        (-w + 0.06, 0.26),
                        (w - 0.06, 0.26),
                        (w, 0.22),
                        (w, 0.0),
                    ]
                });
                for sign in [-1.0, 1.0] {
                    self.rail(i, range, &|s| sign * (half(s) - RAIL_BULGE), -sign);
                }
                let wall = |s: f64| wall_profile(-half(s), half(s));
                self.wall(i, range, &wall);
                for end in [0, 1] {
                    if !self.continues(i, end) {
                        let s = if end == 0 { range.0 } else { range.1 };
                        self.wall_cap(i, s, end, &wall(s));
                    }
                }
            }
            MedianKind::Kerb => {
                let profile = |s: f64| {
                    let w = half(s);
                    let top = w - KERB_SLOPE;
                    vec![
                        (-w, 0.0),
                        (-top, MEDIAN_KERB),
                        (-top, MEDIAN_KERB),
                        (top, MEDIAN_KERB),
                        (top, MEDIAN_KERB),
                        (w, 0.0),
                    ]
                };
                self.strip(i, Material::Concrete, range, &profile);
                self.collide(i, range, &profile);
                for end in [0, 1] {
                    let s = if end == 0 { range.0 } else { range.1 };
                    self.end_cap(i, s, end, Material::Concrete, &profile(s));
                }
            }
        }
    }

    /// Đường chính đi tiếp qua nút ở đầu này, nên hộ lan và dải phân cách cũng liền.
    fn continues(&self, i: usize, end: usize) -> bool {
        let seg = &self.net.segments[i];
        let node = &self.net.nodes[[seg.from, seg.to][end]];
        matches!(node.kind, NodeKind::Join | NodeKind::Ramps)
    }

    /// Các khoảng có bó vỉa hoặc hộ lan ở một bên, và các khoảng có mái taluy.
    fn border_ranges(&self, i: usize, side: usize) -> [Vec<(f64, f64)>; 2] {
        let seg = &self.net.segments[i];
        let (mut from, mut to) = seg.surface_range();
        for end in [0, 1] {
            if let Some(skew) = seg.ends[end].skew {
                // Bên phải đường dẫn đi tiếp tới tận nút, vì mép ngoài chỗ nhập là mép của nó.
                let s = if side == RIGHT {
                    seg.from_end(end, 0.0)
                } else {
                    skew.left
                };
                if end == 0 {
                    from = s;
                } else {
                    to = s;
                }
            }
        }
        let mut holes: Vec<(f64, f64)> =
            self.net.gores_of(i, side).map(|(_, a, b)| (a, b)).collect();
        let parkings = self
            .net
            .parkings
            .iter()
            .filter(|p| p.segment == i && p.side == side);
        let slopes = cut_out(
            (from, to),
            holes
                .iter()
                .copied()
                .chain(parkings.clone().map(|p| (p.s[0], p.s[1])))
                .chain(seg.bridges.iter().map(|b| (b.s[0], b.s[1])))
                .collect(),
        );
        holes.extend(parkings.map(|p| (p.gate[0], p.gate[1])));
        [cut_out((from, to), holes), slopes]
    }

    fn border(&mut self, i: usize, side: usize) {
        let net = self.net;
        let seg = &net.segments[i];
        let sign = sign_of(side);
        let kind = seg.sides[side].own.border;
        let [ranges, slopes] = self.border_ranges(i, side);
        for &range in &ranges {
            match kind {
                Border::Guardrail => {
                    self.rail(i, range, &|s| sign * seg.side_at(s, side).border, sign);
                    let wall = |s: f64| {
                        let x = seg.side_at(s, side).border;
                        let (front, back) = (sign * (x - RAIL_BULGE), sign * (x + RAIL_DEPTH));
                        wall_profile(front.min(back), front.max(back))
                    };
                    self.wall(i, range, &wall);
                    for end in [0, 1] {
                        let s = if end == 0 { range.0 } else { range.1 };
                        let at_node = (s - seg.from_end(end, 0.0)).abs() < 1e-3;
                        let at_nose = seg.ends[end].skew.is_some_and(|k| k.left == s)
                            || net.gores_of(i, side).any(|(_, a, b)| s == a || s == b);
                        if !at_nose && !(at_node && self.continues(i, end)) {
                            self.wall_cap(i, s, end, &wall(s));
                        }
                    }
                }
                Border::Kerb => {
                    let kerb = |s: f64| mirrored(kerb_profile(seg.side_at(s, side).border), sign);
                    let walk = |s: f64| {
                        let at = seg.side_at(s, side);
                        mirrored(walk_profile(at.border, at.walk), sign)
                    };
                    self.strip(i, Material::Concrete, range, &kerb);
                    self.strip(i, Material::Sidewalk, range, &walk);
                    let whole = |s: f64| {
                        let mut p = kerb(s);
                        if sign > 0.0 {
                            p.extend(walk(s));
                        } else {
                            p.splice(0..0, walk(s));
                        }
                        p
                    };
                    self.collide(i, range, &whole);
                    for end in [0, 1] {
                        let s = if end == 0 { range.0 } else { range.1 };
                        self.end_cap(i, s, end, Material::Concrete, &whole(s));
                    }
                }
                Border::Town | Border::None => {}
            }
        }
        if !seg.verge {
            return;
        }
        for range in slopes {
            for (chunk, a, b) in self.split(i, range.0, range.1) {
                let tops: Vec<(Vec3, Vec3)> = self
                    .rows(i, a, b)
                    .iter()
                    .map(|r| {
                        let x = seg.side_at(r.s, side).walk;
                        (r.at(sign * x, 0.0), r.right * sign)
                    })
                    .collect();
                self.verge(chunk, &tops);
            }
        }
    }

    /// Mái taluy dốc 1:2 từ mép đường xuống mặt đất. `tops`: các điểm ở mép và hướng ra ngoài.
    fn verge(&mut self, chunk: usize, tops: &[(Vec3, Vec3)]) {
        let field = self.net.field_level;
        let rows: Vec<(Vec3, Vec3)> = tops
            .iter()
            .map(|(top, out)| {
                let mut toe = *top + *out * ((top.y - field).max(0.0) * 2.0 + 0.2);
                toe.y = field - 0.1;
                (*top - Vec3::UP * 0.01, toe)
            })
            .collect();
        for w in rows.windows(2) {
            let ((a, b), (c, d)) = (w[0], w[1]);
            for t in [[a, c, d], [a, d, b]] {
                let normal = (t[2] - t[0]).cross(t[1] - t[0]);
                if normal.length() < 1e-9 {
                    continue;
                }
                let t = if normal.y < 0.0 {
                    [t[0], t[2], t[1]]
                } else {
                    t
                };
                let normal = normal.normalized() * normal.y.signum();
                let soup = self.part(chunk, Material::Grass);
                soup.vertices.extend(t);
                soup.normals.extend([normal; 3]);
                self.model.ground.extend(t);
            }
        }
    }

    /// Cầu: dầm dưới mặt đường, hai mố ở đầu, các hàng trụ hai cột có xà mũ.
    fn bridges(&mut self, i: usize) {
        let net = self.net;
        let seg = &net.segments[i];
        let half = |s: f64, side: usize| seg.side_at(s, side).walk;
        for b in &seg.bridges {
            self.strip(i, Material::Concrete, (b.s[0], b.s[1]), &|s| {
                // Đi từ phải sang trái để mặt trước quay ra ngoài và xuống dưới.
                let (l, r) = (-half(s, LEFT), half(s, RIGHT));
                vec![
                    (r, 0.0),
                    (r, -DECK * 0.5),
                    (r, -DECK * 0.5),
                    (r - 0.8, -DECK),
                    (r - 0.8, -DECK),
                    (l + 0.8, -DECK),
                    (l + 0.8, -DECK),
                    (l, -DECK * 0.5),
                    (l, -DECK * 0.5),
                    (l, 0.0),
                ]
            });
            for (s, end) in [(b.s[0], 1.0), (b.s[1], -1.0)] {
                let row = self.row(i, s);
                let (l, r) = (row.at(-half(s, LEFT), 0.0), row.at(half(s, RIGHT), 0.0));
                let foot = |p: Vec3, out: Vec3| {
                    let mut q = p + out * ((p.y - net.field_level).max(0.0) * 2.0 + 0.2);
                    q.y = net.field_level - 0.1;
                    q
                };
                let chunk = self.chunk(i, s);
                let quad = [l, r, foot(r, row.right), foot(l, row.right * -1.0)];
                let ahead = Vec3::UP.cross(row.right) * end;
                self.face(chunk, quad, ahead);
            }
            for &s in &b.piers {
                self.pier(i, s, [half(s, LEFT), half(s, RIGHT)]);
            }
        }
    }

    /// Tứ giác bê tông đứng, mặt trước quay theo `front`; cũng là vật chắn.
    fn face(&mut self, chunk: usize, q: [Vec3; 4], front: Vec3) {
        for t in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]] {
            let n = (t[2] - t[0]).cross(t[1] - t[0]);
            if n.length() < 1e-9 {
                continue;
            }
            let t = if n.dot(front) < 0.0 {
                [t[0], t[2], t[1]]
            } else {
                t
            };
            let soup = self.part(chunk, Material::Concrete);
            soup.vertices.extend(t);
            soup.normals.extend([front.normalized(); 3]);
            self.model.walls.extend(t);
        }
    }

    fn pier(&mut self, i: usize, s: f64, half: [f64; 2]) {
        let net = self.net;
        let seg = &net.segments[i];
        let row = self.row(i, s);
        let ahead = Vec3::UP.cross(row.right);
        let chunk = self.chunk(i, s);
        let top = row.origin.y - DECK;
        // Xà mũ dưới dầm.
        let corner = |x: f64, z: f64, y: f64| {
            let mut p = row.origin + row.right * x + ahead * z;
            p.y = y;
            p
        };
        let (l, r) = (-half[0] + 0.9, half[1] - 0.9);
        let (z, low) = (PIER_RADIUS + 0.15, top - 0.9);
        let up = |x0: f64, z0: f64, x1: f64, z1: f64| {
            [
                corner(x0, z0, top),
                corner(x1, z1, top),
                corner(x1, z1, low),
                corner(x0, z0, low),
            ]
        };
        self.face(chunk, up(l, z, r, z), ahead);
        self.face(chunk, up(l, -z, r, -z), ahead * -1.0);
        self.face(chunk, up(l, -z, l, z), row.right * -1.0);
        self.face(chunk, up(r, -z, r, z), row.right);
        let under = [
            corner(l, -z, low),
            corner(r, -z, low),
            corner(r, z, low),
            corner(l, z, low),
        ];
        self.face(chunk, under, Vec3::UP * -1.0);
        for x in pier_columns(half) {
            let center = seg.curve.at(s, x);
            let foot = net.field_level - 0.2;
            let ring = |k: usize| {
                let a = std::f64::consts::TAU * k as f64 / PIER_SIDES as f64;
                Vec3::new(a.cos(), 0.0, a.sin())
            };
            for k in 0..PIER_SIDES {
                let (a, b) = (ring(k), ring(k + 1));
                let at = |d: Vec3, y: f64| {
                    let mut p = center + d * PIER_RADIUS;
                    p.y = y;
                    p
                };
                self.face(
                    chunk,
                    [at(a, low), at(b, low), at(b, foot), at(a, foot)],
                    (a + b).normalized(),
                );
            }
        }
    }

    /// Hàng hộ lan. `out` là chiều từ làn xe ra lan can (1 là sang phải).
    fn rail(&mut self, i: usize, range: (f64, f64), x: &dyn Fn(f64) -> f64, out: f64) {
        self.strip(i, Material::Rail, range, &|s| rail_profile(x(s), out));
        // Tôn sóng tự đổ bóng lên gân của nó thì mép bóng răng cưa. Bóng do một dải phẳng nằm sau lưng tôn đổ thay.
        self.strip(i, Material::RailShade, range, &|s| shade_profile(x(s), out));
        let seg = &self.net.segments[i];
        let mut s = range.0;
        while s < range.1 - 0.1 {
            let foot = seg.curve.at(s, x(s) + out * 0.06);
            let key = self.chunk_key(i, s, POST_CHUNK);
            self.post(key, foot, seg.curve.heading(s));
            s += POST_SPACING;
        }
    }

    fn post(&mut self, key: (usize, i64, i64), foot: Vec3, heading: f64) {
        let next = self.clumps.len();
        let clump = *self.clumps.entry(key).or_insert(next);
        self.model
            .posts
            .entry(clump)
            .or_default()
            .push((foot, heading));
    }

    fn wall_cap(&mut self, i: usize, s: f64, end: usize, profile: &[(f64, f64)]) {
        let row = self.row(i, s);
        cap(&mut self.model.walls, None, &row, profile, end);
    }

    fn end_cap(
        &mut self,
        i: usize,
        s: f64,
        end: usize,
        material: Material,
        profile: &[(f64, f64)],
    ) {
        let row = self.row(i, s);
        let chunk = self.chunk(i, s);
        let soup = self.model.parts.entry((chunk, material)).or_default();
        cap(&mut self.model.ground, Some(soup), &row, profile, end);
    }

    fn paint(
        &mut self,
        i: usize,
        material: Material,
        range: (f64, f64),
        x: &dyn Fn(f64) -> f64,
        width: f64,
    ) {
        if range.1 - range.0 < 0.05 {
            return;
        }
        self.strip(i, material, range, &|s| {
            let x = x(s);
            vec![(x - width / 2.0, PAINT), (x + width / 2.0, PAINT)]
        });
    }

    fn stripe(&mut self, i: usize, (from, to): (f64, f64), x: &dyn Fn(f64) -> f64, stripe: Stripe) {
        let material = if stripe.yellow {
            Material::Yellow
        } else {
            Material::White
        };
        if stripe.dash == 0.0 {
            self.paint(i, material, (from, to), x, stripe.width);
            return;
        }
        // Nét vạch tính từ đầu đoạn. Nét nằm vắt qua ranh giới khúc thì thuộc khúc có điểm đầu của nó.
        let mut s = (from / stripe.period).ceil() * stripe.period;
        while s < to {
            let end = (s + stripe.dash).min(to);
            if end - s > 0.3 {
                let rows: Vec<Row> = {
                    let n = ((end - s) / STEP).ceil() as usize;
                    (0..=n)
                        .map(|j| self.row(i, s + (end - s) * j as f64 / n as f64))
                        .collect()
                };
                let profiles: Vec<Profile> = rows
                    .iter()
                    .map(|r| {
                        let x = x(r.s);
                        vec![
                            (x - stripe.width / 2.0, PAINT),
                            (x + stripe.width / 2.0, PAINT),
                        ]
                    })
                    .collect();
                let chunk = self.chunk(i, s);
                ribbon(self.part(chunk, material), &rows, &profiles);
            }
            s += stripe.period;
        }
    }

    /// Vạch dọc đường.
    fn lines(&mut self, i: usize) {
        let net = self.net;
        let seg = &net.segments[i];
        let range = self.median_range(i);
        for (offset, stripe) in markings::center(seg.center_line, seg.class) {
            self.stripe(i, range, &|_| offset, stripe);
        }
        let divided = seg.median.is_some() || seg.one_way();
        for side in [RIGHT, LEFT] {
            let lanes = seg.sides[side].lanes();
            if lanes == 0 {
                continue;
            }
            let sign = sign_of(side);
            let direction = if side == RIGHT { 1 } else { -1 };
            if let Some(stripe) = markings::edge(seg.edge_line) {
                if divided {
                    self.stripe(
                        i,
                        range,
                        &|s| sign * seg.side_at(s, side).inner_line(),
                        stripe,
                    );
                }
                self.stripe(
                    i,
                    range,
                    &|s| sign * seg.side_at(s, side).outer_line(),
                    stripe,
                );
            }
            for lane in 1..lanes {
                let x = |s: f64| sign * seg.side_at(s, side).bound(lane);
                let auxiliary = seg.sides[side].auxiliary.is_some_and(|a| lane + 1 >= a);
                // Làn đang vuốt về 0 thì vạch của nó nhập vào vạch mép.
                let (from, to) = seg.lane_range(direction * (lane as i32 + 1));
                let mut cuts = vec![from.max(range.0)];
                let exit = usize::from(direction > 0);
                if let Some(stop) = seg.ends[exit].stop {
                    let solid = seg.from_end(exit, stop + super::lanes::SOLID_BEFORE_STOP);
                    cuts.push(solid.clamp(cuts[0], to.min(range.1)));
                }
                cuts.push(to.min(range.1));
                for w in cuts.windows(2) {
                    let middle = (w[0] + w[1]) / 2.0;
                    let kind = net.lane_line(seg, direction, lane, middle);
                    if let Some(stripe) = markings::lane(kind, seg.class, auxiliary) {
                        self.stripe(i, (w[0], w[1]), &x, stripe);
                    }
                }
            }
        }
    }

    /// Vạch dừng và vạch người đi bộ ở hai đầu.
    fn arm_paint(&mut self, i: usize) {
        let net = self.net;
        let seg = &net.segments[i];
        for end in [0, 1] {
            let e = seg.ends[end];
            let arm = Arm { segment: i, end };
            if let Some(stop) = e.stop {
                let s = seg.from_end(end, stop);
                let side = arm.incoming_side();
                let at = seg.side_at(s, side);
                let mut x = [at.inner_line(), at.outer_line()].map(|x| x * sign_of(side));
                x.sort_by(f64::total_cmp);
                let half = markings::STOP_WIDTH / 2.0;
                self.strip(i, Material::White, (s - half, s + half), &|_| {
                    vec![(x[0], PAINT), (x[1], PAINT)]
                });
            }
            if let Some((a, b)) = e.crosswalk {
                let (a, b) = (seg.from_end(end, a), seg.from_end(end, b));
                let range = (a.min(b), a.max(b));
                let left = seg.side_at(range.0, LEFT).edge;
                let right = seg.side_at(range.0, RIGHT).edge;
                let width = left + right - 0.6;
                let n = ((width + markings::ZEBRA) / (2.0 * markings::ZEBRA)).floor();
                let pitch = (width - markings::ZEBRA) / (n - 1.0).max(1.0);
                for j in 0..n as usize {
                    let x = -left + 0.3 + j as f64 * pitch;
                    self.strip(i, Material::White, range, &|_| {
                        vec![(x, PAINT), (x + markings::ZEBRA, PAINT)]
                    });
                }
            }
        }
    }

    fn junction(&mut self, node: usize, shape: &JunctionShape) {
        let net = self.net;
        let arms = &net.nodes[node].arms;
        let center = net.nodes[node].at;
        let chunk = self.chunk_id(cell_key(center, CHUNK));
        let material = self.surface_material(arms[0].segment);
        for t in triangulate(&shape.outline) {
            let t = t.map(|j| shape.outline[j]);
            let soup = self.part(chunk, material);
            soup.vertices.extend(t);
            soup.normals.extend([Vec3::UP; 3]);
            self.model.ground.extend(t);
        }
        // Lớp va chạm thứ hai: quạt từ tâm nút, chờm qua mép vào từng nhánh để không có khe đúng ở chỗ nối.
        let mut wide = Vec::new();
        for (k, corner) in shape.corners.iter().enumerate() {
            let arm = arms[k];
            let cut = net.segments[arm.segment].ends[arm.end].cut + 1.5;
            let reach = |right: bool| {
                let seg = &net.segments[arm.segment];
                let side = if right {
                    arm.right_side()
                } else {
                    1 - arm.right_side()
                };
                let x = seg.side_at(seg.from_end(arm.end, cut), side).edge;
                net.arm_point(arm, cut, if right { x } else { -x })
            };
            wide.extend([reach(false), reach(true)]);
            wide.extend(corner.edge.iter().map(|e| e.0));
        }
        for j in 0..wide.len() {
            let (a, b) = (wide[j], wide[(j + 1) % wide.len()]);
            let area = (a - center).cross(b - center).y;
            if area < -1e-6 {
                self.model.ground.extend([center, a, b]);
            }
        }
        for corner in &shape.corners {
            let n = corner.edge.len();
            // Phía ngoài đường là tay phải khi đi ngược lại từ nhánh sau về nhánh trước.
            let rows: Vec<Row> = corner
                .edge
                .iter()
                .rev()
                .map(|(p, out)| Row {
                    s: 0.0,
                    origin: *p,
                    right: *out,
                    up: Vec3::UP,
                })
                .collect();
            let [a, b] = corner.widths;
            let walks: Vec<f64> = (0..n)
                .map(|j| b + (a - b) * j as f64 / (n - 1) as f64)
                .collect();
            if corner.sidewalk {
                let kerbs: Vec<Profile> = walks.iter().map(|_| kerb_profile(0.0)).collect();
                let tops: Vec<Profile> = walks.iter().map(|w| walk_profile(0.0, *w)).collect();
                ribbon(self.part(chunk, Material::Concrete), &rows, &kerbs);
                ribbon(self.part(chunk, Material::Sidewalk), &rows, &tops);
                faces(&mut self.model.ground, &rows, &kerbs);
                faces(&mut self.model.ground, &rows, &tops);
            } else if corner.verge {
                // Vỉa hè của một nhánh hết ở đây: đất phẳng hẹp dần để mái taluy hai nhánh nối liền.
                let flat: Vec<Profile> = walks
                    .iter()
                    .map(|w| vec![(0.0, -0.01), (*w, -0.01)])
                    .collect();
                ribbon(self.part(chunk, Material::Grass), &rows, &flat);
                faces(&mut self.model.ground, &rows, &flat);
            }
            if corner.verge {
                let tops: Vec<(Vec3, Vec3)> = rows
                    .iter()
                    .zip(&walks)
                    .map(|(r, w)| (r.at(*w, 0.0), r.right))
                    .collect();
                self.verge(chunk, &tops);
            }
        }
    }

    /// Lớp va chạm chờm qua chỗ hai đoạn nối nhau.
    fn joint(&mut self, node: usize) {
        let net = self.net;
        let mains: Vec<Arm> = net.nodes[node]
            .arms
            .iter()
            .copied()
            .filter(|a| net.gores.iter().all(|g| g.ramp != *a))
            .collect();
        let row = |arm: Arm, first: bool| {
            let seg = &net.segments[arm.segment];
            let s = seg.from_end(arm.end, 1.0);
            // Hàng đỉnh đi từ trái sang phải khi nhìn từ nhánh đầu sang nhánh sau.
            let right_side = if first {
                1 - arm.right_side()
            } else {
                arm.right_side()
            };
            let point = |side: usize| {
                seg.curve
                    .at(s, sign_of(side) * net.paved_edge(arm.segment, side, s))
            };
            [point(1 - right_side), point(right_side)]
        };
        let (a, b) = (row(mains[0], true), row(mains[1], false));
        self.model
            .ground
            .extend([a[0], b[0], b[1], a[0], b[1], a[1]]);
    }

    /// Chỗ nhập, tách: phần mặt đường nới ra tới mép đường dẫn, vạch chữ V, đầu hộ lan ở mũi tách.
    fn gore(&mut self, index: usize) {
        let net = self.net;
        let g = net.gores[index];
        let i = g.main.segment;
        let seg = &net.segments[i];
        let sign = sign_of(g.side);
        let end = g.main.end;
        let (from, to) = if end == 0 {
            (0.0, g.nose)
        } else {
            (seg.length() - g.nose, seg.length())
        };
        let outer =
            |s: f64, line: RampLine| ramp_offset(&net.segments, &g, s, line).map_or(0.0, |r| r.1);
        let material = self.surface_material(i);
        let wide = |inset: f64| {
            move |s: f64| {
                let own = seg.side_at(s, g.side).edge;
                let far = outer(s, RampLine::RightEdge).max(own);
                mirrored(vec![(own - inset, 0.0), (far, 0.0)], sign)
            }
        };
        self.strip(i, material, (from, to), &wide(0.0));
        self.collide(i, (from, to), &wide(0.0));
        let rows = between(&self.rows(i, from, to), |s| self.row(i, s));
        let profiles: Vec<Profile> = rows.iter().map(|r| wide(1.0)(r.s)).collect();
        faces(&mut self.model.ground, &rows, &profiles);

        // Bịt khe va chạm ngang mũi tách.
        let ramp = &net.segments[g.ramp.segment];
        if let Some(skew) = ramp.ends[g.ramp.end].skew {
            let back = if g.ramp.end == 1 { -1.5 } else { 1.5 };
            let (sl, sr) = (skew.left + back, skew.right + back);
            let mut a = [
                ramp.curve.at(sl, -ramp.side_at(sl, LEFT).edge),
                ramp.curve.at(sr, ramp.side_at(sr, RIGHT).edge),
            ];
            let s = seg.from_end(end, g.nose - 1.5);
            let mut b = [RampLine::LeftEdge, RampLine::RightEdge]
                .map(|line| seg.curve.at(s, sign * outer(s, line)));
            if g.ramp.end == 0 {
                std::mem::swap(&mut a, &mut b);
            }
            self.model
                .ground
                .extend([a[0], b[0], b[1], a[0], b[1], a[1]]);
            self.nose_rail(index, skew.left);
        }

        // Vạch chữ V trên phần đường không được chạy, nét chéo hướng theo chiều xe đi tới.
        let toward = if end == 0 { 1.0 } else { -1.0 };
        let chunk = self.chunk(i, (from + to) / 2.0);
        let mut d = 1.0;
        while d < g.nose - 1.0 {
            let s = seg.from_end(end, d);
            let near = seg.side_at(s, g.side).outer_line() + 0.35;
            let inner = ramp.side_at(ramp.length() / 2.0, RIGHT).inner_line();
            let far = outer(s, RampLine::Reference) + inner - 0.35;
            let room = far - near;
            // Đầu chữ V nhô về phía mũi tách; chữ nào chạm hộ lan ở đó thì bỏ.
            if room > 0.5 && d + room / 2.0 + markings::CHEVRON < g.nose - 1.0 {
                let lean = toward * room / 2.0;
                let rows: Vec<Row> = [s, s + toward * markings::CHEVRON]
                    .iter()
                    .map(|s| self.row(i, *s))
                    .collect();
                let middle = (near + far) / 2.0;
                for (x0, x1) in [(near, middle), (middle, far)] {
                    let p = |row: &Row, x: f64| {
                        let along = lean * (1.0 - ((x - middle).abs() / (room / 2.0)));
                        let r = self.row(i, (row.s + along).clamp(0.0, seg.length()));
                        r.at(sign * x, PAINT)
                    };
                    let quad = [
                        p(&rows[0], x0),
                        p(&rows[1], x0),
                        p(&rows[1], x1),
                        p(&rows[0], x1),
                    ];
                    let soup = self.part(chunk, Material::White);
                    flat_quad(soup, quad);
                }
            }
            d += markings::CHEVRON * 2.5;
        }
    }

    /// Nửa vòng hộ lan nối lan can đường chính với lan can trái của đường dẫn.
    fn nose_rail(&mut self, index: usize, ramp_s: f64) {
        let net = self.net;
        let g = net.gores[index];
        let (main, ramp) = (&net.segments[g.main.segment], &net.segments[g.ramp.segment]);
        if main.sides[g.side].own.border != Border::Guardrail
            || ramp.sides[LEFT].own.border != Border::Guardrail
        {
            return;
        }
        let s = main.from_end(g.main.end, g.nose);
        let a = main
            .curve
            .at(s, sign_of(g.side) * main.side_at(s, g.side).border);
        let b = ramp.curve.at(ramp_s, -ramp.side_at(ramp_s, LEFT).border);
        let center = (a + b) * 0.5;
        let radius = flat_distance(a, b) / 2.0;
        let to_a = {
            let d = a - center;
            Vec3::new(d.x, 0.0, d.z).normalized()
        };
        // Nửa vòng phình về phía nút. Hàng đỉnh đi ngược chiều kim đồng hồ quanh tâm thì tay phải là phía ngoài.
        let bulge = main.curve.frame(s).forward * if g.main.end == 1 { 1.0 } else { -1.0 };
        let first = if to_a.cross(bulge).y > 0.0 {
            to_a
        } else {
            to_a * -1.0
        };
        const N: usize = 10;
        let rows: Vec<Row> = (0..=N)
            .map(|j| {
                let angle = std::f64::consts::PI * j as f64 / N as f64;
                let right = first * angle.cos() + bulge * angle.sin();
                Row {
                    s: 0.0,
                    origin: center,
                    right: Vec3::new(right.x, 0.0, right.z).normalized(),
                    up: Vec3::UP,
                }
            })
            .collect();
        let chunk = self.chunk(g.main.segment, s);
        // Lưng tôn quay vào tâm, gân nhô ra ngoài về phía xe.
        let beams = vec![rail_profile(radius, -1.0); rows.len()];
        ribbon(self.part(chunk, Material::Rail), &rows, &beams);
        let shades = vec![shade_profile(radius, -1.0); rows.len()];
        ribbon(self.part(chunk, Material::RailShade), &rows, &shades);
        let walls = vec![wall_profile(radius - RAIL_DEPTH, radius + RAIL_BULGE); rows.len()];
        faces(&mut self.model.walls, &rows, &walls);
        let key = self.chunk_key(g.main.segment, s, POST_CHUNK);
        let out = rows[N / 2].right;
        self.post(
            key,
            center + out * (radius - 0.06),
            super::curve::heading_of(out),
        );
    }

    /// Vạch của sân tập.
    fn yard(&mut self) {
        let net = self.net;
        for (color, quad) in net.yard.iter().flat_map(|y| &y.paint) {
            let Some(place) = net.locate(quad[0], None) else {
                continue;
            };
            let chunk = self.chunk(place.segment, place.s);
            let material = match color {
                PaintColor::White => Material::White,
                PaintColor::Yellow => Material::Yellow,
            };
            flat_quad(self.part(chunk, material), *quad);
        }
    }

    fn parking(&mut self, index: usize) {
        let net = self.net;
        let p = &net.parkings[index];
        let i = p.segment;
        let seg = &net.segments[i];
        let sign = sign_of(p.side);
        let material = self.surface_material(i);
        let near = |s: f64| seg.side_at(s, p.side).walk;
        let lot = |s: f64| mirrored(vec![(near(s), 0.0), (near(s) + p.depth, 0.0)], sign);
        let range = (p.s[0], p.s[1]);
        self.strip(i, material, range, &lot);
        self.collide(i, range, &lot);
        let gate = (p.gate[0], p.gate[1]);
        let edge = |s: f64| seg.side_at(s, p.side).edge;
        if near(p.gate[0]) - edge(p.gate[0]) > 1e-6 {
            let drive = |s: f64| mirrored(vec![(edge(s), 0.0), (near(s), 0.0)], sign);
            self.strip(i, material, gate, &drive);
            self.collide(i, gate, &drive);
        }
        // Lớp va chạm thứ hai, chờm qua mép đường và mép bãi.
        for (range, from, to) in [(gate, -1.0, 1.0), (range, 0.0, p.depth)] {
            let rows = between(&self.rows(i, range.0, range.1), |s| self.row(i, s));
            let profiles: Vec<Profile> = rows
                .iter()
                .map(|r| {
                    let base = if from < 0.0 { edge(r.s) } else { near(r.s) };
                    mirrored(vec![(base + from, 0.0), (near(r.s) + to, 0.0)], sign)
                })
                .collect();
            faces(&mut self.model.ground, &rows, &profiles);
        }
        let n = ((p.s[1] - p.s[0]) / p.stall[0] + 1e-6) as usize;
        for j in 0..=n {
            let s = (p.s[0] + j as f64 * p.stall[0]).clamp(p.s[0] + 0.06, p.s[1] - 0.06);
            self.strip(i, Material::White, (s - 0.06, s + 0.06), &|s| {
                let far = near(s) + p.depth;
                mirrored(vec![(far - p.stall[1], PAINT), (far - 0.1, PAINT)], sign)
            });
        }
        if seg.verge {
            let rows = self.rows(i, p.s[0], p.s[1]);
            let (first, last) = (rows[0], rows[rows.len() - 1]);
            let back = first.up.cross(first.right);
            let ahead = last.up.cross(last.right);
            let far = |r: &Row| r.at(sign * (near(r.s) + p.depth), 0.0);
            let mut tops = vec![(first.at(sign * near(first.s), 0.0), back * -1.0)];
            tops.push((far(&first), (first.right * sign - back).normalized()));
            tops.extend(
                rows[1..rows.len() - 1]
                    .iter()
                    .map(|r| (far(r), r.right * sign)),
            );
            tops.push((far(&last), (last.right * sign + ahead).normalized()));
            tops.push((last.at(sign * near(last.s), 0.0), ahead));
            let chunk = self.chunk(i, (p.s[0] + p.s[1]) / 2.0);
            self.verge(chunk, &tops);
        }
    }
}

/// Lệch ngang của các cột trong một hàng trụ. Cầu hẹp thì một cột giữa.
pub(super) fn pier_columns(half: [f64; 2]) -> Vec<f64> {
    if half[0] + half[1] < 14.0 {
        vec![(half[1] - half[0]) / 2.0]
    } else {
        vec![-half[0] * PIER_SPREAD, half[1] * PIER_SPREAD]
    }
}

fn cell_key(p: Vec3, size: f64) -> (usize, i64, i64) {
    (0, (p.x / size).floor() as i64, (p.z / size).floor() as i64)
}

/// Các hàng nằm giữa những hàng đã cho.
fn between(rows: &[Row], row: impl Fn(f64) -> Row) -> Vec<Row> {
    rows.windows(2)
        .map(|w| row((w[0].s + w[1].s) / 2.0))
        .collect()
}

/// Phần còn lại của khoảng sau khi bỏ các lỗ.
fn cut_out(range: (f64, f64), mut holes: Vec<(f64, f64)>) -> Vec<(f64, f64)> {
    holes.sort_by(|a, b| a.0.total_cmp(&b.0));
    let mut out = Vec::new();
    let mut from = range.0;
    for (a, b) in holes {
        if a > from + 0.05 {
            out.push((from, a.min(range.1)));
        }
        from = from.max(b);
    }
    if range.1 > from + 0.05 {
        out.push((from, range.1));
    }
    out
}

/// Lật mặt cắt sang bên trái, giữ thứ tự từ trái sang phải.
fn mirrored(profile: Profile, sign: f64) -> Profile {
    if sign > 0.0 {
        return profile;
    }
    profile.into_iter().rev().map(|(x, y)| (-x, y)).collect()
}

fn kerb_profile(x: f64) -> Profile {
    vec![
        (x, 0.0),
        (x + KERB_SLOPE, KERB_HEIGHT),
        (x + KERB_SLOPE, KERB_HEIGHT),
        (x + 0.18, KERB_HEIGHT),
    ]
}

/// Mặt vỉa hè và lưng của nó.
fn walk_profile(from: f64, to: f64) -> Profile {
    let to = to.max(from + 0.2);
    vec![
        (from + 0.18, KERB_HEIGHT),
        (to, KERB_HEIGHT),
        (to, KERB_HEIGHT),
        (to, -0.3),
    ]
}

fn rail_profile(x: f64, out: f64) -> Profile {
    W_BEAM.iter().map(|(b, y)| (x - out * b, *y)).collect()
}

fn shade_profile(x: f64, out: f64) -> Profile {
    vec![(x + out * 0.03, 0.5), (x + out * 0.03, 0.75)]
}

fn wall_profile(left: f64, right: f64) -> Profile {
    vec![
        (left, -0.3),
        (left, RAIL_TOP),
        (right, RAIL_TOP),
        (right, -0.3),
    ]
}

/// Kéo các mặt cắt (điểm từ trái sang phải) qua các hàng.
fn ribbon(soup: &mut Soup, rows: &[Row], profiles: &[Profile]) {
    // Pháp tuyến trong mặt cắt, lấy trung bình hai cạnh kề để gân tôn trông tròn. Điểm lặp lại là góc sắc.
    let normals: Vec<Vec<Vec3>> = rows
        .iter()
        .zip(profiles)
        .map(|(row, p)| {
            (0..p.len())
                .map(|j| {
                    let (a, b) = (p[j.saturating_sub(1)], p[(j + 1).min(p.len() - 1)]);
                    let n = row.right * (a.1 - b.1) + row.up * (b.0 - a.0);
                    if n.length() < 1e-9 {
                        row.up
                    } else {
                        n.normalized()
                    }
                })
                .collect()
        })
        .collect();
    each_triangle(rows, profiles, |t| {
        for (i, j) in t {
            let (x, y) = profiles[i][j];
            soup.vertices.push(rows[i].at(x, y));
            soup.normals.push(normals[i][j]);
        }
    });
}

fn faces(out: &mut Vec<Vec3>, rows: &[Row], profiles: &[Profile]) {
    each_triangle(rows, profiles, |t| {
        out.extend(t.map(|(i, j)| rows[i].at(profiles[i][j].0, profiles[i][j].1)));
    });
}

fn each_triangle(rows: &[Row], profiles: &[Profile], mut emit: impl FnMut([(usize, usize); 3])) {
    let point = |(i, j): (usize, usize)| rows[i].at(profiles[i][j].0, profiles[i][j].1);
    for (i, profile) in profiles
        .iter()
        .enumerate()
        .take(rows.len().saturating_sub(1))
    {
        for j in 0..profile.len() - 1 {
            for t in [
                [(i, j), (i + 1, j), (i + 1, j + 1)],
                [(i, j), (i + 1, j + 1), (i, j + 1)],
            ] {
                let [a, b, c] = t.map(point);
                if (b - a).cross(c - a).length() > 1e-7 {
                    emit(t);
                }
            }
        }
    }
}

/// Bịt đầu hở của một mặt cắt. `end` 0 là đầu phía trước nhìn về lý trình nhỏ.
fn cap(
    solid: &mut Vec<Vec3>,
    soup: Option<&mut Soup>,
    row: &Row,
    profile: &[(f64, f64)],
    end: usize,
) {
    let base = profile
        .iter()
        .map(|p| p.1)
        .fold(f64::MAX, f64::min)
        .max(-0.3);
    let forward = row.up.cross(row.right);
    let normal = if end == 0 { forward * -1.0 } else { forward };
    let mut triangles = Vec::new();
    for w in profile.windows(2) {
        let [a, b] = [w[0], w[1]];
        let quad = [
            row.at(a.0, a.1),
            row.at(b.0, b.1),
            row.at(b.0, base),
            row.at(a.0, base),
        ];
        for t in [[quad[0], quad[1], quad[2]], [quad[0], quad[2], quad[3]]] {
            let n = (t[2] - t[0]).cross(t[1] - t[0]);
            if n.length() < 1e-7 {
                continue;
            }
            triangles.push(if n.dot(normal) < 0.0 {
                [t[0], t[2], t[1]]
            } else {
                t
            });
        }
    }
    solid.extend(triangles.iter().flatten());
    if let Some(soup) = soup {
        soup.normals
            .extend(std::iter::repeat_n(normal, triangles.len() * 3));
        soup.vertices.extend(triangles.iter().flatten());
    }
}

/// Tứ giác nằm ngang, đỉnh đi vòng theo chiều nào cũng được.
fn flat_quad(soup: &mut Soup, q: [Vec3; 4]) {
    for t in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]] {
        let n = (t[2] - t[0]).cross(t[1] - t[0]);
        if n.length() < 1e-7 {
            continue;
        }
        soup.vertices
            .extend(if n.y < 0.0 { [t[0], t[2], t[1]] } else { t });
        soup.normals.extend([Vec3::UP; 3]);
    }
}

/// Chia đa giác đơn (đỉnh theo chiều kim đồng hồ nhìn từ trên) thành tam giác bằng cách cắt tai.
pub fn triangulate(outline: &[Vec3]) -> Vec<[usize; 3]> {
    let turn = |a: usize, b: usize, c: usize| {
        let (u, v) = (outline[b] - outline[a], outline[c] - outline[a]);
        u.x * v.z - u.z * v.x
    };
    let mut left: Vec<usize> = (0..outline.len()).collect();
    let mut out = Vec::new();
    while left.len() > 3 {
        let n = left.len();
        // Trong các tai hợp lệ, cắt tai béo nhất để tam giác không quá dẹt.
        let best = (0..n)
            .filter_map(|i| {
                let [a, b, c] = [left[(i + n - 1) % n], left[i], left[(i + 1) % n]];
                let area = turn(a, b, c);
                if area <= 1e-9 {
                    return None;
                }
                let blocked = left.iter().any(|&p| {
                    ![a, b, c].contains(&p)
                        && turn(a, b, p) >= -1e-9
                        && turn(b, c, p) >= -1e-9
                        && turn(c, a, p) >= -1e-9
                });
                let longest = [(a, b), (b, c), (c, a)]
                    .map(|(p, q)| flat_distance(outline[p], outline[q]))
                    .into_iter()
                    .fold(0.0, f64::max);
                (!blocked).then_some((i, area / (longest * longest)))
            })
            .max_by(|a, b| a.1.total_cmp(&b.1));
        let Some((i, _)) = best else {
            // Đa giác tự cắt hoặc toàn điểm thẳng hàng: bỏ một điểm rồi thử tiếp.
            left.remove(0);
            continue;
        };
        out.push([left[(i + n - 1) % n], left[i], left[(i + 1) % n]]);
        left.remove(i);
    }
    if left.len() == 3 && turn(left[0], left[1], left[2]) > 1e-9 {
        out.push([left[0], left[1], left[2]]);
    }
    out
}
