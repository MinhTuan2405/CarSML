//! `CarSmlLesson`: bài tập lái nhìn từ GDScript. Luật nằm ở `carsml_core::lesson`; lớp này đọc `data/lessons/`, đưa trạng thái xe vào và
//! đưa kết luận ra.

use crate::car_sim::{CarSim, data_dir, read_vehicle, to_godot};
use crate::roads::{CarSmlRoads, upright};
use carsml_core::lesson::{
    Aids, Body, Engine, Gearbox, Leg, Lesson, Observation, Part, Place, Session, Status,
};
use carsml_core::road::Network;
use carsml_core::vehicle::Vec3;
use godot::prelude::*;
use std::sync::Arc;

/// Gọi `list` để biết các bài. `open` một bài trên mạng đường đã nạp, rồi mỗi khung hình một lần `advance`.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct CarSmlLesson {
    session: Option<Session>,
    net: Option<Arc<Network>>,
}

#[godot_api]
impl CarSmlLesson {
    /// Mọi bài theo thứ tự: `id`, `title`, `description`, `objective`, `road`, `route`, `manual`. Bài hỏng thì chỉ có `id` và `error`.
    #[func]
    fn list(&self) -> Array<VarDictionary> {
        let folder = data_dir().join("lessons");
        let Ok(files) = std::fs::read_dir(&folder) else {
            return Array::new();
        };
        let mut all: Vec<(u32, String, Result<Lesson, String>)> = files
            .filter_map(|f| {
                let name = f.ok()?.file_name().into_string().ok()?;
                let id = name.strip_suffix(".json")?.to_owned();
                let lesson = read_lesson(&id);
                let order = lesson.as_ref().map_or(u32::MAX, |l| l.order);
                Some((order, id, lesson))
            })
            .collect();
        all.sort_by(|a, b| (a.0, &a.1).cmp(&(b.0, &b.1)));
        all.iter()
            .map(|(_, id, lesson)| match lesson {
                Ok(l) => vdict! {
                    "id" => id.as_str(),
                    "title" => l.title.as_str(),
                    "description" => l.description.as_str(),
                    "objective" => l.objective.as_str(),
                    "road" => l.road.as_str(),
                    "route" => l.route.as_str(),
                    "manual" => l.vehicle.gearbox == Gearbox::Manual,
                },
                Err(e) => vdict! { "id" => id.as_str(), "error" => e.as_str() },
            })
            .collect()
    }

    /// Mở bài `id` trên mạng mà `roads` đang giữ, thân xe theo `data/vehicles/<vehicle>.toml`. Trả nội dung lỗi, rỗng là được.
    #[func]
    fn open(&mut self, roads: Gd<CarSmlRoads>, id: GString, vehicle: GString) -> GString {
        self.session = None;
        self.net = roads.bind().network();
        match self.start(&id.to_string(), &vehicle.to_string()) {
            Ok(session) => {
                self.session = Some(session);
                GString::new()
            }
            Err(e) => (&e).into(),
        }
    }

    /// Bài đang mở cần: `manual`, `engine_running` (máy nổ sẵn lúc đặt xe xuống), `aids` (như `CarSim.set_aids`), `spawn`, `restart`
    /// (chỗ đặt xe lần đầu và khi tập lại).
    #[func]
    fn setup(&self) -> VarDictionary {
        let Some(s) = &self.session else {
            return VarDictionary::new();
        };
        let l = s.lesson();
        vdict! {
            "manual" => l.vehicle.gearbox == Gearbox::Manual,
            "engine_running" => l.initial.engine == Engine::Running,
            "aids" => &aids(l.vehicle.aids),
            "spawn" => self.place(l.spawn),
            "restart" => self.place(l.restart()),
        }
    }

    /// Bắt đầu lại lượt tập.
    #[func]
    fn restart(&mut self) {
        if let Some(s) = &mut self.session {
            s.restart();
        }
    }

    /// Xét thêm một khung hình. `handbrake` là phanh tay đang giữ, 0..1. Trả "running", "passed" hoặc "failed"; có kết quả rồi thì giữ
    /// nguyên tới khi `restart`.
    #[func]
    fn advance(&mut self, car: Gd<CarSim>, handbrake: f64, delta: f64) -> GString {
        let (Some(s), Some(state)) = (&mut self.session, car.bind().state()) else {
            return "".into();
        };
        match s.advance(&Observation::of(&state, handbrake, delta)) {
            Status::Running => "running",
            Status::Passed => "passed",
            Status::Failed(_) => "failed",
        }
        .into()
    }

