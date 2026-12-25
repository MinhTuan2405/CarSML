//! `CarSmlRoads`: mạng đường nhìn từ GDScript. Đọc file, kiểm lỗi, dựng lưới, định vị, tìm đường đều nằm ở `carsml_core::road`.

use crate::car_sim::{data_dir, from_godot, to_godot};
use carsml_core::road::data::{Border, Class, Difficulty};
use carsml_core::road::guidance::{self, Choice, Guide, NoRoute, Status};
use carsml_core::road::mesh::{self, Bounds, Material, SOLID_CELL, SolidCell, Soup};
use carsml_core::road::{
    LEFT, LaneId, Network, NodeKind, Place, Problem, RIGHT, Route, RouteTable, SignData,
    SignalHead, Step, Turn,
};
use carsml_core::signals::Light;
use carsml_core::signs::Library;
use godot::prelude::*;
use std::collections::BTreeMap;
use std::sync::Arc;
use std::thread::JoinHandle;
use std::time::Instant;

/// Số đường khác nhiều nhất hiện kèm một tuyến.
const MORE_CHOICES: usize = 2;

/// Gọi `load_file` trước; các hàm khác trả rỗng khi chưa có mạng nào.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
pub(crate) struct CarSmlRoads {
    /// Tên file mạng đường, rỗng khi nạp từ chữ.
    road: String,
    /// Dùng chung với luồng đang tìm đường lại.
    net: Option<Arc<Network>>,
    model: Option<mesh::Model>,
    /// Va chạm chia theo ô, xem `solid_cells`.
    cells: Option<BTreeMap<(i64, i64), SolidCell>>,
    heads: Vec<SignalHead>,
    guide: Option<Guide>,
    search: Option<JoinHandle<Found>>,
}

/// Kết quả của một lần tìm đường lại, kèm số mili giây đã tính ở luồng phụ.
struct Found {
    guide: Result<(Guide, RouteTable), NoRoute>,
    ms: f64,
}

#[godot_api]
impl CarSmlRoads {
    pub(crate) fn network(&self) -> Option<Arc<Network>> {
        self.net.clone()
    }

    pub(crate) fn road(&self) -> &str {
        &self.road
    }

