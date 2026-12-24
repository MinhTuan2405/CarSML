//! Tuyến đi: một dãy đoạn trên mạng, nhìn như một con đường duy nhất có lý trình `s` và lệch ngang `x`.
//! Kèm tìm đường ngắn nhất và chọn làn để đi hết tuyến.

use super::curve::{Curve, STEP, right_of};
use super::data::{self, At, Border, Difficulty, MedianKind, TrafficCar};
use super::lanes::{LaneId, SOLID_BEFORE_STOP};
use super::network::{Network, side_of};
use super::place::Place;
use super::shape::{LEFT, smooth};
use crate::vehicle::Vec3;
use serde::Serialize;
use std::cmp::Ordering;
use std::collections::{BinaryHeap, HashMap};

/// Tim đường dẫn không trùng tim đường chính; sau chỗ nhập, đường gốc của tuyến dịch dần về tim đường chính trong khoảng này.
const SHIFT_LENGTH: f64 = 120.0;
/// Đổi một làn mất chừng này giây.
const LANE_CHANGE_SECONDS: f64 = 3.5;

/// Một đoạn đi theo chiều `direction` (1 là `from` → `to`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct Step {
    pub segment: usize,
    pub direction: i32,
}

#[derive(Clone, Debug)]
enum Leg {
    Segment {
        step: usize,
        /// Quãng đã đi trong đoạn (theo chiều đi) ở đầu và cuối chặng.
        from: f64,
        to: f64,
        /// Đường gốc lệch khỏi tim đoạn ở đầu và cuối đoạn.
        shift: [f64; 2],
    },
    Junction {
        node: usize,
        curve: Curve,
        /// Bước trước đó.
        step: usize,
    },
}

#[derive(Clone, Debug)]
pub struct Route {
    pub steps: Vec<Step>,
    legs: Vec<Leg>,
    /// Lý trình đầu mỗi chặng, và cuối tuyến.
    starts: Vec<f64>,
    /// Đường gốc, cách đều `STEP`.
    pub line: Curve,
    /// Làn vào và làn ra của mỗi bước.
    pub lanes: Vec<(usize, usize)>,
    /// Lệch ngang của đường xe nên chạy, tại từng điểm của `line`.
    pub drive: Vec<f64>,
}

/// Mặt cắt của tuyến tại một lý trình, một bên, tính từ đường gốc.
#[derive(Clone, Copy, Debug, Default)]
pub struct RouteSide {
    pub lanes: usize,
    pub median: f64,
    pub inner_line: f64,
    pub outer_line: f64,
    pub border: f64,
    pub edge: f64,
    pub walk: f64,
    /// Có hộ lan ở mép ngoài, có hộ lan ở dải phân cách.
    pub rail: bool,
    pub barrier: bool,
}

impl RouteSide {
    fn values(&self) -> [f64; 6] {
        [
            self.median,
            self.inner_line,
            self.outer_line,
            self.border,
            self.edge,
            self.walk,
        ]
    }

    fn mix(a: Self, b: Self, t: f64) -> Self {
        let (a_values, b_values) = (a.values(), b.values());
        let [median, inner_line, outer_line, border, edge, walk] =
            std::array::from_fn(|i| a_values[i] + (b_values[i] - a_values[i]) * t);
        Self {
            lanes: a.lanes.min(b.lanes),
            median,
            inner_line,
            outer_line,
            border,
            edge,
            walk,
            // Trong nút giao không có hộ lan.
            rail: false,
            barrier: false,
        }
    }
}

/// Chỗ ứng với một lý trình của tuyến.
#[derive(Clone, Copy, Debug)]
pub struct Stretch {
    pub step: Step,
    /// Số thứ tự của bước trong tuyến.
    pub index: usize,
    /// Lý trình trong đoạn.
    pub s: f64,
    pub junction: Option<usize>,
}

impl Network {
    /// Dựng tuyến qua các bước đã cho. `start_lane` là làn lúc vào tuyến.
    pub fn route(&self, steps: &[Step], start_lane: usize) -> Result<Route, (usize, String)> {
        Route::new(self, steps, start_lane)
    }

    /// Dãy đoạn ngắn nhất theo thời gian từ chỗ đang đứng (đang chạy theo `direction`) tới `goal`.
    /// `goal_direction` là 0 khi đến bằng chiều nào cũng được. Không quay đầu, không lùi.
    pub fn shortest(
        &self,
        from: &Place,
        direction: i32,
        goal: &Place,
        goal_direction: i32,
    ) -> Option<Vec<Step>> {
        self.search(from, direction, goal, goal_direction, &[], &[])
    }

