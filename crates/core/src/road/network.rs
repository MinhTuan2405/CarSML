//! Mạng đường đã dựng xong: hình học, nút, liên kết làn. Chỉ tạo được từ dữ liệu không có lỗi.

use super::curve::{Curve, direction};
use super::data::{
    Border, Bridge, CenterLine, Class, LaneLine, MedianKind, SignData, SlotSide, Surface, Zone,
};
use super::lanes::Link;
use super::place::Grid;
use super::route::RouteInfo;
use super::shape::{LEFT, RIGHT, SideAt, SideShape};
use super::signs::direction_of;
use crate::signals::Plan;
use crate::vehicle::Vec3;
use std::f64::consts::PI;

/// Khoảng cách từ mép nhựa cao tốc tới mép nhựa đường dẫn ở mũi tách, m.
pub const NOSE_GAP: f64 = 0.6;
/// Biển tốc độ khai trong file cách chỗ đổi giới hạn dưới mức này (m) thì không tự sinh thêm biển.
const NEAR_SPEED_SIGN: f64 = 20.0;

#[derive(Clone, Debug)]
pub struct Network {
    pub name: String,
    pub field_level: f64,
    pub grip: f64,
    pub nodes: Vec<Node>,
    pub segments: Vec<Segment>,
    pub gores: Vec<Gore>,
    pub links: Vec<Link>,
    pub parkings: Vec<Parking>,
    pub routes: Vec<RouteInfo>,
    /// Số xe do máy lái giữ trên mạng, nếu file có ghi.
    pub cars: Option<usize>,
    /// Số xe máy muốn giữ.
    pub bikes: usize,
    /// Số người đi bộ muốn giữ ở từng khu.
    pub people: Vec<(Zone, usize)>,
    /// Vật của sân tập, chỉ mạng có khóa `yard` mới có.
    pub yard: Option<super::yard::Yard>,
    pub(super) grid: Grid,
    /// Khung chữ nhật quanh từng đoạn, để hỏi về một điểm thì bỏ qua ngay các đoạn ở xa.
    pub(super) around: Vec<Around>,
}

/// Khung trên mặt bằng của một đoạn, đã nới thêm bề rộng mặt đường và mái taluy.
#[derive(Clone, Copy, Debug)]
pub(super) struct Around {
    x: [f64; 2],
    z: [f64; 2],
}

impl Around {
    /// Rộng hơn nửa mặt đường lớn nhất, kể cả chỗ nới ra đón đường dẫn và vỉa hè, m.
    const HALF_ROAD: f64 = 40.0;

    pub fn new(curve: &Curve, field_level: f64) -> Self {
        let range = |of: fn(&Vec3) -> f64| {
            curve
                .points
                .iter()
                .map(of)
                .fold([f64::INFINITY, f64::NEG_INFINITY], |r, v| {
                    [r[0].min(v), r[1].max(v)]
                })
        };
        let reach = Self::HALF_ROAD + 2.0 * (range(|p| p.y)[1] - field_level).max(0.0);
        let wider = |r: [f64; 2]| [r[0] - reach, r[1] + reach];
        Self {
            x: wider(range(|p| p.x)),
            z: wider(range(|p| p.z)),
        }
    }

    pub fn near(&self, p: Vec3, margin: f64) -> bool {
        let inside = |r: [f64; 2], v: f64| v > r[0] - margin && v < r[1] + margin;
        inside(self.x, p.x) && inside(self.z, p.z)
    }
}

#[derive(Clone, Debug)]
pub struct Node {
    pub id: String,
    pub at: Vec3,
    pub kind: NodeKind,
    /// Các đoạn gặp nhau ở nút; ở nút giao thì xếp theo chiều kim đồng hồ.
    pub arms: Vec<Arm>,
    /// Chu kỳ đèn; không có là nút không có đèn.
    pub signals: Option<Plan>,
    /// Các đoạn thuộc đường ưu tiên ở nút không đèn.
    pub priority: Vec<usize>,
    /// Lượng xe do máy lái vào ra ở đầu cụt này so với các đầu khác.
    pub flow: f64,
}

