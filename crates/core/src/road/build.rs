//! Từ file dữ liệu ra mạng đường, theo từng bước; bước nào có lỗi thì dừng ở cuối bước đó và báo hết các lỗi cùng lúc.

use super::check;
use super::curve::{
    Corner as Bend, Curve, direction, flat, flat_distance, right_of, through, wrap,
};
use super::data::{self, Border, CenterLine, Class, File, LaneLine};
use super::lanes::{self, LaneId, Link, Turn};
use super::lines::line_map;
use super::network::*;
use super::place::Grid;
use super::route::RouteInfo;
use super::shape::{Blend, LEFT, MAX_LANES, RIGHT, SideShape, SideSpec};
use crate::signals::{Movement, Phase, Plan};
use crate::vehicle::Vec3;
use std::collections::HashMap;
use std::f64::consts::PI;
use std::fmt;

/// Mặt đường giữ phẳng thêm chừng này sau mép nút giao, để vạch và lớp va chạm chờm qua mép vẫn phẳng.
const FLAT_BEYOND: f64 = 3.0;
const CROSSWALK_GAP: f64 = 0.6;
const CROSSWALK_WIDTH: f64 = 3.0;
const STOP_GAP: f64 = 1.2;
const STOP_WIDTH: f64 = 0.4;
/// Xanh ngắn nhất, giây: QCVN 41:2024/BGTVT, phụ lục A.
const MIN_GREEN: f64 = 15.0;

/// Một lỗi trong dữ liệu.
#[derive(Clone, Debug, PartialEq)]
pub struct Problem {
    /// Dòng trong file, 0 là không gắn với dòng nào.
    pub line: usize,
    /// Phần tử có lỗi, ví dụ `đoạn "pho_bac"`.
    pub place: String,
    pub reason: String,
    /// Chỗ có lỗi trên mặt bằng, để công cụ xem đánh dấu.
    pub at: Option<[f64; 2]>,
}

impl fmt::Display for Problem {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if self.line > 0 {
            write!(f, "dòng {}: ", self.line)?;
        }
        if !self.place.is_empty() {
            write!(f, "{}: ", self.place)?;
        }
        f.write_str(&self.reason)
    }
}

pub(super) struct Problems {
    lines: HashMap<String, usize>,
    pub found: Vec<Problem>,
}

impl Problems {
    pub fn new(text: &str) -> Self {
        Self {
            lines: line_map(text),
            found: Vec::new(),
        }
    }

    /// `key` là đường dẫn trong file, ví dụ `segments/3`.
    pub fn add(&mut self, key: &str, place: String, reason: String) {
        self.add_at(key, place, reason, None);
    }

    pub fn add_at(&mut self, key: &str, place: String, reason: String, at: Option<Vec3>) {
        // Khóa con không có trong file thì lấy dòng của phần tử chứa nó.
        let mut key = key;
        let line = loop {
            if let Some(line) = self.lines.get(key) {
                break *line;
            }
            match key.rfind('/') {
                Some(i) => key = &key[..i],
                None => break 0,
            }
        };
        self.found.push(Problem {
            line,
            place,
            reason,
            at: at.map(|p| [p.x, p.z]),
        });
    }

    fn segment(&mut self, file: &File, i: usize, sub: &str, reason: String, at: Option<Vec3>) {
        self.add_at(
            &format!("segments/{i}{sub}"),
            segment_name(file, i),
            reason,
            at,
        );
    }

    fn node(&mut self, file: &File, i: usize, reason: String) {
        let at = file.nodes[i].at.map(flat);
        self.add_at(&format!("nodes/{i}"), node_name(file, i), reason, at);
    }

    fn done(&mut self) -> Result<(), Vec<Problem>> {
        if self.found.is_empty() {
            return Ok(());
        }
        let mut found = std::mem::take(&mut self.found);
        found.sort_by_key(|p| p.line);
        Err(found)
    }
}

fn segment_name(file: &File, i: usize) -> String {
    format!("đoạn \"{}\"", file.segments[i].id)
}

fn node_name(file: &File, i: usize) -> String {
    format!("nút \"{}\"", file.nodes[i].id)
}

impl Network {
    /// Đọc và kiểm nội dung một file đường.
    pub fn from_json(text: &str) -> Result<Self, Vec<Problem>> {
        let file: File = serde_json::from_str(text).map_err(|e| {
            vec![Problem {
                line: e.line(),
                place: String::new(),
                reason: format!("JSON không đọc được: {e}"),
                at: None,
            }]
        })?;
        let mut problems = Problems::new(text);
        build(&file, &mut problems)
    }
}

/// Tên đoạn, nút đã đổi ra số thứ tự.
struct Ids {
    ends: Vec<[usize; 2]>,
    arms: Vec<Vec<Arm>>,
    /// Cho mỗi nút: các đường dẫn nối vào, (nhánh, số làn).
    ramps: Vec<Vec<(Arm, i32)>>,
}

fn build(file: &File, problems: &mut Problems) -> Result<Network, Vec<Problem>> {
    check_values(file, problems);
    problems.done()?;
    let ids = resolve(file, problems);
    problems.done()?;

    let mut nodes: Vec<Vec3> = Vec::new();
    let mut segments = place_main_lines(file, &ids, &mut nodes, problems);
    problems.done()?;
    let mut kinds = classify(file, &ids, &segments, problems);
    problems.done()?;
    let gores = add_ramps(file, &ids, &nodes, &kinds, &mut segments, problems);
    problems.done()?;
    let mut segments: Vec<Segment> = segments.into_iter().flatten().collect();
    for kind in &mut kinds {
        kind.arms.sort_by(|a, b| {
            let h = |a: &Arm| wrap(lanes::incoming_heading(&segments, *a) + PI);
            h(a).total_cmp(&h(b))
        });
    }
    let mut shapes = cut_junctions(file, &kinds, &mut segments, problems);
    problems.done()?;
    let gores = find_noses(file, gores, &mut segments, problems);
    problems.done()?;
    set_heights(file, &ids, &nodes, &kinds, &gores, &mut segments, problems);
    problems.done()?;

    let links = make_links(file, &ids, &kinds, &segments, problems);
    let nodes = (0..file.nodes.len())
        .map(|i| {
            let shape = shapes[i].take().map(|mut shape| {
                set_level(&mut shape, nodes[i].y);
                shape
            });
            Node {
                id: file.nodes[i].id.clone(),
                at: nodes[i],
                arms: kinds[i].arms.clone(),
                signals: None,
                priority: priority_arms(file, i, &segments),
                flow: file.nodes[i].traffic.as_ref().map_or(1.0, |t| t.flow),
                kind: match (&kinds[i].role, shape) {
                    (_, Some(shape)) => NodeKind::Junction(shape),
                    (Role::Ramps { .. }, _) => NodeKind::Ramps,
                    (Role::End, _) => NodeKind::End,
                    _ => NodeKind::Join,
                },
            }
        })
        .collect();
    let mut network = Network {
        name: file.name.clone(),
        field_level: file.field_level,
        grip: file.grip,
        nodes,
        segments,
        gores,
        links,
        parkings: Vec::new(),
        routes: Vec::new(),
        cars: file.traffic.as_ref().map(|t| t.cars),
        bikes: file.traffic.as_ref().map_or(0, |t| t.bikes),
        people: file.traffic.as_ref().map_or(Vec::new(), |t| {
            t.people.iter().map(|(z, n)| (*z, *n)).collect()
        }),
        yard: None,
        grid: Grid::default(),
        around: Vec::new(),
    };
    add_parkings(file, &mut network, problems);
    check_traffic(file, &network, problems);
    problems.done()?;
    check::geometry(file, &network, problems);
    check::lanes(file, &network, problems);
    problems.done()?;
    let plans = make_plans(file, &network.segments, &network.links, problems);
    problems.done()?;
    for (node, plan) in network.nodes.iter_mut().zip(plans) {
        node.signals = plan;
    }
    network.grid = Grid::new(&network);
    let around = |seg: &Segment| Around::new(&seg.curve, network.field_level);
    network.around = network.segments.iter().map(around).collect();
    super::yard::add(file, &mut network, problems);
    for (i, route) in file.routes.iter().enumerate() {
        if let Some(id) = &route.traffic_route
            && !file.routes.iter().any(|r| r.id == *id)
        {
            problems.add(
                &format!("routes/{i}/traffic_route"),
                format!("tuyến \"{}\"", route.id),
                format!("không có tuyến \"{id}\" cho xe giao thông"),
            );
        }
        match RouteInfo::new(&network, route) {
            Ok(info) => network.routes.push(info),
            Err((sub, reason)) => problems.add(
                &format!("routes/{i}/{sub}"),
                format!("tuyến \"{}\"", route.id),
                reason,
            ),
        }
    }
    problems.done()?;
    Ok(network)
}

