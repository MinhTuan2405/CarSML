//! Mạng đường nhìn từ xe do máy lái: mỗi làn và mỗi đường rẽ qua nút giao là một `Path` đi một chiều, có chiều dài thật của chính nó.
//! Tính một lần lúc mở mạng: tốc độ nên chạy ở từng mét, chỗ được đổi làn, đường tới từng đầu cụt, hai đường rẽ nào chạm nhau.

use super::body::Body;
use super::spec::{Spec, VehicleKind};
use crate::road::curve::{Curve, direction, flat_distance, heading_of, right_of, wrap};
use crate::road::data::{Border, Class};
use crate::road::{LEFT, LaneId, Network, NodeKind, RIGHT, Segment, Turn};
use crate::signals::{Light, Plan};
use crate::vehicle::Vec3;
use serde::{Deserialize, Serialize};

pub type PathId = usize;

/// Gia tốc ngang chấp nhận khi vào cua, m/s² [ước].
const SIDE: f64 = 2.0;
/// Chậm dần trước chỗ phải chạy chậm hơn, m/s² [ước].
pub(super) const EASE: f64 = 1.2;
/// Chỗ được đổi làn ngắn hơn mức này (m) thì coi như không đổi được.
const SHORTEST_ZONE: f64 = 40.0;
/// Giá của một lần đổi làn, giây; đoạn càng ngắn càng đắt.
const CHANGE_COST: f64 = 5.0;
/// Quãng trước và sau đường rẽ được xét chạm nhau, m: thân xe dài còn thò lại đó.
const AROUND: f64 = 15.0;
/// Khoảng hở tối thiểu giữa hai thân xe cùng ở trong nút giao, m.
const CLEAR: f64 = 0.25;
/// Chỗ dừng lùi sau vạch nhiều nhất chừng này mét để nhường chỗ cho xe dài đang rẽ.
const MOST_BACK: f64 = 6.0;
/// Thân xe máy cách mặt bó vỉa hay mép nhựa ít nhất chừng này, m.
const KERB: f64 = 0.15;
/// Như trên, với hộ lan: cột và tôn sóng nhô ra ngang tay lái nên người ta đi xa hơn.
const RAIL: f64 = 0.35;
/// Phần bên trái làn trong cùng mà xe máy được dùng, tính từ tim làn: bằng nửa bề ngang xe buýt, nên chỗ đã đủ cho xe buýt thì đủ cho nó.
const LEFT_HALF: f64 = 1.27;
/// Thân xe máy tính cả khe hở, khi xét chạm nhau trong nút giao: nửa chiều dài, m.
const BIKE_HALF: f64 = 1.1;
/// Đã sắp vào nút thì thân xe máy nằm trong làn mình, cách vạch chừng này, m: hai làn cạnh nhau vào nút không vướng nhau.
pub const INSIDE: f64 = -0.15;
/// Đi song song với làn bên qua nút thì được cưỡi vạch: thân xe lấn sang chừng này, m, đủ để đi giữa hai hàng ô tô.
pub const ASTRIDE: f64 = 0.4;
/// Vào nút từ chỗ đứng trên vạch như thế thì thu dần vào trong từng này mét đầu đường rẽ.
const GATHER: f64 = 10.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PathKind {
    Lane(LaneId),
    /// Đường rẽ: số thứ tự trong `Network::links`.
    Link(usize),
}

/// Làn bên cạnh: `from..to` là quãng (tính trên làn này) được phép đang đổi sang.
#[derive(Clone, Copy, Debug)]
pub struct Beside {
    pub path: PathId,
    pub from: f64,
    pub to: f64,
}

/// Đường cùng chiều chạy sát bên, dù vạch có cho đổi làn hay không.
#[derive(Clone, Debug)]
pub struct Adjacent {
    pub path: PathId,
    /// Ở từng điểm của đường này: chỗ ngang hàng trên đường kia, và tim đường kia lệch ngang bao nhiêu (dương là bên phải). Không có là
    /// chỗ đó đường kia chưa có hay đã hết.
    at: Vec<Option<(f64, f64)>>,
}

impl Adjacent {
    pub fn across(&self, u: f64, step: f64) -> Option<(f64, f64)> {
        let t = (u / step).clamp(0.0, (self.at.len() - 1) as f64);
        let i = (t as usize).min(self.at.len() - 2);
        let (a, b) = (self.at[i]?, self.at[i + 1]?);
        let f = t - i as f64;
        Some((a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f))
    }
}

#[derive(Clone, Debug)]
pub struct Path {
    pub kind: PathKind,
    pub class: Class,
    /// Đường xe chạy, theo chiều chạy.
    pub curve: Curve,
    /// Lý trình trong đoạn ở từng điểm của `curve`; đường rẽ thì rỗng.
    station: Vec<f64>,
    /// Tốc độ cao nhất nên chạy ở từng điểm, m/s: giới hạn, khúc cua, và chỗ phải chậm hơn ở phía trước.
    speed: Vec<f64>,
    pub next: Vec<PathId>,
    pub previous: Vec<PathId>,
    /// Làn bên trái và bên phải.
    pub beside: [Option<Beside>; 2],
    /// Nút giao ở cuối làn: (nút trong `Map::junctions`, chỗ mũi xe phải dừng).
    pub stop: Option<(usize, f64)>,
    /// Đầu cụt ở cuối làn: xe ra khỏi mạng ở đây.
    pub exit: Option<usize>,
    /// Mép xa của vạch đi bộ ngay sau nút giao, tính từ đầu làn; 0 là không có vạch.
    pub zebra: f64,
    /// Đi hết thì mất chừng này giây.
    time: f64,
    pub turn: Turn,
    /// Đường rẽ: hướng ra trừ hướng vào, rad, dương là rẽ phải.
    pub bearing: f64,
    /// Mép trái và mép phải của phần đường mà thân xe máy được chiếm ở từng điểm, so với tim đường; gồm mọi làn cùng chiều và lề. Rỗng ở
    /// đường xe máy không đi.
    room: Vec<(f64, f64)>,
    /// Như `room` nhưng chỉ kể mép đường. Khác nhau ở đường rẽ, chỗ `room` còn giữ xe máy trong làn của mình.
    hard: Vec<(f64, f64)>,
    /// Đường cùng chiều bên trái và bên phải.
    pub near: [Option<Adjacent>; 2],
}

