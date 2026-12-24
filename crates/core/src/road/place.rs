//! Một điểm đang ở đoạn nào, làn nào, lý trình nào.

use super::curve::{direction, flat_distance, wrap};
use super::lanes::LaneId;
use super::network::{Network, NodeKind, side_of};
use super::shape::{LEFT, RIGHT};
use crate::vehicle::Vec3;
use std::collections::HashMap;

const CELL: f64 = 50.0;
/// Chiều dài mỗi khúc trong lưới tra cứu.
const REACH: f64 = 25.0;
/// Điểm cách mặt đường quá mức này theo chiều cao thì thuộc đường khác (cầu vượt).
const TALL: f64 = 3.5;

/// Lưới ô vuông: ô nào có khúc nào của đoạn nào đi qua.
#[derive(Clone, Debug, Default)]
pub struct Grid {
    cells: HashMap<(i64, i64), Vec<(usize, f64)>>,
}

impl Grid {
    pub(super) fn new(network: &Network) -> Self {
        let mut cells: HashMap<(i64, i64), Vec<(usize, f64)>> = HashMap::new();
        for (i, seg) in network.segments.iter().enumerate() {
            let mut s = 0.0;
            while s < seg.length() {
                let wide = [RIGHT, LEFT]
                    .map(|side| seg.side_at(s, side).walk)
                    .into_iter()
                    .fold(0.0, f64::max)
                    + REACH;
                let p = seg.curve.point((s + REACH / 2.0).min(seg.length()));
                for x in cell(p.x - wide)..=cell(p.x + wide) {
                    for z in cell(p.z - wide)..=cell(p.z + wide) {
                        cells.entry((x, z)).or_default().push((i, s));
                    }
                }
                s += REACH;
            }
        }
        Self { cells }
    }
}