    /// Như `shortest`. `only` khác rỗng: đoạn kế tiếp phải là một trong số đó. `banned`: các bước không được đi.
    pub(super) fn search(
        &self,
        from: &Place,
        direction: i32,
        goal: &Place,
        goal_direction: i32,
        only: &[Step],
        banned: &[Step],
    ) -> Option<Vec<Step>> {
        let start = Step {
            segment: from.segment,
            direction,
        };
        // Đang trong nút giao thì đã rời đoạn cũ: đi tiếp theo liên kết đang chạy.
        let forced = from.link.filter(|_| from.junction.is_some()).map(|l| {
            let to = self.links[l].to;
            Step {
                segment: to.segment,
                direction: to.direction(),
            }
        });
        let travelled = |step: Step, s: f64| {
            if step.direction > 0 {
                s
            } else {
                self.segments[step.segment].length() - s
            }
        };
        let seconds = |step: Step, a: f64, b: f64| {
            let seg = &self.segments[step.segment];
            let n = 8;
            (0..n)
                .map(|i| {
                    let t = a + (b - a) * (i as f64 + 0.5) / n as f64;
                    let s = if step.direction > 0 {
                        t
                    } else {
                        seg.length() - t
                    };
                    (b - a) / n as f64 / (seg.speed_kmh(s) / 3.6)
                })
                .sum::<f64>()
        };
        let reaches = |step: Step| {
            step.segment == goal.segment
                && (goal_direction == 0 || goal_direction == step.direction)
                && self.segments[step.segment].lanes(step.direction) > 0
        };
        if forced.is_none()
            && reaches(start)
            && travelled(start, goal.s) >= travelled(start, from.s)
        {
            return Some(vec![start]);
        }
        let mut next: HashMap<Step, Vec<Step>> = HashMap::new();
        for link in &self.links {
            let step = |lane: LaneId| Step {
                segment: lane.segment,
                direction: lane.direction(),
            };
            let list = next.entry(step(link.from)).or_default();
            if !list.contains(&step(link.to)) {
                list.push(step(link.to));
            }
        }
        // Trạng thái là "đã đi hết đoạn này". Riêng đích tính tới đúng chỗ dừng.
        let mut best: HashMap<Step, (f64, Option<Step>)> = HashMap::new();
        let mut queue = BinaryHeap::new();
        let whole = |step: Step| seconds(step, 0.0, self.segments[step.segment].length());
        let first = travelled(start, from.s);
        let left = seconds(start, first, self.segments[start.segment].length());
        best.insert(start, (left, None));
        queue.push(Open(left, start));
        let mut found: Option<(f64, Step, Step)> = None;
        while let Some(Open(cost, step)) = queue.pop() {
            if found.is_some_and(|f| f.0 <= cost) {
                break;
            }
            if best[&step].0 < cost {
                continue;
            }
            for &to in next.get(&step).into_iter().flatten() {
                let first = step == start && best[&step].1.is_none();
                if first && forced.is_some_and(|f| f != to)
                    || first && !only.is_empty() && !only.contains(&to)
                    || banned.contains(&to)
                {
                    continue;
                }
                if reaches(to) {
                    let total = cost + seconds(to, 0.0, travelled(to, goal.s));
                    if found.is_none_or(|f| total < f.0) {
                        found = Some((total, step, to));
                    }
                    if to == start {
                        continue;
                    }
                }
                let total = cost + whole(to);
                if best.get(&to).is_none_or(|b| total < b.0) {
                    best.insert(to, (total, Some(step)));
                    queue.push(Open(total, to));
                }
            }
        }
        let (_, last, to) = found?;
        let mut steps = vec![to, last];
        while let Some(before) = best[&steps[steps.len() - 1]].1 {
            steps.push(before);
        }
        steps.reverse();
        Some(steps)
    }
}

/// Phần tử của hàng đợi, nhỏ nhất ra trước.
struct Open(f64, Step);

impl PartialEq for Open {
    fn eq(&self, o: &Self) -> bool {
        self.cmp(o) == Ordering::Equal
    }
}
impl Eq for Open {}
impl PartialOrd for Open {
    fn partial_cmp(&self, o: &Self) -> Option<Ordering> {
        Some(self.cmp(o))
    }
}
impl Ord for Open {
    fn cmp(&self, o: &Self) -> Ordering {
        o.0.total_cmp(&self.0).then(o.1.cmp(&self.1))
    }
}