    /// Đọc `data/roads/<id>.json`. Trả danh sách lỗi `line`, `place`, `reason`, `text`, `at` ([x, z], có thể thiếu); rỗng là được.
    #[func]
    fn load_file(&mut self, id: GString) -> Array<VarDictionary> {
        let id = id.to_string();
        if id.is_empty() || !id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
            return one_problem(format!("mã đường không hợp lệ: '{id}'"));
        }
        let path = data_dir().join("roads").join(format!("{id}.json"));
        match std::fs::read_to_string(&path) {
            Ok(text) => {
                let problems = self.read(&text);
                self.road = id;
                problems
            }
            Err(e) => one_problem(format!("không đọc được {path:?}: {e}")),
        }
    }

    /// Như `load_file`, từ nội dung file.
    #[func]
    fn load_text(&mut self, text: GString) -> Array<VarDictionary> {
        self.read(&text.to_string())
    }

    #[func]
    fn field_level(&self) -> f64 {
        self.net.as_ref().map_or(0.0, |n| n.field_level)
    }

    /// Lưới để vẽ: mỗi phần có `chunk`, `material`, `vertices`, `normals`, và `uvs` (mét, theo trục thế giới) nếu là mặt đường.
    #[func]
    fn parts(&mut self) -> Array<VarDictionary> {
        let Some(model) = self.model() else {
            return Array::new();
        };
        model
            .parts
            .iter()
            .map(|((chunk, material), soup)| part(*chunk, *material, soup))
            .collect()
    }

    /// Chân cột hộ lan theo từng cụm, Y hướng lên, -Z dọc đường.
    #[func]
    fn posts(&mut self) -> Array<VarArray> {
        let Some(model) = self.model() else {
            return Array::new();
        };
        model
            .posts
            .values()
            .map(|posts| {
                posts
                    .iter()
                    .map(|(foot, heading)| upright(to_godot(*foot), *heading).to_variant())
                    .collect()
            })
            .collect()
    }

    /// `ground`: mặt đường, vỉa hè, taluy; `walls`: hộ lan. Cứ ba đỉnh một tam giác.
    #[func]
    fn collision(&mut self) -> VarDictionary {
        let Some(model) = self.model() else {
            return VarDictionary::new();
        };
        vdict! { "ground" => &points(&model.ground), "walls" => &points(&model.walls) }
    }

    /// Các mảnh của `parts` mà chưa lấy lưới: `chunk`, `material`, `area` (khung bao trên mặt bằng, x và z).
    #[func]
    fn part_list(&mut self) -> Array<VarDictionary> {
        let Some(model) = self.model() else {
            return Array::new();
        };
        model
            .parts
            .iter()
            .filter_map(|((chunk, material), soup)| {
                let area = rect(Bounds::of(&soup.vertices)?);
                Some(
                    vdict! { "chunk" => *chunk as i64, "material" => material.name(), "area" => area },
                )
            })
            .collect()
    }

    /// Lưới của mọi vật liệu trong một khúc, cùng khuôn với `parts`.
    #[func]
    fn parts_of(&mut self, chunk: i64) -> Array<VarDictionary> {
        let (Some(model), Ok(chunk)) = (self.model(), usize::try_from(chunk)) else {
            return Array::new();
        };
        model
            .parts
            .iter()
            .filter(|((c, _), _)| *c == chunk)
            .map(|((c, material), soup)| part(*c, *material, soup))
            .collect()
    }

    /// Các ô va chạm có mặt đường: `cell` và `area` (khung bao thật của các tam giác, thò ra ngoài ô được).
    #[func]
    fn solid_cells(&mut self) -> Array<VarDictionary> {
        self.cells()
            .iter()
            .filter_map(|((x, z), c)| {
                let area = rect(Bounds::of(&c.ground)?);
                Some(vdict! { "cell" => Vector2i::new(*x as i32, *z as i32), "area" => area })
            })
            .collect()
    }

    /// Tam giác mặt đường, vỉa hè, taluy của một ô.
    #[func]
    fn ground_of(&mut self, cell: Vector2i) -> PackedVector3Array {
        let key = (i64::from(cell.x), i64::from(cell.y));
        self.cells()
            .get(&key)
            .map(|c| points(&c.ground))
            .unwrap_or_default()
    }

    /// Hộ lan, dải phân cách có hộ lan trong mọi ô chạm vào hình tròn quanh (x, z), thành một lưới liền.
    #[func]
    fn walls_near(&mut self, x: f64, z: f64, radius: f64) -> PackedVector3Array {
        let near = |cell: i64, at: f64| {
            let low = cell as f64 * SOLID_CELL;
            at > low - radius && at < low + SOLID_CELL + radius
        };
        let mut out = Vec::new();
        for ((cx, cz), c) in self.cells() {
            if near(*cx, x) && near(*cz, z) {
                out.extend_from_slice(&c.walls);
            }
        }
        points(&out)
    }

    #[func]
    fn route_ids(&self) -> PackedStringArray {
        let routes = self.net.iter().flat_map(|n| &n.routes);
        routes.map(|r| GString::from(&r.id)).collect()
    }

    /// Tuyến ghi trong file: `info` (chuỗi JSON) và các mảng theo từng mét, xem `route_arrays`. Không có thì trả rỗng.
    #[func]
    fn route(&self, id: GString) -> VarDictionary {
        let id = id.to_string();
        let found = self.net.as_ref().and_then(|net| {
            let info = net.routes.iter().find(|r| r.id == id)?;
            let route = net.route(&info.steps, info.start_lane).ok()?;
            let mut out = route_arrays(net, &route, route.table(net));
            out.set("info", &GString::from(&info.to_json()));
            Some(out)
        });
        found.unwrap_or_default()
    }

    /// Tuyến qua các đoạn đã cho (`"-id"` là đi ngược), thí dụ kết quả của `shortest`. Lỗi nằm ở `error`.
    #[func]
    fn route_through(&self, segments: PackedStringArray, start_lane: i64) -> VarDictionary {
        let Some(net) = &self.net else {
            return VarDictionary::new();
        };
        let steps: Option<Vec<Step>> = segments
            .as_slice()
            .iter()
            .map(|name| step_named(net, &name.to_string()))
            .collect();
        let Some(steps) = steps else {
            return vdict! { "error" => "không có đoạn tên đó" };
        };
        match net.route(&steps, start_lane.max(1) as usize) {
            Ok(route) => route_arrays(net, &route, route.table(net)),
            Err((_, reason)) => vdict! { "error" => &GString::from(&reason) },
        }
    }

    /// Dãy đoạn đi nhanh nhất từ một chỗ tới một chỗ, không quay đầu, không lùi. Rỗng khi không có đường.
    /// `heading` rad: 0 là -Z, dương là quay phải.
    #[func]
    fn shortest(&self, from: Vector3, heading: f64, to: Vector3) -> PackedStringArray {
        let steps = self.net.as_ref().and_then(|net| {
            let start = net.locate(from_godot(from), Some(heading))?;
            let goal = net.locate(from_godot(to), None)?;
            let seg = &net.segments[start.segment];
            let along = (seg.curve.heading(start.s) - heading).cos() >= 0.0;
            let direction = match start.link {
                Some(link) => net.links[link].from.direction(),
                None => start
                    .lane
                    .map_or(if along { 1 } else { -1 }, LaneId::direction),
            };
            net.shortest(
                &start,
                direction,
                &goal,
                goal.lane.map_or(0, LaneId::direction),
            )
        });
        let net = self.net.iter();
        net.flat_map(|net| steps.iter().flatten().map(|s| step_name(net, *s)))
            .collect()
    }

    /// Mọi tuyến trong file, cho màn hình chọn tuyến: `id`, `name`, `start_name`, `destination`, `difficulty` (easy, medium, hard, rỗng là
    /// không ghi), `status`, và `choices`: tuyến trong file rồi các đường khác tới cùng đích, mỗi đường có `via` (tên đường khác tuyến
    /// chính, rỗng ở tuyến chính), `segments`, `meters`, `seconds`, `roads` (mét trên từng loại đường), `line` (Vector2 x, z).
    #[func]
    fn route_cards(&self) -> Array<VarDictionary> {
        let Some(net) = &self.net else {
            return Array::new();
        };
        let card = |r: &carsml_core::road::RouteInfo| {
            let choices: Array<VarDictionary> = guidance::choices(net, r, MORE_CHOICES)
                .iter()
                .map(|c| choice_dictionary(net, c))
                .collect();
            let difficulty = r.difficulty.map_or("", |d| match d {
                Difficulty::Easy => "easy",
                Difficulty::Medium => "medium",
                Difficulty::Hard => "hard",
            });
            vdict! {
                "id" => &GString::from(&r.id),
                "name" => &GString::from(&r.name),
                "start_name" => &GString::from(&r.start_name),
                "destination" => &GString::from(&r.destination),
                "difficulty" => difficulty,
                "status" => &GString::from(&r.status),
                "choices" => &choices,
            }
        };
        net.routes
            .iter()
            .filter(|r| !r.internal)
            .map(card)
            .collect()
    }

    /// Bắt đầu chỉ đường tới đích của tuyến `route`. `segments` rỗng thì đi đúng tuyến trong file; khác rỗng thì đi qua các đoạn đó,
    /// và trả bảng như `route_through` kèm `start`, `finish`, `limits`. Lỗi nằm ở `error`.
    #[func]
    fn guide_start(&mut self, route: GString, segments: PackedStringArray) -> VarDictionary {
        let result = self.new_guide(&route.to_string(), segments.as_slice());
        match result {
            Ok(guide) => {
                let net = self.net.as_ref();
                let out = match net.filter(|_| !segments.is_empty()) {
                    Some(net) => guide_arrays(net, &guide, guide.route.table(net)),
                    None => vdict! { "error" => "" },
                };
                self.search = None;
                self.guide = Some(guide);
                out
            }
            Err(reason) => vdict! { "error" => &GString::from(&reason) },
        }
    }

    /// Nơi xe đang ở trên đường được chỉ; `station` không âm là chỗ đã biết, dùng khi vừa đặt xe. Trả `status` (on_route, off_route,
    /// off_road, arrived), `station`, `meters`, `seconds` còn lại, `at_edge` (sắp hết mạng đường), và chỉ dẫn kế: `move` (xem
    /// `guide_moves`) cùng `move_meters`.
    #[func]
    fn guide_track(&mut self, position: Vector3, heading: f64, station: f64) -> VarDictionary {
        let (Some(net), Some(guide)) = (&self.net, &mut self.guide) else {
            return VarDictionary::new();
        };
        if station >= 0.0 {
            guide.station = station;
        }
        let status = match guide.track(net, from_godot(position), heading) {
            Status::OnRoute => "on_route",
            Status::OffRoute => "off_route",
            Status::OffRoad => "off_road",
            Status::Arrived => "arrived",
        };
        let next = guide.next();
        vdict! {
            "status" => status,
            "station" => guide.station,
            "meters" => guide.meters_left(),
            "seconds" => guide.seconds_left(),
            "at_edge" => guide.at_edge,
            "move" => &move_dictionary(next),
            "move_meters" => (next.at - guide.station).max(0.0),
        }
    }

    /// Mọi chỉ dẫn của đường đang đi: `kind` (straight, left, right, u_turn, ramp, merge, exit, arrive), `turn`, `at` (lý trình), `name`
    /// (đường sẽ vào), `lanes` và `good` (số làn trước nút và những làn đi được, 1 là trong cùng; 0 là không cần chọn).
    #[func]
    fn guide_moves(&self) -> Array<VarDictionary> {
        let moves = self.guide.iter().flat_map(|g| &g.moves);
        moves.map(move_dictionary).collect()
    }

    /// Tìm đường lại từ chỗ xe đang ở tới đích, ở luồng khác. Hỏi kết quả bằng `rerouted`.
    #[func]
    fn reroute(&mut self, position: Vector3, heading: f64) {
        let (Some(net), Some(guide)) = (&self.net, &self.guide) else {
            return;
        };
        let (net, goal, p) = (Arc::clone(net), guide.goal, from_godot(position));
        self.search = Some(std::thread::spawn(move || {
            let start = Instant::now();
            let guide = guidance::reroute(&net, p, heading, goal).map(|g| {
                let table = g.route.table(&net);
                (g, table)
            });
            Found {
                guide,
                ms: start.elapsed().as_secs_f64() * 1e3,
            }
        }));
    }

    /// Rỗng khi còn đang tìm. Xong thì có `ms` (thời gian ở luồng phụ) và `error`: `no_way` (không có đường đúng luật), `off_road`, hoặc rỗng
    /// kèm bảng như `guide_start`; từ lúc đó `guide_track` theo đường mới.
    #[func]
    fn rerouted(&mut self) -> VarDictionary {
        let Some(search) = self.search.take_if(|s| s.is_finished()) else {
            return VarDictionary::new();
        };
        let (Ok(found), Some(net)) = (search.join(), &self.net) else {
            return vdict! { "error" => "no_way", "ms" => 0.0 };
        };
        let mut out = match found.guide {
            Ok((guide, table)) => {
                let out = guide_arrays(net, &guide, table);
                self.guide = Some(guide);
                out
            }
            Err(NoRoute::NoWay) => vdict! { "error" => "no_way" },
            Err(NoRoute::OffRoad) => vdict! { "error" => "off_road" },
        };
        out.set("ms", found.ms);
        out
    }

    /// `segment`, `s`, `x`, `lane` (0 là ngoài làn), `speed_kmh`, `junction` (chuỗi rỗng khi không ở nút). Ngoài đường thì rỗng.
    #[func]
    fn locate(&self, position: Vector3, heading: f64) -> VarDictionary {
        let place = |net: &Arc<Network>| {
            let p = net.locate(from_godot(position), Some(heading))?;
            Some(place_dictionary(net, &p))
        };
        self.net.as_ref().and_then(place).unwrap_or_default()
    }

    /// Các làn đi tiếp được: `segment`, `lane`, `turn`, `node`.
    #[func]
    fn next_lanes(&self, segment: GString, lane: i64) -> Array<VarDictionary> {
        let Some((net, id)) = self.lane(&segment, lane) else {
            return Array::new();
        };
        net.next_lanes(id)
            .map(|l| {
                vdict! {
                    "segment" => &GString::from(&net.segments[l.to.segment].id),
                    "lane" => l.to.lane,
                    "turn" => l.turn.name(),
                    "node" => &GString::from(&net.nodes[l.node].id),
                }
            })
            .collect()
    }

    /// Làn bên cạnh cùng chiều ở lý trình `s`: `left`, `right` (0 là không có), `left_allowed`, `right_allowed`.
    #[func]
    fn neighbours(&self, segment: GString, lane: i64, s: f64) -> VarDictionary {
        let Some((net, id)) = self.lane(&segment, lane) else {
            return VarDictionary::new();
        };
        let [left, right] = net.neighbours(id, s);
        vdict! {
            "left" => left.map_or(0, |n| n.lane.lane),
            "left_allowed" => left.is_some_and(|n| n.allowed),
            "right" => right.map_or(0, |n| n.lane.lane),
            "right_allowed" => right.is_some_and(|n| n.allowed),
        }
    }

    /// Mọi làn: `segment`, `lane`, `speed_kmh`, `points` (tim làn theo chiều xe chạy, mỗi 5 m).
    #[func]
    fn lanes(&self) -> Array<VarDictionary> {
        let nets = self.net.iter();
        nets.flat_map(|net| net.lane_ids().map(move |id| lane_dictionary(net, id)))
            .collect()
    }

    /// Mọi liên kết làn qua nút: `node`, `from`, `from_lane`, `to`, `to_lane`, `turn`, `points` (rỗng khi nối thẳng).
    #[func]
    fn links(&self) -> Array<VarDictionary> {
        let nets = self.net.iter();
        nets.flat_map(|net| {
            net.links.iter().map(move |l| {
                let curve: PackedVector3Array = l
                    .curve
                    .iter()
                    .flat_map(|c| c.points.iter().map(|p| to_godot(*p)))
                    .collect();
                vdict! {
                    "node" => &GString::from(&net.nodes[l.node].id),
                    "from" => &GString::from(&net.segments[l.from.segment].id),
                    "from_lane" => l.from.lane,
                    "to" => &GString::from(&net.segments[l.to.segment].id),
                    "to_lane" => l.to.lane,
                    "turn" => l.turn.name(),
                    "points" => &curve,
                }
            })
        })
        .collect()
    }

    /// Mọi nút: `id`, `kind` (end, join, ramps, junction), `at`.
    #[func]
    fn nodes(&self) -> Array<VarDictionary> {
        let nodes = self.net.iter().flat_map(|n| &n.nodes);
        nodes
            .map(|n| {
                let kind = match n.kind {
                    NodeKind::End => "end",
                    NodeKind::Join => "join",
                    NodeKind::Ramps => "ramps",
                    NodeKind::Junction(_) => "junction",
                };
                vdict! { "id" => &GString::from(&n.id), "kind" => kind, "at" => to_godot(n.at) }
            })
            .collect()
    }

    /// Mọi đoạn: `id`, `name`, `from`, `to`, `length`, `points` (tim đường, mỗi mét), `speeds` ([lý trình, km/h] nối tiếp),
    /// `range` (khoảng có mặt đường riêng), `width` ([trái, phải] tới mép nhựa, ở giữa đoạn), `class` (street, ramp,
    /// expressway), `zone` (khu hai bên), `borders` và `walks` (kiểu mép, bề rộng vỉa hè: [trái, phải]), `median` (nửa bề rộng dải
    /// phân cách, 0 là không có), `bridges` ([từ, tới] nối tiếp).
    #[func]
    fn segments(&self) -> Array<VarDictionary> {
        let nets = self.net.iter();
        nets.flat_map(|net| {
            net.segments.iter().map(move |seg| {
                let line = points(&seg.curve.points);
                let speeds: PackedFloat64Array =
                    seg.speeds.iter().flat_map(|(s, v)| [*s, *v]).collect();
                let (from, to) = seg.surface_range();
                let middle = seg.length() / 2.0;
                let [left, right] = [LEFT, RIGHT].map(|side| seg.side_at(middle, side).edge);
                let walks = [LEFT, RIGHT].map(|side| {
                    let at = seg.side_at(middle, side);
                    (at.walk - at.edge) as f32
                });
                let borders: PackedStringArray = [LEFT, RIGHT]
                    .iter()
                    .map(|side| GString::from(border_name(seg.sides[*side].own.border)))
                    .collect();
                let bridges: PackedFloat64Array = seg.bridges.iter().flat_map(|b| b.s).collect();
                vdict! {
                    "id" => &GString::from(&seg.id),
                    "name" => &GString::from(&seg.name),
                    "class" => class_name(seg.class),
                    "from" => &GString::from(&net.nodes[seg.from].id),
                    "to" => &GString::from(&net.nodes[seg.to].id),
                    "length" => seg.length(),
                    "points" => &line,
                    "speeds" => &speeds,
                    "range" => Vector2::new(from as f32, to as f32),
                    "width" => Vector2::new(left as f32, right as f32),
                    "class" => class_name(seg.class),
                    "zone" => seg.zone.name(),
                    "borders" => &borders,
                    "walks" => Vector2::new(walks[0], walks[1]),
                    "median" => seg.side_at(middle, RIGHT).median,
                    "bridges" => &bridges,
                }
            })
        })
        .collect()
    }

    /// Mép nhựa của một bên đoạn (`side` 1 là phải, -1 là trái theo chiều from → to), từ lý trình `from` tới `to` theo từng bước
    /// `step` mét, dời ra ngoài `out` mét. `from` lớn hơn `to` thì đi ngược.
    #[func]
    fn side_line(
        &self,
        segment: GString,
        side: i64,
        from: f64,
        to: f64,
        step: f64,
        out: f64,
    ) -> PackedVector3Array {
        let Some(net) = &self.net else {
            return PackedVector3Array::new();
        };
        let Some(i) = net.segment_index(&segment.to_string()) else {
            return PackedVector3Array::new();
        };
        let seg = &net.segments[i];
        let (index, sign) = if side > 0 { (RIGHT, 1.0) } else { (LEFT, -1.0) };
        let n = ((to - from).abs() / step.max(0.1)).ceil().max(1.0) as usize;
        (0..=n)
            .map(|k| {
                let s = from + (to - from) * k as f64 / n as f64;
                to_godot(seg.curve.at(s, sign * (seg.side_at(s, index).edge + out)))
            })
            .collect()
    }

    /// Góc phố ở các nút giao: `node`, `transform` (gốc ở chỗ hai mép nhựa kéo dài gặp nhau, -Z dọc nhánh `along`, nhánh `across`
    /// nằm phía +X), `along`, `across` (tên đoạn), `along_end`, `across_end` (0 là nút ở đầu `from`), `turn` (độ), `walk_along`,
    /// `walk_across` (bề rộng vỉa hè), `radius`.
    #[func]
    fn corners(&self) -> Array<VarDictionary> {
        let nets = self.net.iter();
        nets.flat_map(|net| {
            net.corners().into_iter().map(move |c| {
                let [along, across] = c.arms.map(|a| GString::from(&net.segments[a.segment].id));
                vdict! {
                    "node" => &GString::from(&net.nodes[c.node].id),
                    "transform" => upright(to_godot(c.at), c.heading),
                    "along" => &along,
                    "across" => &across,
                    "along_end" => c.arms[0].end as i64,
                    "across_end" => c.arms[1].end as i64,
                    "turn" => c.turn.to_degrees(),
                    "walk_along" => c.walks[0],
                    "walk_across" => c.walks[1],
                    "radius" => c.radius,
                }
            })
        })
        .collect()
    }

    /// Nằm dưới mặt cầu của đường khác, hoặc cách mép cầu dưới `margin` mét.
    #[func]
    fn is_under_bridge(&self, position: Vector3, margin: f64) -> bool {
        let p = from_godot(position);
        self.net
            .as_ref()
            .is_some_and(|n| n.is_under_bridge(p, margin))
    }

    /// Vạch dừng: `node`, `segment`, `lane_sign` (chiều xe tới), `s`, `from`, `to` (hai đầu vạch).
    #[func]
    fn stop_lines(&self) -> Array<VarDictionary> {
        let nets = self.net.iter();
        nets.flat_map(|net| {
            net.stop_lines().into_iter().map(move |l| {
                let seg = &net.segments[l.segment];
                let [from, to] = l.x.map(|x| to_godot(seg.curve.at(l.s, x)));
                vdict! {
                    "node" => &GString::from(&net.nodes[l.node].id),
                    "segment" => &GString::from(&seg.id),
                    "lane_sign" => l.direction,
                    "s" => l.s,
                    "from" => from,
                    "to" => to,
                }
            })
        })
        .collect()
    }

    /// Chỗ đặt đèn, biển: `id`, `kind` (signal, speed, hoặc như trong file), `segment`, `s`, `speed_kmh`, `transform`
    /// (chân cột; -Z là chiều xe đang tới), `lane_sign` (chiều đó), `x`; `signs` (xem `sign`), `size`, `mount` (rỗng là theo biển);
    /// `edge` và `edges`: mép nhựa cùng bên với `x`, và hai bên [trái, phải], đều là số dương; `borders`: lưng hộ lan hay bó vỉa hai bên;
    /// `lanes`: mép trong và ngoài của các làn chiều đó, lệch ngang có dấu.
    #[func]
    fn spots(&self) -> Array<VarDictionary> {
        let nets = self.net.iter();
        nets.flat_map(|net| {
            net.spots().into_iter().map(move |s| {
                let seg = &net.segments[s.segment];
                vdict! {
                    "id" => &GString::from(&s.id),
                    "kind" => &GString::from(&s.kind),
                    "segment" => &GString::from(&seg.id),
                    "s" => s.s,
                    "speed_kmh" => seg.speed_kmh(s.s),
                    "transform" => upright(to_godot(s.at), s.heading),
                    "lane_sign" => s.direction,
                    "x" => s.x,
                    "signs" => &s.signs.iter().map(sign).collect::<Array<VarDictionary>>(),
                    "size" => &GString::from(&s.size),
                    "mount" => &GString::from(s.mount.as_deref().unwrap_or("")),
                    "edge" => net.paved_edge(s.segment, usize::from(s.x < 0.0), s.s),
                    "edges" => pair([LEFT, RIGHT].map(|side| net.paved_edge(s.segment, side, s.s))),
                    "borders" => pair([LEFT, RIGHT].map(|side| seg.side_at(s.s, side).border)),
                    "lanes" => pair({
                        let own = seg.side_at(s.s, if s.direction > 0 { RIGHT } else { LEFT });
                        let sign = f64::from(s.direction);
                        [sign * own.inner_line(), sign * own.outer_line()]
                    }),
                    "min_kmh" => seg.min_kmh.unwrap_or(0.0),
                }
            })
        })
        .collect()
    }

    /// Các cụm đèn tín hiệu: `node`, `segment`, `lane_sign`, `s` (vạch dừng), `main` (đèn tròn chính của vạch dừng), `turns` (các hướng
    /// dùng cụm này), `repeater` (chân cột nhắc lại bên kia nút, -Z là chiều xe tới). Thứ tự này là thứ tự của `signal_states`.
    #[func]
    fn signal_heads(&self) -> Array<VarDictionary> {
        let Some(net) = &self.net else {
            return Array::new();
        };
        self.heads
            .iter()
            .map(|h| {
                let (repeater, heading) = net.repeater(&h.line);
                let turns: PackedStringArray =
                    h.turns.iter().map(|t| GString::from(t.name())).collect();
                vdict! {
                    "node" => &GString::from(&net.nodes[h.line.node].id),
                    "segment" => &GString::from(&net.segments[h.line.segment].id),
                    "lane_sign" => h.line.direction,
                    "s" => h.line.s,
                    "main" => h.main,
                    "turns" => &turns,
                    "repeater" => upright(to_godot(repeater), heading),
                }
            })
            .collect()
    }

    /// Hai số cho mỗi cụm đèn ở giây `time` của đồng hồ đèn: màu (0 đỏ, 1 vàng, 2 xanh) và số giây còn lại.
    #[func]
    fn signal_states(&self, time: f64) -> PackedFloat64Array {
        let Some(net) = &self.net else {
            return PackedFloat64Array::new();
        };
        let states = self.heads.iter().filter_map(|h| {
            let plan = net.nodes[h.line.node].signals.as_ref()?;
            let state = plan.state(h.movement(), time);
            let light = match state.light {
                Light::Red => 0.0,
                Light::Yellow => 1.0,
                Light::Green => 2.0,
            };
            Some([light, state.left])
        });
        states.flatten().collect()
    }

    /// Làn này ở vạch dừng phía trước đang thấy đèn gì: `light` (red, yellow, green), `left` (giây còn lại), `s` (vạch dừng), `node`.
    /// `turn` là hướng định rẽ (straight, left, right), rỗng là hướng chính của làn. Rỗng khi làn không dẫn tới nút có đèn.
    #[func]
    fn signal_at(&self, segment: GString, lane: i64, turn: GString, time: f64) -> VarDictionary {
        let turn = turn.to_string();
        let found = self.lane(&segment, lane).and_then(|(net, id)| {
            let turn = match turn.as_str() {
                "" => None,
                name => Some(Turn::from_name(name)?),
            };
            let (line, state) = net.signal_at(id, turn, time)?;
            Some(vdict! {
                "light" => state.light.name(),
                "left" => state.left,
                "s" => line.s,
                "node" => &GString::from(&net.nodes[line.node].id),
            })
        });
        found.unwrap_or_default()
    }

    /// Ô đỗ xe: `parking`, `transform` (giữa ô, -Z hướng ra lối đi).
    #[func]
    fn stalls(&self) -> Array<VarDictionary> {
        let nets = self.net.iter();
        nets.flat_map(|net| {
            net.parkings.iter().flat_map(move |p| {
                net.stalls(p).into_iter().map(move |(at, heading)| {
                    vdict! {
                        "parking" => &GString::from(&p.id),
                        "transform" => upright(to_godot(at), heading),
                    }
                })
            })
        })
        .collect()
    }

    /// Vật của sân tập (khóa `yard`), rỗng là mạng này không có: `stalls` (`id`, `transform`, `size` [rộng, dài], -Z là hướng đầu xe khi đỗ
    /// đúng), `cones` (vị trí), `cars` (`model`, `transform`, `size` rộng, cao, dài), `fences`, `buildings`, `houses`. Vạch nằm sẵn trong lưới đường.
    #[func]
    fn yard(&self) -> VarDictionary {
        let Some(yard) = self.net.as_ref().and_then(|n| n.yard.as_ref()) else {
            return VarDictionary::new();
        };
        let size = |s: [f64; 3]| Vector3::new(s[0] as f32, s[1] as f32, s[2] as f32);
        let stalls: Array<VarDictionary> = yard
            .stalls
            .iter()
            .map(|s| {
                vdict! {
                    "id" => s.id.as_str(),
                    "transform" => upright(to_godot(s.center), s.heading),
                    "size" => pair(s.half) * 2.0,
                }
            })
            .collect();
        let cars: Array<VarDictionary> = yard
            .cars
            .iter()
            .map(|c| {
                vdict! {
                    "model" => c.model.as_str(),
                    "transform" => upright(to_godot(c.at), c.heading),
                    "size" => size(c.size),
                }
            })
            .collect();
        let fences: Array<PackedVector3Array> = yard.fences.iter().map(|f| points(f)).collect();
        let buildings: Array<VarDictionary> = yard
            .buildings
            .iter()
            .map(|b| {
                let at = Vector3::new(b.at[0] as f32, 0.0, b.at[1] as f32);
                vdict! {
                    "text" => b.text.as_str(),
                    "transform" => upright(at, b.heading_deg.to_radians()),
                    "size" => size(b.size),
                }
            })
            .collect();
        let houses: Array<PackedVector2Array> = yard
            .houses
            .iter()
            .map(|h| [pair(h.from), pair(h.to)].into_iter().collect())
            .collect();
        let cones: PackedVector3Array = yard.cones.iter().map(|c| to_godot(c.at)).collect();
        vdict! {
            "stalls" => &stalls, "cones" => &cones, "cars" => &cars, "fences" => &fences, "buildings" => &buildings, "houses" => &houses,
        }
    }

    /// Cách mọi mặt đường, vỉa hè, bãi đỗ ít nhất `margin` mét.
    #[func]
    fn is_clear(&self, position: Vector3, margin: f64) -> bool {
        let p = from_godot(position);
        self.net.as_ref().is_none_or(|n| n.is_clear(p, margin))
    }

    /// Độ cao mặt đường, taluy hoặc đồng.
    #[func]
    fn ground_height(&self, position: Vector3) -> f64 {
        let p = from_godot(position);
        self.net.as_ref().map_or(0.0, |n| n.ground_height(p))
    }
}

