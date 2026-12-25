//! Chuyển động của xe: thân xe 6 bậc tự do tựa trên bốn hệ treo, gom lực rồi tích phân ở nhịp cố định.

mod collide;
mod snapshot;
mod wheels;

use super::body::{Inertia, RigidBody, Rotation};
use super::driveline::{Driveline, DriverAids, Refusal, Selector, Situation};
use super::engine::EngineState;
use super::spec::{Axle, Gearbox, VehicleSpec};
use super::suspension::{damper_force, spring_force};
use super::tire::{Grip, SlipStiffness, grip, slip_stiffness};
use super::world::{BodyBox, Contact, Vec3, World};
use serde::{Deserialize, Serialize};
use std::f64::consts::PI;

pub use snapshot::VehicleSnapshot;

/// Nhịp vật lý, s.
pub const TICK: f64 = 1.0 / 60.0;
/// Số tick tối đa mỗi lần gọi. Khung hình dài hơn 0.25 s thì phần thừa bị bỏ, game chậm lại thay vì treo.
pub const MAX_TICKS_PER_CALL: u32 = 15;
/// Thân xe, treo, lốp, phanh và truyền động chạy 480 Hz.
const SUBSTEPS: u32 = 8;
const DT: f64 = TICK / SUBSTEPS as f64;

const GRAVITY: f64 = 9.81;
const AIR_DENSITY: f64 = 1.2;
/// Hằng số thời gian của chân ga và chân phanh, s.
const THROTTLE_LAG: f64 = 0.12;
const BRAKE_LAG: f64 = 0.08;
/// Mặt đường cao hơn đáy bánh không quá mức này thì bánh leo lên được, m.
const WHEEL_CLIMB: f64 = 0.35;
/// Lúc đặt xe xuống thì dò mặt đường rộng chừng này quanh đáy bánh, đủ cho dốc 100%, m.
const SEAT_RANGE: f64 = 1.6;
/// Dò xuống quá hành trình hồi thêm chừng này, m.
const PROBE_MARGIN: f64 = 0.05;
/// Mặt đường nhô lên đột ngột quá mức này là gờ: bánh lăn lên dần chứ không nhảy một phát, m.
const STEP: f64 = 0.0005;
/// Lực treo không tính thêm khi nén quá cao su chặn chừng này, m. Khi đó gầm xe đã chạm đất.
const MAX_SQUASH: f64 = 0.10;
/// Mặt dốc hơn mức này (pháp tuyến so với hướng lên của xe) thì bánh không tựa vào được.
const STEEPEST: f64 = 0.3;
/// Đề-pa ngang dốc: dốc từ mức này mới giữ phanh hộ, giữ tối đa chừng này giây với chừng này phần lực phanh; chân phanh đạp từ
/// mức `HILL_BRAKE` là đang tự giữ.
const HILL_SLOPE: f64 = 0.02;
const HILL_TIME: f64 = 3.0;
const HILL_HOLD: f64 = 0.6;
const HILL_BRAKE: f64 = 0.1;
/// Xe coi như đứng yên khi chậm hơn mức này, m/s và rad/s.
const STANDSTILL: f64 = 0.05;
/// Thân xe hết nhún: vận tốc (m/s, rad/s) và gia tốc còn lại dưới mức này thì dừng hẳn.
const SETTLED_SPEED: f64 = 2e-4;
const SETTLED_ACCELERATION: f64 = 0.02;

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Controls {
    /// 0..1
    pub throttle: f64,
    /// 0..1
    pub brake: f64,
    /// -1 hết lái trái, +1 hết lái phải.
    pub steer: f64,
    /// 0..1
    pub handbrake: f64,
    /// 0..1, 1 là đạp hết côn. Hộp số tự động bỏ qua.
    pub clutch: f64,
}

/// Vị trí thân xe. Gốc là điểm nằm trên mặt đường, dưới giữa chiều dài xe, khi xe đứng yên; nó gắn với thân xe nên nhún
/// và nghiêng theo thân.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Pose {
    pub position: Vec3,
    pub rotation: Rotation,
    /// Hướng đầu xe trên mặt phẳng ngang, rad, dương là quay trái. Không bị cuộn về ±π.
    pub yaw: f64,
}

impl Pose {
    /// Ba trục đơn vị: phải, lên, sau.
    pub fn axes(&self) -> [Vec3; 3] {
        self.rotation.axes()
    }

    fn lerp(&self, to: &Self, t: f64) -> Self {
        Self {
            position: self.position + (to.position - self.position) * t,
            rotation: self.rotation.lerp(to.rotation, t),
            yaw: self.yaw + (to.yaw - self.yaw) * t,
        }
    }
}