impl Path {
    pub fn length(&self) -> f64 {
        self.curve.length()
    }

    /// Hết làn mà không đi tiếp đâu được: phải đổi làn trước đó.
    pub fn is_dead_end(&self) -> bool {
        self.next.is_empty() && self.exit.is_none()
    }

    pub fn speed_at(&self, u: f64) -> f64 {
        let i = ((u / self.curve.step).max(0.0) as usize).min(self.speed.len() - 1);
        self.speed[i]
    }

    /// Xe máy đi được.
    pub fn is_street(&self) -> bool {
        !self.room.is_empty()
    }

    /// Phần đường mà thân xe máy được chiếm ở chỗ `u`: (mép trái, mép phải) so với tim đường.
    pub fn room(&self, u: f64) -> (f64, f64) {
        self.between(&self.room, u)
    }

    /// Chỗ `u` rộng tới đâu nếu chỉ kể mép đường: ra ngoài là lên vỉa hè, không phải chỉ là lấn sang chỗ người khác.
    pub fn hard_room(&self, u: f64) -> (f64, f64) {
        let own = if self.hard.is_empty() {
            &self.room
        } else {
            &self.hard
        };
        self.between(own, u)
    }

    fn between(&self, room: &[(f64, f64)], u: f64) -> (f64, f64) {
        let Some(last) = room.len().checked_sub(1) else {
            return (0.0, 0.0);
        };
        let t = (u / self.curve.step).clamp(0.0, last as f64);
        let i = (t as usize).min(last - 1);
        let (a, b, f) = (room[i], room[i + 1], t - i as f64);
        (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f)
    }

    /// Rẽ hẳn sang đường khác, không phải đi thẳng qua nút.
    pub fn turns(&self) -> bool {
        matches!(self.turn, Turn::Left | Turn::Right | Turn::UTurn)
    }

    pub fn station(&self, u: f64) -> f64 {
        let t = (u / self.curve.step).clamp(0.0, (self.station.len() - 1) as f64);
        let i = (t as usize).min(self.station.len() - 2);
        self.station[i] + (self.station[i + 1] - self.station[i]) * (t - i as f64)
    }

    /// Chỗ trên làn ứng với lý trình `s` của đoạn.
    pub fn at_station(&self, s: f64) -> f64 {
        let way = if self.station[self.station.len() - 1] >= self.station[0] {
            1.0
        } else {
            -1.0
        };
        let after = self.station.partition_point(|v| way * v < way * s);
        let i = after.clamp(1, self.station.len() - 1) - 1;
        let (a, b) = (self.station[i], self.station[i + 1]);
        (i as f64 + ((s - a) / (b - a)).clamp(0.0, 1.0)) * self.curve.step
    }
}

/// Hai đường rẽ của một nút chạm nhau thế nào. Khoảng tính bằng vị trí tâm xe, từ đầu đường rẽ (âm là còn ở làn vào).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Meeting {
    /// Từ cùng một làn tách ra: xe sau bám xe trước tới khi xe trước qua khỏi `until` trên đường của nó.
    Split { until: f64 },
    /// Cắt hoặc nhập vào nhau: tâm xe mình trong `mine` thì có thể chạm xe có tâm trong `theirs`.
    Cross {
        mine: (f64, f64),
        theirs: (f64, f64),
    },
}

#[derive(Clone, Debug)]
pub struct Junction {
    pub node: usize,
    pub at: Vec3,
    pub radius: f64,
    pub links: Vec<PathId>,
    /// Làn đi vào nút, mỗi làn một lần.
    pub lanes: Vec<PathId>,
    /// Hàng `a`, cột `b`: đường `a` gặp đường `b` ra sao, khi cả hai là ô tô.
    meetings: Vec<Option<Meeting>>,
    /// Như trên, khi bên `a` là xe máy, khi bên `b` là xe máy, và khi cả hai là xe máy. Xe máy lệch ngang tùy lúc nên tính cả dải đường
    /// nó có thể đi.
    bike_meetings: [Vec<Option<Meeting>>; 3],
    /// Hàng `a`, cột `b`: xe đi `a` phải nhường xe đi `b`.
    yields: Vec<bool>,
    pub plan: Option<Plan>,
}

impl Junction {
    pub fn index(&self, link: PathId) -> usize {
        // Đường rẽ của một nút được đánh số liền nhau.
        link - self.links[0]
    }

    pub fn meeting(&self, a: PathId, b: PathId) -> Option<Meeting> {
        self.meetings[self.index(a) * self.links.len() + self.index(b)]
    }

    /// Như `meeting`, khi biết xe trên `a` và xe trên `b` có phải xe máy không.
    pub fn meeting_of(&self, a: (PathId, bool), b: (PathId, bool)) -> Option<Meeting> {
        let table = match (a.1, b.1) {
            (false, false) => &self.meetings,
            (true, false) => &self.bike_meetings[0],
            (false, true) => &self.bike_meetings[1],
            (true, true) => &self.bike_meetings[2],
        };
        table[self.index(a.0) * self.links.len() + self.index(b.0)]
    }

    pub fn yields(&self, a: PathId, b: PathId) -> bool {
        self.yields[self.index(a) * self.links.len() + self.index(b)]
    }
}

/// Đầu cụt của mạng, nơi xe vào và ra.
#[derive(Clone, Debug)]
pub struct Gate {
    pub node: usize,
    pub flow: f64,
    /// Các làn đi từ đầu này vào mạng.
    pub lanes: Vec<PathId>,
    /// Có làn đi ra khỏi mạng ở đây.
    pub leaves: bool,
}