#[derive(Clone, Debug)]
pub enum NodeKind {
    /// Đầu cụt, cũng là rìa của mạng.
    End,
    /// Hai đoạn nối tiếp nhau.
    Join,
    /// Đường dẫn nhập vào hoặc tách ra khỏi đường chính.
    Ramps,
    Junction(JunctionShape),
}

/// Một đoạn nhìn từ nút.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Arm {
    pub segment: usize,
    /// 0: nút là đầu `from` của đoạn; 1: là đầu `to`.
    pub end: usize,
}

impl Arm {
    /// Dấu của các làn đi vào nút.
    pub fn incoming(self) -> i32 {
        if self.end == 1 { 1 } else { -1 }
    }

    /// Bên nằm ở tay phải khi đứng ở nút nhìn ra.
    pub fn right_side(self) -> usize {
        if self.end == 0 { RIGHT } else { LEFT }
    }

    pub fn incoming_side(self) -> usize {
        if self.end == 1 { RIGHT } else { LEFT }
    }
}

/// Mặt nút giao: đa giác phẳng, chung đỉnh với mép các đoạn.
#[derive(Clone, Debug)]
pub struct JunctionShape {
    /// Đỉnh theo chiều kim đồng hồ nhìn từ trên: từng góc nối nhau, mỗi góc từ nhánh này sang nhánh kế.
    pub outline: Vec<Vec3>,
    pub corners: Vec<Corner>,
    pub crosswalks: bool,
}

/// Mép đường ở góc giữa hai nhánh liền nhau.
#[derive(Clone, Debug)]
pub struct Corner {
    /// Từ mép nhánh trước tới mép nhánh sau; kèm hướng nằm ngang chỉ ra ngoài đường.
    pub edge: Vec<(Vec3, Vec3)>,
    /// Từ mép nhựa ra mép ngoài vỉa hè ở hai đầu.
    pub widths: [f64; 2],
    /// Vỉa hè nối liền hai nhánh; không thì phần đó là đất phẳng.
    pub sidewalk: bool,
    pub verge: bool,
    pub radius: f64,
}