/// Trạng thái sau tick gần nhất.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct VehicleState {
    pub pose: Pose,
    /// Vận tốc trọng tâm trong thế giới, m/s.
    pub velocity: Vec3,
    /// Tốc độ theo hướng đầu xe dọc mặt đường, m/s, âm khi lùi.
    pub speed: f64,
    /// rad/s, dương là quay trái.
    pub yaw_rate: f64,
    /// Góc thân xe so với mặt đường, rad: `pitch` dương là ngóc mũi, `roll` dương là nghiêng sang phải.
    pub pitch: f64,
    pub roll: f64,
    pub engine: EngineState,
    pub engine_rpm: f64,
    /// Tải máy: phần khí hút vào so với mở hết ga ở cùng vòng tua, 0..1.
    pub engine_load: f64,
    /// Mô-men trên trục khuỷu, N·m, âm khi máy hãm xe.
    pub engine_torque: f64,
    pub selector: Selector,
    /// -1 lùi, 0 không gài, 1.. số tiến.
    pub gear: i32,
    /// Côn đang bám bao nhiêu, 0 là cắt hẳn, 1 là dính hẳn; luôn 1 ở hộp số tự động.
    pub clutch_grip: f64,
    /// Vòng tua của trục vào hộp số, tính từ bánh; bằng vòng tua máy khi côn dính hẳn.
    pub input_rpm: f64,
    /// Vì sao lần gạt số hay bấm nút khởi động gần nhất bị từ chối.
    pub refusal: Option<Refusal>,
    /// Số lần nghiến bánh răng vì vào số sai, đếm từ lúc đặt xe; xem `manual::grinds`.
    pub grinds: u32,
    /// Phanh đỗ tự kéo sẵn lúc đặt xe số sàn xuống, nhả khi đạp phanh hoặc vào số.
    pub parking_brake: bool,
    /// Đang giữ phanh hộ khi đề-pa ngang dốc.
    pub hill_hold: bool,
    /// Góc bánh quanh trục Y của xe, rad, dương là trái. Bánh sau luôn 0.
    pub wheel_steer: [f64; 4],
    /// Góc vô lăng, rad, dương là trái.
    pub steering_wheel: f64,
    /// Tốc độ quay của bánh, rad/s, dương là tiến.
    pub wheel_speed: [f64; 4],
    /// Góc đã quay của bánh, rad, trong 0..2π.
    pub wheel_angle: [f64; 4],
    /// Vận tốc trượt của mặt lốp trên đường, m/s.
    pub wheel_slip: [f64; 4],
    /// Độ nén treo so với lúc đứng yên, m, dương là bánh đi lên vào hốc.
    pub wheel_travel: [f64; 4],
    /// Tải trên từng bánh, N.
    pub wheel_load: [f64; 4],
    /// Hệ thống đang can thiệp trong tick vừa rồi.
    pub abs_active: bool,
    pub traction_control_active: bool,
    pub fuel_l: f64,
    pub fuel_used_l: f64,
    /// Quãng đường đã đi, m.
    pub distance: f64,
    /// Số bánh đang chạm đất.
    pub wheels_on_ground: usize,
}

struct Wheel {
    /// Vị trí so với trọng tâm: tiến, trái.
    x: f64,
    y: f64,
    front: bool,
    driven: bool,
    cornering: f64,
    /// Tải khi xe đứng yên trên đường bằng, N.
    rest: f64,
    /// Mặt đường dưới bánh, coi như phẳng trong một nhịp.
    ground: Option<(Vec3, Vec3)>,
    /// Độ bám của mặt đường so với nhựa khô.
    surface: f64,
    /// Bánh còn thấp hơn mặt đường mới chừng này (âm) khi đang lăn lên gờ, m.
    lift: f64,
    travel: f64,
    touching: bool,
    /// Lực ngang của lốp ở bước con trước, N, dương là sang trái.
    side_force: f64,
    abs: f64,
}

/// Điểm chạm của một bánh trong một bước con.
#[derive(Clone, Copy, Default)]
struct Patch {
    /// Cánh tay đòn từ trọng tâm.
    arm: Vec3,
    normal: Vec3,
    /// Hướng lăn và hướng trái của bánh trên mặt đường.
    ahead: Vec3,
    left: Vec3,
    load: f64,
}

pub struct VehicleSim {
    spec: VehicleSpec,
    inertia: Inertia,
    controls: Controls,
    state: VehicleState,
    body: RigidBody,
    previous: Pose,
    previous_travel: [f64; 4],
    accumulator: f64,
    driveline: Driveline,
    wheels: [Wheel; 4],
    throttle: f64,
    brake: f64,
    /// Góc bánh quy về giữa cầu, rad, dương là trái.
    steer: f64,
    traction: f64,
    /// Tổng lực dọc của lốp ở bước con trước, N, dương là đẩy xe tới.
    drive_force: f64,
    /// Hướng lên vuông góc mặt đường dưới xe.
    road_up: Vec3,
    /// Vừa đặt xe xuống, chưa áp thân xe theo mặt đường.
    just_placed: bool,
    /// Mô-men truyền động đang đưa ra hai bánh chủ động, N·m.
    wheel_torque: f64,
    parked: bool,
    /// Số giây còn giữ phanh hộ trên dốc.
    hill_hold: f64,
    contacts: Vec<Contact>,
}

