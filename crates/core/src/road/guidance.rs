//! Chỉ đường: từ một tuyến sinh ra các chỉ dẫn, theo dõi xe trên tuyến, và tìm đường lại khi xe đi khác.
//!
//! Cách dùng: `Guide::new` cho tuyến đang đi, gọi `track` đều đặn với vị trí và hướng xe. `Status::OffRoute` thì gọi `reroute` (chạy
//! được ở luồng khác) rồi thay `Guide`. Chỉ đi theo liên kết làn có thật nên không bao giờ chỉ quay đầu giữa đường, ngược chiều hay lùi.

use super::curve::{flat_distance, wrap};
use super::data::Class;
use super::lanes::{LaneId, SOLID_BEFORE_STOP, Turn};
use super::network::{Network, NodeKind};
use super::place::Place;
use super::route::{Route, RouteInfo, Step};
use crate::vehicle::Vec3;
use std::f64::consts::PI;

/// Đi quá chừng này trên đường không thuộc tuyến thì mới coi là lệch, để chệch làn ở mũi tách hay góc nút giao không bị tính, m.
const OFF_DISTANCE: f64 = 12.0;
/// Ngoài mặt đường (bãi đỗ, lề cỏ) mà còn cách tuyến chừng này thì vẫn coi là đang theo tuyến, m.
const BESIDE: f64 = 30.0;
/// Nhập vào đường chính sớm hơn nút một đoạn ngắn hơn mức này thì vẫn là đúng tuyến, m.
const EARLY_MERGE: f64 = 80.0;
/// Đi tiếp ở nút giao cách lý trình đang biết không quá chừng này, m.
const NEAR: f64 = 120.0;
/// Cách đầu cụt của mạng chừng này là hết đường, m.
const EDGE: f64 = 2.0;
/// Đường khác tới đích chỉ đáng giới thiệu khi không lâu hơn chừng này lần.
const WORTH: f64 = 1.8;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MoveKind {
    Straight,
    Left,
    Right,
    UTurn,
    /// Từ phố vào đường dẫn; `turn` cho biết rẽ bên nào.
    Ramp,
    /// Nhập vào cao tốc.
    Merge,
    /// Ra khỏi cao tốc.
    Exit,
    Arrive,
}

impl MoveKind {
    pub fn name(self) -> &'static str {
        match self {
            Self::Straight => "straight",
            Self::Left => "left",
            Self::Right => "right",
            Self::UTurn => "u_turn",
            Self::Ramp => "ramp",
            Self::Merge => "merge",
            Self::Exit => "exit",
            Self::Arrive => "arrive",
        }
    }
}

/// Một chỉ dẫn.
#[derive(Clone, Debug)]
pub struct Move {
    pub kind: MoveKind,
    pub turn: Turn,
    /// Lý trình bắt đầu (mép nút giao, chỗ nhập, chỗ tách, đích) và lý trình làm xong.
    pub at: f64,
    pub done: f64,
    /// Tên đường sẽ đi vào; ở đích thì rỗng.
    pub name: String,
    /// Số làn cùng chiều ngay trước nút và những làn đi được hướng này, 1 là làn trong cùng. Không cần chọn làn thì `lanes` là 0.
    pub lanes: usize,
    pub good: Vec<usize>,
}