/// Đường tới mọi đầu cụt, cho nhóm loại xe được đi cùng các loại đường.
#[derive(Clone, Debug)]
struct Guide {
    roads: Vec<Class>,
    /// Xe máy: làn đang đi hết thì cứ theo mép đường mà đi tiếp, không phải đổi làn, nên không tính giá.
    bike: bool,
    /// Số giây từ cuối đường này tới đầu cụt, khi đi hết nó mà không đổi làn; vô cực là không tới được.
    after: Vec<f64>,
    next: Vec<Option<PathId>>,
}

#[derive(Clone, Debug)]
pub struct Map {
    pub paths: Vec<Path>,
    pub junctions: Vec<Junction>,
    pub gates: Vec<Gate>,
    guides: Vec<Guide>,
    /// Với mỗi loại xe: dùng `guides` nào.
    guide_of: Vec<usize>,
    /// Xe lớn nhất: dài, rộng, chiều dài cơ sở.
    largest: (f64, f64, f64),
}

impl Map {
    /// Mọi chỗ mà thân xe lớn nhất quét qua khi rẽ ở nút này.
    pub(super) fn swept(&self, junction: usize) -> Vec<Body> {
        let links = self.junctions[junction].links.iter();
        links
            .flat_map(|&l| sweep(&self.paths, l, self.largest))
            .map(|s| s.1)
            .collect()
    }

    pub fn new(net: &Network, spec: &Spec) -> Self {
        let mut paths: Vec<Path> = net.lane_ids().map(|id| lane_path(net, id)).collect();
        let lanes = paths.len();
        let find = |paths: &[Path], id: LaneId| {
            let same = |p: &Path| p.kind == PathKind::Lane(id);
            paths[..lanes].iter().position(same).unwrap()
        };
        // Đường rẽ xếp liền nhau theo nút, để `Junction::index` là một phép trừ.
        let mut order: Vec<usize> = (0..net.links.len()).collect();
        order.sort_by_key(|&i| (net.links[i].node, i));
        for i in order {
            let link = &net.links[i];
            let (from, to) = (find(&paths, link.from), find(&paths, link.to));
            if let Some(curve) = &link.curve {
                let id = add_link(&mut paths, net, i, curve);
                let kerbs: Vec<Vec<Vec3>> = match &net.nodes[link.node].kind {
                    NodeKind::Junction(shape) => {
                        let edge = |c: &Vec<(Vec3, Vec3)>| c.iter().map(|p| p.0).collect();
                        shape.corners.iter().map(|c| edge(&c.edge)).collect()
                    }
                    _ => Vec::new(),
                };
                paths[id].room = link_room(&paths[from], &paths[id], &paths[to], &kerbs);
                join(&mut paths, from, id);
                join(&mut paths, id, to);
            } else {
                join(&mut paths, from, to);
            }
        }
        for i in 0..lanes {
            paths[i].beside = beside(net, &paths, i, lanes);
        }
        for i in 0..paths.len() {
            paths[i].near = [-1, 1].map(|side| adjacent(net, &paths, i, side));
        }
        for i in lanes..paths.len() {
            keep_apart(&mut paths, i);
        }
        let mut gates: Vec<Gate> = Vec::new();
        for (node, n) in net.nodes.iter().enumerate() {
            if !matches!(n.kind, NodeKind::End) || n.flow <= 0.0 {
                continue;
            }
            let mut gate = Gate {
                node,
                flow: n.flow,
                lanes: Vec::new(),
                leaves: false,
            };
            for arm in &n.arms {
                let count = |sign: i32| net.segments[arm.segment].lanes(sign) as i32;
                let id = |lane: i32| LaneId {
                    segment: arm.segment,
                    lane,
                };
                for i in 1..=count(-arm.incoming()) {
                    gate.lanes.push(find(&paths, id(-arm.incoming() * i)));
                }
                for i in 1..=count(arm.incoming()) {
                    let lane = find(&paths, id(arm.incoming() * i));
                    paths[lane].exit = Some(gates.len());
                    gate.leaves = true;
                }
            }
            gates.push(gate);
        }
        let largest = spec.largest();
        let mut junctions = Vec::new();
        for (node, n) in net.nodes.iter().enumerate() {
            if !net.is_junction(node) {
                continue;
            }
            let here = |p: &Path| matches!(p.kind, PathKind::Link(l) if net.links[l].node == node);
            let links: Vec<PathId> = (lanes..paths.len()).filter(|&i| here(&paths[i])).collect();
            if links.is_empty() {
                continue;
            }
            for &link in &links {
                let from = paths[link].previous[0];
                let PathKind::Lane(id) = paths[from].kind else {
                    unreachable!()
                };
                let seg = &net.segments[id.segment];
                let end = &seg.ends[usize::from(id.lane > 0)];
                let back = end.stop.map_or(1.0, |stop| stop - end.cut);
                paths[from].stop = Some((junctions.len(), paths[from].length() - back));
            }
            keep_clear(&mut paths, &links, largest);
            junctions.push(junction(
                net,
                &paths,
                node,
                links,
                n.signals.clone(),
                largest,
            ));
        }
        let mut map = Self {
            paths,
            junctions,
            gates,
            guides: Vec::new(),
            guide_of: Vec::new(),
            largest,
        };
        for v in &spec.vehicles {
            let bike = v.bike.is_some();
            let same = |g: &Guide| g.roads == v.roads && g.bike == bike;
            let known = map.guides.iter().position(same);
            let guide = known.unwrap_or_else(|| {
                let guide = map.guide(&v.roads, bike);
                map.guides.push(guide);
                map.guides.len() - 1
            });
            map.guide_of.push(guide);
        }
        map
    }