impl VehicleSim {
    pub fn new(spec: VehicleSpec) -> Self {
        Self::with_aids(spec, DriverAids::default())
    }

    /// Không có `auto_start` thì xe đặt xuống với máy tắt.
    pub fn with_aids(spec: VehicleSpec, aids: DriverAids) -> Self {
        let manual = matches!(spec.transmission.gearbox, Gearbox::Manual(_));
        let b = &spec.body;
        let t = &spec.tire;
        let to_front = b.wheelbase * (1.0 - b.front_weight_share);
        let wheel = |front: bool, side: f64| {
            let share = if front {
                b.front_weight_share
            } else {
                1.0 - b.front_weight_share
            };
            Wheel {
                x: if front {
                    to_front
                } else {
                    to_front - b.wheelbase
                },
                y: side * 0.5 * if front { b.track_front } else { b.track_rear },
                front,
                driven: front == (spec.transmission.driven_axle == Axle::Front),
                cornering: if front {
                    t.cornering_stiffness_front
                } else {
                    t.cornering_stiffness_rear
                },
                rest: 0.5 * share * b.mass * GRAVITY,
                ground: None,
                surface: 1.0,
                lift: 0.0,
                travel: 0.0,
                touching: true,
                side_force: 0.0,
                abs: 1.0,
            }
        };
        let wheels = [
            wheel(true, 1.0),
            wheel(true, -1.0),
            wheel(false, 1.0),
            wheel(false, -1.0),
        ];
        let driveline = Driveline::new(&spec, aids);
        let mut sim = Self {
            inertia: Inertia {
                mass: b.mass,
                about: Vec3::new(b.pitch_inertia, b.yaw_inertia, b.roll_inertia),
            },
            controls: Controls::default(),
            state: VehicleState {
                pose: Pose::default(),
                velocity: Vec3::ZERO,
                speed: 0.0,
                yaw_rate: 0.0,
                pitch: 0.0,
                roll: 0.0,
                engine: driveline.motor.state,
                engine_rpm: driveline.motor.rpm(),
                engine_load: 0.0,
                engine_torque: 0.0,
                selector: driveline.selector,
                gear: 0,
                clutch_grip: 1.0,
                input_rpm: 0.0,
                refusal: None,
                grinds: 0,
                parking_brake: manual,
                hill_hold: false,
                wheel_steer: [0.0; 4],
                steering_wheel: 0.0,
                wheel_speed: [0.0; 4],
                wheel_angle: [0.0; 4],
                wheel_slip: [0.0; 4],
                wheel_travel: [0.0; 4],
                wheel_load: [0, 1, 2, 3].map(|i: usize| wheels[i].rest),
                abs_active: false,
                traction_control_active: false,
                fuel_l: spec.fuel.capacity_l,
                fuel_used_l: 0.0,
                distance: 0.0,
                wheels_on_ground: 4,
            },
            body: RigidBody {
                center: Vec3::ZERO,
                rotation: Rotation::default(),
                velocity: Vec3::ZERO,
                spin: Vec3::ZERO,
            },
            previous: Pose::default(),
            previous_travel: [0.0; 4],
            accumulator: 0.0,
            driveline,
            wheels,
            throttle: 0.0,
            brake: 0.0,
            steer: 0.0,
            traction: 1.0,
            drive_force: 0.0,
            road_up: Vec3::UP,
            just_placed: true,
            wheel_torque: 0.0,
            parked: manual,
            hill_hold: 0.0,
            contacts: Vec::new(),
            spec,
        };
        sim.place(Vec3::ZERO, Rotation::default(), 0.0);
        sim
    }

    /// Đặt xe đứng yên ở điểm xuất phát, số P (số sàn: số mo, kéo phanh đỗ), đầy bình. Chỉ dùng khi bắt đầu hoặc chơi lại.
    pub fn reset(&mut self, position: Vec3, yaw: f64) {
        *self = Self::with_aids(self.spec.clone(), self.driveline.aids);
        self.place(position, Rotation::from_yaw(yaw), yaw);
    }

    fn place(&mut self, position: Vec3, rotation: Rotation, yaw: f64) {
        self.state.pose = Pose {
            position,
            rotation,
            yaw,
        };
        self.previous = self.state.pose;
        self.body.rotation = rotation;
        self.body.center = position - self.origin_from_center();
    }

    pub fn spec(&self) -> &VehicleSpec {
        &self.spec
    }

    pub fn state(&self) -> &VehicleState {
        &self.state
    }