impl CarSmlRoads {
    fn read(&mut self, text: &str) -> Array<VarDictionary> {
        self.road.clear();
        self.net = None;
        self.model = None;
        self.cells = None;
        self.heads.clear();
        self.guide = None;
        self.search = None;
        match Network::from_json(text) {
            Ok(net) => {
                let problems = match read_library() {
                    Ok(library) => net.check_signs(text, &library),
                    Err(reason) => return one_problem(reason),
                };
                if !problems.is_empty() {
                    return problems.iter().map(problem).collect();
                }
                self.heads = net.signal_heads();
                self.net = Some(Arc::new(net));
                Array::new()
            }
            Err(problems) => problems.iter().map(problem).collect(),
        }
    }

    fn new_guide(&self, route: &str, segments: &[GString]) -> Result<Guide, String> {
        let net = self.net.as_ref().ok_or("chưa đọc file đường")?;
        let info = net.routes.iter().find(|r| r.id == route);
        let info = info.ok_or_else(|| format!("không có tuyến \"{route}\""))?;
        let goal = guidance::goal_of(net, info).ok_or("tuyến không có đích")?;
        if segments.is_empty() {
            let way = net.route(&info.steps, info.start_lane).map_err(|e| e.1)?;
            return Guide::new(net, way, goal, info.start).ok_or("tuyến không qua đích".into());
        }
        let steps: Option<Vec<Step>> = segments
            .iter()
            .map(|name| step_named(net, &name.to_string()))
            .collect();
        let steps = steps.ok_or("không có đoạn tên đó")?;
        let first = steps[0];
        let most = net.segments[first.segment].lanes(first.direction);
        let way = net
            .route(&steps, info.start_lane.min(most))
            .map_err(|e| e.1)?;
        // Cùng đoạn đầu với tuyến trong file thì điểm đầu là một chỗ.
        let own = net.route(&info.steps, info.start_lane).map_err(|e| e.1)?;
        let at = own.stretch(net, info.start);
        let start = way.stations(net, at.step, at.s).next().unwrap_or(0.0);
        Guide::new(net, way, goal, start).ok_or("đường không qua đích".into())
    }

