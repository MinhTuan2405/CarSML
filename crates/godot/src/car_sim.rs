//! `CarSim`: xe mô phỏng nhìn từ GDScript. Lõi tính chuyển động, lớp này chỉ đổi kiểu dữ liệu và trả lời
//! các câu hỏi về mặt đường, vật cản bằng truy vấn vào thế giới vật lý của Godot (Jolt).

use carsml_core::units::ms_to_kmh;
use carsml_core::vehicle::{
    BodyBox, Contact, Controls, DriverAids, EngineState, Gearbox, Ground, Pose, Refusal, Selector,
    Vec3, VehicleSim, VehicleSnapshot, VehicleSpec, VehicleState, World,
};
use godot::classes::{
    BoxShape3D, Os, PhysicsDirectSpaceState3D, PhysicsRayQueryParameters3D,
    PhysicsShapeQueryParameters3D, ProjectSettings,
};
use godot::prelude::*;
use std::path::{Path, PathBuf};

/// Dữ liệu `set_meta` trên thân va chạm của mặt đường: độ bám so với nhựa khô, dành cho chỗ khác với cả tuyến (vũng nước, cỏ).
const GRIP_META: &str = "grip";
/// Số cặp điểm chạm tối đa lấy về mỗi lần hỏi.
const MAX_CONTACTS: i32 = 16;
/// Nạp chuyến đã lưu: mặt đường phải nằm trong khoảng này trên hay dưới gốc xe, m. Rộng để xe lưu lúc đang nảy vẫn nạp được.
const GROUND_WITHIN: f64 = 3.0;

/// Cách dùng: `load_vehicle` → `set_world` → `reset`, rồi mỗi khung hình `set_input`, `advance(delta)`,
/// gán `get_transform()` cho xe và đọc `get_state()`.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
pub(crate) struct CarSim {
    sim: Option<VehicleSim>,
    aids: DriverAids,
    clutch: f64,
    world: Option<GodotWorld>,
}

#[godot_api]
impl CarSim {
    /// Nạp `data/vehicles/<id>.toml`. Trả chuỗi rỗng khi được, không thì trả nội dung lỗi.
    #[func]
    fn load_vehicle(&mut self, id: GString) -> GString {
        match read_vehicle(&id.to_string()) {
            Ok(spec) => {
                self.sim = Some(VehicleSim::with_aids(spec, self.aids));
                GString::new()
            }
            Err(error) => GString::from(&error),
        }
    }

    /// Thế giới để dò mặt đường và va chạm, thường là `get_world_3d().direct_space_state`.
    /// `exclude` chứa RID các vật phải bỏ qua, ví dụ thân va chạm gắn theo chính xe này.
    #[func]
    fn set_world(
        &mut self,
        space: Gd<PhysicsDirectSpaceState3D>,
        collision_mask: u32,
        exclude: Array<Rid>,
    ) {
        self.world = Some(GodotWorld::new(space, collision_mask, &exclude));
    }

    /// Độ bám của cả tuyến đường so với nhựa khô: 1 là khô, nhựa ướt khoảng 0.7. Gọi sau `set_world`.
    #[func]
    fn set_road_grip(&mut self, grip: f64) {
        match &mut self.world {
            Some(world) if grip.is_finite() && grip > 0.0 => world.grip = grip,
            _ => godot_error!(
                "CarSim.set_road_grip: cần set_world trước và độ bám dương, nhận {grip}"
            ),
        }
    }

    /// Đặt xe đứng yên ở số P, đầy bình. Gốc của `start` là điểm trên mặt đường dưới giữa thân xe,
    /// đầu xe hướng về -Z của nó. Chỉ lấy vị trí và hướng, độ nghiêng xe tự theo mặt đường.
    #[func]
    fn reset(&mut self, start: Transform3D) {
        if let Some(sim) = &mut self.sim {
            let back = start.basis.col_c();
            let yaw = f64::from(back.x).atan2(f64::from(back.z));
            sim.reset(from_godot(start.origin), yaw);
        }
    }