#[derive(Clone, Debug)]
pub struct Segment {
    pub id: String,
    pub name: String,
    pub class: Class,
    pub surface: Surface,
    pub from: usize,
    pub to: usize,
    pub curve: Curve,
    /// Phải, trái theo chiều `from` → `to`.
    pub sides: [SideShape; 2],
    pub median: Option<MedianKind>,
    pub center_line: CenterLine,
    pub lane_line: LaneLine,
    pub edge_line: LaneLine,
    pub verge: bool,
    /// (từ lý trình, km/h), phần tử đầu ở lý trình 0.
    pub speeds: Vec<(f64, f64)>,
    pub min_kmh: Option<f64>,
    pub ends: [SegmentEnd; 2],
    pub slots: Vec<Slot>,
    pub zone: Zone,
    pub bridges: Vec<Bridge>,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct SegmentEnd {
    /// Cách nút chừng này thì mặt đường của đoạn bắt đầu; phần trong là của nút giao hoặc của đường chính.
    pub cut: f64,
    /// Cách nút chừng này thì vạch kẻ bắt đầu.
    pub mark: f64,
    /// Vạch dừng: khoảng cách từ nút tới giữa vạch.
    pub stop: Option<f64>,
    /// Vạch cho người đi bộ: khoảng cách từ nút tới hai mép.
    pub crosswalk: Option<(f64, f64)>,
    /// Hàng cuối của đường dẫn nằm chéo để trùng với mặt cắt của đường chính.
    pub skew: Option<Skew>,
}

#[derive(Clone, Copy, Debug)]
pub struct Skew {
    /// Lý trình của mép trái và mép phải.
    pub left: f64,
    pub right: f64,
    pub height: f64,
}

/// Chỗ mặt đường chính nới rộng ra để gồm cả đường dẫn, từ mũi tách tới nút.
#[derive(Clone, Copy, Debug)]
pub struct Gore {
    pub node: usize,
    /// Đoạn đường chính bị nới, đầu nào và bên nào.
    pub main: Arm,
    pub side: usize,
    pub ramp: Arm,
    /// Khoảng cách từ nút tới mũi tách, dọc đường chính.
    pub nose: f64,
}

#[derive(Clone, Debug)]
pub struct Slot {
    pub id: String,
    pub kind: String,
    pub s: f64,
    pub side: SlotSide,
    pub offset: f64,
    pub direction: Option<i32>,
    pub signs: Vec<SignData>,
    pub size: Option<String>,
    pub mount: Option<String>,
}

#[derive(Clone, Debug)]
pub struct Parking {
    pub id: String,
    pub name: String,
    pub segment: usize,
    pub side: usize,
    pub s: [f64; 2],
    pub gate: [f64; 2],
    pub depth: f64,
    pub stall: [f64; 2],
}

/// Vạch dừng của một chiều xe đi vào nút giao.
#[derive(Clone, Copy, Debug)]
pub struct StopLine {
    pub node: usize,
    pub segment: usize,
    /// 1 là chiều `from` → `to`, -1 là ngược lại.
    pub direction: i32,
    pub s: f64,
    /// Hai đầu vạch, lệch ngang có dấu.
    pub x: [f64; 2],
}

/// Chỗ đặt một vật cạnh đường: vị trí chân và hướng mà xe đang chạy tới đó.
#[derive(Clone, Debug)]
pub struct Spot {
    pub id: String,
    pub kind: String,
    pub segment: usize,
    pub direction: i32,
    pub s: f64,
    pub x: f64,
    pub at: Vec3,
    pub heading: f64,
    /// Các biển treo ở đây, từ trên xuống.
    pub signs: Vec<SignData>,
    /// Cỡ biển: khóa của `z_mm` trong thư viện biển.
    pub size: String,
    pub mount: Option<String>,
}

/// Góc giữa hai nhánh liền nhau của một nút giao, để cảnh khu phố dựng vỉa hè.
#[derive(Clone, Copy, Debug)]
pub struct CornerFrame {
    pub node: usize,
    /// Nhánh trước (chạy theo -Z của góc) và nhánh kế theo chiều kim đồng hồ (chạy theo +X).
    pub arms: [Arm; 2],
    /// Chỗ hai mép nhựa kéo dài gặp nhau.
    pub at: Vec3,
    /// Hướng từ nút ra theo nhánh trước.
    pub heading: f64,
    /// Góc giữa hai nhánh, rad.
    pub turn: f64,
    /// Bề rộng vỉa hè của nhánh trước và nhánh sau ở góc này.
    pub walks: [f64; 2],
    pub radius: f64,
}

#[derive(Clone, Copy, Debug)]
pub enum RampLine {
    LeftEdge,
    /// Vạch trái của đường dẫn.
    Reference,
    RightEdge,
}

impl Segment {
    pub fn length(&self) -> f64 {
        self.curve.length()
    }

    pub fn side_at(&self, s: f64, side: usize) -> SideAt {
        self.sides[side].at(s.max(0.0), (self.length() - s).max(0.0))
    }

    pub fn lanes(&self, direction: i32) -> usize {
        self.sides[side_of(direction)].lanes()
    }

    /// Đã khai biển tốc độ cho chiều này ở gần lý trình `s`.
    fn has_speed_sign(&self, direction: i32, s: f64) -> bool {
        let speed = |sign: &SignData| ["P.127", "DP.134", "IE.452"].contains(&sign.code.as_str());
        self.slots.iter().any(|slot| {
            (slot.s - s).abs() < NEAR_SPEED_SIGN
                && direction_of(self, slot) == direction
                && slot.signs.iter().any(speed)
        })
    }

    pub fn one_way(&self) -> bool {
        self.sides[LEFT].lanes() == 0
    }

    /// Lệch ngang của tim làn; `lane` âm là chiều ngược lại.
    pub fn lane_center(&self, s: f64, lane: i32) -> f64 {
        let side = self.side_at(s, side_of(lane));
        f64::from(lane.signum()) * side.center(lane.unsigned_abs() as usize)
    }

