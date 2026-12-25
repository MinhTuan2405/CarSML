//! Vật của sân tập khai trong file đường (khóa `yard`): ô đỗ, vạch, cọc tiêu, cổng, xe đỗ, hàng rào, nhà. Lõi đặt chúng lên mặt
//! đường, vẽ vạch và cho bài học (`crate::lesson`) biết chỗ; hình 3D do `game/world/yard.gd` dựng.

use super::build::Problems;
use super::data::File;
use super::network::Network;
use crate::vehicle::Vec3;
use serde::Deserialize;
use std::collections::{BTreeMap, HashSet};

/// Vạch cao hơn mặt đường chừng này, trên vạch của đoạn đường một chút để không nháy.
const PAINT: f64 = 0.014;
const LINE_WIDTH: f64 = 0.12;
/// Vạch dài hơn mức này thì chia nhỏ để theo mặt dốc.
const PIECE: f64 = 1.0;
/// Bán kính đế cọc tiêu, m [ước].
pub const CONE_RADIUS: f64 = 0.18;

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(deny_unknown_fields, default)]
pub struct YardData {
    stalls: Vec<StallData>,
    lines: Vec<LineData>,
    cones: Vec<ConeData>,
    gates: Vec<GateData>,
    cars: Vec<CarData>,
    fences: Vec<Vec<[f64; 2]>>,
    buildings: Vec<BuildingData>,
    houses: Vec<HouseRow>,
}

#[derive(Clone, Copy, Debug, Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
enum StallPaint {
    /// Ba cạnh, hở phía đầu ô.
    #[default]
    OpenFront,
    Closed,
    None,
}