    /// Ga, phanh, phanh tay: 0..1. Lái: -1 hết trái, +1 hết phải. Giữ nguyên tới lần gọi sau.
    #[func]
    fn set_input(&mut self, throttle: f64, brake: f64, steer: f64, handbrake: f64) {
        if let Some(sim) = &mut self.sim {
            sim.set_controls(Controls {
                throttle,
                brake,
                steer,
                handbrake,
                clutch: self.clutch,
            });
        }
    }

    /// Bàn đạp côn của xe số sàn: 0 là nhả, 1 là đạp hết. Gọi trước `set_input` của khung hình đó; xe tự động bỏ qua.
    #[func]
    fn set_clutch(&mut self, clutch: f64) {
        self.clutch = clutch;
    }

    /// Hỗ trợ người lái, khóa nào thiếu là tắt: `auto_clutch`, `auto_start`, `anti_stall`, `hill_start`, `simple_gearbox`.
    /// Áp ngay và giữ qua `reset`, `load_vehicle`. Không có `auto_start` thì `reset` đặt xe xuống với máy tắt.
    #[func]
    fn set_aids(&mut self, aids: VarDictionary) {
        let on = |key: &str| {
            aids.get(key)
                .and_then(|v| v.try_to::<bool>().ok())
                .unwrap_or(false)
        };
        self.aids = DriverAids {
            auto_clutch: on("auto_clutch"),
            auto_start: on("auto_start"),
            anti_stall: on("anti_stall"),
            hill_start: on("hill_start"),
            simple_gearbox: on("simple_gearbox"),
        };
        if let Some(sim) = &mut self.sim {
            sim.set_aids(self.aids);
        }
    }

    /// Nhấn nút khởi động. Đang nổ thì tắt máy; chưa nổ mà đạp côn (xe tự động: đạp phanh ở P, N) thì đề; không đạp thì chỉ
    /// bật, tắt điện. Trả `false` khi bị từ chối, lý do ở `refusal`.
    #[func]
    fn press_start(&mut self) -> bool {
        self.sim.as_mut().is_some_and(VehicleSim::press_start)
    }

    /// Gạt cần số. Trả `false` khi bị khóa, lý do ở `refusal`. Gọi sau `set_input` của khung hình đó.
    /// Tự động: "P", "R", "N", "D", "S"; "+" và "-" lên xuống số bằng tay (M). Phải đạp phanh để rời P và để vào R, D lúc đứng
    /// yên; không vào P hay đảo chiều khi xe còn chạy.
    /// Số sàn: "R", "N", "1".."6", "+", "-"; "D" là vào số 1 khi đang ở mo. Phải đạp côn, trừ khi có hỗ trợ côn.
    #[func]
    fn request_gear(&mut self, gear: GString) -> bool {
        let Some(sim) = &mut self.sim else {
            return false;
        };
        match gear.to_string().as_str() {
            "P" => sim.select(Selector::P),
            "R" => sim.select(Selector::R),
            "N" => sim.select(Selector::N),
            "D" => sim.select(Selector::D),
            "S" => sim.select(Selector::S),
            "+" => sim.shift(1),
            "-" => sim.shift(-1),
            other => match other.parse::<i32>() {
                Ok(number) if (1..=9).contains(&number) => sim.shift_to(number),
                _ => {
                    godot_error!("CarSim.request_gear: không có số '{other}'");
                    false
                }
            },
        }
    }

    /// Chạy mô phỏng thêm `delta` giây ở nhịp cố định bên trong. Gọi từ `_process` hay `_physics_process`
    /// đều cho cùng quỹ đạo, miễn chỉ gọi ở một nơi.
    #[func]
    fn advance(&mut self, delta: f64) {
        let (Some(sim), Some(world)) = (&mut self.sim, &self.world) else {
            godot_error!("CarSim.advance: cần gọi load_vehicle và set_world trước");
            return;
        };
        if !world.space.is_instance_valid() {
            godot_error!("CarSim.advance: thế giới vật lý đã bị xóa, gọi lại set_world");
            return;
        }
        sim.advance(delta, world);
    }