    /// Thân một xe ở từng nửa mét dọc đường rẽ, kể cả quãng làn trước và sau nút.
    pub fn sweep(&self, link: PathId, vehicle: &VehicleKind) -> Vec<Body> {
        let size = (
            vehicle.length - CLEAR,
            vehicle.width - CLEAR,
            vehicle.wheelbase,
        );
        let swept = sweep(&self.paths, link, size);
        swept.into_iter().map(|(_, body)| body).collect()
    }

    /// Mọi đường khác đi ra từ cùng làn với đường rẽ này.
    pub fn siblings(&self, link: PathId) -> impl Iterator<Item = PathId> + '_ {
        let from = self.paths[link].previous[0];
        let next = &self.paths[from].next;
        next.iter().copied().filter(move |&n| n != link)
    }

    pub fn lane(&self, id: LaneId) -> Option<PathId> {
        self.paths.iter().position(|p| p.kind == PathKind::Lane(id))
    }

    /// Đường kế tiếp để tới `exit` khi đi hết `path`; không có là không tới được từ làn này.
    pub fn next(&self, vehicle: usize, exit: usize, path: PathId) -> Option<PathId> {
        self.guides[self.guide_of[vehicle]].next[exit * self.paths.len() + path]
    }

    /// Số giây từ cuối `path` tới `exit`.
    pub fn after(&self, vehicle: usize, exit: usize, path: PathId) -> f64 {
        self.guides[self.guide_of[vehicle]].after[exit * self.paths.len() + path]
    }

    /// Số giây từ đầu `path` tới `exit`, đổi làn khi cần.
    pub fn whole(&self, vehicle: usize, exit: usize, path: PathId) -> f64 {
        let after = |p: PathId| self.after(vehicle, exit, p);
        let bike = self.guides[self.guide_of[vehicle]].bike;
        self.paths[path].time + self.best_lane(path, bike, &after).1
    }

    pub fn time(&self, path: PathId) -> f64 {
        self.paths[path].time
    }

    /// Nên ở làn nào lúc hết đoạn này: (bên, số làn phải đổi) và số giây kể cả giá đổi làn. Bên: -1 trái, 1 phải, 0 là ở nguyên.
    pub fn wanted_side(&self, vehicle: usize, exit: usize, path: PathId) -> (i32, usize, f64) {
        let after = |p: PathId| self.after(vehicle, exit, p);
        let bike = self.guides[self.guide_of[vehicle]].bike;
        let ((side, count), cost) = self.best_lane(path, bike, &after);
        (side, count, cost)
    }

    fn best_lane(
        &self,
        path: PathId,
        bike: bool,
        after: &dyn Fn(PathId) -> f64,
    ) -> ((i32, usize), f64) {
        let mut best = ((0, 0), after(path));
        for side in 0..2 {
            let (mut at, mut cost) = (path, 0.0);
            for count in 1.. {
                let Some(beside) = self.paths[at].beside[side] else {
                    break;
                };
                if !(bike && self.paths[at].is_dead_end()) {
                    cost += CHANGE_COST * (1.0 + 200.0 / (beside.to - beside.from));
                }
                at = beside.path;
                if cost + after(at) < best.1 {
                    best = (([-1, 1][side], count), cost + after(at));
                }
            }
        }
        best
    }

    fn guide(&self, roads: &[Class], bike: bool) -> Guide {
        let n = self.paths.len();
        let mut after = vec![f64::INFINITY; n * self.gates.len()];
        let mut next = vec![None; n * self.gates.len()];
        let allowed = |p: PathId| roads.contains(&self.paths[p].class);
        for gate in 0..self.gates.len() {
            let row = &mut after[gate * n..(gate + 1) * n];
            for (p, path) in self.paths.iter().enumerate() {
                if path.exit == Some(gate) {
                    row[p] = 0.0;
                }
            }
            // Lặp tới khi không đường nào ngắn thêm; mạng nhỏ nên không cần hàng đợi ưu tiên.
            loop {
                let mut changed = false;
                for p in 0..n {
                    for &q in &self.paths[p].next {
                        if !allowed(q) {
                            continue;
                        }
                        let turning = match self.paths[q].turn {
                            Turn::Left => 6.0,
                            Turn::Right => 2.0,
                            _ => 0.0,
                        };
                        let cost =
                            turning + self.paths[q].time + self.best_lane(q, bike, &|p| row[p]).1;
                        if cost < row[p] - 1e-6 {
                            row[p] = cost;
                            next[gate * n + p] = Some(q);
                            changed = true;
                        }
                    }
                }
                if !changed {
                    break;
                }
            }
        }
        Guide {
            roads: roads.to_vec(),
            bike,
            after,
            next,
        }
    }
}

fn join(paths: &mut [Path], a: PathId, b: PathId) {
    paths[a].next.push(b);
    paths[b].previous.push(a);
}

/// Thêm đường rẽ `link` vào danh sách, trả số thứ tự.
fn add_link(paths: &mut Vec<Path>, net: &Network, link: usize, curve: &Curve) -> PathId {
    let l = &net.links[link];
    let seg = &net.segments[l.from.segment];
    let limit = seg.speed_kmh(if l.from.lane > 0 { seg.length() } else { 0.0 }) / 3.6;
    let (speed, time) = speeds(curve, |_| limit);
    paths.push(Path {
        kind: PathKind::Link(link),
        class: Class::Street,
        curve: curve.clone(),
        station: Vec::new(),
        speed,
        next: Vec::new(),
        previous: Vec::new(),
        beside: [None, None],
        stop: None,
        exit: None,
        zebra: 0.0,
        time,
        turn: l.turn,
        bearing: wrap(curve.headings[curve.headings.len() - 1] - curve.headings[0]),
        room: Vec::new(),
        hard: Vec::new(),
        near: [None, None],
    });
    paths.len() - 1
}

