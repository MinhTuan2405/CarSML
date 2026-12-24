//! Đồ thị làn: làn nào đi tiếp được sang làn nào, đổi được sang làn bên cạnh không.

use super::curve::{Curve, wrap};
use super::data::LaneLine;
use super::network::{Arm, Network, NodeKind, Segment, side_of};

/// Đoạn cuối trước vạch dừng kẻ vạch liền, không được đổi làn.
pub const SOLID_BEFORE_STOP: f64 = 30.0;
/// Hai đường xe chạy gần nhau dưới mức này (m) là cắt nhau.
const CROSSING: f64 = 1.5;

/// Một làn của một đoạn. `lane` dương chạy theo chiều `from` → `to`, âm là ngược lại; 1 là làn trong cùng.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct LaneId {
    pub segment: usize,
    pub lane: i32,
}

impl LaneId {
    pub fn direction(self) -> i32 {
        self.lane.signum()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Turn {
    /// Nối tiếp cùng đường, không qua nút giao.
    Through,
    Straight,
    Left,
    Right,
    UTurn,
    /// Từ đường dẫn vào làn tăng tốc.
    Merge,
    /// Từ làn giảm tốc ra đường dẫn.
    Diverge,
}

impl Turn {
    pub fn name(self) -> &'static str {
        match self {
            Self::Through => "through",
            Self::Straight => "straight",
            Self::Left => "left",
            Self::Right => "right",
            Self::UTurn => "u_turn",
            Self::Merge => "merge",
            Self::Diverge => "diverge",
        }
    }

    pub fn from_name(name: &str) -> Option<Self> {
        [Self::Straight, Self::Left, Self::Right, Self::UTurn]
            .into_iter()
            .find(|t| t.name() == name)
    }

    pub fn between(incoming: f64, outgoing: f64) -> Self {
        let turn = wrap(outgoing - incoming).to_degrees();
        match turn {
            t if t.abs() <= 35.0 => Self::Straight,
            t if t.abs() >= 160.0 => Self::UTurn,
            t if t > 0.0 => Self::Right,
            _ => Self::Left,
        }
    }
}

#[derive(Clone, Debug)]
pub struct Link {
    pub from: LaneId,
    pub to: LaneId,
    pub node: usize,
    pub turn: Turn,
    /// Đường xe chạy qua nút giao; nối tiếp cùng đường thì không có.
    pub curve: Option<Curve>,
}

/// Làn bên cạnh cùng chiều.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Neighbour {
    pub lane: LaneId,
    /// Vạch giữa hai làn cho phép đè qua, và làn kia còn đủ rộng.
    pub allowed: bool,
}

impl Network {
    pub fn next_lanes(&self, lane: LaneId) -> impl Iterator<Item = &Link> {
        self.links.iter().filter(move |l| l.from == lane)
    }

    pub fn previous_lanes(&self, lane: LaneId) -> impl Iterator<Item = &Link> {
        self.links.iter().filter(move |l| l.to == lane)
    }

    pub fn has_lane(&self, lane: LaneId) -> bool {
        self.segments.get(lane.segment).is_some_and(|s| {
            lane.lane != 0 && lane.lane.unsigned_abs() as usize <= s.lanes(lane.lane)
        })
    }

    /// (làn bên trái, làn bên phải) theo chiều xe chạy.
    pub fn neighbours(&self, lane: LaneId, s: f64) -> [Option<Neighbour>; 2] {
        let seg = &self.segments[lane.segment];
        let sign = lane.lane.signum();
        let i = lane.lane.abs();
        [i - 1, i + 1].map(|other| {
            let id = LaneId {
                segment: lane.segment,
                lane: sign * other,
            };
            (other >= 1 && self.has_lane(id)).then(|| {
                let (from, to) = seg.lane_range(id.lane);
                Neighbour {
                    lane: id,
                    allowed: s >= from
                        && s <= to
                        && self.lane_line(seg, sign, i.min(other) as usize, s) == LaneLine::Dashed,
                }
            })
        })
    }

    /// Loại vạch giữa làn `inner` và làn kế ngoài nó.
    pub fn lane_line(&self, seg: &Segment, direction: i32, inner: usize, s: f64) -> LaneLine {
        let shape = &seg.sides[side_of(direction)];
        if shape.auxiliary.is_some_and(|a| inner + 1 >= a) {
            return LaneLine::Dashed;
        }
        let exit = usize::from(direction > 0);
        let left = if direction > 0 { seg.length() - s } else { s };
        match seg.ends[exit].stop {
            Some(d) if left < d + SOLID_BEFORE_STOP && seg.lane_line == LaneLine::Dashed => {
                LaneLine::Solid
            }
            _ => seg.lane_line,
        }
    }

    /// Mọi làn của mạng.
    pub fn lane_ids(&self) -> impl Iterator<Item = LaneId> {
        self.segments.iter().enumerate().flat_map(|(segment, s)| {
            let right = s.lanes(1) as i32;
            let left = s.lanes(-1) as i32;
            (1..=right)
                .chain((1..=left).map(|i| -i))
                .map(move |lane| LaneId { segment, lane })
        })
    }
}