    /// Vị trí để vẽ xe, đã nội suy cho mượt. Gốc và hướng như trong `reset`.
    #[func]
    fn get_transform(&self) -> Transform3D {
        self.sim.as_ref().map_or(Transform3D::IDENTITY, |sim| {
            transform_of(&sim.render_pose())
        })
    }

    /// Lượng xăng trong bình, lít.
    #[func]
    fn set_fuel(&mut self, liters: f64) {
        if let Some(sim) = &mut self.sim {
            sim.set_fuel(liters);
        }
    }

    /// Trạng thái sau nhịp gần nhất; rỗng khi chưa nạp xe. Mảng bốn bánh xếp: trước trái, trước phải,
    /// sau trái, sau phải.
    #[func]
    fn get_state(&self) -> VarDictionary {
        let Some(sim) = &self.sim else {
            return VarDictionary::new();
        };
        let s = sim.state();
        let four = |v: [f64; 4]| PackedFloat64Array::from(v);
        let selector = match s.selector {
            Selector::P => "P",
            Selector::R => "R",
            Selector::N => "N",
            Selector::D => "D",
            Selector::S => "S",
            Selector::M => "M",
        };
        let engine = match s.engine {
            EngineState::Off => "off",
            EngineState::On => "on",
            EngineState::Cranking => "cranking",
            EngineState::Running => "running",
            EngineState::Stalled => "stalled",
        };
        let refusal = match s.refusal {
            None => "",
            Some(Refusal::Brake) => "brake",
            Some(Refusal::Clutch) => "clutch",
            Some(Refusal::Moving) => "moving",
            Some(Refusal::OverRev) => "over_rev",
            Some(Refusal::Neutral) => "neutral",
            Some(Refusal::NoGear) => "no_gear",
        };
        let manual = matches!(sim.spec().transmission.gearbox, Gearbox::Manual(_));
        let aids = sim.aids();
        vdict! {
            // Tốc độ theo hướng đầu xe, âm khi lùi.
            "speed_kmh" => ms_to_kmh(s.speed),
            "speed" => s.speed,
            "velocity" => to_godot(s.velocity),
            // rad/s, dương là quay trái.
            "yaw_rate" => s.yaw_rate,
            // Góc thân xe so với mặt đường, rad: pitch dương là ngóc mũi, roll dương là nghiêng sang phải.
            "pitch" => s.pitch,
            "roll" => s.roll,
            "rpm" => s.engine_rpm,
            // 0..1, lượng khí hút vào so với mở hết ga ở cùng vòng tua.
            "engine_load" => s.engine_load,
            // N·m trên trục khuỷu, âm khi máy hãm xe.
            "engine_torque" => s.engine_torque,
            // "off", "on" (bật điện, chưa nổ), "cranking" (đang đề), "running", "stalled" (chết máy).
            "engine" => engine,
            "max_rpm" => sim.spec().engine.max_rpm,
            // Tự động: P, R, N, D, S, M. Số sàn: R, N, và D khi đang ở một số tiến.
            "selector" => selector,
            // -1 lùi, 0 không gài, 1.. số tiến.
            "gear" => s.gear,
            "gears" => sim.spec().transmission.ratios.len() as i64,
            "manual" => manual,
            // Người lái phải tự đạp côn; phải tự chọn số.
            "needs_clutch" => manual && !aids.clutch_is_automatic(),
            "needs_shifting" => manual && !aids.simple_gearbox,
            "auto_start" => aids.auto_start,
            // 0 côn cắt hẳn, 1 dính hẳn; vòng tua trục vào hộp số, bằng vòng tua máy khi côn dính.
            "clutch_grip" => s.clutch_grip,
            "input_rpm" => s.input_rpm,
            // Vì sao lần gạt số hay nhấn nút khởi động gần nhất bị từ chối; rỗng là được.
            "refusal" => refusal,
            // Số lần bánh răng nghiến vì vào số sai, đếm từ lúc đặt xe; một lần gạt giữ nhiều khung hình chỉ tính một.
            "grinds" => i64::from(s.grinds),
            "parking_brake" => s.parking_brake,
            "hill_hold" => s.hill_hold,
            // Góc quanh trục Y, rad, dương là trái: gán thẳng cho rotation.y của bánh.
            "wheel_steer" => &four(s.wheel_steer),
            // rad, dương là trái.
            "steering_wheel" => s.steering_wheel,
            // Góc vô lăng khi đánh hết lái, rad; mô-men tự trả lái trên vành vô lăng, N·m, dương là kéo sang trái.
            "steering_wheel_max" => sim.spec().steering.max_angle_deg.to_radians() * sim.spec().steering.ratio,
            "steering_torque" => sim.steering_torque(),
            // rad/s, dương khi xe tiến.
            "wheel_speed" => &four(s.wheel_speed),
            // rad, 0..2π.
            "wheel_angle" => &four(s.wheel_angle),
            // Mặt lốp trượt trên đường, m/s.
            "wheel_slip" => &four(s.wheel_slip),
            // Độ nén treo so với lúc đứng yên, m, dương là bánh đi lên. Đã nội suy cùng `get_transform`.
            "wheel_travel" => &four(sim.render_travel()),
            // N.
            "wheel_load" => &four(s.wheel_load),
            "abs_active" => s.abs_active,
            "traction_control_active" => s.traction_control_active,
            "fuel_l" => s.fuel_l,
            "fuel_used_l" => s.fuel_used_l,
            "fuel_capacity_l" => sim.spec().fuel.capacity_l,
            "distance_m" => s.distance,
            "wheels_on_ground" => s.wheels_on_ground as i64,
        }
    }
}