impl Route {
    fn new(net: &Network, steps: &[Step], start_lane: usize) -> Result<Self, (usize, String)> {
        let Some(first) = steps.first() else {
            return Err((0, "tuyến không có đoạn nào".into()));
        };
        if net.segments[first.segment].lanes(first.direction) < start_lane.max(1) {
            return Err((0, format!("đoạn đầu không có làn {start_lane}")));
        }
        let mut legs = Vec::new();
        let mut from = 0.0;
        let mut shift_in = 0.0;
        for (i, step) in steps.iter().enumerate() {
            let seg = &net.segments[step.segment];
            let mut leg_to = seg.length();
            let mut shift_out = 0.0;
            let mut junction = None;
            let mut next_from = 0.0;
            let mut next_shift = 0.0;
            if let Some(next) = steps.get(i + 1) {
                let after = &net.segments[next.segment];
                let exit = usize::from(step.direction > 0);
                let entry = usize::from(next.direction < 0);
                let node = [seg.from, seg.to][exit];
                let linked = net.links.iter().any(|l| {
                    l.node == node
                        && (l.from.segment, l.from.direction()) == (step.segment, step.direction)
                        && (l.to.segment, l.to.direction()) == (next.segment, next.direction)
                });
                if !linked {
                    return Err((
                        i + 1,
                        format!(
                            "không có làn nào đi từ đoạn \"{}\" sang \"{}\"",
                            seg.id, after.id
                        ),
                    ));
                }
                let a = seg.from_end(exit, seg.ends[exit].cut);
                let b = after.from_end(entry, after.ends[entry].cut);
                let turned = |direction: i32| {
                    if direction > 0 {
                        0.0
                    } else {
                        std::f64::consts::PI
                    }
                };
                if net.is_junction(node) {
                    leg_to = seg.length() - seg.ends[exit].cut;
                    next_from = after.ends[entry].cut;
                    let mut curve = Curve::joining(
                        seg.curve.point(a),
                        seg.curve.heading(a) + turned(step.direction),
                        after.curve.point(b),
                        after.curve.heading(b) + turned(next.direction),
                    );
                    let y = net.nodes[node].at.y;
                    for p in &mut curve.points {
                        p.y = y;
                    }
                    junction = Some(Leg::Junction {
                        node,
                        curve,
                        step: i,
                    });
                } else {
                    // Tim hai đoạn lệch nhau ở chỗ nhập, tách: đoạn đường chính gánh phần dịch.
                    let end = seg.curve.point(seg.from_end(exit, 0.0));
                    let start = after.curve.point(after.from_end(entry, 0.0));
                    let heading =
                        seg.curve.heading(seg.from_end(exit, 0.0)) + turned(step.direction);
                    let offset = (start - end).dot(right_of(heading));
                    let leaving = net
                        .gores
                        .iter()
                        .any(|g| g.node == node && g.ramp.segment == next.segment);
                    if leaving {
                        shift_out = offset;
                    } else {
                        next_shift = -offset;
                    }
                }
            }
            legs.push(Leg::Segment {
                step: i,
                from,
                to: leg_to,
                shift: [shift_in, shift_out],
            });
            legs.extend(junction);
            from = next_from;
            shift_in = next_shift;
        }
        let mut starts = vec![0.0];
        for leg in &legs {
            let length = match leg {
                Leg::Segment { from, to, .. } => to - from,
                Leg::Junction { curve, .. } => curve.length(),
            };
            starts.push(starts[starts.len() - 1] + length);
        }
        let lanes = plan_lanes(net, steps, start_lane)?;
        let mut route = Self {
            steps: steps.to_vec(),
            legs,
            starts,
            line: Curve::default(),
            lanes,
            drive: Vec::new(),
        };
        let n = (route.starts[route.starts.len() - 1] / STEP + 1e-6).floor() as usize;
        let mut line = Curve {
            step: STEP,
            ..Curve::default()
        };
        for i in 0..=n {
            let (point, heading) = route.pose(net, i as f64 * STEP);
            let heading = match line.headings.last() {
                Some(last) => last + super::curve::wrap(heading - last),
                None => heading,
            };
            line.points.push(point);
            line.headings.push(heading);
        }
        route.line = line;
        route.drive = (0..=n)
            .map(|i| route.drive_offset(net, i as f64 * STEP))
            .collect();
        Ok(route)
    }

    pub fn length(&self) -> f64 {
        self.line.length()
    }

    fn leg(&self, s: f64) -> (usize, f64) {
        let i = self.starts[1..]
            .iter()
            .position(|e| s < *e)
            .unwrap_or(self.legs.len() - 1);
        (i, (s - self.starts[i]).max(0.0))
    }