    fn model(&mut self) -> Option<&mesh::Model> {
        if self.model.is_none() {
            self.model = Some(mesh::build(self.net.as_ref()?));
        }
        self.model.as_ref()
    }

    fn cells(&mut self) -> &BTreeMap<(i64, i64), SolidCell> {
        if self.cells.is_none() {
            self.cells = Some(self.model().map(|m| m.solid_cells()).unwrap_or_default());
        }
        self.cells.get_or_insert_default()
    }

    fn lane(&self, segment: &GString, lane: i64) -> Option<(&Network, LaneId)> {
        let net = self.net.as_ref()?;
        let id = LaneId {
            segment: net.segment_index(&segment.to_string())?,
            lane: i32::try_from(lane).ok()?,
        };
        net.has_lane(id).then_some((net, id))
    }
}

fn read_library() -> Result<Library, String> {
    let path = data_dir().join("signs/signs.json");
    let text =
        std::fs::read_to_string(&path).map_err(|e| format!("không đọc được {path:?}: {e}"))?;
    Library::from_json(&text).map_err(|p| format!("signs/signs.json: {}", p.join("; ")))
}

fn pair(v: [f64; 2]) -> Vector2 {
    Vector2::new(v[0] as f32, v[1] as f32)
}

/// Một biển trên cột, các khóa như trong file đường: `code`, `value` và `km` (0 là không có), `text`, `number`, `groups`, `extra`, `extra_text`.
fn sign(s: &SignData) -> VarDictionary {
    let words = |list: &[String]| {
        list.iter()
            .map(GString::from)
            .collect::<PackedStringArray>()
    };
    let groups: Array<VarDictionary> = s
        .groups
        .iter()
        .map(|g| vdict! { "arrow" => &GString::from(&g.arrow), "lines" => &words(&g.lines) })
        .collect();
    let (extra, extra_text) = s
        .extra
        .as_ref()
        .map_or(("", ""), |e| (e.code.as_str(), e.text.as_str()));
    vdict! {
        "code" => &GString::from(&s.code),
        "value" => s.value.unwrap_or(0.0),
        "km" => s.km.unwrap_or(0.0),
        "text" => &words(&s.text),
        "number" => &GString::from(&s.number),
        "groups" => &groups,
        "extra" => &GString::from(extra),
        "extra_text" => &GString::from(extra_text),
    }
}