fn lane_path(net: &Network, id: LaneId) -> Path {
    let seg = &net.segments[id.segment];
    let (narrow_from, narrow_to) = seg.lane_range(id.lane);
    // Đầu của làn ở phía nút `end` của đoạn.
    let reach = |end: usize| {
        let node = if end == 0 { seg.from } else { seg.to };
        let entering = (end == 0) == (id.lane > 0);
        let linked = net
            .links
            .iter()
            .any(|l| l.node == node && if entering { l.to == id } else { l.from == id });
        let d = match net.nodes[node].kind {
            NodeKind::Junction(_) => seg.ends[end].cut,
            NodeKind::End => 0.0,
            _ if linked => 0.0,
            _ => return if end == 0 { narrow_from } else { narrow_to },
        };
        seg.from_end(end, d)
    };
    let (mut from, mut to) = (reach(0), reach(1));
    if id.lane < 0 {
        std::mem::swap(&mut from, &mut to);
    }
    // Rải điểm dày theo tim đường, rồi chia đều lại theo chiều dài thật của làn.
    let dense = ((to - from).abs() / 0.5).ceil().max(2.0) as usize;
    let station = |i: usize| from + (to - from) * i as f64 / dense as f64;
    let points: Vec<Vec3> = (0..=dense)
        .map(|i| {
            let s = station(i);
            seg.curve.at(s, seg.lane_center(s, id.lane))
        })
        .collect();
    let mut along = vec![0.0];
    for w in points.windows(2) {
        along.push(along[along.len() - 1] + flat_distance(w[0], w[1]));
    }
    let length = along[dense];
    let n = length.ceil().max(2.0) as usize;
    let mut curve = Curve {
        step: length / n as f64,
        ..Curve::default()
    };
    let mut stations = Vec::with_capacity(n + 1);
    let mut j = 0;
    for i in 0..=n {
        let u = curve.step * i as f64;
        while j + 2 <= dense && along[j + 1] < u {
            j += 1;
        }
        let t = ((u - along[j]) / (along[j + 1] - along[j])).clamp(0.0, 1.0);
        curve
            .points
            .push(points[j] + (points[j + 1] - points[j]) * t);
        stations.push(station(j) + (station(j + 1) - station(j)) * t);
    }
    let turn = if id.lane > 0 {
        0.0
    } else {
        std::f64::consts::PI
    };
    for i in 0..=n {
        let (a, b) = (i.saturating_sub(1), (i + 1).min(n));
        let heading = heading_of(curve.points[b] - curve.points[a]);
        let last = match curve.headings.last() {
            Some(h) => *h,
            None => seg.curve.heading(from) + turn,
        };
        curve.headings.push(last + wrap(heading - last));
    }
    let (speed, time) = speeds(&curve, |i| seg.speed_kmh(stations[i]) / 3.6);
    let room = lane_room(seg, id, &stations);
    let entry = &seg.ends[usize::from(id.lane < 0)];
    let zebra = entry.crosswalk.map_or(0.0, |c| (c.1 - entry.cut).max(0.0));
    Path {
        kind: PathKind::Lane(id),
        class: seg.class,
        curve,
        station: stations,
        speed,
        next: Vec::new(),
        previous: Vec::new(),
        beside: [None, None],
        stop: None,
        exit: None,
        zebra,
        time,
        turn: Turn::Through,
        bearing: 0.0,
        room,
        hard: Vec::new(),
        near: [None, None],
    }
}

fn side_of(lane: i32) -> usize {
    if lane > 0 { RIGHT } else { LEFT }
}

/// Phần đường dành cho xe máy ở từng lý trình của làn: từ bên trái làn trong cùng tới sát mép ngoài.
fn lane_room(seg: &Segment, id: LaneId, stations: &[f64]) -> Vec<(f64, f64)> {
    if seg.class != Class::Street {
        return Vec::new();
    }
    let clear = match seg.sides[side_of(id.lane)].own.border {
        Border::Guardrail => RAIL,
        _ => KERB,
    };
    let room = |&s: &f64| {
        let side = seg.side_at(s, side_of(id.lane));
        let center = side.center(id.lane.unsigned_abs() as usize);
        (
            side.center(1) - LEFT_HALF - center,
            side.border - clear - center,
        )
    };
    stations.iter().map(room).collect()
}

/// Phần đường dành cho xe máy trên đường rẽ: vuốt từ mép làn vào sang mép làn ra, mà không leo lên bó vỉa ở góc (`kerbs`).
fn link_room(from: &Path, link: &Path, to: &Path, kerbs: &[Vec<Vec3>]) -> Vec<(f64, f64)> {
    let (Some(a), Some(b)) = (from.room.last(), to.room.first()) else {
        return Vec::new();
    };
    let count = link.curve.points.len();
    let last = (count - 1) as f64;
    let mut out: Vec<(f64, f64)> = (0..count)
        .map(|i| {
            let t = i as f64 / last;
            (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)
        })
        .collect();
    let edges = kerbs.iter().flat_map(|k| k.windows(2));
    for pair in edges {
        let (p, q) = (pair[0], pair[1]);
        let parts = (flat_distance(p, q) / 0.5).ceil().max(1.0);
        for k in 0..=parts as usize {
            let at = p + (q - p) * (k as f64 / parts);
            let (u, x) = link.curve.project(at, 0.0, link.length());
            if u <= 0.0 || u >= link.length() || !(0.0..8.0).contains(&x) {
                continue;
            }
            let i = (u / link.curve.step).round() as usize;
            for room in &mut out[i.saturating_sub(1)..(i + 2).min(count)] {
                room.1 = room.1.min(x - KERB);
            }
        }
    }
    out
}