fn cell(v: f64) -> i64 {
    (v / CELL).floor() as i64
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Place {
    pub segment: usize,
    /// Nút giao đang đứng trong, nếu có; khi đó `segment` là đoạn gần nhất.
    pub junction: Option<usize>,
    /// Liên kết làn gần nhất trong nút giao.
    pub link: Option<usize>,
    pub s: f64,
    /// Lệch ngang so với tim đoạn, dương sang phải theo chiều `from` → `to`.
    pub x: f64,
    /// Làn đang đứng, `None` là ở lề, dải phân cách, vỉa hè hoặc trong nút giao.
    pub lane: Option<LaneId>,
    pub speed_kmh: f64,
}

impl Network {
    /// Vị trí của `p` trên mạng; `None` khi ở ngoài đường. Có `heading` thì trong nút giao chọn được đúng hướng đang rẽ.
    pub fn locate(&self, p: Vec3, heading: Option<f64>) -> Option<Place> {
        let mut best: Option<(f64, Place)> = None;
        for &(i, from) in self.grid.cells.get(&(cell(p.x), cell(p.z)))? {
            let seg = &self.segments[i];
            let (s, x) = seg.curve.project(
                p,
                (from - 5.0).max(0.0),
                (from + REACH + 5.0).min(seg.length()),
            );
            let level = seg.curve.point(s);
            // Quá đầu khúc thì hình chiếu dừng ở đó và điểm còn lệch dọc đường; khúc kế sẽ nhận.
            let along = (p - level).dot(direction(seg.curve.heading(s)));
            if (p.y - level.y).abs() > TALL || along.abs() > 0.05 {
                continue;
            }
            let side = side_of(if x >= 0.0 { 1 } else { -1 });
            let at = seg.side_at(s, side);
            let (start, end) = seg.surface_range();
            // Đường dẫn trong vùng nhập: mặt đường là của đường chính, nhưng làn vẫn là của đường dẫn.
            let own = s >= start && s <= end;
            let shared = (s < start && seg.ends[0].skew.is_some())
                || (s > end && seg.ends[1].skew.is_some());
            if (!own && !shared) || x.abs() > at.walk.max(self.paved_edge(i, side, s)) {
                continue;
            }
            let lane = at.lane_at(x.abs()).map(|n| LaneId {
                segment: i,
                lane: n as i32 * if side == RIGHT { 1 } else { -1 },
            });
            if shared && lane.is_none() {
                continue;
            }
            let score = match lane {
                Some(_) => 0.0,
                None => 1.0 + (x.abs() - at.outer_line()).max(0.0),
            };
            if best.as_ref().is_none_or(|b| score < b.0) {
                best = Some((
                    score,
                    Place {
                        segment: i,
                        junction: None,
                        link: None,
                        s,
                        x,
                        lane,
                        speed_kmh: seg.speed_kmh(s),
                    },
                ));
            }
        }
        best.map(|b| b.1)
            .or_else(|| self.locate_in_junction(p, heading))
    }

    fn locate_in_junction(&self, p: Vec3, heading: Option<f64>) -> Option<Place> {
        let (node, _) = self.nodes.iter().enumerate().find(|(_, n)| {
            matches!(&n.kind, NodeKind::Junction(shape) if (p.y - n.at.y).abs() < TALL && inside(&shape.outline, p))
        })?;
        let score = |link: usize| {
            let curve = self.links[link].curve.as_ref()?;
            let (s, x) = curve.project(p, 0.0, curve.length());
            let off = heading.map_or(0.0, |h| wrap(curve.heading(s) - h).abs());
            Some(x.abs() + flat_distance(p, curve.at(s, x)) + 4.0 * off)
        };
        let link = (0..self.links.len())
            .filter(|&i| self.links[i].node == node)
            .filter_map(|i| score(i).map(|v| (i, v)))
            .min_by(|a, b| a.1.total_cmp(&b.1))
            .map(|v| v.0);
        let arm = self.nodes[node].arms.iter().copied().max_by(|a, b| {
            let along = |a: &super::network::Arm| {
                let h = super::lanes::incoming_heading(&self.segments, *a) + std::f64::consts::PI;
                (p - self.nodes[node].at).dot(direction(h))
            };
            along(a).total_cmp(&along(b))
        })?;
        let segment = link.map_or(arm.segment, |l| self.links[l].from.segment);
        let seg = &self.segments[segment];
        let (s, x) = seg.curve.project(p, 0.0, seg.length());
        Some(Place {
            segment,
            junction: Some(node),
            link,
            s,
            x,
            lane: None,
            speed_kmh: seg.speed_kmh(s),
        })
    }

    /// Cách mép nhựa hoặc vỉa hè gần nhất ít nhất `margin` mét. Dùng khi rải cây, nhà.
    pub fn is_clear(&self, p: Vec3, margin: f64) -> bool {
        self.segments.iter().enumerate().all(|(i, seg)| {
            if !self.around[i].near(p, margin) {
                return true;
            }
            let (s, x) = seg.curve.project(p, 0.0, seg.length());
            let side = side_of(if x >= 0.0 { 1 } else { -1 });
            let edge = seg.side_at(s, side).walk.max(self.paved_edge(i, side, s));
            flat_distance(p, seg.curve.point(s)) > edge + margin
        }) && self.parkings.iter().all(|k| {
            let seg = &self.segments[k.segment];
            if !self.around[k.segment].near(p, margin + k.depth) {
                return true;
            }
            let (s, x) = seg.curve.project(p, 0.0, seg.length());
            let x = x * super::network::sign_of(k.side);
            let near = seg.side_at(s, k.side).walk;
            s < k.s[0] - margin || s > k.s[1] + margin || x < near || x > near + k.depth + margin
        })
    }
}

impl Network {
    /// Độ cao mặt đất tại một điểm: mặt đường, mái taluy dốc 1:2 hoặc đồng. Đường chồng khác mức thì lấy mức cao nhất.
    pub fn ground_height(&self, p: Vec3) -> f64 {
        self.segments
            .iter()
            .enumerate()
            .filter(|(i, seg)| seg.verge && self.around[*i].near(p, 0.0))
            .map(|(i, seg)| {
                let (s, x) = seg.curve.project(p, 0.0, seg.length());
                if seg.on_bridge(s) {
                    return self.field_level;
                }
                let side = side_of(if x >= 0.0 { 1 } else { -1 });
                let edge = seg.side_at(s, side).walk.max(self.paved_edge(i, side, s));
                let level = seg.curve.point(s);
                level.y - (flat_distance(p, level) - edge).max(0.0) / 2.0
            })
            .fold(self.field_level, f64::max)
    }
}

/// Điểm nằm trong đa giác trên mặt bằng.
pub(super) fn inside(outline: &[Vec3], p: Vec3) -> bool {
    let mut odd = false;
    for i in 0..outline.len() {
        let (a, b) = (outline[i], outline[(i + 1) % outline.len()]);
        if (a.z > p.z) != (b.z > p.z) && p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x {
            odd = !odd;
        }
    }
    odd
}