    /// Lý trình trong đoạn ứng với quãng `t` đã đi theo chiều của bước.
    fn segment_s(&self, net: &Network, step: usize, t: f64) -> f64 {
        let step = self.steps[step];
        if step.direction > 0 {
            t
        } else {
            net.segments[step.segment].length() - t
        }
    }

    fn shift(net: &Network, segment: usize, shift: &[f64; 2], t: f64) -> f64 {
        let length = net.segments[segment].length();
        let reach = SHIFT_LENGTH.min(length * 0.45);
        shift[0] * (1.0 - smooth(t / reach)) + shift[1] * smooth((t - (length - reach)) / reach)
    }

    fn pose(&self, net: &Network, s: f64) -> (Vec3, f64) {
        let (i, t) = self.leg(s);
        match &self.legs[i] {
            Leg::Junction { curve, .. } => (curve.point(t), curve.heading(t)),
            Leg::Segment {
                step, from, shift, ..
            } => {
                let t = from + t;
                let at = self.steps[*step];
                let curve = &net.segments[at.segment].curve;
                let s = self.segment_s(net, *step, t);
                let sign = f64::from(at.direction);
                let offset = |t: f64| Self::shift(net, at.segment, shift, t);
                let bend = (offset(t + 0.5) - offset(t - 0.5)).atan();
                let turned = if at.direction > 0 {
                    0.0
                } else {
                    std::f64::consts::PI
                };
                (
                    curve.at(s, sign * offset(t)),
                    curve.heading(s) + turned + bend,
                )
            }
        }
    }

    pub fn stretch(&self, net: &Network, s: f64) -> Stretch {
        let (i, t) = self.leg(s);
        match &self.legs[i] {
            Leg::Segment { step, from, .. } => Stretch {
                step: self.steps[*step],
                index: *step,
                s: self.segment_s(net, *step, from + t),
                junction: None,
            },
            Leg::Junction { node, step, .. } => {
                let at = self.steps[*step];
                let seg = &net.segments[at.segment];
                let exit = usize::from(at.direction > 0);
                Stretch {
                    step: at,
                    index: *step,
                    s: seg.from_end(exit, seg.ends[exit].cut),
                    junction: Some(*node),
                }
            }
        }
    }

    /// Khu dọc tuyến; hai bước liền nhau cùng khu thì gộp. Nút giao thuộc khu của đoạn đi tới nó.
    pub fn zones(&self, net: &Network) -> Vec<Stage> {
        let mut out: Vec<Stage> = Vec::new();
        for (i, leg) in self.legs.iter().enumerate() {
            let (Leg::Segment { step, .. } | Leg::Junction { step, .. }) = leg;
            let zone = net.segments[self.steps[*step].segment].zone.name();
            let to = self.starts[i + 1];
            match out.last_mut() {
                Some(last) if last.zone == zone => last.to = to,
                _ => out.push(Stage {
                    from: self.starts[i],
                    to,
                    zone,
                }),
            }
        }
        out
    }

    pub fn speed_kmh(&self, net: &Network, s: f64) -> f64 {
        let at = self.stretch(net, s);
        net.segments[at.step.segment].speed_kmh(at.s)
    }

    /// Lý trình trên tuyến của một chỗ trong đoạn; `None` khi tuyến không đi qua đó.
    pub fn station(&self, net: &Network, segment: usize, s: f64) -> Option<f64> {
        self.legs.iter().enumerate().find_map(|(i, leg)| {
            let Leg::Segment { step, from, to, .. } = leg else {
                return None;
            };
            if self.steps[*step].segment != segment {
                return None;
            }
            let t = self.segment_s(net, *step, s);
            (t >= from - 1e-6 && t <= to + 1e-6).then(|| self.starts[i] + t - from)
        })
    }