fn priority_arms(file: &File, node: usize, segments: &[Segment]) -> Vec<usize> {
    let junction = file.nodes[node].junction.as_ref();
    junction.map_or(Vec::new(), |j| {
        let find = |id: &String| segments.iter().position(|s| s.id == *id);
        j.priority.iter().filter_map(find).collect()
    })
}

/// Các khóa về xe do máy lái: đường ưu tiên và lượng xe ở đầu cụt.
fn check_traffic(file: &File, network: &Network, problems: &mut Problems) {
    for (i, (data, node)) in file.nodes.iter().zip(&network.nodes).enumerate() {
        if let Some(traffic) = &data.traffic {
            if !matches!(node.kind, NodeKind::End) {
                problems.node(
                    file,
                    i,
                    "\"traffic\" chỉ ghi được ở đầu cụt của mạng".into(),
                );
            }
            if !(0.0..=100.0).contains(&traffic.flow) {
                problems.node(file, i, "\"flow\" phải từ 0 tới 100".into());
            }
        }
        let Some(junction) = &data.junction else {
            continue;
        };
        if !junction.priority.is_empty() && junction.signals.is_some() {
            let reason = "nút có đèn thì đèn quyết định, không ghi \"priority\"";
            problems.node(file, i, reason.into());
        }
        for id in &junction.priority {
            let here = |a: &Arm| network.segments[a.segment].id == *id;
            if !node.arms.iter().any(here) {
                let reason = format!("đường ưu tiên: không có đoạn \"{id}\" ở nút này");
                problems.node(file, i, reason);
            }
        }
    }
}

fn set_level(shape: &mut JunctionShape, y: f64) {
    let points = shape
        .corners
        .iter_mut()
        .flat_map(|c| c.edge.iter_mut().map(|e| &mut e.0))
        .chain(&mut shape.outline);
    for p in points {
        p.y = y;
    }
}

fn check_values(file: &File, problems: &mut Problems) {
    if file.format != data::FORMAT || file.version != data::VERSION {
        problems.add(
            "version",
            String::new(),
            format!(
                "cần format \"{}\" bản {}, file ghi \"{}\" bản {}",
                data::FORMAT,
                data::VERSION,
                file.format,
                file.version
            ),
        );
    }
    if file.grip <= 0.0 {
        problems.add("grip", String::new(), "độ bám phải dương".into());
    }
    for (id, section) in &file.sections {
        let mut bad = |reason: &str| {
            problems.add(
                &format!("sections/{id}"),
                format!("mặt cắt \"{id}\""),
                reason.into(),
            );
        };
        let left = section.left.unwrap_or(section.right);
        for side in [section.right, left] {
            if side.lanes > MAX_LANES {
                bad(&format!("nhiều nhất {MAX_LANES} làn mỗi bên"));
            }
            if side.lanes > 0 && !(2.0..=6.0).contains(&side.lane_width) {
                bad("bề rộng làn phải trong khoảng 2-6 m");
            }
            if [side.inner, side.shoulder, side.strip, side.sidewalk]
                .iter()
                .any(|v| *v < 0.0)
            {
                bad("bề rộng không được âm");
            }
            if side.sidewalk > 0.0 && !matches!(side.border, Border::Kerb | Border::Town) {
                bad("vỉa hè cần border là \"kerb\" hoặc \"town\"");
            }
        }
        if section.right.lanes == 0 {
            bad("bên phải phải có ít nhất một làn; đường một chiều thì để bên trái 0 làn");
        }
        if section.median.as_ref().is_some_and(|m| m.half_width < 0.3) {
            bad("dải phân cách phải rộng từ 0,6 m (half_width từ 0,3)");
        }
        if section.speed_kmh <= 0.0 {
            bad("giới hạn tốc độ phải dương");
        }
    }
}

fn resolve(file: &File, problems: &mut Problems) -> Ids {
    let mut node_ids = HashMap::new();
    for (i, n) in file.nodes.iter().enumerate() {
        if node_ids.insert(n.id.as_str(), i).is_some() {
            problems.node(file, i, "trùng tên với một nút khác".into());
        }
    }
    let mut segment_ids = HashMap::new();
    let mut ends = Vec::new();
    let mut arms = vec![Vec::new(); file.nodes.len()];
    for (i, s) in file.segments.iter().enumerate() {
        if segment_ids.insert(s.id.as_str(), i).is_some() || s.id.starts_with('-') {
            problems.segment(
                file,
                i,
                "/id",
                "tên trùng với đoạn khác hoặc bắt đầu bằng dấu trừ".into(),
                None,
            );
        }
        let mut pair = [0, 0];
        for (end, (key, id)) in [("/from", &s.from), ("/to", &s.to)].into_iter().enumerate() {
            match node_ids.get(id.as_str()) {
                Some(&n) => {
                    pair[end] = n;
                    arms[n].push(Arm { segment: i, end });
                }
                None => problems.segment(
                    file,
                    i,
                    key,
                    format!("đoạn hở: không có nút \"{id}\""),
                    None,
                ),
            }
        }
        if s.from == s.to {
            problems.segment(file, i, "/to", "hai đầu là cùng một nút".into(), None);
        }
        if !file.sections.contains_key(&s.section) {
            problems.segment(
                file,
                i,
                "/section",
                format!("không có mặt cắt \"{}\"", s.section),
                None,
            );
        }
        ends.push(pair);
    }
    let mut ramps = vec![Vec::new(); file.nodes.len()];
    for (i, n) in file.nodes.iter().enumerate() {
        if arms[i].is_empty() {
            problems.node(file, i, "không có đoạn nào nối vào".into());
        }
        for (id, lane) in &n.ramps {
            let arm = segment_ids
                .get(id.as_str())
                .and_then(|&s| arms[i].iter().find(|a| a.segment == s));
            match arm {
                Some(&arm) if *lane != 0 => ramps[i].push((arm, *lane)),
                _ => problems.add(
                    &format!("nodes/{i}/ramps/{id}"),
                    node_name(file, i),
                    format!("đường dẫn \"{id}\" không nối vào nút này, hoặc số làn là 0"),
                ),
            }
        }
        if !n.ramps.is_empty() && (arms[i].len() != 2 + n.ramps.len() || n.junction.is_some()) {
            problems.node(
                file,
                i,
                format!(
                    "nút có đường dẫn cần đúng hai đoạn đường chính, đang có {}; và không được là nút giao",
                    arms[i].len() - n.ramps.len()
                ),
            );
        }
    }
    Ids { ends, arms, ramps }
}