    /// Mô-men tự trả lái mà lực ngang của hai bánh trước đặt lên vành vô lăng, N·m, dương là kéo sang trái (V06-04). Chưa tính trợ
    /// lực lái. Chỉ để đưa ra ngoài cho phản hồi lực, không tác động lại xe.
    pub fn steering_torque(&self) -> f64 {
        /// Điểm đặt lực ngang của lốp nằm sau trục lái chừng này, m `[ước]`.
        const TRAIL: f64 = 0.04;
        let side: f64 = self
            .wheels
            .iter()
            .filter(|w| w.front && w.touching)
            .map(|w| w.side_force)
            .sum();
        -side * TRAIL / self.spec.steering.ratio
    }

    /// Giá trị ngoài khoảng bị kẹp lại; NaN coi như 0.
    pub fn set_controls(&mut self, c: Controls) {
        let fix = |v: f64, lo: f64| if v.is_nan() { 0.0 } else { v.clamp(lo, 1.0) };
        self.controls = Controls {
            throttle: fix(c.throttle, 0.0),
            brake: fix(c.brake, 0.0),
            steer: fix(c.steer, -1.0),
            handbrake: fix(c.handbrake, 0.0),
            clutch: fix(c.clutch, 0.0),
        };
    }

    /// Bật tắt hỗ trợ, áp ngay. `auto_start` chỉ có tác dụng với lần đặt xe và lần chết máy sau đó.
    pub fn set_aids(&mut self, aids: DriverAids) {
        self.driveline.aids = aids;
    }

    pub fn aids(&self) -> DriverAids {
        self.driveline.aids
    }

    /// Gạt cần số. Trả `false` khi bị khóa, lý do nằm ở `state().refusal`: chưa đạp phanh hay côn, hoặc xe đang chạy quá nhanh.
    pub fn select(&mut self, to: Selector) -> bool {
        let now = self.situation();
        let result = self.driveline.select(&self.spec, to, now);
        self.answer(result)
    }

    /// Lên (1) hoặc xuống (-1) một số. Ở hộp số tự động thì chuyển sang tự chọn số (M).
    pub fn shift(&mut self, by: i32) -> bool {
        let now = self.situation();
        let result = self.driveline.shift(&self.spec, by.signum(), now);
        self.answer(result)
    }

    /// Vào thẳng một số: -1 lùi, 0 mo, 1.. số tiến.
    pub fn shift_to(&mut self, gear: i32) -> bool {
        let now = self.situation();
        let result = self.driveline.shift_to(&self.spec, gear, now);
        self.answer(result)
    }

    /// Nhấn nút khởi động: xem `Driveline::press_start`.
    pub fn press_start(&mut self) -> bool {
        let now = self.situation();
        let result = self.driveline.press_start(&self.spec, now);
        self.answer(result)
    }

    fn situation(&self) -> Situation {
        Situation {
            speed: self.state.speed,
            brake: self.controls.brake,
            clutch: self.controls.clutch,
            wheel_radius: self.spec.tire.radius,
        }
    }

    fn answer(&mut self, result: Result<(), Refusal>) -> bool {
        self.state.refusal = result.err();
        self.state.selector = self.driveline.selector;
        self.state.gear = self.driveline.gear;
        self.state.grinds = self.driveline.grinds;
        self.state.engine = self.driveline.motor.state;
        result.is_ok()
    }

    pub fn set_fuel(&mut self, liters: f64) {
        if liters.is_finite() {
            self.state.fuel_l = liters.clamp(0.0, self.spec.fuel.capacity_l);
        }
    }

    /// Chạy mô phỏng thêm `delta` giây. Bên trong luôn đi từng nhịp `TICK`, phần lẻ để dành cho lần sau,
    /// nên kết quả không phụ thuộc cách chia khung hình.
    pub fn advance(&mut self, delta: f64, world: &impl World) {
        if !(delta.is_finite() && delta > 0.0) {
            return;
        }
        self.accumulator += delta;
        // Bù sai số cộng dồn: 1/120 + 1/120 phải đủ một nhịp.
        const EPSILON: f64 = 1e-9;
        let mut ticks = 0;
        while self.accumulator >= TICK - EPSILON {
            if ticks == MAX_TICKS_PER_CALL {
                self.accumulator = 0.0;
                break;
            }
            self.accumulator -= TICK;
            self.tick(world);
            ticks += 1;
        }
    }

    /// Vị trí để vẽ, nội suy giữa hai nhịp gần nhất cho mượt ở mọi FPS. Trễ tối đa một nhịp.
    pub fn render_pose(&self) -> Pose {
        self.previous.lerp(&self.state.pose, self.between_ticks())
    }

    /// Độ nén treo để vẽ, nội suy cùng nhịp với `render_pose` để bánh không rung so với mặt đường.
    pub fn render_travel(&self) -> [f64; 4] {
        let t = self.between_ticks();
        let (a, b) = (self.previous_travel, self.state.wheel_travel);
        [0, 1, 2, 3].map(|i| a[i] + (b[i] - a[i]) * t)
    }

    fn between_ticks(&self) -> f64 {
        (self.accumulator / TICK).clamp(0.0, 1.0)
    }