fn incoming_lanes(segments: &[Segment], arm: Arm) -> Vec<LaneId> {
    let sign = arm.incoming();
    (1..=segments[arm.segment].lanes(sign) as i32)
        .map(|i| LaneId {
            segment: arm.segment,
            lane: sign * i,
        })
        .collect()
}

fn outgoing_lanes(segments: &[Segment], arm: Arm) -> Vec<LaneId> {
    let sign = -arm.incoming();
    (1..=segments[arm.segment].lanes(sign) as i32)
        .map(|i| LaneId {
            segment: arm.segment,
            lane: sign * i,
        })
        .collect()
}

/// Hướng xe chạy khi vào nút qua nhánh này.
pub(super) fn incoming_heading(segments: &[Segment], arm: Arm) -> f64 {
    let curve = &segments[arm.segment].curve;
    if arm.end == 1 {
        curve.heading(curve.length())
    } else {
        curve.heading(0.0) + std::f64::consts::PI
    }
}

pub(super) fn turn_between(segments: &[Segment], from: Arm, to: Arm) -> Turn {
    Turn::between(
        incoming_heading(segments, from),
        incoming_heading(segments, to) + std::f64::consts::PI,
    )
}

/// Cách chia làn mặc định ở nút giao: làn trong cùng rẽ trái, làn ngoài cùng rẽ phải, làn nào cũng được đi thẳng.
/// Thiếu hướng đi thẳng thì các làn còn lại theo hướng rẽ gần nhất.
pub(super) fn default_links(segments: &[Segment], arms: &[Arm]) -> Vec<(LaneId, LaneId, Turn)> {
    let mut out = Vec::new();
    for &from in arms {
        let lanes = incoming_lanes(segments, from);
        let exits: Vec<(Turn, Vec<LaneId>)> = arms
            .iter()
            .filter(|a| **a != from)
            .map(|&a| (turn_between(segments, from, a), outgoing_lanes(segments, a)))
            .filter(|(turn, to)| !to.is_empty() && *turn != Turn::UTurn)
            .collect();
        let n = lanes.len();
        let mut used = vec![false; n];
        let mut add = |i: usize, turn: Turn, to: LaneId, used: &mut Vec<bool>| {
            used[i] = true;
            out.push((lanes[i], to, turn));
        };
        if n == 0 {
            continue;
        }
        for (turn, to) in &exits {
            match turn {
                Turn::Left => add(0, *turn, to[0], &mut used),
                Turn::Right => add(n - 1, *turn, to[to.len() - 1], &mut used),
                _ => {
                    for i in 0..n {
                        add(i, *turn, to[i.min(to.len() - 1)], &mut used);
                    }
                }
            }
        }
        for i in 0..n {
            if used[i] {
                continue;
            }
            // Nửa trong theo hướng rẽ trái, nửa ngoài theo hướng rẽ phải.
            let wish = if 2 * i < n { Turn::Left } else { Turn::Right };
            let exit = exits.iter().find(|e| e.0 == wish).or(exits.first());
            if let Some((turn, to)) = exit {
                let j = if *turn == Turn::Right {
                    (to.len() + i).saturating_sub(n)
                } else {
                    i.min(to.len() - 1)
                };
                add(i, *turn, to[j], &mut used);
            }
        }
    }
    out
}

/// Hai đầu của một liên kết qua nút giao: (điểm, hướng) ở mép nút của làn vào và làn ra.
pub(super) fn link_curve(segments: &[Segment], from: (LaneId, Arm), to: (LaneId, Arm)) -> Curve {
    let place = |(lane, arm): (LaneId, Arm)| {
        let seg = &segments[lane.segment];
        let s = seg.from_end(arm.end, seg.ends[arm.end].cut);
        let turn = if lane.lane > 0 {
            0.0
        } else {
            std::f64::consts::PI
        };
        (
            seg.curve.at(s, seg.lane_center(s, lane.lane)),
            seg.curve.heading(s) + turn,
        )
    };
    let ((p0, h0), (p1, h1)) = (place(from), place(to));
    Curve::joining(p0, h0, p1, h1)
}

/// Hai đường đi qua nút có cắt hay nhập vào nhau không. Rẽ trái nhường xe đi ngược chiều thì không tính: hai bên cùng xanh là bình
/// thường, người rẽ tự nhường.
pub fn cross(a: &Link, b: &Link) -> bool {
    let (Some(p), Some(q)) = (&a.curve, &b.curve) else {
        return false;
    };
    let facing = wrap(p.headings[0] - q.headings[0]).abs() > 135_f64.to_radians();
    let turns_left = |l: &Link| matches!(l.turn, Turn::Left | Turn::UTurn);
    if facing && (turns_left(a) || turns_left(b)) {
        return false;
    }
    p.points
        .iter()
        .any(|u| q.points.iter().any(|v| (*u - *v).length() < CROSSING))
}

impl Network {
    pub fn is_junction(&self, node: usize) -> bool {
        matches!(self.nodes[node].kind, NodeKind::Junction(_))
    }
}