    pub fn speed_kmh(&self, s: f64) -> f64 {
        self.speeds
            .iter()
            .rev()
            .find(|v| s >= v.0)
            .unwrap_or(&self.speeds[0])
            .1
    }

    /// Lý trình cách đầu `end` một khoảng `d`.
    pub fn from_end(&self, end: usize, d: f64) -> f64 {
        if end == 0 { d } else { self.length() - d }
    }

    pub fn on_bridge(&self, s: f64) -> bool {
        self.bridges.iter().any(|b| s >= b.s[0] && s <= b.s[1])
    }

    /// Khoảng có mặt đường của chính đoạn này.
    pub fn surface_range(&self) -> (f64, f64) {
        (self.ends[0].cut, self.length() - self.ends[1].cut)
    }

    /// Làn còn đủ rộng để chạy trong khoảng này: trừ phần vuốt ở hai đầu.
    pub fn lane_range(&self, lane: i32) -> (f64, f64) {
        let shape = &self.sides[side_of(lane)];
        let i = lane.unsigned_abs() as usize - 1;
        let trim = |end: usize| match &shape.blends[end] {
            Some(b)
                if b.other
                    .widths
                    .get(i)
                    .is_none_or(|w| *w < shape.own.widths[i] * 0.8) =>
            {
                b.length * 0.8
            }
            _ => 0.0,
        };
        let (from, to) = (trim(0), self.length() - trim(1));
        // Đường dẫn trong vùng nhập không có mặt đường riêng nhưng làn vẫn chạy tới tận nút.
        let cut = |end: usize| match self.ends[end].skew {
            Some(_) => 0.0,
            None => self.ends[end].cut,
        };
        (from.max(cut(0)), to.min(self.length() - cut(1)))
    }
}

/// Bên chứa các làn chạy theo `direction` (hoặc theo dấu của số làn).
pub fn side_of(direction: i32) -> usize {
    if direction > 0 { RIGHT } else { LEFT }
}

pub fn sign_of(side: usize) -> f64 {
    if side == RIGHT { 1.0 } else { -1.0 }
}

impl Network {
    pub fn arm_point(&self, arm: Arm, d: f64, right: f64) -> Vec3 {
        let seg = &self.segments[arm.segment];
        let x = if arm.end == 0 { right } else { -right };
        seg.curve.at(seg.from_end(arm.end, d), x)
    }

    pub fn segment_index(&self, id: &str) -> Option<usize> {
        self.segments.iter().position(|s| s.id == id)
    }

    /// Vùng nới rộng ở bên `side` của đoạn, nếu có; kèm khoảng lý trình.
    pub fn gores_of(&self, segment: usize, side: usize) -> impl Iterator<Item = (&Gore, f64, f64)> {
        let length = self.segments[segment].length();
        self.gores
            .iter()
            .filter(move |g| g.main.segment == segment && g.side == side)
            .map(move |g| {
                if g.main.end == 0 {
                    (g, 0.0, g.nose)
                } else {
                    (g, length - g.nose, length)
                }
            })
    }

    /// Mép nhựa ngoài cùng của một bên, tính cả phần nới ở chỗ nhập, tách.
    pub fn paved_edge(&self, segment: usize, side: usize, s: f64) -> f64 {
        let own = self.segments[segment].side_at(s, side).edge;
        self.gores_of(segment, side)
            .filter(|(_, from, to)| s >= *from && s <= *to)
            .filter_map(|(g, ..)| ramp_offset(&self.segments, g, s, RampLine::RightEdge))
            .map(|(_, x)| x)
            .fold(own, f64::max)
    }