    /// Hộp va chạm của thân xe ở vị trí hiện tại.
    pub fn body_box(&self) -> BodyBox {
        let b = &self.spec.body;
        let axes = self.state.pose.axes();
        let middle = 0.5 * (b.ground_clearance + b.height);
        BodyBox {
            center: self.state.pose.position + axes[1] * middle,
            axes,
            half_extents: Vec3::new(
                0.5 * b.width,
                0.5 * (b.height - b.ground_clearance),
                0.5 * b.length,
            ),
        }
    }

    fn tick(&mut self, world: &impl World) {
        if self.just_placed {
            self.just_placed = false;
            self.sit_on_ground(world);
        }
        self.previous = self.state.pose;
        self.previous_travel = self.state.wheel_travel;
        self.probe_ground(world);

        let speed = self.forward_speed();
        self.throttle += (self.controls.throttle - self.throttle) * lag(TICK, THROTTLE_LAG);
        let brake = self.controls.brake.max(self.hold_on_hill(speed));
        self.brake += (brake - self.brake) * lag(TICK, BRAKE_LAG);
        self.parked &= self.controls.brake < 0.1 && self.driveline.gear == 0;
        self.update_steering(speed);
        self.driveline.update_gear(
            &self.spec,
            Situation {
                speed,
                ..self.situation()
            },
            self.throttle,
            self.state.fuel_l > 0.0,
            TICK,
        );
        self.driveline.motor.fuel_burned_l = 0.0;
        self.state.abs_active = false;
        self.state.traction_control_active = false;
        let start = self.body.center;
        for _ in 0..SUBSTEPS {
            self.substep();
        }
        let burned = self.driveline.motor.fuel_burned_l.min(self.state.fuel_l);
        self.state.fuel_l -= burned;
        self.state.fuel_used_l += burned;

        self.sync_pose();
        self.resolve_collisions(world);

        let moved = self.body.center - start;
        self.state.distance += moved.x.hypot(moved.z);
        self.update_state();
    }

    fn update_state(&mut self) {
        let [right, _, back] = self.state.pose.axes();
        let speed = self.forward_speed();
        let s = &mut self.state;
        s.velocity = self.body.velocity;
        s.speed = speed;
        s.yaw_rate = self.body.spin.y;
        s.pitch = (-back.dot(self.road_up)).clamp(-1.0, 1.0).asin();
        s.roll = (-right.dot(self.road_up)).clamp(-1.0, 1.0).asin();
        let motor = &self.driveline.motor;
        s.engine = motor.state;
        s.engine_rpm = motor.rpm();
        s.engine_load = motor.load;
        s.engine_torque = motor.torque;
        s.gear = self.driveline.gear;
        s.selector = self.driveline.selector;
        s.clutch_grip = match self.spec.transmission.gearbox {
            Gearbox::Manual(_) => self.driveline.manual.grip,
            Gearbox::Automatic(_) => 1.0,
        };
        s.parking_brake = self.parked;
        s.hill_hold = self.hill_hold > 0.0 && self.controls.brake < HILL_BRAKE;
        s.steering_wheel = self.steer * self.spec.steering.ratio;
        s.wheel_travel = [0, 1, 2, 3].map(|i| self.wheels[i].travel);
        s.wheels_on_ground = self.wheels.iter().filter(|w| w.touching).count();
        for (angle, speed) in s.wheel_angle.iter_mut().zip(s.wheel_speed) {
            *angle = (*angle + speed * TICK).rem_euclid(2.0 * PI);
        }
    }

    /// Hỗ trợ đề-pa ngang dốc: xe đứng trên dốc với số ngược chiều trôi thì giữ phanh thêm một lúc sau khi nhả chân, thôi giữ
    /// khi máy đã kéo đủ hoặc hết giờ. Trả mức phanh giữ hộ.
    fn hold_on_hill(&mut self, speed: f64) -> f64 {
        let direction = f64::from(self.driveline.gear.signum());
        let [_, _, back] = self.body.rotation.axes();
        // Lực cần để không tụt, theo chiều số đang gài.
        let ahead = along_plane(back * -1.0, self.road_up);
        let weight = self.spec.body.mass * GRAVITY * ahead.dot(Vec3::UP) * direction;
        let pull = self.wheel_torque * direction / self.spec.tire.radius;
        let steep = weight > HILL_SLOPE * self.spec.body.mass * GRAVITY;
        if !self.driveline.aids.hill_start || !steep || speed.abs() > 0.3 {
            self.hill_hold = 0.0;
        } else if self.controls.brake >= HILL_BRAKE {
            self.hill_hold = HILL_TIME;
        } else if pull > weight {
            self.hill_hold = 0.0;
        } else {
            self.hill_hold = (self.hill_hold - TICK).max(0.0);
        }
        if self.hill_hold > 0.0 { HILL_HOLD } else { 0.0 }
    }