fn is_ramp(ids: &Ids, segment: usize) -> bool {
    ids.ramps.iter().flatten().any(|r| r.0.segment == segment)
}

/// Dựng tim của mọi đoạn trừ đường dẫn, và vị trí mọi nút.
fn place_main_lines(
    file: &File,
    ids: &Ids,
    nodes: &mut Vec<Vec3>,
    problems: &mut Problems,
) -> Vec<Option<Segment>> {
    // Đoạn vẽ bằng alignment có chỗ đứng riêng, nút ở hai đầu theo nó.
    let mut curves: Vec<Option<Curve>> = vec![None; file.segments.len()];
    let mut at: Vec<Option<Vec3>> = file.nodes.iter().map(|n| n.at.map(flat)).collect();
    for (i, s) in file.segments.iter().enumerate() {
        let Some(a) = &s.alignment else { continue };
        if !s.points.is_empty() || is_ramp(ids, i) {
            problems.segment(
                file,
                i,
                "/alignment",
                "alignment không dùng chung với points, và không dùng cho đường dẫn".into(),
                None,
            );
            continue;
        }
        let whole: f64 = a.parts.iter().map(|p| p[0]).sum();
        if a.parts.iter().any(|p| p[0] < 1.0) || !(0.0..=whole).contains(&a.origin.s) {
            problems.segment(
                file,
                i,
                "/alignment",
                format!("mỗi phần phải dài từ 1 m và origin.s nằm trong 0..{whole:.0}"),
                None,
            );
            continue;
        }
        let mut curve = Curve::from_alignment(a.initial_radius, &a.parts);
        curve.anchor(
            a.origin.s,
            flat(a.origin.at),
            a.origin.heading_deg.to_radians(),
        );
        for (end, p) in [
            (0, curve.points[0]),
            (1, curve.points[curve.points.len() - 1]),
        ] {
            let n = ids.ends[i][end];
            match at[n] {
                Some(q) if flat_distance(p, q) > 0.02 => problems.segment(
                    file,
                    i,
                    "/alignment",
                    format!(
                        "đoạn hở: đầu đoạn nằm ở ({:.2}, {:.2}), cách nút \"{}\" {:.2} m",
                        p.x,
                        p.z,
                        file.nodes[n].id,
                        flat_distance(p, q)
                    ),
                    Some(p),
                ),
                Some(_) => {}
                None => at[n] = Some(p),
            }
        }
        curves[i] = Some(curve);
    }
    for (i, p) in at.iter().enumerate() {
        match p {
            Some(p) => nodes.push(Vec3::new(p.x, file.nodes[i].y, p.z)),
            None => problems.node(file, i, "thiếu vị trí `at`".into()),
        }
    }
    if !problems.found.is_empty() {
        return Vec::new();
    }
    (0..file.segments.len())
        .map(|i| {
            if is_ramp(ids, i) {
                return None;
            }
            let curve = curves[i].take().or_else(|| {
                let [from, to] = ids.ends[i].map(|n| Vec3::new(nodes[n].x, 0.0, nodes[n].z));
                plan(file, i, from, &[], &[], to, problems)
            })?;
            Some(new_segment(file, ids, i, curve))
        })
        .collect()
}

/// Tim đường qua các đỉnh của file, thêm đỉnh tự sinh ở hai đầu.
fn plan(
    file: &File,
    i: usize,
    from: Vec3,
    first: &[Bend],
    last: &[Bend],
    to: Vec3,
    problems: &mut Problems,
) -> Option<Curve> {
    let s = &file.segments[i];
    let lowest = check::smallest_radius(file.sections[&s.section].class);
    let mut bends = first.to_vec();
    for (j, p) in s.points.iter().enumerate() {
        if p.radius < lowest || p.spiral < 0.0 {
            problems.segment(
                file,
                i,
                &format!("/points/{j}"),
                format!(
                    "bán kính quá nhỏ: {} m, loại đường này cần từ {lowest} m",
                    p.radius
                ),
                Some(flat(p.at)),
            );
            return None;
        }
        bends.push(Bend {
            at: flat(p.at),
            radius: p.radius,
            spiral: p.spiral,
            source: Some(j),
        });
    }
    bends.extend_from_slice(last);
    match through(from, &bends, to) {
        Ok(curve) => Some(curve),
        Err((j, reason)) => {
            let sub = j.map_or(String::new(), |j| format!("/points/{j}"));
            let at = j.map_or(from, |j| flat(s.points[j].at));
            problems.segment(file, i, &sub, reason, Some(at));
            None
        }
    }
}

fn new_segment(file: &File, ids: &Ids, i: usize, curve: Curve) -> Segment {
    let s = &file.segments[i];
    let section = &file.sections[&s.section];
    let median = section.median.as_ref().map_or(0.0, |m| m.half_width);
    let left = section.left.unwrap_or(section.right);
    let mut speeds = vec![(0.0, s.speed_kmh.unwrap_or(section.speed_kmh))];
    speeds.extend(s.speeds.iter().map(|v| (v[0], v[1])));
    let highway = section.class != Class::Street;
    let divided = section.median.is_some() || left.lanes == 0;
    Segment {
        id: s.id.clone(),
        name: s.name.clone(),
        class: section.class,
        surface: section.surface,
        from: ids.ends[i][0],
        to: ids.ends[i][1],
        curve,
        sides: [section.right, left].map(|side| SideShape::new(SideSpec::new(&side, median))),
        median: section.median.as_ref().map(|m| m.kind),
        center_line: section.markings.center.unwrap_or(if divided {
            CenterLine::None
        } else {
            CenterLine::YellowDashed
        }),
        lane_line: section.markings.lanes.unwrap_or(LaneLine::Dashed),
        edge_line: section.markings.edge.unwrap_or(if highway {
            LaneLine::Solid
        } else {
            LaneLine::None
        }),
        verge: section.verge,
        speeds,
        min_kmh: section.min_kmh,
        ends: [SegmentEnd::default(); 2],
        zone: s.zone,
        bridges: s.bridges.clone(),
        slots: s
            .slots
            .iter()
            .map(|slot| Slot {
                id: slot.id.clone(),
                kind: slot.kind.clone(),
                s: slot.s,
                side: slot.side,
                offset: slot.offset,
                direction: slot.direction,
                signs: slot.signs.clone(),
                size: slot.size.clone(),
                mount: slot.mount.clone(),
            })
            .collect(),
    }
}

enum Role {
    End,
    Join,
    Junction,
    /// `wide` là đoạn chính có làn phụ, `narrow` là đoạn kia.
    Ramps {
        wide: Arm,
        narrow: Arm,
    },
}

struct Kind {
    role: Role,
    arms: Vec<Arm>,
}