fn problem(p: &Problem) -> VarDictionary {
    let mut out = vdict! {
        "line" => p.line as i64,
        "place" => &GString::from(&p.place),
        "reason" => &GString::from(&p.reason),
        "text" => &GString::from(&p.to_string()),
    };
    if let Some(at) = p.at {
        out.set("at", Vector2::new(at[0] as f32, at[1] as f32));
    }
    out
}

fn one_problem(text: String) -> Array<VarDictionary> {
    let text = GString::from(&text);
    let mut out = Array::new();
    out.push(&vdict! { "line" => 0, "place" => "", "reason" => &text, "text" => &text });
    out
}

fn part(chunk: usize, material: Material, soup: &Soup) -> VarDictionary {
    let mut out = vdict! {
        "chunk" => chunk as i64,
        "material" => material.name(),
        "vertices" => &points(&soup.vertices),
        "normals" => &points(&soup.normals),
    };
    if matches!(material, Material::Asphalt | Material::Slab) {
        let uvs: PackedVector2Array = soup
            .vertices
            .iter()
            .map(|v| Vector2::new(v.x as f32, v.z as f32))
            .collect();
        out.set("uvs", &uvs);
    }
    out
}

/// Mỗi mét một phần tử: `points`, `headings`, `drive` (lệch ngang nên chạy), `speeds` km/h; `sides` mỗi mét mười số: phải rồi
/// trái, mỗi bên `median, inner_line, outer_line, border, edge`; `walks` hai số mỗi mét; `rails` mỗi mét một số bit (1 hộ lan
/// phải, 2 hộ lan trái, 4 dải phân cách có hộ lan); `lanes[làn]` là tim làn, dương là cùng chiều tuyến. Kèm `segments`, `starts` (lý trình bắt đầu mỗi
/// đoạn) và `uniform` (mặt cắt không đổi, hai bên như nhau).
fn route_arrays(net: &Network, route: &Route, table: RouteTable) -> VarDictionary {
    let mut lanes = VarDictionary::new();
    for (lane, line) in table.lanes {
        lanes.set(lane, &PackedFloat64Array::from(line));
    }
    let names: PackedStringArray = route.steps.iter().map(|s| step_name(net, *s)).collect();
    // Mặt cắt không đổi suốt tuyến: tính ở đây vì GDScript mất vài mili giây để so cả bảng.
    let first = &table.sides[..table.sides.len().min(10)];
    let same = |a: &[f64], b: &[f64]| a.iter().zip(b).all(|(a, b)| (a - b).abs() <= 1e-6);
    let uniform = same(first, &[&first[5..], &first[..5]].concat())
        && table.sides.chunks(10).all(|row| same(first, row));
    vdict! {
        "error" => "",
        "points" => &points(&route.line.points),
        "headings" => &PackedFloat64Array::from(route.line.headings.clone()),
        "drive" => &PackedFloat64Array::from(route.drive.clone()),
        "speeds" => &PackedFloat64Array::from(table.speeds),
        "sides" => &PackedFloat64Array::from(table.sides),
        "walks" => &PackedFloat64Array::from(table.walks),
        "rails" => &PackedByteArray::from(table.rails),
        "lanes" => &lanes,
        "segments" => &names,
        "starts" => &PackedFloat64Array::from(table.starts),
        "uniform" => uniform,
    }
}