    /// Mọi lý trình mà tuyến đi qua chỗ `s` của đoạn theo đúng chiều của `step`. Phần của đoạn nằm trong nút thì tính vào mép nút.
    pub fn stations<'a>(
        &'a self,
        net: &'a Network,
        step: Step,
        s: f64,
    ) -> impl Iterator<Item = f64> + 'a {
        self.legs.iter().enumerate().filter_map(move |(i, leg)| {
            let Leg::Segment {
                step: n, from, to, ..
            } = leg
            else {
                return None;
            };
            (self.steps[*n] == step)
                .then(|| self.starts[i] + self.segment_s(net, *n, s).clamp(*from, *to) - from)
        })
    }

    /// Các nút giao trên tuyến: (nút, lý trình vào, lý trình ra).
    pub fn junctions(&self) -> impl Iterator<Item = (usize, f64, f64)> + '_ {
        self.legs
            .iter()
            .enumerate()
            .filter_map(|(i, leg)| match leg {
                Leg::Junction { node, .. } => Some((*node, self.starts[i], self.starts[i + 1])),
                Leg::Segment { .. } => None,
            })
    }

    /// Lý trình bắt đầu bước thứ `step`.
    pub fn step_start(&self, step: usize) -> f64 {
        let leg = self
            .legs
            .iter()
            .position(|l| matches!(l, Leg::Segment { step: i, .. } if *i == step));
        self.starts[leg.unwrap_or(0)]
    }

    /// Giá trị tại `s`; trong nút giao thì đi đều từ giá trị ở mép vào tới mép ra.
    fn across<T>(&self, s: f64, on: impl Fn(usize, f64) -> T, mix: impl Fn(T, T, f64) -> T) -> T {
        let (i, t) = self.leg(s);
        let edge = |leg: usize, at_end: bool| match &self.legs[leg] {
            Leg::Segment { step, from, to, .. } => {
                let t = if at_end { *to } else { *from };
                Some(on(*step, t))
            }
            Leg::Junction { .. } => None,
        };
        match &self.legs[i] {
            Leg::Segment { step, from, .. } => on(*step, from + t),
            Leg::Junction { curve, .. } => match (edge(i - 1, true), edge(i + 1, false)) {
                (Some(a), Some(b)) => mix(a, b, t / curve.length()),
                _ => unreachable!("nút giao luôn nằm giữa hai đoạn"),
            },
        }
    }

    /// Tim làn `lane` (dương là cùng chiều tuyến) tính từ đường gốc. Số làn lớn hơn số làn đang có thì lấy làn ngoài cùng.
    pub fn lane_x(&self, net: &Network, s: f64, lane: i32) -> f64 {
        self.across(
            s,
            |step, t| {
                let at = self.steps[step];
                let seg = &net.segments[at.segment];
                let way = lane.signum() * at.direction;
                let n = seg.lanes(way) as i32;
                let along = self.segment_s(net, step, t);
                let x = if n == 0 {
                    // Đường một chiều: phía bên kia không có làn, lấy mép.
                    f64::from(way) * seg.side_at(along, side_of(way)).edge
                } else {
                    seg.lane_center(along, way * lane.abs().min(n))
                };
                f64::from(at.direction) * x - self.step_shift(net, step, t)
            },
            |a, b, t| a + (b - a) * t,
        )
    }

    fn step_shift(&self, net: &Network, step: usize, t: f64) -> f64 {
        self.legs
            .iter()
            .find_map(|leg| match leg {
                Leg::Segment { step: i, shift, .. } if *i == step => {
                    Some(Self::shift(net, self.steps[step].segment, shift, t))
                }
                _ => None,
            })
            .unwrap_or(0.0)
    }

    /// Mặt cắt: bên phải (cùng chiều tuyến) rồi bên trái.
    pub fn sides(&self, net: &Network, s: f64) -> [RouteSide; 2] {
        [1, -1].map(|way| {
            self.across(
                s,
                |step, t| {
                    let at = self.steps[step];
                    let seg = &net.segments[at.segment];
                    let along = self.segment_s(net, step, t);
                    let side = side_of(way * at.direction);
                    let v = seg.side_at(along, side);
                    // Lệch của đường gốc làm một bên hẹp lại, bên kia rộng ra.
                    let shift = f64::from(way) * self.step_shift(net, step, t);
                    // Chỗ nhập, tách: hộ lan ngoài là của đường dẫn, còn đường dẫn thì hở bên trái.
                    let edge = net.paved_edge(at.segment, side, along);
                    let open = side == LEFT
                        && [0, 1].iter().any(|end| {
                            seg.ends[*end].skew.is_some_and(|k| {
                                if *end == 0 {
                                    along < k.left
                                } else {
                                    along > k.left
                                }
                            })
                        });
                    RouteSide {
                        lanes: v.lanes,
                        median: v.median - shift,
                        inner_line: v.inner_line() - shift,
                        outer_line: v.outer_line() - shift,
                        border: v.border + edge - v.edge - shift,
                        edge: edge - shift,
                        walk: v.walk.max(edge) - shift,
                        rail: seg.sides[side].own.border == Border::Guardrail && !open,
                        barrier: seg.median == Some(MedianKind::Barrier),
                    }
                },
                RouteSide::mix,
            )
        })
    }

    /// Lệch ngang của đường xe nên chạy.
    fn drive_offset(&self, net: &Network, s: f64) -> f64 {
        let (i, t) = self.leg(s);
        match &self.legs[i] {
            Leg::Segment { step, from, .. } => {
                let t = from + t;
                let at = self.steps[*step];
                let (enter, leave) = self.lanes[*step];
                let x = |lane: usize| self.lane_x(net, s, lane as i32);
                if enter == leave {
                    return x(enter);
                }
                let (a, b) = lane_change(net, at, enter, leave);
                x(enter) + (x(leave) - x(enter)) * smooth((t - a) / (b - a))
            }
            Leg::Junction { step, curve, node } => {
                let (from, to) = (self.steps[*step], self.steps[*step + 1]);
                let link = net.links.iter().find(|l| {
                    l.node == *node
                        && l.from == lane_id(from, self.lanes[*step].1)
                        && l.to == lane_id(to, self.lanes[*step + 1].0)
                });
                let point = curve.point(t);
                match link.and_then(|l| l.curve.as_ref()) {
                    Some(c) => -c.project(point, 0.0, c.length()).1,
                    None => 0.0,
                }
            }
        }
    }
}