fn classify(
    file: &File,
    ids: &Ids,
    segments: &[Option<Segment>],
    problems: &mut Problems,
) -> Vec<Kind> {
    let mut out = Vec::new();
    for (i, node) in file.nodes.iter().enumerate() {
        let arms = ids.arms[i].clone();
        let mains: Vec<Arm> = arms
            .iter()
            .copied()
            .filter(|a| ids.ramps[i].iter().all(|r| r.0 != *a))
            .collect();
        let heading = |a: Arm| {
            segments[a.segment].as_ref().map(|s| {
                let turn = if a.end == 0 { 0.0 } else { PI };
                s.curve.heading(if a.end == 0 { 0.0 } else { s.length() }) + turn
            })
        };
        let role = if !ids.ramps[i].is_empty() {
            let has = |a: &Arm, lane: i32| {
                segments[a.segment]
                    .as_ref()
                    .is_some_and(|s| s.lanes(lane) >= lane.unsigned_abs() as usize)
            };
            let lane = ids.ramps[i][0].1;
            let (a, b) = (mains[0], mains[1]);
            if a.end == b.end {
                problems.node(
                    file,
                    i,
                    "hai đoạn đường chính phải cùng chiều: một đoạn kết thúc, một đoạn bắt đầu ở nút này".into(),
                );
                continue;
            }
            match (has(&a, lane), has(&b, lane)) {
                (true, false) => Role::Ramps { wide: a, narrow: b },
                (false, true) => Role::Ramps { wide: b, narrow: a },
                _ => {
                    problems.node(
                        file,
                        i,
                        format!("làn không nối: làn {lane} phải có ở một trong hai đoạn đường chính và không có ở đoạn kia"),
                    );
                    continue;
                }
            }
        } else if node.junction.is_some() || arms.len() > 2 {
            if arms.len() < 2 {
                problems.node(file, i, "nút giao cần ít nhất hai đoạn".into());
            }
            Role::Junction
        } else if arms.len() == 1 {
            Role::End
        } else {
            Role::Join
        };
        if matches!(role, Role::Join | Role::Ramps { .. })
            && let (Some(a), Some(b)) = (heading(mains[0]), heading(mains[1]))
        {
            let kink = wrap(a - b - PI).to_degrees().abs();
            if kink > 0.5 {
                problems.node(
                    file,
                    i,
                    format!(
                        "hai đoạn gặp nhau gãy góc {kink:.1}°: dời điểm để hai đoạn thẳng hàng ở nút, hoặc thêm \"junction\": {{}}"
                    ),
                );
            }
        }
        out.push(Kind { role, arms });
    }
    out
}

struct RampEnd {
    node: usize,
    ramp: Arm,
    wide: Arm,
    narrow: Arm,
    side: usize,
}

/// Dựng các đường dẫn: đầu gắn vào đường chính được tính từ vị trí của làn nó nối vào.
fn add_ramps(
    file: &File,
    ids: &Ids,
    nodes: &[Vec3],
    kinds: &[Kind],
    segments: &mut [Option<Segment>],
    problems: &mut Problems,
) -> Vec<RampEnd> {
    let mut attached = Vec::new();
    let mut anchors: HashMap<(usize, usize), (Vec3, f64)> = HashMap::new();
    // Mặt cắt hai đoạn nối nhau khác nhau thì đoạn nhiều làn hơn tự vuốt.
    for (i, kind) in kinds.iter().enumerate() {
        match &kind.role {
            Role::Join => blend_join(file, kind.arms[0], kind.arms[1], None, segments),
            Role::Ramps { wide, narrow } => {
                let side = side_of(ids.ramps[i][0].1);
                blend_join(file, *wide, *narrow, Some(side), segments);
            }
            _ => {}
        }
    }
    for (node, kind) in kinds.iter().enumerate() {
        let Role::Ramps { wide, narrow } = kind.role else {
            continue;
        };
        for &(ramp, lane) in &ids.ramps[node] {
            let section = &file.sections[&file.segments[ramp.segment].section];
            let ramp_lanes = section.right.lanes;
            let side = side_of(lane);
            let Some(main) = segments[wide.segment].as_ref() else {
                continue;
            };
            let first = lane.unsigned_abs() as usize;
            let narrow_lanes = segments[narrow.segment]
                .as_ref()
                .map_or(0, |s| s.lanes(lane));
            // Xe trên đường dẫn đi vào nút thì nhập vào đoạn rộng ở phía trước, đi ra thì đoạn rộng ở phía sau.
            let merges = ramp.end == 1;
            let flows_out = wide.incoming() != lane.signum();
            let reason = if section.left.is_none_or(|l| l.lanes > 0) {
                Some("đường dẫn phải là đường một chiều (left.lanes = 0)".to_owned())
            } else if first + ramp_lanes - 1 != main.lanes(lane) || narrow_lanes + 1 != first {
                Some(format!(
                    "làn không nối: đường dẫn {ramp_lanes} làn nối từ làn {first}, đường chính có {narrow_lanes} rồi {} làn",
                    main.lanes(lane)
                ))
            } else if merges != flows_out {
                Some("đường dẫn chạy ngược chiều với làn nó nối vào".to_owned())
            } else {
                None
            };
            if let Some(reason) = reason {
                problems.add_at(
                    &format!("nodes/{node}/ramps"),
                    format!(
                        "đường dẫn \"{}\" ở {}",
                        file.segments[ramp.segment].id,
                        node_name(file, node)
                    ),
                    reason,
                    Some(nodes[node]),
                );
                continue;
            }
            let s = main.from_end(wide.end, 0.0);
            let sign = sign_of(side);
            let boundary = main.side_at(s, side).bound(first - 1);
            let heading = main.curve.heading(s) + if side == RIGHT { 0.0 } else { PI };
            let median = section.median.as_ref().map_or(0.0, |m| m.half_width);
            let at = main
                .curve
                .at(s, sign * (boundary - median - section.right.inner));
            anchors.insert((ramp.segment, ramp.end), (at, heading));
            attached.push(RampEnd {
                node,
                ramp,
                wide,
                narrow,
                side,
            });
        }
    }
    if !problems.found.is_empty() {
        return attached;
    }
    for i in 0..file.segments.len() {
        if !is_ramp(ids, i) {
            continue;
        }
        let lead = file.segments[i].lead.unwrap_or_default();
        let mut first = Vec::new();
        let mut last = Vec::new();
        let mut ends = [Vec3::ZERO; 2];
        for end in [0, 1] {
            if let Some((at, heading)) = anchors.get(&(i, end)) {
                ends[end] = *at;
                let away = if end == 0 { 1.0 } else { -1.0 };
                let bend = Bend {
                    at: *at + direction(*heading) * (away * lead.length),
                    radius: lead.radius,
                    spiral: lead.spiral,
                    source: None,
                };
                if end == 0 { &mut first } else { &mut last }.push(bend);
            } else {
                let n = nodes[ids.ends[i][end]];
                ends[end] = Vec3::new(n.x, 0.0, n.z);
            }
        }
        let Some(curve) = plan(file, i, ends[0], &first, &last, ends[1], problems) else {
            continue;
        };
        let mut ramp = new_segment(file, ids, i, curve);
        for end in [0, 1] {
            let Some(a) = attached.iter().find(|a| a.ramp == Arm { segment: i, end }) else {
                continue;
            };
            // Mép phải của đường dẫn vuốt về đúng mép của làn phụ mà nó nối vào.
            let Some(main) = segments[a.wide.segment].as_ref() else {
                continue;
            };
            let target = &main.sides[a.side].own;
            let own = &ramp.sides[RIGHT].own;
            let n = own.widths.len();
            let other = SideSpec {
                median: own.median,
                inner: own.inner,
                widths: target.widths[target.widths.len() - n..].to_vec(),
                shoulder: target.shoulder,
                strip: target.strip,
                border: own.border,
                sidewalk: own.sidewalk,
            };
            let length = taper(file, i, ramp.class, false).min(ramp.length() * 0.4);
            ramp.sides[RIGHT].blends[end] = Some(Blend { length, other });
        }
        segments[i] = Some(ramp);
    }
    for a in &attached {
        if let Some(main) = segments[a.wide.segment].as_mut() {
            let narrow = main.lanes(if a.side == RIGHT { 1 } else { -1 })
                - file.sections[&file.segments[a.ramp.segment].section]
                    .right
                    .lanes;
            main.sides[a.side].auxiliary = Some(narrow + 1);
        }
    }
    attached
}