/// Đường rẽ mà làn bên không có đường song song đi kèm thì xe máy vào và ra khỏi nó trong đúng làn của mình.
fn keep_apart(paths: &mut [Path], link: PathId) {
    if paths[link].room.is_empty() {
        return;
    }
    let (from, to) = (paths[link].previous[0], paths[link].next[0]);
    let end = paths[from].length();
    // Ra tới đường mới thì còn dời tiếp được, nên chỉ kể mép đường, không kể vạch giữa hai làn.
    let out = paths[to].room(0.0);
    let astride: Vec<_> = (0..paths[link].room.len())
        .map(|i| {
            let left = 1.0 - i as f64 * paths[link].curve.step / GATHER;
            own_room(&paths[from], end, [ASTRIDE * left.max(0.0); 2])
        })
        .collect();
    let path = &mut paths[link];
    path.hard = path.room.clone();
    // Vào nút thì còn được đứng trên vạch như lúc chờ, rồi thu về trong làn. Còn đầu ra mà hẹp hơn thì hẹp như thế ngay từ lúc vào:
    // các hàng xe máy không phải dồn lại ở giữa nút, là chỗ không ai nhường được ai.
    for (room, own) in path.room.iter_mut().zip(astride) {
        if path.near[0].is_none() {
            room.0 = room.0.max(own.0).max(out.0);
        }
        if path.near[1].is_none() {
            room.1 = room.1.min(own.1).min(out.1);
        }
    }
}

/// Đường cùng chiều ở bên `side` (-1 trái, 1 phải) của đường `i`: làn kế, hoặc đường rẽ cùng đi từ làn kế tới làn kế.
fn adjacent(net: &Network, paths: &[Path], i: PathId, side: i32) -> Option<Adjacent> {
    let path = &paths[i];
    if path.room.is_empty() {
        return None;
    }
    let next_to = |id: LaneId| LaneId {
        lane: id.lane + side * id.lane.signum(),
        ..id
    };
    let same = |a: LaneId, b: LaneId| a.lane != 0 && a.segment == b.segment && a.lane == b.lane;
    let step = path.curve.step;
    match path.kind {
        PathKind::Lane(id) => {
            let other = paths
                .iter()
                .position(|p| matches!(p.kind, PathKind::Lane(l) if same(next_to(id), l)))?;
            let seg = &net.segments[id.segment];
            let ends = &paths[other].station;
            let (a, b) = (ends[0], ends[ends.len() - 1]);
            let at = path.station.iter().map(|&s| {
                let shape = seg.side_at(s, side_of(id.lane));
                let center = |lane: i32| shape.center(lane.unsigned_abs() as usize);
                (s >= a.min(b) && s <= a.max(b)).then(|| {
                    let u = paths[other].at_station(s);
                    (u, center(next_to(id).lane) - center(id.lane))
                })
            });
            Some(Adjacent {
                path: other,
                at: at.collect(),
            })
        }
        PathKind::Link(l) => {
            let l = &net.links[l];
            let other = paths.iter().position(|p| {
                matches!(p.kind, PathKind::Link(o)
                    if same(next_to(l.from), net.links[o].from) && same(next_to(l.to), net.links[o].to))
            })?;
            let curve = &paths[other].curve;
            let at = path.curve.points.iter().enumerate().map(|(n, &p)| {
                let (u, _) = curve.project(p, 0.0, curve.length());
                let right = right_of(path.curve.heading(n as f64 * step));
                Some((u, (curve.point(u) - p).dot(right)))
            });
            Some(Adjacent {
                path: other,
                at: at.collect(),
            })
        }
    }
}

/// Tốc độ nên chạy ở từng điểm và thời gian đi hết đường.
fn speeds(curve: &Curve, limit: impl Fn(usize) -> f64) -> (Vec<f64>, f64) {
    let last = curve.points.len() - 1;
    let mut out: Vec<f64> = (0..=last)
        .map(|i| {
            let (a, b) = (i.saturating_sub(2), (i + 2).min(last));
            let bend =
                (curve.headings[b] - curve.headings[a]).abs() / ((b - a) as f64 * curve.step);
            limit(i).min((SIDE / bend.max(1e-6)).sqrt())
        })
        .collect();
    for i in (0..last).rev() {
        out[i] = out[i].min((out[i + 1] * out[i + 1] + 2.0 * EASE * curve.step).sqrt());
    }
    let time = out.iter().skip(1).map(|v| curve.step / v).sum();
    (out, time)
}

/// Chậm dần trước chỗ phải chạy chậm hơn: tốc độ được phép khi còn cách chỗ đó `distance`.
pub fn before(speed: f64, distance: f64) -> f64 {
    (speed * speed + 2.0 * EASE * distance.max(0.0)).sqrt()
}

/// Quãng phải nhìn trước để kịp chậm lại một cách êm.
pub fn preview(v: f64) -> f64 {
    v * v / (2.0 * EASE) + 10.0
}

fn beside(net: &Network, paths: &[Path], i: PathId, lanes: usize) -> [Option<Beside>; 2] {
    let path = &paths[i];
    let PathKind::Lane(id) = path.kind else {
        return [None, None];
    };
    [0, 1].map(|side| {
        // (đầu, cuối) quãng dài nhất và quãng đang dò.
        let (mut best, mut now): ((f64, f64), Option<(f64, f64)>) = ((0.0, 0.0), None);
        let mut found = None;
        for (k, &s) in path.station.iter().enumerate() {
            let u = k as f64 * path.curve.step;
            let other = net.neighbours(id, s)[side].filter(|n| n.allowed);
            match other {
                Some(n) => {
                    found = Some(n.lane);
                    let run = now.map_or((u, u), |r| (r.0, u));
                    now = Some(run);
                    if run.1 - run.0 > best.1 - best.0 {
                        best = run;
                    }
                }
                None => now = None,
            }
        }
        let same = |p: &Path| Some(p.kind) == found.map(PathKind::Lane);
        let other = paths[..lanes].iter().position(same)?;
        (best.1 - best.0 >= SHORTEST_ZONE).then_some(Beside {
            path: other,
            from: best.0,
            to: best.1,
        })
    })
}

