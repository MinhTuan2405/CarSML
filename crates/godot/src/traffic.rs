//! `CarSmlTraffic`: xe do máy lái nhìn từ GDScript. Mọi quyết định và chuyển động nằm ở `carsml_core::traffic`; lớp này chỉ đưa đồng hồ, chỗ
//! của người chơi vào và đưa vị trí các xe ra.

use crate::car_sim::{data_dir, from_godot, to_godot};
use crate::roads::CarSmlRoads;
use crate::traffic_lamps::{BRAKE, Doing, LEFT, RIGHT, TrafficLamps};
use crate::traffic_people::People;
use carsml_core::road::LaneId;
use carsml_core::road::curve::{flat_distance, heading_of, wrap};
use carsml_core::traffic::map::PathKind;
use carsml_core::traffic::{Body, Event, Player, Spec, TICK, Traffic};
use carsml_core::vehicle::Vec3;
use godot::prelude::*;

/// Chỗ một xe được vẽ.
#[derive(Clone, Copy)]
struct Pose {
    id: u32,
    at: Vec3,
    heading: f64,
    pitch: f64,
}

/// Gọi `open` trước. Rồi `start`, `populate`, và mỗi `tick()` giây mô phỏng một lần `step`.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
pub(crate) struct CarSmlTraffic {
    pub(crate) traffic: Option<Traffic>,
    player: Option<Player>,
    /// Chỗ các xe ở nhịp trước, xếp theo id, để vẽ chỗ ở giữa hai nhịp.
    before: Vec<Pose>,
    lamps: TrafficLamps,
    /// Người đi bộ, các hàm ở `traffic_people.rs`.
    pub(crate) people: People,
}

#[godot_api]
impl CarSmlTraffic {
    /// Mở mạng mà `roads` đang giữ, đọc `data/traffic/vehicles.toml`. Trả nội dung lỗi, rỗng là được.
    #[func]
    fn open(&mut self, roads: Gd<CarSmlRoads>) -> GString {
        let road = roads.bind().road().to_string();
        let Some(net) = roads.bind().network() else {
            return "chưa có mạng đường".into();
        };
        let path = data_dir().join("traffic").join("vehicles.toml");
        let spec = std::fs::read_to_string(&path)
            .map_err(|e| format!("không đọc được {path:?}: {e}"))
            .and_then(|text| Spec::from_toml(&text));
        let opened = spec.and_then(|spec| {
            let traffic = Traffic::new(net, spec, 0);
            Ok((People::open(&road, &traffic)?, traffic))
        });
        match opened {
            Ok((people, traffic)) => {
                (self.people, self.traffic) = (people, Some(traffic));
                GString::new()
            }
            Err(e) => (&e).into(),
        }
    }

    /// Các loại xe: `model`, `size` (rộng, cao, dài), `wheel_radius`, `wheelbase`, `bike` (là xe máy). Thứ tự này là `kinds` của `near`.
    #[func]
    fn kinds(&self) -> Array<VarDictionary> {
        let Some(t) = &self.traffic else {
            return Array::new();
        };
        let all = t.spec.vehicles.iter().map(|v| {
            vdict! {
                "model" => v.model.as_str(),
                "size" => Vector3::new(v.width as f32, v.height as f32, v.length as f32),
                "wheel_radius" => v.wheel_radius,
                "wheelbase" => v.wheelbase,
                "bike" => v.bike.is_some(),
            }
        });
        all.collect()
    }

    /// Độ dài một nhịp, giây.
    #[func]
    fn tick(&self) -> f64 {
        TICK
    }

    /// Số xe mà file mạng đường muốn giữ; -1 là file không ghi.
    #[func]
    fn wanted_cars(&self) -> i64 {
        let cars = self.traffic.as_ref().and_then(|t| t.net.cars);
        cars.map_or(-1, |n| n as i64)
    }

    /// Số xe máy mà file mạng đường muốn giữ, 0 là không có.
    #[func]
    fn wanted_bikes(&self) -> i64 {
        self.traffic.as_ref().map_or(0, |t| t.net.bikes as i64)
    }