fn taper(file: &File, i: usize, class: Class, lanes_change: bool) -> f64 {
    file.segments[i]
        .taper
        .unwrap_or(match (class, lanes_change) {
            (Class::Expressway, true) => 70.0,
            (Class::Expressway, false) => 50.0,
            (Class::Ramp, _) => 40.0,
            (Class::Street, _) => 25.0,
        })
}

/// Hai đoạn nối nhau: mỗi bên, đoạn nhiều làn hơn vuốt về mặt cắt của đoạn kia. `skip` là bên có đường dẫn, không vuốt.
fn blend_join(file: &File, a: Arm, b: Arm, skip: Option<usize>, segments: &mut [Option<Segment>]) {
    for right in [true, false] {
        // Bên tay phải của nhánh này là bên tay trái của nhánh kia khi cùng đứng ở nút nhìn ra.
        let side_a = if right {
            a.right_side()
        } else {
            1 - a.right_side()
        };
        let side_b = if right {
            1 - b.right_side()
        } else {
            b.right_side()
        };
        if skip == Some(side_a) {
            continue;
        }
        let (Some(sa), Some(sb)) = (&segments[a.segment], &segments[b.segment]) else {
            continue;
        };
        let (own_a, own_b) = (sa.sides[side_a].own.clone(), sb.sides[side_b].own.clone());
        if own_a == own_b {
            continue;
        }
        let (na, nb) = (own_a.widths.len(), own_b.widths.len());
        let (arm, side, other) = if na > nb || (na == nb && a.segment > b.segment) {
            (a, side_a, own_b)
        } else {
            (b, side_b, own_a)
        };
        if let Some(seg) = segments[arm.segment].as_mut() {
            let length = taper(file, arm.segment, seg.class, na != nb).min(seg.length() * 0.45);
            seg.sides[side].blends[arm.end] = Some(Blend { length, other });
        }
    }
}

/// Cắt các nhánh ở mép nút giao và dựng đa giác mặt nút.
fn cut_junctions(
    file: &File,
    kinds: &[Kind],
    segments: &mut [Segment],
    problems: &mut Problems,
) -> Vec<Option<JunctionShape>> {
    let mut shapes: Vec<Option<JunctionShape>> = Vec::new();
    for (i, kind) in kinds.iter().enumerate() {
        shapes.push(None);
        if !matches!(kind.role, Role::Junction) {
            continue;
        }
        let spec = file.nodes[i].junction.clone().unwrap_or_default();
        let arms = &kind.arms;
        let headings: Vec<f64> = arms
            .iter()
            .map(|a| lanes::incoming_heading(segments, *a) + PI)
            .collect();
        let n = arms.len();
        // Khoảng cách từ tim tới (mép nhựa, mép vỉa hè) ở tay phải và tay trái khi nhìn ra.
        let reach = |a: Arm, right: bool| {
            let seg = &segments[a.segment];
            let side = if right {
                a.right_side()
            } else {
                1 - a.right_side()
            };
            let at = seg.side_at(seg.from_end(a.end, 0.0), side);
            (at.edge, at.walk, seg.sides[side].own.border)
        };
        let mut cuts = vec![3.0_f64; n];
        for k in 0..n {
            let next = (k + 1) % n;
            let turn = (headings[next] - headings[k]).rem_euclid(2.0 * PI);
            let (a, b) = (reach(arms[k], true), reach(arms[next], false));
            if turn < 20_f64.to_radians() || (n == 2 && turn > 340_f64.to_radians()) {
                problems.node(
                    file,
                    i,
                    format!(
                        "chồng lấn: đoạn \"{}\" và \"{}\" chỉ lệch nhau {:.0}°, cần ít nhất 20°",
                        segments[arms[k].segment].id,
                        segments[arms[next].segment].id,
                        turn.to_degrees()
                    ),
                );
                continue;
            }
            let both_walk = a.1 > a.0 && b.1 > b.0;
            if both_walk && spec.corner_radius < (a.1 - a.0).max(b.1 - b.0) + 0.5 {
                problems.node(
                    file,
                    i,
                    format!(
                        "bán kính quá nhỏ: corner_radius {} m phải hơn bề rộng vỉa hè ít nhất 0,5 m",
                        spec.corner_radius
                    ),
                );
                continue;
            }
            if turn.to_degrees() > 175.0 {
                continue;
            }
            // Hai mép cắt nhau cách nút bao xa, đo dọc từng nhánh; cộng chỗ để vuốt góc.
            let meet = |own: f64, other: f64| (other + own * turn.cos()) / turn.sin();
            let round = spec.corner_radius / (turn / 2.0).tan();
            let walks = |own: f64, other: f64| {
                if both_walk {
                    meet(own, other) + 0.2
                } else {
                    0.0
                }
            };
            cuts[k] = cuts[k].max(meet(a.0, b.0) + round).max(walks(a.1, b.1));
            cuts[next] = cuts[next].max(meet(b.0, a.0) + round).max(walks(b.1, a.1));
        }
        for (k, arm) in arms.iter().enumerate() {
            // Nhích thêm một chút để cung tròn không bắt đầu đúng ở mép cắt.
            set_cut(
                &mut segments[arm.segment],
                arm.end,
                cuts[k] + 0.1,
                spec.crosswalks,
            );
        }
        shapes[i] = Some(JunctionShape {
            outline: Vec::new(),
            corners: Vec::new(),
            crosswalks: spec.crosswalks,
        });
    }
    // Cắt đủ cả hai đầu rồi mới kiểm độ dài và độ thẳng.
    for (i, seg) in segments.iter().enumerate() {
        let need: f64 = seg.ends.iter().map(|e| e.mark.max(e.cut)).sum();
        if need > seg.length() - 5.0 {
            problems.segment(
                file,
                i,
                "",
                format!(
                    "đoạn quá ngắn: dài {:.1} m mà hai nút giao đã chiếm {need:.1} m",
                    seg.length()
                ),
                Some(seg.curve.point(seg.length() / 2.0)),
            );
            continue;
        }
        for (end, e) in seg.ends.iter().enumerate() {
            if e.cut == 0.0 {
                continue;
            }
            let flat_to = seg.from_end(end, e.cut + FLAT_BEYOND);
            let edge = seg.from_end(end, 0.0);
            let bend = wrap(seg.curve.heading(flat_to) - seg.curve.heading(edge));
            if bend.abs() > 1e-4 {
                problems.segment(
                    file,
                    i,
                    "",
                    format!(
                        "đoạn cong ngay trong nút \"{}\": cần thẳng ít nhất {:.1} m tính từ nút",
                        file.nodes[[seg.from, seg.to][end]].id,
                        e.cut + FLAT_BEYOND
                    ),
                    Some(seg.curve.point(flat_to)),
                );
            }
        }
    }
    if !problems.found.is_empty() {
        return shapes;
    }
    for (i, kind) in kinds.iter().enumerate() {
        let Some(shape) = &mut shapes[i] else {
            continue;
        };
        let radius = file.nodes[i]
            .junction
            .clone()
            .unwrap_or_default()
            .corner_radius;
        build_outline(shape, &kind.arms, radius, segments);
    }
    shapes
}