/// Bảng của đường đang được chỉ, kèm `start`, `finish`, `limits` như `info` của tuyến trong file. Đầu nào của đường không phải rìa
/// mạng thì không giới hạn.
fn guide_arrays(net: &Network, guide: &Guide, table: RouteTable) -> VarDictionary {
    let steps = &guide.route.steps;
    let ends_at = |step: &Step, exit: bool| {
        let seg = &net.segments[step.segment];
        let node = if (step.direction > 0) == exit {
            seg.to
        } else {
            seg.from
        };
        matches!(net.nodes[node].kind, NodeKind::End)
    };
    let mut limits = [f64::NEG_INFINITY, f64::INFINITY];
    if steps.first().is_some_and(|s| ends_at(s, false)) {
        limits[0] = 2.0;
    }
    if steps.last().is_some_and(|s| ends_at(s, true)) {
        limits[1] = guide.route.length() - 2.0;
    }
    let mut out = route_arrays(net, &guide.route, table);
    out.set("start", guide.station);
    out.set("finish", guide.finish);
    out.set("limits", &PackedFloat64Array::from(limits));
    out
}

fn class_name(class: Class) -> &'static str {
    match class {
        Class::Street => "street",
        Class::Ramp => "ramp",
        Class::Expressway => "expressway",
    }
}