fn lane_id(step: Step, lane: usize) -> LaneId {
    LaneId {
        segment: step.segment,
        lane: step.direction * lane as i32,
    }
}

/// Quãng đường (theo chiều đi trong đoạn) dành để đổi từ làn `a` sang làn `b`.
fn lane_change(net: &Network, step: Step, a: usize, b: usize) -> (f64, f64) {
    let seg = &net.segments[step.segment];
    let length = seg.length();
    let mut from = 0.0_f64;
    let mut to = length;
    for lane in [a, b] {
        let (mut lo, mut hi) = seg.lane_range(step.direction * lane as i32);
        if step.direction < 0 {
            (lo, hi) = (length - hi, length - lo);
        }
        from = from.max(lo);
        to = to.min(hi);
    }
    if let Some(stop) = seg.ends[usize::from(step.direction > 0)].stop {
        to = to.min(length - stop - SOLID_BEFORE_STOP);
    }
    let room = (to - from).max(10.0);
    let middle = from + room / 2.0;
    let s = if step.direction > 0 {
        middle
    } else {
        length - middle
    };
    let want = seg.speed_kmh(s) / 3.6 * LANE_CHANGE_SECONDS * a.abs_diff(b) as f64;
    let half = want.max(25.0).min(room * 0.9) / 2.0;
    (middle - half, middle + half)
}

/// Chọn làn vào, làn ra ở mỗi bước sao cho đi được hết tuyến và ít đổi làn nhất.
fn plan_lanes(
    net: &Network,
    steps: &[Step],
    start_lane: usize,
) -> Result<Vec<(usize, usize)>, (usize, String)> {
    // costs[i][làn vào] = (số lần đổi làn, làn vào của bước trước, làn ra của bước trước)
    type Entry = Option<(usize, usize, usize)>;
    let mut costs: Vec<Vec<Entry>> = vec![vec![None; start_lane + 1]];
    costs[0][start_lane] = Some((0, 0, 0));
    for i in 1..steps.len() {
        let (a, b) = (steps[i - 1], steps[i]);
        let mut row: Vec<Entry> = vec![None; net.segments[b.segment].lanes(b.direction) + 1];
        for link in net.links.iter().filter(|l| {
            (l.from.segment, l.from.direction()) == (a.segment, a.direction)
                && (l.to.segment, l.to.direction()) == (b.segment, b.direction)
        }) {
            let (out, enter) = (
                link.from.lane.unsigned_abs() as usize,
                link.to.lane.unsigned_abs() as usize,
            );
            for (lane, cost) in costs[i - 1].iter().enumerate() {
                let Some((cost, ..)) = cost else { continue };
                let total = cost + lane.abs_diff(out);
                if row[enter].is_none_or(|r| total < r.0) {
                    row[enter] = Some((total, lane, out));
                }
            }
        }
        if row.iter().all(Option::is_none) {
            return Err((i, "không có làn nào đi được từ đoạn trước sang".into()));
        }
        costs.push(row);
    }
    let last = steps.len() - 1;
    let mut lane = (0..costs[last].len())
        .filter(|&l| costs[last][l].is_some())
        .min_by_key(|&l| costs[last][l].map(|c| c.0))
        .unwrap_or(start_lane);
    let mut out = vec![(lane, lane); steps.len()];
    for i in (1..steps.len()).rev() {
        out[i].0 = lane;
        if let Some((_, before, leave)) = costs[i][lane] {
            out[i - 1].1 = leave;
            lane = before;
        }
    }
    out[0].0 = lane;
    Ok(out)
}