    /// Bỏ hết xe, bắt đầu lại từ `seed`; `clock` là đồng hồ đèn.
    #[func]
    fn start(&mut self, seed: i64, clock: f64) {
        if let Some(t) = &mut self.traffic {
            t.clear(seed as u64, clock);
        }
        self.before.clear();
        self.lamps.clear();
    }

    #[func]
    fn set_target(&mut self, cars: i64) {
        if let Some(t) = &mut self.traffic {
            t.set_target(cars.max(0) as usize);
        }
    }

    /// Số xe máy giữ trên mạng, ngoài số ô tô của `set_target`.
    #[func]
    fn set_bikes(&mut self, bikes: i64) {
        if let Some(t) = &mut self.traffic {
            t.set_bikes(bikes.max(0) as usize);
        }
    }

    /// Xếp xe và người khắp mạng cho tới đủ số muốn giữ, chừa chỗ quanh người chơi.
    #[func]
    fn populate(&mut self) {
        let player = self.player;
        if let Some(t) = self.with_sidewalks() {
            t.populate(player);
        }
        self.remember();
        self.advance_lamps(0.0);
    }

    /// Đặt một xe ở lý trình `s` của đoạn, chạy `speed` m/s, không kiểm có đè lên xe khác không. Trả id, -1 là không đặt được.
    #[func]
    fn place(&mut self, model: GString, segment: GString, lane: i32, s: f64, speed: f64) -> i64 {
        let Some(t) = &mut self.traffic else {
            return -1;
        };
        let Some(segment) = t.net.segment_index(&segment.to_string()) else {
            return -1;
        };
        let id = t.place(&model.to_string(), LaneId { segment, lane }, s, speed);
        self.remember();
        self.advance_lamps(0.0);
        id.map_or(-1, i64::from)
    }

    /// Chỉnh một xe đã đặt: `limit` là tốc độ cao nhất, m/s; `exit` là tên đầu cụt nó đi tới, rỗng là để nguyên.
    #[func]
    fn direct(&mut self, id: i64, limit: f64, exit: GString) {
        let Some(t) = &mut self.traffic else { return };
        let exit = exit.to_string();
        let gate = |g: &carsml_core::traffic::map::Gate| t.net.nodes[g.node].id == exit;
        let gate = t.map.gates.iter().position(gate);
        if let Some(car) = u32::try_from(id).ok().and_then(|id| t.car_mut(id)) {
            car.limit = limit;
            car.exit = gate.unwrap_or(car.exit);
        }
    }

    /// Chỗ người chơi: `at` là gốc xe trên mặt đường, `half` là nửa bề ngang và nửa chiều dài.
    #[func]
    fn set_player(&mut self, at: Transform3D, velocity: Vector3, half: Vector2) {
        self.player = Some(Player {
            body: Body {
                at: from_godot(at.origin),
                heading: heading_of(from_godot(-at.basis.col_c())),
                half_length: half.y.into(),
                half_width: half.x.into(),
            },
            velocity: from_godot(velocity),
        });
    }

    #[func]
    fn no_player(&mut self) {
        self.player = None;
    }

    /// Chạy một nhịp; `clock` là đồng hồ đèn ở đầu nhịp.
    #[func]
    fn step(&mut self, clock: f64) {
        self.remember();
        if let Some(t) = &mut self.traffic {
            t.step(clock, self.player);
        }
        self.advance_lamps(TICK);
    }

    #[func]
    fn count(&self) -> i64 {
        self.traffic.as_ref().map_or(0, |t| t.cars().len() as i64)
    }