/// Thân của xe lớn nhất ở từng mét dọc đường rẽ, kể cả quãng trước và sau: (vị trí tâm xe, thân).
fn sweep(paths: &[Path], link: PathId, size: (f64, f64, f64)) -> Vec<(f64, Body)> {
    let (from, to) = (paths[link].previous[0], paths[link].next[0]);
    let point = |u: f64| {
        let before = paths[from].length();
        let length = paths[link].length();
        if u < 0.0 {
            paths[from].curve.point(before + u)
        } else if u <= length {
            paths[link].curve.point(u)
        } else {
            paths[to].curve.point(u - length)
        }
    };
    const FINE: f64 = 0.25;
    let start = -(AROUND + 10.0).min(paths[from].length() - 0.5);
    let end = paths[link].length() + AROUND.min(paths[to].length() - 0.5);
    let mut out = Vec::new();
    let mut trail = Trail::new(
        point(start),
        paths[from].curve.heading(paths[from].length()),
        size.2,
    );
    let mut u = start;
    let mut i = 0;
    while u <= end {
        trail.pull(point(u));
        if u >= -AROUND && i % 2 == 0 {
            out.push((
                u,
                Body {
                    at: trail.at,
                    heading: trail.heading,
                    half_length: size.0 / 2.0 + CLEAR / 2.0,
                    half_width: size.1 / 2.0 + CLEAR / 2.0,
                },
            ));
        }
        u += FINE;
        i += 1;
    }
    out
}

/// Lùi chỗ dừng của từng làn vào nút, nếu xe lớn nhất đứng ở vạch sẽ vướng thân của xe lớn nhất đang rẽ qua trước mũi nó.
fn keep_clear(paths: &mut [Path], links: &[PathId], size: (f64, f64, f64)) {
    let swept: Vec<_> = links
        .iter()
        .map(|&l| (paths[l].previous[0], sweep(paths, l, size)))
        .collect();
    for &link in links {
        let lane = paths[link].previous[0];
        let (junction, mut line) = paths[lane].stop.unwrap();
        let blocked = |line: f64| {
            let u = line - size.0 / 2.0;
            let body = Body {
                at: paths[lane].curve.point(u),
                heading: paths[lane].curve.heading(u),
                half_length: size.0 / 2.0,
                half_width: size.1 / 2.0,
            };
            let mut others = swept.iter().filter(|(from, _)| *from != lane);
            others.any(|(_, bodies)| bodies.iter().any(|(_, b)| b.overlaps(&body)))
        };
        let painted = line;
        while painted - line < MOST_BACK && blocked(line) {
            line -= 0.1;
        }
        paths[lane].stop = Some((junction, line));
    }
}

/// Tâm xe đi theo đường, trục sau bị kéo theo và không trượt ngang: hướng thân xe tự ra như xe thật.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Trail {
    pub at: Vec3,
    pub heading: f64,
    arm: f64,
}

impl Trail {
    pub fn new(at: Vec3, heading: f64, wheelbase: f64) -> Self {
        Self {
            at,
            heading,
            arm: wheelbase / 2.0,
        }
    }

    pub fn pull(&mut self, to: Vec3) {
        let rear = self.at - direction(self.heading) * self.arm;
        let reach = Vec3::new(to.x - rear.x, 0.0, to.z - rear.z);
        self.at = to;
        self.heading += wrap(heading_of(reach) - self.heading);
    }
}

fn junction(
    net: &Network,
    paths: &[Path],
    node: usize,
    links: Vec<PathId>,
    plan: Option<Plan>,
    largest: (f64, f64, f64),
) -> Junction {
    let swept: Vec<Vec<(f64, Body)>> = links.iter().map(|&l| sweep(paths, l, largest)).collect();
    let n = links.len();
    let mut yields = vec![false; n * n];
    for a in 0..n {
        for b in 0..n {
            let split = paths[links[a]].previous[0] == paths[links[b]].previous[0];
            yields[a * n + b] = !split && must_yield(net, paths, node, links[a], links[b]);
        }
    }
    let meetings = meetings(paths, &links, &swept, &swept);
    let bikes: Vec<Vec<(f64, Body)>> = links.iter().map(|&l| bike_sweep(paths, l)).collect();
    // Hai làn cạnh nhau đi song song, ô tô không vướng nhau, thì xe máy đi giữa hai làn cũng chỉ cần nhìn xe hai bên.
    let from = |link: PathId| match paths[paths[link].previous[0]].kind {
        PathKind::Lane(id) => id,
        PathKind::Link(_) => unreachable!(),
    };
    let parallel = |a: usize, b: usize| {
        let (one, other) = (from(links[a]), from(links[b]));
        one.segment == other.segment && one != other && meetings[a * n + b].is_none()
    };
    let bike_meetings = [(&bikes, &swept), (&swept, &bikes), (&bikes, &bikes)].map(|(x, y)| {
        let mut out = self::meetings(paths, &links, x, y);
        for (k, m) in out.iter_mut().enumerate() {
            if parallel(k / n, k % n) {
                *m = None;
            }
        }
        out
    });
    let mut lanes: Vec<PathId> = links.iter().map(|&l| paths[l].previous[0]).collect();
    lanes.sort_unstable();
    lanes.dedup();
    let at = net.nodes[node].at;
    let ends = links.iter().flat_map(|&l| {
        let c = &paths[l].curve;
        [c.points[0], c.points[c.points.len() - 1]]
    });
    let radius = ends.map(|p| flat_distance(p, at)).fold(0.0, f64::max);
    Junction {
        node,
        at,
        radius,
        links,
        lanes,
        meetings,
        bike_meetings,
        yields,
        plan,
    }
}

