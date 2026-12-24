//! Kiểm hình học và đồ thị làn của mạng đã dựng: dốc, bán kính, chồng lấn, làn cụt.
//! Các ngưỡng là số ước để bắt lỗi nhập liệu, không phải trích từ tiêu chuẩn thiết kế.

use super::build::Problems;
use super::data::{Class, File, SlotSide};
use super::lanes::LaneId;
use super::mesh;
use super::network::{Network, NodeKind, sign_of};
use super::shape::{LEFT, RIGHT};
use crate::vehicle::Vec3;
use std::collections::{HashMap, HashSet};

/// Hai đường cách nhau theo chiều cao từ mức này thì là cầu vượt, không phải chồng lấn.
const CLEARANCE: f64 = 4.5;
/// Lấn vào nhau dưới mức này coi như chỉ chạm mép, m.
const TOUCH: f64 = 0.15;
const PIECE: f64 = 6.0;
const CELL: f64 = 40.0;

pub fn smallest_radius(class: Class) -> f64 {
    match class {
        Class::Street => 12.0,
        Class::Ramp => 30.0,
        Class::Expressway => 250.0,
    }
}

pub fn steepest_grade(class: Class) -> f64 {
    match class {
        Class::Street => 0.10,
        Class::Ramp => 0.08,
        Class::Expressway => 0.06,
    }
}

pub(super) fn geometry(file: &File, network: &Network, problems: &mut Problems) {
    for (i, seg) in network.segments.iter().enumerate() {
        let place = || format!("đoạn \"{}\"", seg.id);
        let data = &file.segments[i];
        if let Some(a) = &data.alignment {
            let lowest = smallest_radius(seg.class);
            let radii = std::iter::once((None, a.initial_radius))
                .chain(a.parts.iter().enumerate().map(|(j, p)| (Some(j), p[1])));
            for (j, radius) in radii {
                if radius != 0.0 && radius.abs() < lowest {
                    let key = j.map_or(format!("segments/{i}/alignment/initial_radius"), |j| {
                        format!("segments/{i}/alignment/parts/{j}")
                    });
                    problems.add(
                        &key,
                        place(),
                        format!(
                            "bán kính quá nhỏ: {} m, loại đường này cần từ {lowest} m",
                            radius.abs()
                        ),
                    );
                }
            }
        }
        // Mặt cắt rộng hơn bán kính cong thì mép trong bị gấp lên nhau.
        let n = seg.curve.points.len() - 1;
        let mut steepest = (0.0_f64, 0.0);
        let mut folded = None;
        for j in 0..n {
            let s = j as f64 * seg.curve.step;
            let grade = seg.curve.grade(s);
            if grade.abs() > steepest.0.abs() {
                steepest = (grade, s);
            }
            let k = seg.curve.curvature(s);
            let side = if k > 0.0 { RIGHT } else { LEFT };
            if folded.is_none() && k.abs() * network.paved_edge(i, side, s) > 0.9 {
                folded = Some(s);
            }
        }
        if let Some(s) = folded {
            problems.add_at(
                &format!("segments/{i}/points"),
                place(),
                format!("bán kính quá nhỏ so với bề rộng đường tại lý trình {s:.0}"),
                Some(seg.curve.point(s)),
            );
        }
        let limit = steepest_grade(seg.class);
        if steepest.0.abs() > limit {
            problems.add_at(
                &format!("segments/{i}/profile"),
                place(),
                format!(
                    "dốc quá lớn: {:.1} % tại lý trình {:.0}, loại đường này nhiều nhất {:.0} %",
                    steepest.0.abs() * 100.0,
                    steepest.1,
                    limit * 100.0
                ),
                Some(seg.curve.point(steepest.1)),
            );
        }
        bridges(file, network, i, problems);
        for (j, slot) in data.slots.iter().enumerate() {
            let outside = !(0.0..=seg.length()).contains(&slot.s);
            if outside || (slot.side == SlotSide::Median && seg.median.is_none()) {
                problems.add(
                    &format!("segments/{i}/slots/{j}"),
                    place(),
                    format!(
                        "chỗ đặt \"{}\" nằm ngoài đoạn (dài {:.0} m) hoặc đoạn không có dải phân cách",
                        slot.id,
                        seg.length()
                    ),
                );
            }
        }
    }
    overlaps(file, network, problems);
}