    /// Chỗ thân xe loại `kind` đi qua ở từng đường rẽ của mạng, để thử xem có vướng gì trong cảnh: `from`, `from_lane`, `to`, `to_lane`,
    /// `at` (cách nhau nửa mét).
    #[func]
    fn turns(&self, kind: i64) -> Array<VarDictionary> {
        let mut out = Array::new();
        let Some((t, vehicle)) = self
            .traffic
            .as_ref()
            .and_then(|t| Some((t, t.spec.vehicles.get(usize::try_from(kind).ok()?)?)))
        else {
            return out;
        };
        for (link, path) in t.map.paths.iter().enumerate() {
            let PathKind::Link(l) = path.kind else {
                continue;
            };
            let l = &t.net.links[l];
            let at: Array<Transform3D> = t
                .map
                .sweep(link, vehicle)
                .iter()
                .map(|b| {
                    transform_of(Pose {
                        id: 0,
                        at: b.at,
                        heading: b.heading,
                        pitch: 0.0,
                    })
                })
                .collect();
            out.push(&vdict! {
                "from" => &GString::from(&t.net.segments[l.from.segment].id),
                "from_lane" => l.from.lane,
                "to" => &GString::from(&t.net.segments[l.to.segment].id),
                "to_lane" => l.to.lane,
                "at" => &at,
            });
        }
        out
    }

    /// Các xe cách `at` dưới `range` mét, vẽ ở giữa nhịp trước (`blend` 0) và nhịp này (1). Các mảng cùng thứ tự: `ids`, `kinds`, `at`,
    /// `speeds` (m/s), `accelerations`, `signals` (-1 trái, 1 phải), `lamps` (đèn đang sáng, đã tính nhịp nháy: 1 phanh + 2 xi nhan trái
    /// + 4 xi nhan phải), `bends` (thân xe đang quay bao nhiêu rad mỗi mét, dương là sang phải; để vẽ góc lái và độ nghiêng của xe máy).
    #[func]
    fn near(&self, at: Vector3, range: f64, blend: f64) -> VarDictionary {
        let mut ids = PackedInt32Array::new();
        let mut kinds = PackedInt32Array::new();
        let mut poses: Array<Transform3D> = Array::new();
        let mut speeds = PackedFloat32Array::new();
        let mut accelerations = PackedFloat32Array::new();
        let mut signals = PackedInt32Array::new();
        let mut lamps = PackedInt32Array::new();
        let mut bends = PackedFloat32Array::new();
        let center = from_godot(at);
        if let Some(t) = &self.traffic {
            for car in t.cars() {
                let now = pose(t, car);
                if flat_distance(now.at, center) > range {
                    continue;
                }
                ids.push(car.id as i32);
                kinds.push(car.kind as i32);
                poses.push(transform_of(self.blended(now, blend)));
                speeds.push(car.v as f32);
                accelerations.push(car.a as f32);
                signals.push(car.signal);
                lamps.push(self.lamps.lit(car.id));
                bends.push(car.bend as f32);
            }
        }
        vdict! {
            "ids" => &ids, "kinds" => &kinds, "at" => &poses, "speeds" => &speeds, "accelerations" => &accelerations, "signals" => &signals,
            "lamps" => &lamps, "bends" => &bends,
        }
    }

    /// Một xe, cho bài thử và chụp ảnh: `model`, `at`, `speed`, `acceleration`, `signal`, `brake_lamp`, `left_lamp`, `right_lamp`, `segment` và `lane` (hoặc `junction`), `why`
    /// (điều đang giữ nó lại), `still` (giây đã đứng), riêng xe máy có `aside` (lệch khỏi tim làn, m, dương là bên phải). Rỗng là xe đã rời mạng.
    #[func]
    fn car(&self, id: i64) -> VarDictionary {
        let Some((t, car)) = self
            .traffic
            .as_ref()
            .and_then(|t| Some((t, t.car(u32::try_from(id).ok()?)?)))
        else {
            return VarDictionary::new();
        };
        let mut out = vdict! {
            "model" => t.spec.vehicles[car.kind].model.as_str(),
            "at" => transform_of(pose(t, car)),
            "speed" => car.v,
            "acceleration" => car.a,
            "signal" => car.signal,
            "brake_lamp" => self.lamps.lit(car.id) & BRAKE != 0,
            "left_lamp" => self.lamps.lit(car.id) & LEFT != 0,
            "right_lamp" => self.lamps.lit(car.id) & RIGHT != 0,
            "why" => format!("{:?}", car.why).as_str(),
            "still" => car.still,
        };
        if let Some(ride) = &car.ride {
            out.set("aside", ride.x);
        }
        match t.map.paths[car.path].kind {
            PathKind::Lane(l) => {
                out.set("segment", t.net.segments[l.segment].id.as_str());
                out.set("lane", l.lane);
            }
            PathKind::Link(l) => {
                out.set("junction", t.net.nodes[t.net.links[l].node].id.as_str());
            }
        }
        out
    }