fn set_cut(seg: &mut Segment, end: usize, cut: f64, crosswalks: bool) {
    let incoming = if end == 1 { RIGHT } else { LEFT };
    let mut mark = cut + 0.3;
    let mut crosswalk = None;
    if crosswalks {
        let from = cut + CROSSWALK_GAP;
        crosswalk = Some((from, from + CROSSWALK_WIDTH));
        mark = from + CROSSWALK_WIDTH + STOP_GAP;
    }
    let stop = (seg.sides[incoming].lanes() > 0).then_some(mark + STOP_WIDTH / 2.0);
    seg.ends[end] = SegmentEnd {
        cut,
        mark: mark + STOP_WIDTH,
        stop,
        crosswalk,
        skew: None,
    };
}

fn build_outline(shape: &mut JunctionShape, arms: &[Arm], radius: f64, segments: &[Segment]) {
    struct Edge {
        at: Vec3,
        out: f64,
        walk: f64,
        border: Border,
        verge: bool,
    }
    let edge = |a: Arm, right: bool| {
        let seg = &segments[a.segment];
        let side = if right {
            a.right_side()
        } else {
            1 - a.right_side()
        };
        let s = seg.from_end(a.end, seg.ends[a.end].cut);
        let at = seg.side_at(s, side);
        Edge {
            at: seg.curve.at(s, sign_of(side) * at.edge),
            out: seg.curve.heading(s) + if a.end == 0 { 0.0 } else { PI },
            walk: at.walk - at.edge,
            border: seg.sides[side].own.border,
            verge: seg.verge,
        }
    };
    for k in 0..arms.len() {
        let a = edge(arms[k], true);
        let b = edge(arms[(k + 1) % arms.len()], false);
        let points = corner_points(a.at, a.out + PI, b.at, b.out, radius);
        shape.outline.extend(points.iter().map(|p| p.0));
        shape.corners.push(Corner {
            edge: points,
            widths: [a.walk, b.walk],
            sidewalk: a.border == Border::Kerb && b.border == Border::Kerb,
            verge: a.verge && b.verge,
            radius,
        });
    }
}

/// Mép đường ở một góc: từ `a` đi theo hướng `ha` vào nút, vuốt cung tròn, ra `b` theo hướng `hb`.
/// Đi như vậy thì phía ngoài đường luôn ở bên trái.
fn corner_points(a: Vec3, ha: f64, b: Vec3, hb: f64, radius: f64) -> Vec<(Vec3, Vec3)> {
    let turn = wrap(hb - ha);
    let outside = |h: f64| right_of(h) * -1.0;
    let gap = b - a;
    let mut out = vec![(a, outside(ha))];
    if turn.abs() > 1e-3 {
        let ahead = right_of(hb).dot(gap) / right_of(hb).dot(direction(ha));
        let behind = right_of(ha).dot(gap) / right_of(ha).dot(direction(hb));
        let wanted = radius * (turn.abs() / 2.0).tan();
        if turn < 0.0 && ahead > 0.0 && behind > 0.0 {
            let t = wanted.min(ahead).min(behind);
            let r = t / (turn.abs() / 2.0).tan();
            let start = a + direction(ha) * (ahead - t);
            let center = start + outside(ha) * r;
            // Sai lệch của dây cung so với cung dưới 1 cm.
            let n = (turn.abs() / (2.0 * (1.0 - 0.01 / r.max(0.5)).acos()))
                .ceil()
                .max(2.0) as usize;
            for i in 0..=n {
                let h = ha + turn * i as f64 / n as f64;
                let p = center - outside(h) * r;
                if flat_distance(p, out[out.len() - 1].0) > 1e-3 && flat_distance(p, b) > 1e-3 {
                    out.push((p, outside(h)));
                }
            }
        } else {
            // Góc lồi hoặc gần thẳng: một đường cong trơn giữa hai mép.
            let c = Curve::joining(a, ha, b, hb);
            for i in 1..c.points.len() - 1 {
                out.push((c.points[i], outside(c.headings[i])));
            }
        }
    }
    out.push((b, outside(hb)));
    out
}

/// Tìm mũi tách của từng đường dẫn và cắt mặt đường của nó ở đó.
fn find_noses(
    file: &File,
    attached: Vec<RampEnd>,
    segments: &mut [Segment],
    problems: &mut Problems,
) -> Vec<Gore> {
    let mut out = Vec::new();
    for a in attached {
        let mut gore = Gore {
            node: a.node,
            main: a.narrow,
            side: a.side,
            ramp: a.ramp,
            nose: 0.0,
        };
        let main = &segments[a.narrow.segment];
        let place = format!(
            "đường dẫn \"{}\" ở nút \"{}\"",
            file.segments[a.ramp.segment].id, file.nodes[a.node].id
        );
        let key = format!("segments/{}", a.ramp.segment);
        let longest = main.length() - main.ends[1 - a.narrow.end].cut - 5.0;
        let mut d = 0.5;
        while d < longest {
            let s = main.from_end(a.narrow.end, d);
            let at = main.side_at(s, a.side);
            let Some(((_, line), (_, edge))) = ramp_offset(segments, &gore, s, RampLine::Reference)
                .zip(ramp_offset(segments, &gore, s, RampLine::LeftEdge))
            else {
                break;
            };
            let inner = segments[a.ramp.segment].side_at(0.0, RIGHT).inner_line();
            if line + inner < at.outer_line() - 0.3 {
                problems.add_at(
                    &key,
                    place.clone(),
                    format!(
                        "chồng lấn: lấn vào làn của đoạn \"{}\" tại lý trình {s:.0}; giảm lead.length hoặc dời điểm ra xa",
                        main.id
                    ),
                    Some(main.curve.at(s, sign_of(a.side) * line)),
                );
                break;
            }
            if edge >= at.edge + NOSE_GAP {
                gore.nose = d;
                break;
            }
            d += 0.5;
        }
        if gore.nose == 0.0 {
            if problems.found.is_empty() {
                problems.add_at(
                    &key,
                    place,
                    format!(
                        "không tách hẳn khỏi đoạn \"{}\" trong {longest:.0} m; cho đường dẫn đi xa ra hoặc kéo dài đoạn đó",
                        main.id
                    ),
                    Some(main.curve.point(main.from_end(a.narrow.end, 0.0))),
                );
            }
            continue;
        }
        let s = main.from_end(gore.main.end, gore.nose);
        let left = ramp_offset(segments, &gore, s, RampLine::LeftEdge);
        let right = ramp_offset(segments, &gore, s, RampLine::RightEdge);
        if let (Some((left, _)), Some((right, _))) = (left, right) {
            let ramp = &mut segments[gore.ramp.segment];
            let length = ramp.length();
            // Hàng đỉnh thẳng đầu tiên cách hàng chéo một mét, để giữa chúng không có tam giác suy biến.
            let far = 1.0
                + if gore.ramp.end == 1 {
                    length - left.min(right)
                } else {
                    left.max(right)
                };
            ramp.ends[gore.ramp.end] = SegmentEnd {
                cut: far,
                mark: 0.0,
                stop: None,
                crosswalk: None,
                skew: Some(Skew {
                    left,
                    right,
                    height: 0.0,
                }),
            };
        }
        out.push(gore);
    }
    out
}