/// Đích của chuyến, không đổi khi tìm đường lại.
#[derive(Clone, Copy, Debug)]
pub struct Goal {
    pub segment: usize,
    pub s: f64,
    pub direction: i32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Status {
    OnRoute,
    /// Đang ở trên đường khác, hoặc quay đầu xe ngược chiều tuyến.
    OffRoute,
    /// Ngoài mọi mặt đường và xa tuyến.
    OffRoad,
    Arrived,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NoRoute {
    /// Xe không đứng trên đường nào.
    OffRoad,
    /// Từ đây đi đúng luật thì không tới được đích.
    NoWay,
}

#[derive(Clone, Debug)]
pub struct Guide {
    pub route: Route,
    pub goal: Goal,
    pub finish: f64,
    pub moves: Vec<Move>,
    pub status: Status,
    /// Lý trình của xe lần cuối còn trên tuyến.
    pub station: f64,
    /// Xe đang ở đầu cụt của mạng, sắp hết mặt đường.
    pub at_edge: bool,
    /// Giây từ đầu tuyến tới từng mét, chạy đúng giới hạn tốc độ.
    seconds: Vec<f64>,
    /// Chỗ bắt đầu đi lệch.
    left_at: Option<Vec3>,
}

impl Guide {
    /// `station` là chỗ xe đang ở trên tuyến. `None` khi tuyến không đi qua đích.
    pub fn new(net: &Network, route: Route, goal: Goal, station: f64) -> Option<Self> {
        let finish = last_station(net, &route, goal)?;
        let mut seconds = vec![0.0];
        for i in 1..route.line.points.len() {
            let v = route.speed_kmh(net, i as f64 - 0.5) / 3.6;
            seconds.push(seconds[i - 1] + 1.0 / v);
        }
        Some(Self {
            moves: moves(net, &route, finish),
            route,
            goal,
            finish,
            status: Status::OnRoute,
            station,
            at_edge: false,
            seconds,
            left_at: None,
        })
    }

    /// Chỉ dẫn kế tiếp; trong nút giao thì vẫn là chỉ dẫn của nút đó.
    pub fn next(&self) -> &Move {
        let after = self.moves.iter().find(|m| m.done > self.station);
        after.unwrap_or(&self.moves[self.moves.len() - 1])
    }

    pub fn meters_left(&self) -> f64 {
        (self.finish - self.station).max(0.0)
    }

    pub fn seconds_left(&self) -> f64 {
        (self.seconds_at(self.finish) - self.seconds_at(self.station)).max(0.0)
    }

    pub fn seconds_at(&self, s: f64) -> f64 {
        let s = s.clamp(0.0, (self.seconds.len() - 1) as f64);
        let i = (s as usize).min(self.seconds.len().saturating_sub(2));
        let next = self.seconds.get(i + 1).unwrap_or(&self.seconds[i]);
        self.seconds[i] + (next - self.seconds[i]) * (s - i as f64)
    }

    /// Cập nhật theo chỗ xe đang ở. `heading` rad, 0 là -Z, dương là quay phải.
    pub fn track(&mut self, net: &Network, p: Vec3, heading: f64) -> Status {
        let place = net.locate(p, Some(heading));
        self.at_edge = place.is_some_and(|at| near_edge(net, &at));
        let found = match &place {
            Some(at) => self.station_of(net, at, p, heading),
            None => {
                let end = self.route.length();
                let from = (self.station - NEAR).clamp(0.0, end);
                let to = (self.station + NEAR).clamp(from, end);
                let (s, x) = self.route.line.project(p, from, to);
                let near = self.route.line.at(s, x);
                (x.abs() < BESIDE && flat_distance(near, p) < BESIDE).then_some(s)
            }
        };
        if let Some(s) = found {
            self.station = s;
            self.left_at = None;
            self.status = if s >= self.finish {
                Status::Arrived
            } else {
                Status::OnRoute
            };
        } else if place.is_none() {
            self.status = Status::OffRoad;
        } else {
            let from = *self.left_at.get_or_insert(p);
            // Vừa từ ngoài đồng leo lên đường khác thì lệch ngay, không cần chờ.
            if self.status == Status::OffRoad || flat_distance(from, p) > OFF_DISTANCE {
                self.status = Status::OffRoute;
            }
        }
        self.status
    }

    /// Lý trình trên tuyến của một chỗ, `None` khi chỗ đó không thuộc tuyến.
    fn station_of(&self, net: &Network, at: &Place, p: Vec3, heading: f64) -> Option<f64> {
        if let Some(node) = at.junction {
            // Chưa ra khỏi nút thì chưa biết chắc rẽ hướng nào; cứ coi là còn trên tuyến.
            let near = |leg: &(usize, f64, f64)| (leg.1 - self.station).abs();
            let legs = self.route.junctions();
            let (_, from, to) = legs
                .filter(|l| l.0 == node && near(l) < NEAR)
                .min_by(|a, b| near(a).total_cmp(&near(b)))?;
            return Some(self.route.line.project(p, from, to).0);
        }
        let direction = direction_of(net, at, heading);
        let step = Step {
            segment: at.segment,
            direction,
        };
        let best = self.route.stations(net, step, at.s).min_by(|a, b| {
            (a - self.station)
                .abs()
                .total_cmp(&(b - self.station).abs())
        });
        if best.is_some() {
            return best;
        }
        // Đã sang làn của đường chính trước khi tới nút nhập.
        let left = left_in(net, step, at.s);
        let mut joins = self.route.steps.iter().enumerate().skip(1);
        joins.find_map(|(i, next)| {
            let start = self.route.step_start(i);
            let close = left < EARLY_MERGE && (start - self.station).abs() < EARLY_MERGE + NEAR;
            (close && merges(net, self.route.steps[i - 1], step, *next)).then_some(start - left)
        })
    }
}

/// `other` và `step` cùng chạy vào `next` ở một chỗ nhập.
fn merges(net: &Network, step: Step, other: Step, next: Step) -> bool {
    let into = |a: Step| {
        net.links
            .iter()
            .find(|l| step_of(l.from) == a && step_of(l.to) == next && !net.is_junction(l.node))
    };
    into(step).is_some() && into(other).is_some()
}

fn step_of(lane: LaneId) -> Step {
    Step {
        segment: lane.segment,
        direction: lane.direction(),
    }
}

/// Chiều xe đang chạy trong đoạn, theo hướng đầu xe.
fn direction_of(net: &Network, at: &Place, heading: f64) -> i32 {
    let along = wrap(net.segments[at.segment].curve.heading(at.s) - heading).abs();
    if along < PI / 2.0 { 1 } else { -1 }
}

/// Quãng còn lại tới cuối đoạn theo chiều đi.
fn left_in(net: &Network, step: Step, s: f64) -> f64 {
    if step.direction > 0 {
        net.segments[step.segment].length() - s
    } else {
        s
    }
}

fn near_edge(net: &Network, at: &Place) -> bool {
    let seg = &net.segments[at.segment];
    let end = |node: usize, d: f64| matches!(net.nodes[node].kind, NodeKind::End) && d < EDGE;
    at.junction.is_none() && (end(seg.from, at.s) || end(seg.to, seg.length() - at.s))
}

/// Đích nằm ở bước cuối; tuyến qua đoạn đó nhiều lần thì lấy lần sau cùng.
fn last_station(net: &Network, route: &Route, goal: Goal) -> Option<f64> {
    [1, -1]
        .into_iter()
        .flat_map(|direction| {
            let step = Step {
                segment: goal.segment,
                direction,
            };
            route.stations(net, step, goal.s).collect::<Vec<_>>()
        })
        .max_by(f64::total_cmp)
}

fn moves(net: &Network, route: &Route, finish: f64) -> Vec<Move> {
    let mut out = Vec::new();
    for (i, pair) in route.steps.windows(2).enumerate() {
        let (a, b) = (pair[0], pair[1]);
        let links: Vec<_> = net
            .links
            .iter()
            .filter(|l| step_of(l.from) == a && step_of(l.to) == b)
            .collect();
        let Some(turn) = links.first().map(|l| l.turn) else {
            continue;
        };
        let (before, after) = (&net.segments[a.segment], &net.segments[b.segment]);
        let kind = match turn {
            Turn::Through => continue,
            Turn::Merge => MoveKind::Merge,
            Turn::Diverge => MoveKind::Exit,
            _ if after.class == Class::Ramp && before.class != Class::Ramp => MoveKind::Ramp,
            Turn::Straight => MoveKind::Straight,
            Turn::Left => MoveKind::Left,
            Turn::Right => MoveKind::Right,
            Turn::UTurn => MoveKind::UTurn,
        };
        let done = route.step_start(i + 1);
        let at = route
            .junctions()
            .find(|l| (l.2 - done).abs() < 1e-6)
            .map_or(done, |l| l.1);
        if at >= finish {
            break;
        }
        let mut good: Vec<usize> = links
            .iter()
            .map(|l| l.from.lane.unsigned_abs() as usize)
            .collect();
        good.sort_unstable();
        good.dedup();
        let lanes = before.lanes(a.direction);
        let choose = good.len() < lanes;
        out.push(Move {
            kind,
            turn,
            at,
            done,
            name: after.name.clone(),
            lanes: if choose { lanes } else { 0 },
            good: if choose { good } else { Vec::new() },
        });
    }
    out.push(Move {
        kind: MoveKind::Arrive,
        turn: Turn::Straight,
        at: finish,
        done: f64::INFINITY,
        name: String::new(),
        lanes: 0,
        good: Vec::new(),
    });
    out
}

/// Đường từ chỗ xe đang ở, theo hướng đang chạy, tới đích.
pub fn reroute(net: &Network, p: Vec3, heading: f64, goal: Goal) -> Result<Guide, NoRoute> {
    let at = net.locate(p, Some(heading)).ok_or(NoRoute::OffRoad)?;
    let direction = match at.link {
        Some(link) => net.links[link].from.direction(),
        None => direction_of(net, &at, heading),
    };
    // Đang chạy ngược chiều trên đường một chiều: mọi lối đi tiếp đều sai luật.
    if net.segments[at.segment].lanes(direction) == 0 {
        return Err(NoRoute::NoWay);
    }
    let start = Step {
        segment: at.segment,
        direction,
    };
    let lane = at.lane.filter(|l| l.direction() == direction);
    // Đã qua chỗ được đổi làn thì chỉ đi được theo hướng của làn đang đứng.
    let bound: Vec<Step> = lane
        .filter(|_| at.junction.is_none() && past_lane_changes(net, start, at.s))
        .map(|l| net.next_lanes(l).map(|link| step_of(link.to)).collect())
        .unwrap_or_default();
    let search = |only: &[Step]| {
        net.search(
            &at,
            direction,
            &place_of(net, goal),
            goal.direction,
            only,
            &[],
        )
        .or_else(|| {
            // Không có dải phân cách thì tới đích bằng chiều bên kia cũng được.
            let open = net.segments[goal.segment].median.is_none();
            open.then(|| net.search(&at, direction, &place_of(net, goal), 0, only, &[]))?
        })
    };
    let steps = Some(&bound)
        .filter(|b| !b.is_empty())
        .and_then(|b| search(b))
        .or_else(|| search(&[]))
        .ok_or(NoRoute::NoWay)?;
    let lane = lane.map_or(1, |l| l.lane.unsigned_abs() as usize);
    let route = net.route(&steps, lane).map_err(|_| NoRoute::NoWay)?;
    let mut guide = Guide::new(net, route, goal, 0.0).ok_or(NoRoute::NoWay)?;
    guide.station = match at.junction {
        Some(_) => {
            let (_, from, to) = guide.route.junctions().next().ok_or(NoRoute::NoWay)?;
            guide.route.line.project(p, from, to).0
        }
        None => guide
            .route
            .stations(net, start, at.s)
            .next()
            .ok_or(NoRoute::NoWay)?,
    };
    Ok(guide)
}

fn past_lane_changes(net: &Network, step: Step, s: f64) -> bool {
    let end = &net.segments[step.segment].ends[usize::from(step.direction > 0)];
    left_in(net, step, s) < end.stop.unwrap_or(0.0) + SOLID_BEFORE_STOP
}

fn place_of(net: &Network, goal: Goal) -> Place {
    Place {
        segment: goal.segment,
        junction: None,
        link: None,
        s: goal.s,
        x: 0.0,
        lane: None,
        speed_kmh: net.segments[goal.segment].speed_kmh(goal.s),
    }
}

/// Đích của một tuyến trong file.
pub fn goal_of(net: &Network, info: &RouteInfo) -> Option<Goal> {
    let route = net.route(&info.steps, info.start_lane).ok()?;
    let at = route.stretch(net, info.finish);
    Some(Goal {
        segment: at.step.segment,
        s: at.s,
        direction: at.step.direction,
    })
}

/// Một cách đi từ điểm đầu tới đích của một tuyến.
#[derive(Clone, Debug)]
pub struct Choice {
    pub guide: Guide,
    /// Tên con đường dài nhất mà tuyến trong file không đi qua; rỗng ở chính tuyến đó.
    pub via: String,
}

/// Tuyến trong file, rồi tối đa `more` cách khác, nhanh trước. Mỗi cách khác bỏ ít nhất một đoạn của tuyến.
pub fn choices(net: &Network, info: &RouteInfo, more: usize) -> Vec<Choice> {
    let Some(goal) = goal_of(net, info) else {
        return Vec::new();
    };
    let guide = |steps: &[Step]| {
        let route = net.route(steps, info.start_lane).ok()?;
        Guide::new(net, route, goal, info.start)
    };
    let Some(first) = guide(&info.steps) else {
        return Vec::new();
    };
    let at = first.route.stretch(net, info.start);
    let from = place_of(
        net,
        Goal {
            segment: at.step.segment,
            s: at.s,
            direction: at.step.direction,
        },
    );
    let mut others: Vec<Guide> = Vec::new();
    for banned in info.steps.iter().skip(1) {
        let found = net.search(
            &from,
            at.step.direction,
            &place_of(net, goal),
            goal.direction,
            &[],
            &[*banned],
        );
        let Some(steps) = found else { continue };
        if steps == info.steps || others.iter().any(|o| o.route.steps == steps) {
            continue;
        }
        others.extend(guide(&steps).filter(|g| g.seconds_left() < first.seconds_left() * WORTH));
    }
    others.sort_by(|a, b| a.seconds_left().total_cmp(&b.seconds_left()));
    others.truncate(more);
    let via = |guide: &Guide| {
        let own = guide.route.steps.iter().filter(|s| !info.steps.contains(s));
        let segments = own.map(|s| &net.segments[s.segment]);
        segments
            .max_by(|a, b| a.length().total_cmp(&b.length()))
            .map_or(String::new(), |s| s.name.clone())
    };
    let named = others.into_iter().map(|guide| Choice {
        via: via(&guide),
        guide,
    });
    let own = Choice {
        via: String::new(),
        guide: first,
    };
    std::iter::once(own).chain(named).collect()
}