    /// Việc đã xảy ra từ lần hỏi trước: `{"kind": "hit", "id", "speed"}` `{"kind": "stuck", "id", "why", "seconds"}`, hoặc
    /// `{"kind": "blind_spot", "id", "side"}` (xe máy nằm trong điểm mù của người chơi quá một giây; `side` -1 là bên trái),
    /// `{"kind": "struck", "id", "at", "speed", "on_crosswalk", "light"}` (xe người chơi chạm người đi bộ `id`, lúc chạy `speed` m/s; `light` là đèn
    /// của xe ở vạch đó: `green`, `yellow`, `red`, rỗng là chỗ không đèn).
    #[func]
    fn events(&mut self) -> Array<VarDictionary> {
        let events = self.traffic.as_mut().map_or(Vec::new(), Traffic::events);
        let tell = |e: Event| match e {
            Event::Hit { id, speed } => vdict! { "kind" => "hit", "id" => id, "speed" => speed },
            Event::Stuck { id, why, seconds } => {
                vdict! { "kind" => "stuck", "id" => id, "why" => format!("{why:?}").as_str(), "seconds" => seconds }
            }
            Event::BlindSpot { id, side } => {
                vdict! { "kind" => "blind_spot", "id" => id, "side" => side }
            }
            Event::Struck {
                walker,
                at,
                speed,
                on_crosswalk,
                light,
            } => {
                let light = light.map_or(String::new(), |l| format!("{l:?}").to_lowercase());
                vdict! {
                    "kind" => "struck", "id" => walker, "at" => to_godot(at), "speed" => speed,
                    "on_crosswalk" => on_crosswalk, "light" => light.as_str(),
                }
            }
        };
        events.into_iter().map(tell).collect()
    }
}

impl CarSmlTraffic {
    fn advance_lamps(&mut self, dt: f64) {
        let Some(t) = &self.traffic else { return };
        let doing = |c: &carsml_core::traffic::Car| Doing {
            speed: c.v,
            acceleration: c.a,
            signal: c.signal,
        };
        self.lamps
            .advance(dt, t.cars().iter().map(|c| (c.id, doing(c))));
    }

    pub(crate) fn remember(&mut self) {
        if let Some(t) = &self.traffic {
            self.people.remember(t);
            self.before.clear();
            self.before.extend(t.cars().iter().map(|c| pose(t, c)));
        }
    }

    fn blended(&self, now: Pose, blend: f64) -> Pose {
        let Ok(i) = self.before.binary_search_by_key(&now.id, |p| p.id) else {
            return now;
        };
        let old = self.before[i];
        Pose {
            id: now.id,
            at: old.at + (now.at - old.at) * blend,
            heading: old.heading + wrap(now.heading - old.heading) * blend,
            pitch: old.pitch + (now.pitch - old.pitch) * blend,
        }
    }
}

fn pose(t: &Traffic, car: &carsml_core::traffic::Car) -> Pose {
    let body = t.body(car);
    Pose {
        id: car.id,
        at: body.at,
        heading: body.heading,
        pitch: t.grade(car).atan(),
    }
}

fn transform_of(p: Pose) -> Transform3D {
    let basis = Basis::from_axis_angle(Vector3::UP, -p.heading as f32)
        * Basis::from_axis_angle(Vector3::RIGHT, p.pitch as f32);
    Transform3D::new(basis, to_godot(p.at))
}