/// Cầu nằm trong đoạn, trụ nằm trong cầu và không đứng trên phần xe chạy của đường bên dưới.
fn bridges(file: &File, network: &Network, i: usize, problems: &mut Problems) {
    let seg = &network.segments[i];
    let place = || format!("đoạn \"{}\"", file.segments[i].id);
    let (from, to) = seg.surface_range();
    for (j, b) in seg.bridges.iter().enumerate() {
        let key = format!("segments/{i}/bridges/{j}");
        let inside = from <= b.s[0]
            && b.s[0] + 5.0 <= b.s[1]
            && b.s[1] <= to
            && b.piers.iter().all(|p| *p > b.s[0] && *p < b.s[1]);
        if !inside {
            problems.add(
                &key,
                place(),
                format!(
                    "cầu cần s tăng dần trong {from:.0}..{to:.0}, dài từ 5 m, trụ nằm giữa hai mố"
                ),
            );
            continue;
        }
        for &s in &b.piers {
            let half = [LEFT, RIGHT].map(|side| seg.side_at(s, side).walk);
            for x in mesh::pier_columns(half) {
                let foot = seg.curve.at(s, x);
                for (k, below) in network.segments.iter().enumerate() {
                    if k == i {
                        continue;
                    }
                    let (u, v) = below.curve.project(foot, 0.0, below.length());
                    let level = below.curve.point(u);
                    let side = if v >= 0.0 { RIGHT } else { LEFT };
                    let off = super::curve::flat_distance(foot, level);
                    let median = below.median.map_or(0.0, |_| below.side_at(u, side).median);
                    if off < network.paved_edge(k, side, u) + mesh::PIER_RADIUS
                        && off + mesh::PIER_RADIUS > median
                    {
                        problems.add_at(
                            &key,
                            place(),
                            format!(
                                "trụ cầu ở lý trình {s:.0} đứng trên mặt đường của đoạn \"{}\"",
                                below.id
                            ),
                            Some(foot),
                        );
                    }
                }
            }
        }
    }
}

/// Một mảnh mặt đường lồi trên mặt bằng.
struct Piece {
    /// Đoạn, hoặc số đoạn + số nút với mặt nút giao, hoặc tiếp theo là bãi đỗ.
    owner: usize,
    s: f64,
    corners: Vec<Vec3>,
}