fn set_heights(
    file: &File,
    ids: &Ids,
    nodes: &[Vec3],
    kinds: &[Kind],
    gores: &[Gore],
    segments: &mut [Segment],
    problems: &mut Problems,
) {
    // Đường chính trước, vì đường dẫn lấy cao độ của nó ở chỗ nhập.
    let order: Vec<usize> = (0..segments.len())
        .filter(|i| !is_ramp(ids, *i))
        .chain((0..segments.len()).filter(|i| is_ramp(ids, *i)))
        .collect();
    for i in order {
        let length = segments[i].length();
        // (lý trình, cao độ, độ dốc)
        let mut stops: Vec<(f64, f64, f64)> = Vec::new();
        let mut tail: Vec<(f64, f64, f64)> = Vec::new();
        for end in [0, 1] {
            let node = ids.ends[i][end];
            let y = nodes[node].y;
            let gore = gores.iter().find(|g| g.ramp == Arm { segment: i, end });
            let mut points = Vec::new();
            if let Some(g) = gore {
                let u = segments[i].from_end(end, segments[i].ends[end].cut);
                let (h, slope) = main_height(segments, g, u);
                points.push((u, h, slope));
            } else {
                points.push((segments[i].from_end(end, 0.0), y, 0.0));
                if matches!(kinds[node].role, Role::Junction) {
                    let d = segments[i].ends[end].cut + FLAT_BEYOND;
                    points.push((segments[i].from_end(end, d), y, 0.0));
                }
            }
            if end == 0 {
                stops.extend(points);
            } else {
                tail.extend(points.into_iter().rev());
            }
        }
        for (j, p) in file.segments[i].profile.iter().enumerate() {
            let sub = format!("/profile/{j}");
            let before = stops[stops.len() - 1].0;
            if !matches!(p.len(), 2 | 3) || p[0] <= before || p[0] >= tail[0].0 {
                problems.segment(
                    file,
                    i,
                    &sub,
                    format!(
                        "điểm cao độ cần dạng [lý trình, cao độ] hoặc thêm độ dốc %, lý trình tăng dần trong khoảng {before:.0}..{:.0}",
                        tail[0].0
                    ),
                    None,
                );
                break;
            }
            stops.push((p[0], p[1], p.get(2).map_or(0.0, |g| g / 100.0)));
        }
        stops.extend(tail);
        let gore_of = |s: f64| {
            gores.iter().find(|g| {
                g.ramp.segment == i
                    && if g.ramp.end == 0 {
                        s < segments[i].ends[0].cut
                    } else {
                        s > length - segments[i].ends[1].cut
                    }
            })
        };
        let step = segments[i].curve.step;
        let heights: Vec<f64> = (0..segments[i].curve.points.len())
            .map(|j| {
                let s = j as f64 * step;
                match gore_of(s) {
                    Some(g) => main_height(segments, g, s).0,
                    None => height(&stops, s),
                }
            })
            .collect();
        for (p, y) in segments[i].curve.points.iter_mut().zip(heights) {
            p.y = y;
        }
        for g in gores.iter().filter(|g| g.ramp.segment == i) {
            let main = &segments[g.main.segment];
            let y = main.curve.point(main.from_end(g.main.end, g.nose)).y;
            if let Some(skew) = &mut segments[i].ends[g.ramp.end].skew {
                skew.height = y;
            }
        }
    }
}

/// Cao độ và độ dốc (theo chiều đường dẫn) của đường chính ở ngang lý trình `u` của đường dẫn.
fn main_height(segments: &[Segment], g: &Gore, u: f64) -> (f64, f64) {
    let ramp = &segments[g.ramp.segment];
    let main = &segments[g.main.segment];
    let p = ramp.curve.point(u);
    let far = main.from_end(g.main.end, (g.nose + 30.0).min(main.length()));
    let near = main.from_end(g.main.end, 0.0);
    let (s, _) = main.curve.project(p, near.min(far), near.max(far));
    let same = wrap(ramp.curve.heading(u) - main.curve.heading(s)).abs() < PI / 2.0;
    let slope = main.curve.grade(s);
    (main.curve.point(s).y, if same { slope } else { -slope })
}

/// Cao độ đi trơn qua các điểm; độ dốc ở mỗi điểm đúng như đã cho.
fn height(stops: &[(f64, f64, f64)], s: f64) -> f64 {
    let i = stops
        .iter()
        .position(|p| s <= p.0)
        .unwrap_or(stops.len() - 1)
        .max(1);
    let ((s0, y0, g0), (s1, y1, g1)) = (stops[i - 1], stops[i]);
    let length = (s1 - s0).max(1e-9);
    let t = ((s - s0) / length).clamp(0.0, 1.0);
    let bump = g0 * t * (1.0 - t) * (1.0 - t) - g1 * t * t * (1.0 - t);
    y0 + (y1 - y0) * super::shape::smooth(t) + bump * length
}

fn make_links(
    file: &File,
    ids: &Ids,
    kinds: &[Kind],
    segments: &[Segment],
    problems: &mut Problems,
) -> Vec<Link> {
    let mut out = Vec::new();
    for (node, kind) in kinds.iter().enumerate() {
        let id = |arm: Arm, sign: i32, i: usize| LaneId {
            segment: arm.segment,
            lane: sign * i as i32,
        };
        // Các làn cùng số đi thẳng từ đoạn này sang đoạn kia.
        let through = |a: Arm, b: Arm, out: &mut Vec<Link>| {
            for (from, to) in [(a, b), (b, a)] {
                let (sf, st) = (from.incoming(), -to.incoming());
                let n = segments[from.segment]
                    .lanes(sf)
                    .min(segments[to.segment].lanes(st));
                out.extend((1..=n).map(|i| Link {
                    from: id(from, sf, i),
                    to: id(to, st, i),
                    node,
                    turn: Turn::Through,
                    curve: None,
                }));
            }
        };
        match &kind.role {
            Role::End => {}
            Role::Join => through(kind.arms[0], kind.arms[1], &mut out),
            Role::Ramps { wide, narrow } => {
                through(*wide, *narrow, &mut out);
                for &(ramp, lane) in &ids.ramps[node] {
                    for i in 0..segments[ramp.segment].lanes(1) {
                        let on_ramp = id(ramp, 1, i + 1);
                        let on_main = LaneId {
                            segment: wide.segment,
                            lane: lane + lane.signum() * i as i32,
                        };
                        let merges = ramp.end == 1;
                        out.push(Link {
                            from: if merges { on_ramp } else { on_main },
                            to: if merges { on_main } else { on_ramp },
                            node,
                            turn: if merges { Turn::Merge } else { Turn::Diverge },
                            curve: None,
                        });
                    }
                }
            }
            Role::Junction => {
                let arm_of =
                    |segment: usize| kind.arms.iter().copied().find(|a| a.segment == segment);
                let given = file.nodes[node]
                    .junction
                    .as_ref()
                    .and_then(|j| j.links.as_ref());
                let pairs = match given {
                    None => lanes::default_links(segments, &kind.arms),
                    Some(list) => given_links(file, node, list, segments, &arm_of, problems),
                };
                for (from, to, turn) in pairs {
                    let (Some(a), Some(b)) = (arm_of(from.segment), arm_of(to.segment)) else {
                        continue;
                    };
                    out.push(Link {
                        from,
                        to,
                        node,
                        turn,
                        curve: Some({
                            let mut c = lanes::link_curve(segments, (from, a), (to, b));
                            for p in &mut c.points {
                                p.y = file.nodes[node].y;
                            }
                            c
                        }),
                    });
                }
            }
        }
    }
    out
}