/// Mọi cặp đường rẽ chạm nhau ở đâu, khi xe trên đường thứ nhất quét `ours` và xe trên đường thứ hai quét `others`.
fn meetings(
    paths: &[Path],
    links: &[PathId],
    ours: &[Vec<(f64, Body)>],
    others: &[Vec<(f64, Body)>],
) -> Vec<Option<Meeting>> {
    let n = links.len();
    let mut out = vec![None; n * n];
    for a in 0..n {
        for b in 0..n {
            if a == b {
                continue;
            }
            let (mut mine, mut theirs) = (
                [f64::INFINITY, -f64::INFINITY],
                [f64::INFINITY, -f64::INFINITY],
            );
            for (u, one) in &ours[a] {
                for (w, other) in &others[b] {
                    if one.overlaps(other) {
                        mine = [mine[0].min(*u), mine[1].max(*u)];
                        theirs = [theirs[0].min(*w), theirs[1].max(*w)];
                    }
                }
            }
            if mine[0] > mine[1] {
                continue;
            }
            let split = paths[links[a]].previous[0] == paths[links[b]].previous[0];
            out[a * n + b] = Some(if split {
                Meeting::Split { until: theirs[1] }
            } else {
                // Nhập vào cùng làn: qua hết đường rẽ là thành xe trước xe sau trên làn đó.
                let merge = paths[links[a]].next[0] == paths[links[b]].next[0];
                let end = |link: PathId, v: f64| {
                    if merge { paths[link].length() } else { v }
                };
                Meeting::Cross {
                    mine: (mine[0], end(links[a], mine[1])),
                    theirs: (theirs[0], end(links[b], theirs[1])),
                }
            });
        }
    }
    out
}

/// Dải đường mà xe máy có thể chiếm, ở từng nửa mét dọc đường rẽ, kể cả quãng trước và sau.
fn bike_sweep(paths: &[Path], link: PathId) -> Vec<(f64, Body)> {
    let (from, to) = (paths[link].previous[0], paths[link].next[0]);
    if paths[link].room.is_empty() {
        return Vec::new();
    }
    let length = paths[link].length();
    let start = -AROUND.min(paths[from].length() - 0.5);
    let end = length + AROUND.min(paths[to].length() - 0.5);
    let count = ((end - start) / 0.5) as usize;
    let body = |i: usize| {
        let u = start + 0.5 * i as f64;
        let (path, u_there) = if u < 0.0 {
            (&paths[from], paths[from].length() + u)
        } else if u <= length {
            (&paths[link], u)
        } else {
            (&paths[to], u - length)
        };
        // Ngoài nút thì chỉ tính làn của chính đường này: phần đường còn lại là chỗ của làn bên.
        let (lo, hi) = own_room(path, u_there, [0.0; 2]);
        let body = Body {
            at: point(path, u_there, (lo + hi) / 2.0),
            heading: path.curve.heading(u_there),
            half_length: BIKE_HALF,
            half_width: (hi - lo) / 2.0,
        };
        (u, body)
    };
    (0..=count).map(body).collect()
}

/// Phần của `Path::room` thuộc về làn này: có làn cùng chiều bên cạnh thì tới quá vạch `astride` mét (trái, phải).
pub fn own_room(path: &Path, u: f64, astride: [f64; 2]) -> (f64, f64) {
    let (lo, hi) = path.room(u);
    let border = |side: usize| {
        let near = path.near[side].as_ref()?;
        near.across(u, path.curve.step).map(|(_, x)| x / 2.0)
    };
    (
        border(0).map_or(lo, |x| lo.max(x - astride[0])),
        border(1).map_or(hi, |x| hi.min(x + astride[1])),
    )
}

/// Luật nhường ở nút giao: đường ưu tiên, rẽ trái nhường xe đi ngược chiều, rồi nhường xe đến từ bên phải.
fn must_yield(net: &Network, paths: &[Path], node: usize, a: PathId, b: PathId) -> bool {
    let of = |p: PathId| match paths[p].kind {
        PathKind::Link(l) => &net.links[l],
        PathKind::Lane(_) => unreachable!(),
    };
    let (la, lb) = (of(a), of(b));
    if la.from.segment == lb.from.segment {
        return false;
    }
    let first = |s: usize| net.nodes[node].priority.contains(&s);
    let (pa, pb) = (first(la.from.segment), first(lb.from.segment));
    if pa != pb {
        return pb;
    }
    let turn = wrap(paths[b].curve.headings[0] - paths[a].curve.headings[0]).to_degrees();
    if turn.abs() > 135.0 {
        let left = |t: Turn| matches!(t, Turn::Left | Turn::UTurn);
        return left(la.turn) && !left(lb.turn);
    }
    // Xe đến từ bên phải chạy về phía trái của mình.
    turn < -45.0
}

impl Junction {
    /// Đèn của đường rẽ này và còn bao lâu thì đổi; nút không đèn thì luôn xanh.
    pub fn light(&self, net: &Network, map: &Map, link: PathId, time: f64) -> (Light, f64) {
        let PathKind::Link(l) = map.paths[link].kind else {
            unreachable!()
        };
        let l = &net.links[l];
        self.plan
            .as_ref()
            .map_or((Light::Green, f64::INFINITY), |p| {
                let state = p.state((l.from.segment, l.turn), time);
                (state.light, state.left)
            })
    }
}

/// Vị trí `p` so với đường: (dọc, lệch ngang), hoặc không có khi ở xa hơn `reach` hay ở mức khác.
pub fn beside_path(path: &Path, p: Vec3, reach: f64) -> Option<(f64, f64)> {
    let length = path.length();
    let (u, x) = path.curve.project(p, 0.0, length);
    let on = path.curve.point(u);
    let away = (p - on).dot(direction(path.curve.heading(u)));
    let near = x.abs() < reach && away.abs() < reach && (p.y - on.y).abs() < 3.0;
    near.then_some((u + away, x))
}

/// Điểm trên đường, lệch ngang `x`.
pub fn point(path: &Path, u: f64, x: f64) -> Vec3 {
    path.curve.point(u) + right_of(path.curve.heading(u)) * x
}