    /// Từ trọng tâm tới gốc tọa độ xe.
    fn origin_from_center(&self) -> Vec3 {
        let b = &self.spec.body;
        let ahead = self.wheels[0].x + b.front_overhang - 0.5 * b.length;
        self.body
            .rotation
            .apply(Vec3::new(0.0, -b.com_height, -ahead))
    }

    /// Cập nhật `pose` theo thân xe.
    fn sync_pose(&mut self) {
        let [_, _, back] = self.body.rotation.axes();
        let position = self.body.center + self.origin_from_center();
        let p = &mut self.state.pose;
        p.position = position;
        p.rotation = self.body.rotation;
        // Đầu xe chĩa thẳng lên hoặc xuống thì không có hướng ngang, giữ hướng cũ.
        if back.x.hypot(back.z) > 1e-3 {
            let turned = back.x.atan2(back.z) - p.yaw;
            p.yaw += turned - 2.0 * PI * (turned / (2.0 * PI)).round();
        }
    }

    /// Vận tốc dọc mặt đường theo hướng đầu xe.
    fn forward_speed(&self) -> f64 {
        let [_, _, back] = self.body.rotation.axes();
        let ahead = along_plane(back * -1.0, self.road_up);
        let length = ahead.length();
        if length < 1e-3 {
            return 0.0;
        }
        self.body.velocity.dot(ahead) / length
    }

    /// Điểm đáy bánh so với trọng tâm khi treo ở vị trí đứng yên.
    fn wheel_arm(&self, i: usize, [right, up, back]: [Vec3; 3]) -> Vec3 {
        let w = &self.wheels[i];
        back * -w.x + right * -w.y - up * self.spec.body.com_height
    }

    /// Lúc vừa đặt xe: nghiêng và nâng thân xe theo mặt đường dưới bốn bánh, để xe đặt trên dốc không bị rơi hay nảy.
    fn sit_on_ground(&mut self, world: &impl World) {
        let axes = self.body.rotation.axes();
        let mut heights = [0.0; 4];
        for (i, height) in heights.iter_mut().enumerate() {
            let p = self.body.center + self.wheel_arm(i, axes);
            match world.ground(p.x, p.z, p.y + SEAT_RANGE, p.y - SEAT_RANGE) {
                Some(g) => *height = g.height - p.y,
                None => return,
            }
        }
        let b = &self.spec.body;
        let [fl, fr, rl, rr] = heights;
        let forward = (fl + fr - rl - rr) / (2.0 * b.wheelbase);
        let left = (fl + rl - fr - rr) / (b.track_front + b.track_rear);
        let ahead = axes[2] * -1.0 + Vec3::UP * forward;
        let side = axes[0] * -1.0 + Vec3::UP * left;
        let up = ahead.cross(side).normalized();
        let turn = Vec3::UP.cross(up);
        let sin = turn.length();
        let tilt = if sin > 1e-12 {
            Rotation::from_vector(turn * (sin.min(1.0).asin() / sin))
        } else {
            Rotation::default()
        };
        // Mặt phẳng qua bốn bánh, tính tại gốc xe.
        let middle = self.wheels[0].x + b.front_overhang - 0.5 * b.length;
        let average = |a: f64, c: f64| 0.5 * (a + c);
        let front = average(fl, fr);
        let rear = average(rl, rr);
        let rise = rear + (front - rear) * (middle - self.wheels[2].x) / b.wheelbase;
        let mut pose = self.state.pose;
        pose.position.y += rise;
        pose.rotation = tilt.after(pose.rotation);
        self.place(pose.position, pose.rotation, pose.yaw);
    }

    /// Hỏi mặt đường dưới từng bánh, mỗi nhịp một lần.
    fn probe_ground(&mut self, world: &impl World) {
        let axes = self.body.rotation.axes();
        let lean = axes[1].y.max(STEEPEST);
        let falling = (-self.body.velocity.y).max(0.0) * TICK;
        for i in 0..4 {
            let p = self.body.center + self.wheel_arm(i, axes);
            let droop = self.axle(i).droop_travel + PROBE_MARGIN;
            let hit = world.ground(
                p.x,
                p.z,
                p.y + WHEEL_CLIMB,
                p.y - droop / lean - 2.0 * falling,
            );
            let w = &mut self.wheels[i];
            let Some(hit) = hit else {
                w.ground = None;
                w.lift = 0.0;
                continue;
            };
            let normal = if hit.normal.y > STEEPEST {
                hit.normal
            } else {
                Vec3::UP
            };
            // Mặt đường đáng lẽ ở đâu nếu cứ phẳng như nhịp trước; chưa có nhịp trước thì so với đáy bánh.
            let expected = match w.ground {
                Some((q, n)) => q.y - (n.x * (p.x - q.x) + n.z * (p.z - q.z)) / n.y,
                None => p.y,
            };
            let jump = hit.height - expected;
            if jump > STEP {
                w.lift -= jump;
            }
            w.ground = Some((Vec3::new(p.x, hit.height, p.z), normal));
            w.surface = if hit.grip.is_finite() {
                hit.grip.clamp(0.01, 2.0)
            } else {
                1.0
            };
        }
        let up = self
            .wheels
            .iter()
            .filter_map(|w| w.ground.map(|g| g.1))
            .fold(Vec3::ZERO, |a, n| a + n);
        self.road_up = if up.length() > 0.0 {
            up.normalized()
        } else {
            Vec3::UP
        };
    }