/// Cho `CarSmlTrip` (trip.rs): lưu và nạp lại chuyến đang chạy.
impl CarSim {
    pub(crate) fn state(&self) -> Option<VehicleState> {
        self.sim.as_ref().map(|s| s.state().clone())
    }

    pub(crate) fn snapshot(&self) -> Option<VehicleSnapshot> {
        self.sim.as_ref().map(VehicleSim::snapshot)
    }

    /// Hỗ trợ người lái lấy theo lần `set_aids` gần nhất chứ không theo lúc lưu: người chơi có thể vừa đổi trong Cài đặt.
    pub(crate) fn restore(&mut self, saved: &VehicleSnapshot) -> Result<(), String> {
        let (Some(sim), Some(world)) = (&mut self.sim, &self.world) else {
            return Err("chưa gọi load_vehicle và set_world".into());
        };
        // Đường có thể đã đổi hình ở bản game mới: dưới xe phải còn mặt đường, không thì xe rơi mãi.
        let at = saved.state().pose.position;
        let (top, bottom) = (at.y + GROUND_WITHIN, at.y - GROUND_WITHIN);
        if world.ground(at.x, at.z, top, bottom).is_none() {
            return Err(format!("không có mặt đường ở {at:?}"));
        }
        sim.restore(saved)?;
        sim.set_aids(self.aids);
        Ok(())
    }
}

/// Trả lời câu hỏi của lõi bằng truy vấn không gian của Godot. Giữ sẵn các đối tượng truy vấn để khỏi cấp phát mỗi nhịp.
struct GodotWorld {
    space: Gd<PhysicsDirectSpaceState3D>,
    ray: Gd<PhysicsRayQueryParameters3D>,
    body: Gd<PhysicsShapeQueryParameters3D>,
    shape: Gd<BoxShape3D>,
    grip: f64,
}

impl GodotWorld {
    fn new(space: Gd<PhysicsDirectSpaceState3D>, mask: u32, exclude: &Array<Rid>) -> Self {
        let mut ray = PhysicsRayQueryParameters3D::new_gd();
        ray.set_collision_mask(mask);
        ray.set_exclude(exclude);
        let shape = BoxShape3D::new_gd();
        let mut body = PhysicsShapeQueryParameters3D::new_gd();
        body.set_collision_mask(mask);
        body.set_exclude(exclude);
        body.set_shape(&shape);
        Self {
            space,
            ray,
            body,
            shape,
            grip: 1.0,
        }
    }
}