/// Mọi thứ của tuyến theo từng mét, để phần vẽ tra cứu nhanh.
#[derive(Clone, Debug, Default)]
pub struct RouteTable {
    /// Giới hạn tốc độ, km/h.
    pub speeds: Vec<f64>,
    /// Mỗi mét mười số: phải rồi trái, mỗi bên `median, inner_line, outer_line, border, edge`.
    pub sides: Vec<f64>,
    /// Hai số mỗi mét: mép vỉa hè phải, trái.
    pub walks: Vec<f64>,
    /// 1 hộ lan phải, 2 hộ lan trái, 4 dải phân cách có hộ lan.
    pub rails: Vec<u8>,
    /// (số làn, tim làn); dương là cùng chiều tuyến.
    pub lanes: Vec<(i32, Vec<f64>)>,
    /// Lý trình bắt đầu mỗi bước.
    pub starts: Vec<f64>,
}

impl Route {
    pub fn table(&self, net: &Network) -> RouteTable {
        let n = self.line.points.len();
        let mut out = RouteTable::default();
        for i in 0..n {
            let s = i as f64;
            let [right, left] = self.sides(net, s);
            for v in [right, left] {
                out.sides
                    .extend([v.median, v.inner_line, v.outer_line, v.border, v.edge]);
                out.walks.push(v.walk);
            }
            out.rails
                .push(u8::from(right.rail) + 2 * u8::from(left.rail) + 4 * u8::from(right.barrier));
            out.speeds.push(self.speed_kmh(net, s));
            while out.starts.len() <= self.stretch(net, s).index {
                out.starts.push(s);
            }
        }
        let most = self.steps.iter().map(|s| {
            let seg = &net.segments[s.segment];
            seg.lanes(1).max(seg.lanes(-1)) as i32
        });
        for lane in 1..=most.max().unwrap_or(1) {
            for lane in [lane, -lane] {
                let line = (0..n).map(|i| self.lane_x(net, i as f64, lane));
                out.lanes.push((lane, line.collect()));
            }
        }
        out
    }
}

/// Tuyến ghi trong file, mọi chỗ đã đổi ra lý trình dọc tuyến.
#[derive(Clone, Debug, Serialize)]
pub struct RouteInfo {
    pub id: String,
    pub name: String,
    pub destination: String,
    /// Tên điểm đầu; file không ghi thì là tên đường ở đó.
    pub start_name: String,
    pub difficulty: Option<Difficulty>,
    /// Dữ liệu đáng tin tới đâu, viết cho người chơi đọc. Rỗng là không ghi.
    pub status: String,
    pub grip: f64,
    pub start: f64,
    pub start_lane: usize,
    pub finish: f64,
    pub limits: [f64; 2],
    pub length: f64,
    pub first_km: i32,
    pub gantries: Vec<Sign>,
    pub boards: Vec<Sign>,
    pub traffic: Vec<TrafficCar>,
    /// Tuyến mà xe giao thông chạy dọc theo; không có là chính tuyến này.
    pub traffic_route: Option<String>,
    /// Chỗ xe đứng lúc đầu khi tuyến bắt đầu trong ô đỗ; không có thì xe đứng giữa làn ở `start`.
    pub start_pose: Option<Pose>,
    /// Khu hai bên đường dọc tuyến, nối nhau từ 0 tới hết tuyến.
    pub zones: Vec<Stage>,
    pub internal: bool,
    pub about: Option<data::About>,
    #[serde(skip)]
    pub steps: Vec<Step>,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
pub struct Pose {
    pub at: [f64; 3],
    /// Rad, 0 là -Z, dương là quay phải.
    pub heading: f64,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Stage {
    pub from: f64,
    pub to: f64,
    pub zone: &'static str,
}

#[derive(Clone, Debug, Serialize)]
pub struct Sign {
    pub at: f64,
    pub text: String,
    pub arrow: bool,
}

/// Chỗ trên tuyến ngang ô đỗ, và tư thế xe trong ô: đầu xe quay ra lối đi.
fn stall_start(net: &Network, id: &str, index: usize) -> Option<(At, Pose)> {
    let parking = net.parkings.iter().find(|p| p.id == id)?;
    let (at, heading) = *net.stalls(parking).get(index)?;
    let s = parking.s[0] + (index as f64 + 0.5) * parking.stall[0];
    let pose = Pose {
        at: [at.x, at.y, at.z],
        heading,
    };
    Some((At::On(net.segments[parking.segment].id.clone(), s), pose))
}

impl RouteInfo {
    pub fn to_json(&self) -> String {
        serde_json::to_string(self).expect("tuyến chỉ có số và chữ")
    }

