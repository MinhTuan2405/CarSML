//! `CarSmlRoads`: mạng đường nhìn từ GDScript. Đọc file, kiểm lỗi, dựng lưới, định vị, tìm đường đều nằm ở `carsml_core::road`.

use crate::car_sim::{data_dir, from_godot, to_godot};
use carsml_core::road::mesh::{self, Material, Soup};
use carsml_core::road::{
    LEFT, LaneId, Network, NodeKind, Place, Problem, RIGHT, Route, SignData, SignalHead, Step, Turn,
};
use carsml_core::signals::Light;
use carsml_core::signs::Library;
use godot::prelude::*;

/// Gọi `load_file` trước; các hàm khác trả rỗng khi chưa có mạng nào.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct CarSmlRoads {
    net: Option<Network>,
    model: Option<mesh::Model>,
    heads: Vec<SignalHead>,
}

#[godot_api]
impl CarSmlRoads {
    /// Đọc `data/roads/<id>.json`. Trả danh sách lỗi `line`, `place`, `reason`, `text`, `at` ([x, z], có thể thiếu); rỗng là được.
    #[func]
    fn load_file(&mut self, id: GString) -> Array<VarDictionary> {
        let id = id.to_string();
        if id.is_empty() || !id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
            return one_problem(format!("mã đường không hợp lệ: '{id}'"));
        }
        let path = data_dir().join("roads").join(format!("{id}.json"));
        match std::fs::read_to_string(&path) {
            Ok(text) => self.read(&text),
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
            let mut out = route_arrays(net, &route);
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
            Ok(route) => route_arrays(net, &route),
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

    /// `segment`, `s`, `x`, `lane` (0 là ngoài làn), `speed_kmh`, `junction` (chuỗi rỗng khi không ở nút). Ngoài đường thì rỗng.
    #[func]
    fn locate(&self, position: Vector3, heading: f64) -> VarDictionary {
        let place = |net: &Network| {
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
    /// `range` (khoảng có mặt đường riêng), `width` ([trái, phải] tới mép nhựa, ở giữa đoạn).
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
                vdict! {
                    "id" => &GString::from(&seg.id),
                    "name" => &GString::from(&seg.name),
                    "from" => &GString::from(&net.nodes[seg.from].id),
                    "to" => &GString::from(&net.nodes[seg.to].id),
                    "length" => seg.length(),
                    "points" => &line,
                    "speeds" => &speeds,
                    "range" => Vector2::new(from as f32, to as f32),
                    "width" => Vector2::new(left as f32, right as f32),
                }
            })
        })
        .collect()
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
        self.net = None;
        self.model = None;
        self.heads.clear();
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
                self.net = Some(net);
                Array::new()
            }
            Err(problems) => problems.iter().map(problem).collect(),
        }
    }

    fn model(&mut self) -> Option<&mesh::Model> {
        if self.model.is_none() {
            self.model = Some(mesh::build(self.net.as_ref()?));
        }
        self.model.as_ref()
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
/// phải, 2 hộ lan trái, 4 dải phân cách có hộ lan); `lanes[làn]` là tim làn, dương là cùng chiều tuyến. Kèm `segments` và `starts` (lý trình bắt đầu mỗi đoạn).
fn route_arrays(net: &Network, route: &Route) -> VarDictionary {
    let n = route.line.points.len();
    let mut sides = Vec::with_capacity(n * 10);
    let mut walks = Vec::with_capacity(n * 2);
    let mut rails = Vec::with_capacity(n);
    let mut speeds = Vec::with_capacity(n);
    let mut starts: Vec<f64> = Vec::new();
    for i in 0..n {
        let s = i as f64;
        let [right, left] = route.sides(net, s);
        for v in [right, left] {
            sides.extend([v.median, v.inner_line, v.outer_line, v.border, v.edge]);
            walks.push(v.walk);
        }
        rails.push(u8::from(right.rail) + 2 * u8::from(left.rail) + 4 * u8::from(right.barrier));
        speeds.push(route.speed_kmh(net, s));
        while starts.len() <= route.stretch(net, s).index {
            starts.push(s);
        }
    }
    let most = route.steps.iter().map(|s| {
        let seg = &net.segments[s.segment];
        seg.lanes(1).max(seg.lanes(-1)) as i32
    });
    let mut lanes = VarDictionary::new();
    for lane in 1..=most.max().unwrap_or(1) {
        for lane in [lane, -lane] {
            let line: PackedFloat64Array =
                (0..n).map(|i| route.lane_x(net, i as f64, lane)).collect();
            lanes.set(lane, &line);
        }
    }
    let names: PackedStringArray = route.steps.iter().map(|s| step_name(net, *s)).collect();
    vdict! {
        "error" => "",
        "points" => &points(&route.line.points),
        "headings" => &PackedFloat64Array::from(route.line.headings.clone()),
        "drive" => &PackedFloat64Array::from(route.drive.clone()),
        "speeds" => &PackedFloat64Array::from(speeds),
        "sides" => &PackedFloat64Array::from(sides),
        "walks" => &PackedFloat64Array::from(walks),
        "rails" => &PackedByteArray::from(rails),
        "lanes" => &lanes,
        "segments" => &names,
        "starts" => &PackedFloat64Array::from(starts),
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

fn upright(at: Vector3, heading: f64) -> Transform3D {
    Transform3D::new(Basis::from_axis_angle(Vector3::UP, -heading as f32), at)
}