fn pieces(network: &Network) -> Vec<Piece> {
    let mut out = Vec::new();
    for (i, seg) in network.segments.iter().enumerate() {
        let (from, to) = seg.surface_range();
        let n = ((to - from) / PIECE).ceil().max(1.0) as usize;
        let row = |s: f64| {
            [LEFT, RIGHT].map(|side| seg.curve.at(s, sign_of(side) * seg.side_at(s, side).walk))
        };
        for j in 0..n {
            let at = |j: usize| from + (to - from) * j as f64 / n as f64;
            let (a, b) = (row(at(j)), row(at(j + 1)));
            out.push(Piece {
                owner: i,
                s: at(j),
                corners: vec![a[0], b[0], b[1], a[1]],
            });
        }
    }
    for g in &network.gores {
        let seg = &network.segments[g.main.segment];
        let row = |d: f64| {
            let s = seg.from_end(g.main.end, d);
            let own = seg.side_at(s, g.side).edge;
            [own, network.paved_edge(g.main.segment, g.side, s)]
                .map(|x| seg.curve.at(s, sign_of(g.side) * x))
        };
        let n = (g.nose / PIECE).ceil() as usize;
        for j in 0..n {
            let at = |j: usize| (g.nose * j as f64 / n as f64).min(g.nose - 1e-6);
            let (a, b) = (row(at(j)), row(at(j + 1)));
            out.push(Piece {
                owner: g.main.segment,
                s: seg.from_end(g.main.end, at(j)),
                corners: vec![a[0], b[0], b[1], a[1]],
            });
        }
    }
    let segments = network.segments.len();
    for (i, node) in network.nodes.iter().enumerate() {
        let NodeKind::Junction(shape) = &node.kind else {
            continue;
        };
        for t in mesh::triangulate(&shape.outline) {
            out.push(Piece {
                owner: segments + i,
                s: 0.0,
                corners: t.map(|j| shape.outline[j]).to_vec(),
            });
        }
    }
    for (i, p) in network.parkings.iter().enumerate() {
        let seg = &network.segments[p.segment];
        let sign = sign_of(p.side);
        let n = ((p.s[1] - p.s[0]) / PIECE).ceil() as usize;
        for j in 0..n {
            let at = |j: usize| p.s[0] + (p.s[1] - p.s[0]) * j as f64 / n as f64;
            let row = |s: f64| {
                let x = seg.side_at(s, p.side).walk;
                [x, x + p.depth].map(|x| seg.curve.at(s, sign * x))
            };
            let (a, b) = (row(at(j)), row(at(j + 1)));
            out.push(Piece {
                owner: segments + network.nodes.len() + i,
                s: at(j),
                corners: vec![a[0], b[0], b[1], a[1]],
            });
        }
    }
    out
}

fn overlaps(file: &File, network: &Network, problems: &mut Problems) {
    let pieces = pieces(network);
    let mut cells: HashMap<(i64, i64), Vec<usize>> = HashMap::new();
    for (i, p) in pieces.iter().enumerate() {
        let span = |f: fn(&Vec3) -> f64| {
            let lo = p.corners.iter().map(f).fold(f64::MAX, f64::min);
            let hi = p.corners.iter().map(f).fold(f64::MIN, f64::max);
            (lo / CELL).floor() as i64..=(hi / CELL).floor() as i64
        };
        for x in span(|c| c.x) {
            for z in span(|c| c.z) {
                cells.entry((x, z)).or_default().push(i);
            }
        }
    }
    let mut keys: Vec<_> = cells.keys().copied().collect();
    keys.sort_unstable();
    let mut reported = HashSet::new();
    for key in keys {
        let list = &cells[&key];
        for (n, &i) in list.iter().enumerate() {
            for &j in &list[n + 1..] {
                let (a, b) = (&pieces[i], &pieces[j]);
                if a.owner == b.owner {
                    // Cùng một đoạn: chỉ xét khi đường vòng lại cắt chính nó.
                    if a.owner >= network.segments.len() || (a.s - b.s).abs() < 60.0 {
                        continue;
                    }
                }
                let pair = (a.owner.min(b.owner), a.owner.max(b.owner));
                if reported.contains(&pair)
                    || (a.corners[0].y - b.corners[0].y).abs() > CLEARANCE
                    || depth(&a.corners, &b.corners) < TOUCH
                {
                    continue;
                }
                reported.insert(pair);
                let (first, second) = if a.owner <= b.owner { (a, b) } else { (b, a) };
                let at = second.corners[0];
                problems.add_at(
                    &key_of(network, second.owner),
                    owner_name(file, network, second),
                    format!(
                        "chồng lấn với {} quanh điểm ({:.0}, {:.0})",
                        owner_name(file, network, first),
                        at.x,
                        at.z
                    ),
                    Some(at),
                );
            }
        }
    }
}

fn key_of(network: &Network, owner: usize) -> String {
    let (s, n) = (network.segments.len(), network.nodes.len());
    match owner {
        o if o < s => format!("segments/{o}"),
        o if o < s + n => format!("nodes/{}", o - s),
        o => format!("parkings/{}", o - s - n),
    }
}