    /// Các góc phố thật sự của nút giao: hai nhánh lệch nhau dưới 170 độ.
    pub fn corners(&self) -> Vec<CornerFrame> {
        let mut out = Vec::new();
        for (i, node) in self.nodes.iter().enumerate() {
            let NodeKind::Junction(shape) = &node.kind else {
                continue;
            };
            for (k, corner) in shape.corners.iter().enumerate() {
                let arms = [node.arms[k], node.arms[(k + 1) % node.arms.len()]];
                let out_heading = |a: Arm| {
                    let seg = &self.segments[a.segment];
                    let turn = if a.end == 0 { 0.0 } else { PI };
                    seg.curve.heading(seg.from_end(a.end, seg.ends[a.end].cut)) + turn
                };
                let [h0, h1] = arms.map(out_heading);
                let turn = (h1 - h0).rem_euclid(2.0 * PI);
                if turn > 170_f64.to_radians() {
                    continue;
                }
                let (a, b) = (corner.edge[0].0, corner.edge[corner.edge.len() - 1].0);
                // Từ `a` lùi về phía nút theo nhánh trước cho tới mép của nhánh sau.
                let side = super::curve::right_of(h1);
                let back = side.dot(b - a) / side.dot(direction(h0));
                out.push(CornerFrame {
                    node: i,
                    arms,
                    at: a + direction(h0) * back,
                    heading: h0,
                    turn,
                    walks: corner.widths,
                    radius: corner.radius,
                });
            }
        }
        out
    }

    /// Có mặt cầu của đường khác phía trên, trong phạm vi `margin` mét quanh điểm này.
    pub fn is_under_bridge(&self, p: Vec3, margin: f64) -> bool {
        self.segments.iter().any(|seg| {
            seg.bridges.iter().any(|b| {
                let (s, x) = seg.curve.project(p, b.s[0], b.s[1]);
                let level = seg.curve.point(s);
                let side = side_of(if x >= 0.0 { 1 } else { -1 });
                level.y > p.y + 2.0
                    && super::curve::flat_distance(p, level) < seg.side_at(s, side).walk + margin
            })
        })
    }

    pub fn stop_lines(&self) -> Vec<StopLine> {
        let mut out = Vec::new();
        for (node, n) in self.nodes.iter().enumerate() {
            for arm in &n.arms {
                let seg = &self.segments[arm.segment];
                let Some(d) = seg.ends[arm.end].stop else {
                    continue;
                };
                let s = seg.from_end(arm.end, d);
                let side = arm.incoming_side();
                let at = seg.side_at(s, side);
                let sign = sign_of(side);
                out.push(StopLine {
                    node,
                    segment: arm.segment,
                    direction: arm.incoming(),
                    s,
                    x: [sign * at.inner_line(), sign * at.outer_line()],
                });
            }
        }
        out
    }

    /// Chỗ dành cho đèn và biển: các `slots` trong file, cột đèn ở mỗi vạch dừng của nút có đèn, và biển tốc độ cho từng chiều ở
    /// chỗ đổi giới hạn (trừ khi gần đó đã khai biển tốc độ).
    pub fn spots(&self) -> Vec<Spot> {
        let mut out = Vec::new();
        for (i, seg) in self.segments.iter().enumerate() {
            for slot in &seg.slots {
                let x = match slot.side {
                    SlotSide::Right => seg.side_at(slot.s, RIGHT).border + slot.offset,
                    SlotSide::Left => -seg.side_at(slot.s, LEFT).border - slot.offset,
                    SlotSide::Median => 0.0,
                };
                let direction = direction_of(seg, slot);
                let mut spot = self.spot(&slot.id, &slot.kind, i, direction, slot.s, x);
                spot.signs.clone_from(&slot.signs);
                spot.mount.clone_from(&slot.mount);
                if let Some(size) = &slot.size {
                    spot.size.clone_from(size);
                }
                out.push(spot);
            }
            for w in seg.speeds.windows(2) {
                let s = w[1].0;
                for (direction, limit) in [(1, w[1].1), (-1, w[0].1)] {
                    if seg.lanes(direction) == 0 || seg.has_speed_sign(direction, s) {
                        continue;
                    }
                    let side = side_of(direction);
                    let x = sign_of(side) * (seg.side_at(s, side).border + 0.8);
                    let back = if direction > 0 { "" } else { ".nguoc" };
                    let id = format!("{}.speed.{s:.0}{back}", seg.id);
                    let mut spot = self.spot(&id, "speed", i, direction, s, x);
                    spot.signs.push(SignData {
                        code: "P.127".into(),
                        value: Some(limit),
                        ..SignData::default()
                    });
                    out.push(spot);
                }
            }
        }
        for line in self.stop_lines() {
            if self.nodes[line.node].signals.is_none() || self.signal_slot(&line).is_some() {
                continue;
            }
            let seg = &self.segments[line.segment];
            let side = side_of(line.direction);
            let x = sign_of(side) * (seg.side_at(line.s, side).border + 0.8);
            let id = format!("{}.{}", self.nodes[line.node].id, seg.id);
            out.push(self.spot(&id, "signal", line.segment, line.direction, line.s, x));
        }
        out
    }