    /// Lỗi kèm khóa con trong file.
    pub(super) fn new(net: &Network, data: &data::Route) -> Result<Self, (String, String)> {
        let mut steps = Vec::new();
        for (i, name) in data.segments.iter().enumerate() {
            let (id, direction) = match name.strip_prefix('-') {
                Some(id) => (id, -1),
                None => (name.as_str(), 1),
            };
            let segment = net
                .segment_index(id)
                .ok_or_else(|| (format!("segments/{i}"), format!("không có đoạn \"{id}\"")))?;
            steps.push(Step { segment, direction });
        }
        let route = Route::new(net, &steps, data.start_lane)
            .map_err(|(i, reason)| (format!("segments/{i}"), reason))?;
        let place = |at: &At, key: String| match at {
            At::Along(s) if (0.0..=route.length()).contains(s) => Ok(*s),
            At::Along(s) => Err((
                key,
                format!("lý trình {s} nằm ngoài tuyến dài {:.0} m", route.length()),
            )),
            At::On(id, s) => net
                .segment_index(id)
                .and_then(|segment| route.station(net, segment, *s))
                .ok_or_else(|| {
                    (
                        key,
                        format!("tuyến không đi qua đoạn \"{id}\" ở lý trình {s}"),
                    )
                }),
        };
        let (start, start_pose) = match (&data.start, &data.start_stall) {
            (Some(at), None) => (place(at, "start".into())?, None),
            (None, Some((id, index))) => {
                let (at, pose) = stall_start(net, id, *index).ok_or_else(|| {
                    (
                        "start_stall".to_string(),
                        format!("không có ô {index} trong bãi đỗ \"{id}\""),
                    )
                })?;
                (place(&at, "start_stall".into())?, Some(pose))
            }
            _ => {
                return Err((
                    "start".into(),
                    "cần đúng một trong hai khóa start và start_stall".into(),
                ));
            }
        };
        let finish = place(&data.finish, "finish".into())?;
        let limits = match &data.limits {
            Some((a, b)) => [place(a, "limits".into())?, place(b, "limits".into())?],
            None => [2.0, route.length() - 2.0],
        };
        if !(0.0 < limits[0]
            && limits[0] < start
            && start < finish
            && finish < limits[1]
            && limits[1] < route.length())
        {
            return Err((
                "limits".into(),
                format!(
                    "cần 0 < {:.0} (limits đầu) < {start:.0} (start) < {finish:.0} (finish) < {:.0} (limits cuối) < {:.0}",
                    limits[0],
                    limits[1],
                    route.length()
                ),
            ));
        }
        if data.about.as_ref().is_some_and(|a| a.minutes <= 0.0) {
            return Err(("about".into(), "thời gian ước tính phải dương".into()));
        }
        let signs = |key: &str, list: Vec<(&At, &String, bool)>| {
            list.into_iter()
                .enumerate()
                .map(|(i, (at, text, arrow))| {
                    Ok(Sign {
                        at: place(at, format!("{key}/{i}"))?,
                        text: text.clone(),
                        arrow,
                    })
                })
                .collect::<Result<Vec<_>, (String, String)>>()
        };
        Ok(Self {
            id: data.id.clone(),
            name: data.name.clone(),
            destination: data.destination.clone(),
            start_name: if data.start_name.is_empty() {
                net.segments[route.stretch(net, start).step.segment]
                    .name
                    .clone()
            } else {
                data.start_name.clone()
            },
            difficulty: data.difficulty,
            status: data.status.clone(),
            grip: net.grip,
            start,
            start_lane: data.start_lane,
            finish,
            limits,
            length: route.length(),
            first_km: data.first_km,
            gantries: signs(
                "gantries",
                data.gantries
                    .iter()
                    .map(|g| (&g.at, &g.text, g.arrow))
                    .collect(),
            )?,
            boards: signs(
                "boards",
                data.boards
                    .iter()
                    .map(|b| (&b.at, &b.text, false))
                    .collect(),
            )?,
            traffic: data.traffic.clone(),
            traffic_route: data.traffic_route.clone(),
            start_pose,
            zones: route.zones(net),
            internal: data.internal,
            about: data.about.clone(),
            steps,
        })
    }
}