/// Điểm trên mặt bằng của đường từ `from` tới `to`, mỗi 5 m.
fn flat_line(route: &Route, from: f64, to: f64) -> PackedVector2Array {
    let n = ((to - from) / 5.0).ceil().max(1.0) as usize;
    (0..=n)
        .map(|i| {
            let p = route.line.point(from + (to - from) * i as f64 / n as f64);
            Vector2::new(p.x as f32, p.z as f32)
        })
        .collect()
}

fn choice_dictionary(net: &Network, choice: &Choice) -> VarDictionary {
    let guide = &choice.guide;
    let (start, finish) = (guide.station, guide.finish);
    // Mét đi trên từng loại đường.
    let mut meters = [0.0; 3];
    let mut s = start;
    while s < finish {
        let class = net.segments[guide.route.stretch(net, s).step.segment].class;
        meters[class as usize] += 1.0;
        s += 1.0;
    }
    let mut roads = VarDictionary::new();
    for class in [Class::Street, Class::Ramp, Class::Expressway] {
        roads.set(class_name(class), meters[class as usize]);
    }
    let names: PackedStringArray = guide
        .route
        .steps
        .iter()
        .map(|s| step_name(net, *s))
        .collect();
    vdict! {
        "via" => &GString::from(&choice.via),
        "segments" => &names,
        "meters" => guide.meters_left(),
        "seconds" => guide.seconds_left(),
        "roads" => &roads,
        "line" => &flat_line(&guide.route, start, finish),
    }
}