    fn spot(&self, id: &str, kind: &str, segment: usize, direction: i32, s: f64, x: f64) -> Spot {
        let seg = &self.segments[segment];
        let turn = if direction > 0 { 0.0 } else { PI };
        let lift = match seg.sides[if x >= 0.0 { RIGHT } else { LEFT }].own.border {
            Border::Kerb => super::mesh::KERB_HEIGHT,
            Border::Town => super::mesh::TOWN_KERB_HEIGHT,
            _ => 0.0,
        };
        Spot {
            id: id.to_owned(),
            kind: kind.to_owned(),
            segment,
            direction,
            s,
            x,
            at: seg.curve.at(s, x) + Vec3::UP * lift,
            heading: seg.curve.heading(s) + turn,
            signs: Vec::new(),
            size: match seg.class {
                Class::Expressway => "cao_toc",
                Class::Ramp => "thong_thuong",
                Class::Street => "do_thi",
            }
            .into(),
            mount: None,
        }
    }

    /// Chỗ đỗ: (điểm giữa ô, hướng mũi xe quay ra lối đi).
    pub fn stalls(&self, parking: &Parking) -> Vec<(Vec3, f64)> {
        let seg = &self.segments[parking.segment];
        let sign = sign_of(parking.side);
        let n = ((parking.s[1] - parking.s[0]) / parking.stall[0] + 1e-6) as usize;
        (0..n)
            .map(|i| {
                let s = parking.s[0] + (i as f64 + 0.5) * parking.stall[0];
                let x = seg.side_at(s, parking.side).walk + parking.depth - parking.stall[1] / 2.0;
                let heading = seg.curve.heading(s) - sign * std::f64::consts::FRAC_PI_2;
                (seg.curve.at(s, sign * x), heading)
            })
            .collect()
    }
}

/// Tìm chỗ đường vuông góc với đường chính tại `s` cắt một vạch của đường dẫn.
/// Trả (lý trình trên đường dẫn, lệch ngang so với tim đường chính, dương về phía đường dẫn).
pub(super) fn ramp_offset(
    segments: &[Segment],
    gore: &Gore,
    s: f64,
    line: RampLine,
) -> Option<(f64, f64)> {
    let (main, ramp) = (&segments[gore.main.segment], &segments[gore.ramp.segment]);
    let heading = main.curve.heading(s);
    let origin = main.curve.point(s);
    // Hướng đi xa dần nút.
    let away = direction(heading) * if gore.main.end == 0 { 1.0 } else { -1.0 };
    let point = |v: f64| {
        let u = ramp.from_end(gore.ramp.end, v);
        let x = match line {
            RampLine::LeftEdge => -ramp.side_at(u, LEFT).edge,
            RampLine::Reference => 0.0,
            RampLine::RightEdge => ramp.side_at(u, RIGHT).edge,
        };
        (u, ramp.curve.at(u, x))
    };
    let ahead = |v: f64| (point(v).1 - origin).dot(away);
    let d = if gore.main.end == 0 {
        s
    } else {
        main.length() - s
    };
    let (mut lo, mut hi) = (0.0, (d * 1.3 + 15.0).min(ramp.length()));
    if ahead(hi) < 0.0 {
        return None;
    }
    for _ in 0..50 {
        let mid = (lo + hi) / 2.0;
        if ahead(mid) < 0.0 {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    let (u, p) = point(hi);
    let right = super::curve::right_of(heading) * sign_of(gore.side);
    Some((u, (p - origin).dot(right)))
}