    fn axle(&self, i: usize) -> &super::spec::AxleSuspension {
        let s = &self.spec.suspension;
        if self.wheels[i].front {
            &s.front
        } else {
            &s.rear
        }
    }

    /// Bánh xoay dần tới góc yêu cầu. Khi trả lái, xe chạy càng nhanh bánh tự về giữa càng nhanh.
    fn update_steering(&mut self, speed: f64) {
        let s = &self.spec.steering;
        let target = -self.controls.steer * s.max_angle_deg.to_radians();
        let returning = target * self.steer < 0.0 || target.abs() < self.steer.abs();
        let rate = s.rate_deg.to_radians()
            * if returning {
                0.5 + (speed.abs() / 10.0).min(1.0)
            } else {
                1.0
            };
        self.steer += (target - self.steer).clamp(-rate * TICK, rate * TICK);

        // Ackermann: hai bánh trước cùng hướng về một tâm quay nằm trên trục cầu sau.
        let b = &self.spec.body;
        let curvature = self.steer.tan() / b.wheelbase;
        for (w, angle) in self.wheels.iter().zip(&mut self.state.wheel_steer) {
            if w.front {
                *angle = (b.wheelbase * curvature).atan2(1.0 - w.y * curvature);
            }
        }
    }

    /// Độ nén treo, tải và điểm chạm của bốn bánh.
    fn press_wheels(&mut self) -> [Patch; 4] {
        let axes = self.body.rotation.axes();
        let [right, up, back] = axes;
        let climb = 1.5 + 0.3 * self.body.velocity.length();
        let mut patches = [Patch::default(); 4];
        let mut squeeze = [0.0; 4];
        for i in 0..4 {
            let arm = self.wheel_arm(i, axes);
            let droop = self.axle(i).droop_travel;
            let point = self.body.center + arm;
            let velocity = self.body.point_velocity(arm);
            let steer = self.state.wheel_steer[i];
            let w = &mut self.wheels[i];
            w.touching = false;
            let was = w.travel;
            w.travel = -droop;
            let Some((q, normal)) = w.ground else {
                // Bánh hẫng thòng xuống dần, chỉ để vẽ.
                w.travel = (was - 1.5 * DT).max(-droop);
                continue;
            };
            let facing = up.dot(normal);
            if facing < STEEPEST {
                continue;
            }
            let mut rate = -velocity.dot(normal) / facing;
            if w.lift < 0.0 {
                let step = (climb * DT).min(-w.lift);
                w.lift += step;
                rate += step / DT;
            }
            let travel = (q - point).dot(normal) / facing + w.lift;
            if travel <= -droop {
                w.travel = (was - 1.5 * DT).max(-droop);
                continue;
            }
            w.touching = true;
            w.travel = travel;
            squeeze[i] = rate;
            let heading = back * -steer.cos() + right * -steer.sin();
            let ahead = along_plane(heading, normal).normalized();
            patches[i] = Patch {
                arm: arm + up * travel,
                normal,
                ahead,
                left: normal.cross(ahead),
                load: 0.0,
            };
        }
        let b = &self.spec.body;
        let pitching =
            self.spec.suspension.anti_pitch * self.drive_force * b.com_height / (2.0 * b.wheelbase);
        for i in 0..4 {
            let w = &self.wheels[i];
            if !w.touching {
                continue;
            }
            let s = self.axle(i);
            let travel = w.travel.min(s.bump_travel + MAX_SQUASH);
            let spring = spring_force(s, w.rest, travel);
            let bar = s.anti_roll_rate * (w.travel - self.wheels[i ^ 1].travel);
            // Phần chuyển tải đi thẳng qua cần treo: lốp đẩy sang trái (cua trái) thì dồn tải sang bánh phải, lốp hãm xe thì
            // dồn tải ra cầu trước. Bánh gần hẫng thì cần treo cũng hết lực.
            let share = (spring / w.rest).min(1.0);
            let sideways = -w.side_force * s.roll_center / w.y;
            let fore = if w.front { -pitching } else { pitching };
            let load = spring + damper_force(s, squeeze[i]) + bar + sideways + share * fore;
            patches[i].load = load.max(0.0);
        }
        patches
    }