    /// Vì sao trượt: `kind`, `object` (tên vật trong dữ liệu sân), `is_gate`, `value`, `limit`, `part` (phần thân xe, rỗng là không rõ), `at`.
    #[func]
    fn fault(&self) -> VarDictionary {
        let Some(Status::Failed(f)) = self.session.as_ref().map(Session::status) else {
            return VarDictionary::new();
        };
        let yard = self.net.as_ref().and_then(|n| n.yard.as_ref());
        let name = yard.and_then(|y| y.names.get(&f.object));
        vdict! {
            "kind" => f.kind.name(),
            "object" => name.unwrap_or(&f.object).as_str(),
            // `wrong_order`: chặng bị bỏ là cổng chứ không phải ô dừng.
            "is_gate" => yard.is_some_and(|y| y.gates.iter().any(|g| g.id == f.object)),
            "value" => f.value,
            "limit" => f.limit,
            "part" => f.part.map_or("", Part::name),
            "at" => to_godot(f.at),
        }
    }

    /// Bước hướng dẫn đang hiện: `index` từ 0, `count`, `text` (có `{hành động}` chờ thay bằng tên phím).
    #[func]
    fn step(&self) -> VarDictionary {
        let Some(s) = &self.session else {
            return VarDictionary::new();
        };
        let steps = &s.lesson().steps;
        let i = s.step_index();
        vdict! {
            "index" => i as i64,
            "count" => steps.len() as i64,
            "text" => steps[i].text.as_str(),
        }
    }

    /// Mã ô đang là đích, rỗng là không có: ô dừng của chặng đang phải làm, hết chặng dừng thì là `target` của bài.
    #[func]
    fn target(&self) -> GString {
        let Some(s) = &self.session else {
            return GString::new();
        };
        let l = s.lesson();
        let next = l
            .course
            .iter()
            .skip(s.legs_done())
            .find_map(|leg| match leg {
                Leg::Stop { area, .. } => Some(area),
                Leg::Gate(_) => None,
            });
        let any = if l.course.is_empty() {
            l.target.as_ref()
        } else {
            None
        };
        next.or(any).map_or(GString::new(), GString::from)
    }

    /// Các cọc đã bị chạm, số thứ tự như trong `CarSmlRoads.yard().cones`.
    #[func]
    fn cones_hit(&self) -> PackedInt32Array {
        let hit = self.session.as_ref().map_or(&[][..], |s| s.cones_hit());
        hit.iter().map(|i| *i as i32).collect()
    }

    #[func]
    fn seconds(&self) -> f64 {
        self.session.as_ref().map_or(0.0, Session::seconds)
    }
}

impl CarSmlLesson {
    fn start(&self, id: &str, vehicle: &str) -> Result<Session, String> {
        let yard = self
            .net
            .as_ref()
            .and_then(|n| n.yard.as_ref())
            .ok_or("mạng đường này không có sân tập")?;
        Session::new(read_lesson(id)?, yard, Body::of(&read_vehicle(vehicle)?))
            .map_err(|e| format!("bài {id}: {e}"))
    }

    fn place(&self, p: Place) -> Transform3D {
        let at = Vec3::new(p.at[0], 0.0, p.at[1]);
        let y = self.net.as_ref().map_or(0.0, |n| n.ground_height(at));
        upright(
            to_godot(Vec3::new(at.x, y, at.z)),
            p.heading_deg.to_radians(),
        )
    }
}

fn aids(a: Aids) -> VarDictionary {
    vdict! {
        "auto_clutch" => a.auto_clutch,
        "auto_start" => a.auto_start,
        "anti_stall" => a.anti_stall,
        "hill_start" => a.hill_start,
        "simple_gearbox" => a.simple_gearbox,
    }
}

fn read_lesson(id: &str) -> Result<Lesson, String> {
    if !id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
        return Err(format!("mã bài không hợp lệ: '{id}'"));
    }
    let path = data_dir().join("lessons").join(format!("{id}.json"));
    let text =
        std::fs::read_to_string(&path).map_err(|e| format!("không đọc được {path:?}: {e}"))?;
    Lesson::from_json(&text).map_err(|e| format!("lessons/{id}.json: {e}"))
}