impl World for GodotWorld {
    fn ground(&self, x: f64, z: f64, top: f64, bottom: f64) -> Option<Ground> {
        let mut ray = self.ray.clone();
        ray.set_from(to_godot(Vec3::new(x, top, z)));
        ray.set_to(to_godot(Vec3::new(x, bottom, z)));
        let hit = self.space.clone().intersect_ray(&ray);
        let point = hit.get("position")?.try_to::<Vector3>().ok()?;
        let normal = hit.get("normal")?.try_to::<Vector3>().ok()?;
        let patch = hit
            .get("collider")
            .and_then(|c| c.try_to::<Gd<Object>>().ok())
            .filter(|c| c.has_meta(GRIP_META))
            .and_then(|c| c.get_meta(GRIP_META).try_to_relaxed::<f64>().ok());
        Some(Ground {
            height: f64::from(point.y),
            normal: from_godot(normal),
            grip: patch.unwrap_or(1.0) * self.grip,
        })
    }

    fn contacts(&self, body: &BodyBox, out: &mut Vec<Contact>) {
        let mut shape = self.shape.clone();
        shape.set_size(to_godot(body.half_extents * 2.0));
        let mut query = self.body.clone();
        query.set_transform(Transform3D::new(basis_of(body.axes), to_godot(body.center)));
        let pairs = self
            .space
            .clone()
            .collide_shape_ex(&query)
            .max_results(MAX_CONTACTS)
            .done();
        // Mỗi cặp: điểm sâu nhất của xe trong vật cản, rồi điểm tương ứng trên mặt vật cản.
        for i in (0..pairs.len() / 2).map(|i| 2 * i) {
            let (inside, surface) = (from_godot(pairs.at(i)), from_godot(pairs.at(i + 1)));
            let out_of = surface - inside;
            let depth = out_of.length();
            // Đôi khi Jolt trả hướng thoát ngược lại, xuyên qua tường sang bên kia (khoảng 1 trên 100 cú cà hộ lan). Tâm xe còn ở phía
            // này của mặt chạm thì hướng thoát phải quay về phía tâm xe; ngược lại là điểm hỏng, nhịp sau hỏi lại sẽ đúng.
            let level = out_of.y.abs() < 0.7 * depth;
            let toward = body.center - surface;
            if level && out_of.x * toward.x + out_of.z * toward.z < 0.0 {
                continue;
            }
            if depth > 1e-6 {
                out.push(Contact {
                    point: surface,
                    normal: out_of * (1.0 / depth),
                    depth,
                });
            }
        }
    }
}

/// Bản đã xuất đọc thư mục `data` cạnh file exe, khi phát triển thì đọc `data` ở gốc repo.
pub(crate) fn data_dir() -> PathBuf {
    if Os::singleton().has_feature("template") {
        let exe = Os::singleton().get_executable_path().to_string();
        Path::new(&exe).with_file_name("data")
    } else {
        let game = ProjectSettings::singleton().globalize_path("res://");
        Path::new(&game.to_string()).join("../data")
    }
}

pub(crate) fn read_vehicle(id: &str) -> Result<VehicleSpec, String> {
    let valid = |c: char| c.is_ascii_alphanumeric() || c == '_';
    if id.is_empty() || !id.chars().all(valid) {
        return Err(format!("mã xe không hợp lệ: '{id}'"));
    }
    let path = data_dir().join("vehicles").join(format!("{id}.toml"));
    let text =
        std::fs::read_to_string(&path).map_err(|e| format!("không đọc được {path:?}: {e}"))?;
    VehicleSpec::from_toml(&text).map_err(|e| format!("{path:?}: {e}"))
}

pub(crate) fn to_godot(v: Vec3) -> Vector3 {
    Vector3::new(v.x as f32, v.y as f32, v.z as f32)
}

pub(crate) fn from_godot(v: Vector3) -> Vec3 {
    Vec3::new(v.x.into(), v.y.into(), v.z.into())
}

fn basis_of([right, up, back]: [Vec3; 3]) -> Basis {
    Basis::from_cols(to_godot(right), to_godot(up), to_godot(back))
}

fn transform_of(pose: &Pose) -> Transform3D {
    Transform3D::new(basis_of(pose.axes()), to_godot(pose.position))
}