fn owner_name(file: &File, network: &Network, p: &Piece) -> String {
    let (s, n) = (network.segments.len(), network.nodes.len());
    match p.owner {
        o if o < s => format!("đoạn \"{}\" (lý trình {:.0})", file.segments[o].id, p.s),
        o if o < s + n => format!("nút \"{}\"", file.nodes[o - s].id),
        o => format!("bãi đỗ \"{}\"", file.parkings[o - s - n].id),
    }
}

/// Hai đa giác lồi lấn vào nhau bao nhiêu mét trên mặt bằng; 0 hoặc âm là tách rời.
fn depth(a: &[Vec3], b: &[Vec3]) -> f64 {
    let mut least = f64::MAX;
    for shape in [a, b] {
        for i in 0..shape.len() {
            let e = shape[(i + 1) % shape.len()] - shape[i];
            let length = e.x.hypot(e.z);
            if length < 1e-6 {
                continue;
            }
            let normal = Vec3::new(-e.z / length, 0.0, e.x / length);
            let span = |s: &[Vec3]| {
                s.iter()
                    .map(|p| p.dot(normal))
                    .fold((f64::MAX, f64::MIN), |(lo, hi), v| (lo.min(v), hi.max(v)))
            };
            let ((a0, a1), (b0, b1)) = (span(a), span(b));
            least = least.min(a1.min(b1) - a0.max(b0));
            if least <= 0.0 {
                return least;
            }
        }
    }
    least
}

/// Làn nào cũng phải đi tiếp được, hoặc hết làn có vuốt để nhập sang bên cạnh.
pub(super) fn lanes(file: &File, network: &Network, problems: &mut Problems) {
    for id in network.lane_ids() {
        let seg = &network.segments[id.segment];
        let (exit, entry) = if id.lane > 0 { (1, 0) } else { (0, 1) };
        let node_at = |end: usize| &network.nodes[[seg.from, seg.to][end]];
        let place = || format!("đoạn \"{}\"", seg.id);
        let key = format!("segments/{}", id.segment);
        let inner = LaneId {
            lane: id.lane - id.lane.signum(),
            ..id
        };
        let after = node_at(exit);
        if !matches!(after.kind, NodeKind::End)
            && network.next_lanes(id).next().is_none()
            && !(matches!(after.kind, NodeKind::Join)
                && inner.lane != 0
                && network.next_lanes(inner).next().is_some())
        {
            problems.add_at(
                &key,
                place(),
                format!(
                    "làn không nối: làn {} tới nút \"{}\" thì không đi tiếp được",
                    id.lane, after.id
                ),
                Some(after.at),
            );
        }
        let before = node_at(entry);
        let all_unreachable = (1..=seg.lanes(id.lane) as i32).all(|i| {
            network
                .previous_lanes(LaneId {
                    lane: id.lane.signum() * i,
                    ..id
                })
                .next()
                .is_none()
        });
        if id.lane.abs() == 1 && !matches!(before.kind, NodeKind::End) && all_unreachable {
            problems.add_at(
                &key,
                place(),
                format!(
                    "làn không nối: từ nút \"{}\" không có làn nào đi vào đoạn này theo chiều {}",
                    before.id,
                    if id.lane > 0 { "xuôi" } else { "ngược" }
                ),
                Some(before.at),
            );
        }
    }
    let _ = file;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn depth_of_touching_and_crossing_squares() {
        let square = |x: f64| {
            [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)].map(|(a, b)| Vec3::new(a + x, 0.0, b))
        };
        assert!(depth(&square(0.0), &square(1.0)) <= 1e-9);
        assert!((depth(&square(0.0), &square(0.7)) - 0.3).abs() < 1e-9);
        assert!(depth(&square(0.0), &square(3.0)) < 0.0);
    }
}