fn move_dictionary(m: &guidance::Move) -> VarDictionary {
    let good: PackedInt32Array = m.good.iter().map(|l| *l as i32).collect();
    vdict! {
        "kind" => m.kind.name(),
        "turn" => m.turn.name(),
        "at" => m.at,
        "name" => &GString::from(&m.name),
        "lanes" => m.lanes as i64,
        "good" => &good,
    }
}

fn place_dictionary(net: &Network, p: &Place) -> VarDictionary {
    let junction = p.junction.map_or("", |n| net.nodes[n].id.as_str());
    vdict! {
        "segment" => &GString::from(&net.segments[p.segment].id),
        "s" => p.s,
        "x" => p.x,
        "lane" => p.lane.map_or(0, |l| l.lane),
        "speed_kmh" => p.speed_kmh,
        "junction" => &GString::from(junction),
    }
}

fn lane_dictionary(net: &Network, id: LaneId) -> VarDictionary {
    let seg = &net.segments[id.segment];
    let (from, to) = seg.lane_range(id.lane);
    let n = ((to - from) / 5.0).ceil().max(1.0) as usize;
    let mut line: Vec<Vector3> = (0..=n)
        .map(|i| {
            let s = from + (to - from) * i as f64 / n as f64;
            to_godot(seg.curve.at(s, seg.lane_center(s, id.lane)))
        })
        .collect();
    if id.lane < 0 {
        line.reverse();
    }
    vdict! {
        "segment" => &GString::from(&seg.id),
        "lane" => id.lane,
        "speed_kmh" => seg.speed_kmh((from + to) / 2.0),
        "points" => &PackedVector3Array::from(line),
    }
}

fn border_name(border: Border) -> &'static str {
    match border {
        Border::Guardrail => "guardrail",
        Border::Kerb => "kerb",
        Border::Town => "town",
        Border::None => "none",
    }
}

fn step_named(net: &Network, name: &str) -> Option<Step> {
    let (id, direction) = name.strip_prefix('-').map_or((name, 1), |id| (id, -1));
    Some(Step {
        segment: net.segment_index(id)?,
        direction,
    })
}

fn step_name(net: &Network, step: Step) -> GString {
    let sign = if step.direction < 0 { "-" } else { "" };
    GString::from(&format!("{sign}{}", net.segments[step.segment].id))
}

fn points(list: &[carsml_core::vehicle::Vec3]) -> PackedVector3Array {
    list.iter().map(|p| to_godot(*p)).collect()
}

fn rect(b: Bounds) -> Rect2 {
    let low = Vector2::new(b.low[0] as f32, b.low[1] as f32);
    Rect2::from_position_end(low, Vector2::new(b.high[0] as f32, b.high[1] as f32))
}

pub(crate) fn upright(at: Vector3, heading: f64) -> Transform3D {
    Transform3D::new(Basis::from_axis_angle(Vector3::UP, -heading as f32), at)
}