    fn substep(&mut self) {
        let patches = self.press_wheels();
        let loads = patches.map(|p| p.load);
        self.state.wheel_load = loads;

        // Trượt của từng bánh.
        let nominal_load = 0.25 * self.spec.body.mass * GRAVITY;
        let mut along = [0.0; 4];
        let mut across = [0.0; 4];
        let mut stiffness = [SlipStiffness::default(); 4];
        let mut peak = [Grip::default(); 4];
        let t = &self.spec.tire;
        for (i, w) in self.wheels.iter().enumerate() {
            let p = &patches[i];
            self.state.wheel_slip[i] = 0.0;
            if !w.touching {
                continue;
            }
            let v = self.body.point_velocity(p.arm);
            along[i] = v.dot(p.ahead);
            across[i] = v.dot(p.left);
            let rim = self.state.wheel_speed[i] * t.radius;
            peak[i] = grip(t, nominal_load, p.load, w.surface);
            stiffness[i] =
                slip_stiffness(t, w.cornering, peak[i], p.load, along[i], across[i], rim);
            self.state.wheel_slip[i] = (rim - along[i]).hypot(across[i]);
        }

        let resistance = self.brake_torques(&loads, &along);
        let throttle = self.limit_throttle(&along);
        let spins = self.spin_wheels(throttle, &along, &stiffness, &resistance);

        // Gom lực lên thân xe.
        let b = &self.spec.body;
        let radius = self.spec.tire.radius;
        let velocity = self.body.velocity;
        let mut force = Vec3::UP * (-b.mass * GRAVITY)
            + velocity
                * (-0.5 * AIR_DENSITY * b.drag_coefficient * b.frontal_area * velocity.length());
        let mut torque = Vec3::ZERO;
        // Lực của các bánh đang bị giữ: khi xe đứng hẳn thì ma sát nghỉ thay cho chúng.
        let mut sliding = Vec3::ZERO;
        let mut sliding_torque = Vec3::ZERO;
        let mut holding = 0.0;
        let mut depth = 0.0;
        let mut touching = 0.0;
        for i in 0..4 {
            self.state.wheel_speed[i] = spins[i].speed;
            self.wheels[i].side_force = 0.0;
            if !self.wheels[i].touching {
                continue;
            }
            let p = &patches[i];
            let long = stiffness[i].long * (spins[i].speed * radius - along[i]);
            let lat = -stiffness[i].lat * across[i];
            self.wheels[i].side_force = lat;
            let press = p.normal * p.load;
            force = force + press;
            torque = torque + p.arm.cross(press);
            let rub = p.ahead * long + p.left * lat;
            if spins[i].held {
                holding += (p.load * peak[i].lat).min(resistance[i] / radius);
                sliding = sliding + rub;
                sliding_torque = sliding_torque + p.arm.cross(rub);
            } else {
                force = force + rub;
                torque = torque + p.arm.cross(rub);
            }
            depth -= p.arm.dot(self.road_up);
            touching += 1.0;
        }

        // Bánh bị giữ bằng phanh hay cản lăn mà đủ sức cản lại thì xe đứng hẳn, không bò theo độ trượt nhỏ của mô hình lốp.
        // Thân xe vẫn nhún, chúi, lắc cho tới khi lò xo tắt.
        let up = self.road_up;
        let pull = along_plane(force, up);
        let still = along_plane(velocity, up).length() < STANDSTILL
            && self.body.spin.dot(up).abs() < STANDSTILL;
        let held = still && holding > 0.0 && pull.length() < 0.9 * holding;
        if held {
            force = force - pull;
            torque = torque + (up * (-depth / touching)).cross(pull * -1.0);
        } else {
            force = force + sliding;
            torque = torque + sliding_torque;
        }
        let [_, _, back] = self.body.rotation.axes();
        self.drive_force = if held {
            pull.dot(back)
        } else {
            (0..4)
                .filter(|&i| self.wheels[i].touching)
                .map(|i| stiffness[i].long * (spins[i].speed * radius - along[i]))
                .sum()
        };

        let mut push = force * (1.0 / b.mass);
        let mut turn = self.body.angular_acceleration(&self.inertia, torque);
        if held {
            push = up * push.dot(up);
            turn = along_plane(turn, up);
            self.body.velocity = up * velocity.dot(up);
            self.body.spin = along_plane(self.body.spin, up);
            let moving = self.body.velocity.length().max(self.body.spin.length());
            if moving < SETTLED_SPEED && push.length().max(turn.length()) < SETTLED_ACCELERATION {
                self.body.velocity = Vec3::ZERO;
                self.body.spin = Vec3::ZERO;
                return;
            }
        }
        self.body.velocity = self.body.velocity + push * DT;
        self.body.spin = self.body.spin + turn * DT;
        self.body.drift(DT);
    }
}

/// Bỏ phần của `v` vuông góc với mặt phẳng có pháp tuyến `normal`.
fn along_plane(v: Vec3, normal: Vec3) -> Vec3 {
    v - normal * v.dot(normal)
}

/// Hệ số lọc bậc một cho bước `dt`, đúng với mọi `dt`.
fn lag(dt: f64, time_constant: f64) -> f64 {
    1.0 - (-dt / time_constant).exp()
}