#[derive(Clone, Copy, Debug, Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum PaintColor {
    #[default]
    White,
    Yellow,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct StallData {
    id: String,
    #[serde(default)]
    name: String,
    at: [f64; 2],
    #[serde(default)]
    heading_deg: f64,
    /// Rộng, dài.
    size: [f64; 2],
    #[serde(default)]
    paint: StallPaint,
    #[serde(default)]
    color: PaintColor,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct LineData {
    id: String,
    #[serde(default)]
    name: String,
    points: Vec<[f64; 2]>,
    #[serde(default)]
    color: PaintColor,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct ConeData {
    id: String,
    #[serde(default)]
    name: String,
    points: Vec<[f64; 2]>,
    /// Có thì rải cọc dọc đường gãy khúc qua `points`, cách nhau nhiều nhất chừng này; không thì mỗi điểm một cọc.
    every: Option<f64>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct GateData {
    id: String,
    at: [f64; 2],
    #[serde(default)]
    heading_deg: f64,
    width: f64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct CarData {
    model: String,
    #[serde(default)]
    name: String,
    at: [f64; 2],
    #[serde(default)]
    heading_deg: f64,
    /// Rộng, cao, dài.
    size: [f64; 3],
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BuildingData {
    pub text: String,
    pub at: [f64; 2],
    #[serde(default)]
    pub heading_deg: f64,
    /// Rộng, cao, sâu.
    pub size: [f64; 3],
}

/// Một dãy nhà phố ngoài hàng rào, làm nền.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HouseRow {
    pub from: [f64; 2],
    pub to: [f64; 2],
}

/// Hình chữ nhật nằm trên mặt đường. `heading` rad: 0 là -Z, dương là quay phải.
#[derive(Clone, Debug)]
pub struct Stall {
    pub id: String,
    pub center: Vec3,
    pub heading: f64,
    /// Nửa rộng, nửa dài.
    pub half: [f64; 2],
}

#[derive(Clone, Debug)]
pub struct YardLine {
    pub id: String,
    pub points: Vec<Vec3>,
    pub width: f64,
}

#[derive(Clone, Debug)]
pub struct Cone {
    /// Tên hàng cọc.
    pub row: String,
    pub at: Vec3,
}

/// Vạch ảo xe phải đi qua theo chiều `heading`.
#[derive(Clone, Debug)]
pub struct Gate {
    pub id: String,
    pub center: Vec3,
    pub heading: f64,
    pub half: f64,
}

#[derive(Clone, Debug)]
pub struct ParkedCar {
    pub model: String,
    pub name: String,
    pub at: Vec3,
    pub heading: f64,
    /// Rộng, cao, dài.
    pub size: [f64; 3],
}

#[derive(Clone, Debug, Default)]
pub struct Yard {
    /// Mã -> tên gọi cho người chơi, chỉ các ô, vạch, hàng cọc có ghi tên.
    pub names: BTreeMap<String, String>,
    pub stalls: Vec<Stall>,
    pub lines: Vec<YardLine>,
    pub cones: Vec<Cone>,
    pub gates: Vec<Gate>,
    pub cars: Vec<ParkedCar>,
    pub fences: Vec<Vec<Vec3>>,
    pub buildings: Vec<BuildingData>,
    pub houses: Vec<HouseRow>,
    /// Các mảnh sơn, bốn đỉnh mỗi mảnh.
    pub(super) paint: Vec<(PaintColor, [Vec3; 4])>,
}

/// Vector đơn vị trên mặt bằng theo hướng `heading`, và hướng bên phải nó.
pub fn axes(heading: f64) -> (Vec3, Vec3) {
    let (sin, cos) = heading.sin_cos();
    (Vec3::new(sin, 0.0, -cos), Vec3::new(cos, 0.0, sin))
}

impl Stall {
    /// Bốn góc: trước trái, trước phải, sau phải, sau trái.
    pub fn corners(&self) -> [Vec3; 4] {
        let (ahead, right) = axes(self.heading);
        [(1.0, -1.0), (1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0)]
            .map(|(a, r)| self.center + ahead * (a * self.half[1]) + right * (r * self.half[0]))
    }
}

pub(super) fn add(file: &File, net: &mut Network, problems: &mut Problems) {
    let Some(data) = &file.yard else { return };
    let ground = |p: [f64; 2]| {
        let p = Vec3::new(p[0], 0.0, p[1]);
        Vec3::new(p.x, net.ground_height(p), p.z)
    };
    let paved = |p: Vec3| !net.is_clear(p, 0.0);
    let mut yard = Yard::default();
    let mut ids = HashSet::new();
    let mut check = |key: String, id: &str, unique: bool, on: &[Vec3], sizes: &[f64]| {
        let mut bad = |reason: String| problems.add(&key, format!("sân tập \"{id}\""), reason);
        if unique && !ids.insert(id.to_owned()) {
            bad("trùng tên với một vật khác của sân".into());
        }
        if sizes.iter().any(|v| !v.is_finite() || *v <= 0.0) {
            bad("kích thước phải dương".into());
        }
        if let Some(p) = on.iter().find(|p| !paved(**p)) {
            bad(format!("điểm ({:.1}, {:.1}) nằm ngoài mặt đường", p.x, p.z));
        }
    };
    for (i, s) in data.stalls.iter().enumerate() {
        let stall = Stall {
            id: s.id.clone(),
            center: ground(s.at),
            heading: s.heading_deg.to_radians(),
            half: s.size.map(|v| v / 2.0),
        };
        let corners = stall.corners();
        check(format!("yard/stalls/{i}"), &s.id, true, &corners, &s.size);
        let [fl, fr, rr, rl] = corners.map(|c| [c.x, c.z]);
        let outline: &[[f64; 2]] = match s.paint {
            StallPaint::OpenFront => &[fl, rl, rr, fr],
            StallPaint::Closed => &[fl, rl, rr, fr, fl],
            StallPaint::None => &[],
        };
        for w in outline.windows(2) {
            stripe(&mut yard.paint, s.color, w[0], w[1], &ground);
        }
        yard.stalls.push(stall);
    }
    for (i, l) in data.lines.iter().enumerate() {
        let points: Vec<Vec3> = l.points.iter().map(|p| ground(*p)).collect();
        let enough = if points.len() < 2 { -1.0 } else { 1.0 };
        check(format!("yard/lines/{i}"), &l.id, true, &points, &[enough]);
        for w in l.points.windows(2) {
            stripe(&mut yard.paint, l.color, w[0], w[1], &ground);
        }
        yard.lines.push(YardLine {
            id: l.id.clone(),
            points,
            width: LINE_WIDTH,
        });
    }
    for (i, c) in data.cones.iter().enumerate() {
        let points: Vec<Vec3> = spread(&c.points, c.every)
            .into_iter()
            .map(&ground)
            .collect();
        check(
            format!("yard/cones/{i}"),
            &c.id,
            true,
            &points,
            &[c.every.unwrap_or(1.0)],
        );
        yard.cones.extend(points.into_iter().map(|at| Cone {
            row: c.id.clone(),
            at,
        }));
    }
    for (i, g) in data.gates.iter().enumerate() {
        let center = ground(g.at);
        check(
            format!("yard/gates/{i}"),
            &g.id,
            true,
            &[center],
            &[g.width],
        );
        yard.gates.push(Gate {
            id: g.id.clone(),
            center,
            heading: g.heading_deg.to_radians(),
            half: g.width / 2.0,
        });
    }
    for (i, c) in data.cars.iter().enumerate() {
        let at = ground(c.at);
        check(format!("yard/cars/{i}"), &c.model, false, &[at], &c.size);
        yard.cars.push(ParkedCar {
            model: c.model.clone(),
            name: c.name.clone(),
            at,
            heading: c.heading_deg.to_radians(),
            size: c.size,
        });
    }
    let named = (data.stalls.iter().map(|s| (&s.id, &s.name)))
        .chain(data.lines.iter().map(|l| (&l.id, &l.name)))
        .chain(data.cones.iter().map(|c| (&c.id, &c.name)));
    yard.names = named
        .filter(|(_, name)| !name.is_empty())
        .map(|(id, name)| (id.clone(), name.clone()))
        .collect();
    yard.fences = data
        .fences
        .iter()
        .map(|f| f.iter().map(|p| ground(*p)).collect())
        .collect();
    yard.buildings.clone_from(&data.buildings);
    yard.houses.clone_from(&data.houses);
    net.yard = Some(yard);
}

/// Các cọc dọc đường gãy khúc, có cọc ở mọi đỉnh.
fn spread(points: &[[f64; 2]], every: Option<f64>) -> Vec<[f64; 2]> {
    let Some(every) = every.filter(|e| *e > 0.0) else {
        return points.to_vec();
    };
    let mut out: Vec<[f64; 2]> = points.first().copied().into_iter().collect();
    for w in points.windows(2) {
        let n = (distance(w[0], w[1]) / every).ceil().max(1.0) as usize;
        out.extend((1..=n).map(|j| between(w[0], w[1], j as f64 / n as f64)));
    }
    out
}

fn distance(a: [f64; 2], b: [f64; 2]) -> f64 {
    (b[0] - a[0]).hypot(b[1] - a[1])
}

fn between(a: [f64; 2], b: [f64; 2], t: f64) -> [f64; 2] {
    [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]
}

/// Một vạch thẳng, kéo dài nửa bề rộng ở hai đầu để góc ô kín.
fn stripe(
    out: &mut Vec<(PaintColor, [Vec3; 4])>,
    color: PaintColor,
    a: [f64; 2],
    b: [f64; 2],
    ground: &dyn Fn([f64; 2]) -> Vec3,
) {
    let length = distance(a, b);
    if length < 1e-6 {
        return;
    }
    let half = LINE_WIDTH / 2.0;
    let u = [(b[0] - a[0]) / length, (b[1] - a[1]) / length];
    let (a, b) = (
        [a[0] - u[0] * half, a[1] - u[1] * half],
        [b[0] + u[0] * half, b[1] + u[1] * half],
    );
    let n = (length / PIECE).ceil() as usize;
    let edge = |j: usize| {
        let p = between(a, b, j as f64 / n as f64);
        [-half, half]
            .map(|side| ground([p[0] - u[1] * side, p[1] + u[0] * side]) + Vec3::UP * PAINT)
    };
    for j in 0..n {
        let ([a0, a1], [b0, b1]) = (edge(j), edge(j + 1));
        out.push((color, [a0, b0, b1, a1]));
    }
}