/// Đọc chu kỳ đèn của các nút: đổi tên đoạn ra số thứ tự, và không cho hai luồng cắt nhau xanh cùng lúc.
fn make_plans(
    file: &File,
    segments: &[Segment],
    links: &[Link],
    problems: &mut Problems,
) -> Vec<Option<Plan>> {
    let mut out = Vec::new();
    for (node, data) in file.nodes.iter().enumerate() {
        let Some(signals) = data.junction.as_ref().and_then(|j| j.signals.as_ref()) else {
            out.push(None);
            continue;
        };
        let key = format!("nodes/{node}/junction/signals");
        let mut bad = |sub: &str, reason: String| {
            problems.add(&format!("{key}{sub}"), node_name(file, node), reason);
        };
        // Các luồng có thật ở nút này.
        let mut moves: Vec<Movement> = Vec::new();
        for l in links.iter().filter(|l| l.node == node) {
            if !moves.contains(&(l.from.segment, l.turn)) {
                moves.push((l.from.segment, l.turn));
            }
        }
        if signals.phases.is_empty()
            || !(3.0..=6.0).contains(&signals.yellow)
            || !(0.0..=10.0).contains(&signals.all_red)
        {
            bad(
                "",
                "đèn: cần ít nhất một pha, yellow 3-6 giây, all_red 0-10 giây".into(),
            );
        }
        let phase_moves = |phase: &data::SignalPhase| -> Vec<Movement> {
            moves
                .iter()
                .copied()
                .filter(|(segment, turn)| {
                    let id = &segments[*segment].id;
                    let special = |p: &data::SignalPhase| {
                        p.arms.contains(id) && p.turns.iter().any(|t| t == turn.name())
                    };
                    phase.arms.contains(id)
                        && if phase.turns.is_empty() {
                            !signals.phases.iter().any(special)
                        } else {
                            special(phase)
                        }
                })
                .collect()
        };
        let mut phases = Vec::new();
        for (i, phase) in signals.phases.iter().enumerate() {
            let sub = format!("/phases/{i}");
            if phase.green < MIN_GREEN {
                bad(&sub, format!("đèn: xanh ít nhất {MIN_GREEN} giây"));
            }
            for arm in &phase.arms {
                if !moves.iter().any(|(s, _)| segments[*s].id == *arm) {
                    bad(
                        &sub,
                        format!("đèn: không có xe nào từ đoạn \"{arm}\" đi vào nút này"),
                    );
                }
            }
            for turn in &phase.turns {
                if Turn::from_name(turn).is_none() {
                    bad(&sub, format!("đèn: không có hướng \"{turn}\""));
                }
            }
            let green = phase_moves(phase);
            if green.is_empty() {
                bad(&sub, "đèn: pha không cho luồng nào đi".into());
            }
            let on = |l: &&Link| l.node == node && green.contains(&(l.from.segment, l.turn));
            let mut told = false;
            for a in links.iter().filter(on) {
                for b in links.iter().filter(on) {
                    if !told && a.from.segment < b.from.segment && lanes::cross(a, b) {
                        told = true;
                        let name = |l: &Link| {
                            format!("\"{}\" {}", segments[l.from.segment].id, l.turn.name())
                        };
                        bad(
                            &sub,
                            format!("đèn: {} và {} cắt nhau mà cùng xanh", name(a), name(b)),
                        );
                    }
                }
            }
            phases.push(Phase {
                green: phase.green,
                moves: green,
            });
        }
        out.push(Some(Plan {
            offset: signals.offset,
            yellow: signals.yellow,
            all_red: signals.all_red,
            phases,
        }));
    }
    out
}

fn given_links(
    file: &File,
    node: usize,
    list: &[data::LaneLinkData],
    segments: &[Segment],
    arm_of: &dyn Fn(usize) -> Option<Arm>,
    problems: &mut Problems,
) -> Vec<(LaneId, LaneId, Turn)> {
    let mut out = Vec::new();
    for (j, link) in list.iter().enumerate() {
        let find = |(id, lane): &(String, i32), incoming: bool| {
            let segment = segments.iter().position(|s| s.id == *id)?;
            let arm = arm_of(segment)?;
            let sign = if incoming {
                arm.incoming()
            } else {
                -arm.incoming()
            };
            let exists = lane.signum() == sign
                && lane.unsigned_abs() as usize <= segments[segment].lanes(sign);
            exists.then_some((
                LaneId {
                    segment,
                    lane: *lane,
                },
                arm,
            ))
        };
        match (find(&link.from, true), find(&link.to, false)) {
            (Some((from, a)), Some((to, b))) => {
                out.push((from, to, lanes::turn_between(segments, a, b)));
            }
            (from, _) => {
                let ((id, lane), way) = if from.is_none() {
                    (&link.from, "đi vào")
                } else {
                    (&link.to, "đi ra khỏi")
                };
                problems.add(
                    &format!("nodes/{node}/junction/links/{j}"),
                    node_name(file, node),
                    format!("làn không nối: đoạn \"{id}\" không có làn {lane} {way} nút này"),
                );
            }
        }
    }
    out
}

fn add_parkings(file: &File, network: &mut Network, problems: &mut Problems) {
    for (i, p) in file.parkings.iter().enumerate() {
        let mut bad = |reason: String| {
            problems.add(
                &format!("parkings/{i}"),
                format!("bãi đỗ \"{}\"", p.id),
                reason,
            );
        };
        let Some(segment) = network.segment_index(&p.segment) else {
            bad(format!("không có đoạn \"{}\"", p.segment));
            continue;
        };
        let side = match p.side {
            data::SlotSide::Right => RIGHT,
            data::SlotSide::Left => LEFT,
            data::SlotSide::Median => {
                bad("side phải là \"right\" hoặc \"left\"".into());
                continue;
            }
        };
        let (from, to) = network.segments[segment].surface_range();
        let ordered = from + 1.0 <= p.s[0]
            && p.s[0] <= p.gate[0]
            && p.gate[0] + 3.0 <= p.gate[1]
            && p.gate[1] <= p.s[1]
            && p.s[1] <= to - 1.0;
        if !ordered || p.stall[0] < 2.0 || p.depth < p.stall[1] + 4.0 {
            bad(format!(
                "cần s và gate tăng dần trong {:.0}..{:.0}, cổng rộng từ 3 m, bãi sâu hơn ô đỗ ít nhất 4 m",
                from + 1.0,
                to - 1.0
            ));
            continue;
        }
        network.parkings.push(Parking {
            id: p.id.clone(),
            name: p.name.clone(),
            segment,
            side,
            s: p.s,
            gate: p.gate,
            depth: p.depth,
            stall: p.stall,
        });
    }
}
