//! Chuyển động của xe: gom lực, tích phân ở nhịp cố định, xử lý mặt đường và va chạm.

use super::driveline::{Driveline, RPM, Selector};
use super::spec::{Axle, VehicleSpec};
use super::tire::{SlipStiffness, grip, slip_stiffness};
use super::world::{BodyBox, Contact, Vec3, World};
use std::f64::consts::PI;

/// Nhịp vật lý, s.
pub const TICK: f64 = 1.0 / 60.0;
/// Số tick tối đa mỗi lần gọi. Khung hình dài hơn 0.25 s thì phần thừa bị bỏ, game chậm lại thay vì treo.
pub const MAX_TICKS_PER_CALL: u32 = 15;
/// Lốp, phanh và truyền động chạy 480 Hz.
const SUBSTEPS: u32 = 8;
const DT: f64 = TICK / SUBSTEPS as f64;

const GRAVITY: f64 = 9.81;
const AIR_DENSITY: f64 = 1.2;
/// Hằng số thời gian của chân ga, chân phanh và chuyển tải, s.
const THROTTLE_LAG: f64 = 0.12;
const BRAKE_LAG: f64 = 0.08;
const LOAD_LAG: f64 = 0.08;
/// Phần chuyển tải ngang do cầu trước chịu.
const FRONT_ROLL_SHARE: f64 = 0.58;
/// Độ trượt ABS và kiểm soát lực kéo giữ quanh đó, sát dưới đỉnh lực dọc.
const ABS_SLIP: f64 = 0.11;
const TRACTION_SLIP: f64 = 0.09;
/// Dưới tốc độ này ABS không can thiệp để xe dừng hẳn được, m/s.
const ABS_MIN_SPEED: f64 = 2.0;
/// Bánh còn chạm đất khi mặt đường thấp hơn vị trí cũ không quá mức này, và cao hơn không quá mức kia, m.
const WHEEL_DROOP: f64 = 0.12;
const WHEEL_CLIMB: f64 = 0.35;
/// Xe nghiêng tối đa bấy nhiêu khi có bánh hẫng khỏi mép đường (chênh cao / quãng ngang).
const MAX_GRADE: f64 = 0.6;
/// Lún dưới mức này coi như chỉ chạm, m.
const CONTACT_SLOP: f64 = 0.001;
/// Bề mặt có pháp tuyến dốc hơn mức này là mặt đường, không phải vật cản.
const GROUND_NORMAL_Y: f64 = 0.7;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Controls {
    /// 0..1
    pub throttle: f64,
    /// 0..1
    pub brake: f64,
    /// -1 hết lái trái, +1 hết lái phải.
    pub steer: f64,
    /// 0..1
    pub handbrake: f64,
}

/// Vị trí xe. Gốc là điểm trên mặt đường, dưới giữa chiều dài thân xe.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Pose {
    pub position: Vec3,
    /// rad, dương là quay trái. Không bị cuộn về ±π.
    pub yaw: f64,
    /// Độ dốc mặt đường theo hướng đầu xe và theo hướng bên trái (chênh cao / quãng ngang).
    pub grade_forward: f64,
    pub grade_left: f64,
}

impl Pose {
    /// Ba trục đơn vị: phải, lên, sau.
    pub fn axes(&self) -> [Vec3; 3] {
        let (f, l) = horizontal_axes(self.yaw);
        let forward = Vec3::new(f.x, self.grade_forward, f.z).normalized();
        let left = Vec3::new(l.x, self.grade_left, l.z).normalized();
        let up = forward.cross(left).normalized();
        [forward.cross(up), up, forward * -1.0]
    }

    fn lerp(&self, to: &Self, t: f64) -> Self {
        let mix = |a: f64, b: f64| a + (b - a) * t;
        Self {
            position: self.position + (to.position - self.position) * t,
            yaw: mix(self.yaw, to.yaw),
            grade_forward: mix(self.grade_forward, to.grade_forward),
            grade_left: mix(self.grade_left, to.grade_left),
        }
    }
}

/// Trạng thái sau tick gần nhất.
#[derive(Clone, Debug, PartialEq)]
pub struct VehicleState {
    pub pose: Pose,
    /// Vận tốc trọng tâm trong thế giới, m/s.
    pub velocity: Vec3,
    /// Tốc độ theo hướng đầu xe, m/s, âm khi lùi.
    pub speed: f64,
    /// rad/s, dương là quay trái.
    pub yaw_rate: f64,
    pub engine_rpm: f64,
    pub selector: Selector,
    /// -1 lùi, 0 không gài, 1.. số tiến.
    pub gear: i32,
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
    /// Độ cao đáy bánh sau tick này.
    height: f64,
    grounded: bool,
    abs: f64,
}

/// Kết quả giải tốc độ một bánh trong một bước con.
#[derive(Clone, Copy, Default)]
struct Spin {
    speed: f64,
    held: bool,
}

pub struct VehicleSim {
    spec: VehicleSpec,
    controls: Controls,
    state: VehicleState,
    previous: Pose,
    accumulator: f64,
    driveline: Driveline,
    wheels: [Wheel; 4],
    throttle: f64,
    brake: f64,
    /// Góc bánh quy về giữa cầu, rad, dương là trái.
    steer: f64,
    traction: f64,
    /// Lực lốp đã lọc theo trục xe, N, dùng cho chuyển tải.
    load_force: (f64, f64),
    contacts: Vec<Contact>,
}

impl VehicleSim {
    pub fn new(spec: VehicleSpec) -> Self {
        let b = &spec.body;
        let t = &spec.tire;
        let to_front = b.wheelbase * (1.0 - b.front_weight_share);
        let wheel = |front: bool, side: f64| Wheel {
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
            height: 0.0,
            grounded: true,
            abs: 1.0,
        };
        let wheels = [
            wheel(true, 1.0),
            wheel(true, -1.0),
            wheel(false, 1.0),
            wheel(false, -1.0),
        ];
        let driveline = Driveline::new(&spec);
        let mut sim = Self {
            controls: Controls::default(),
            state: VehicleState {
                pose: Pose::default(),
                velocity: Vec3::ZERO,
                speed: 0.0,
                yaw_rate: 0.0,
                engine_rpm: spec.engine.idle_rpm,
                selector: Selector::P,
                gear: 0,
                wheel_steer: [0.0; 4],
                steering_wheel: 0.0,
                wheel_speed: [0.0; 4],
                wheel_angle: [0.0; 4],
                wheel_slip: [0.0; 4],
                fuel_l: spec.fuel.capacity_l,
                fuel_used_l: 0.0,
                distance: 0.0,
                wheels_on_ground: 4,
            },
            previous: Pose::default(),
            accumulator: 0.0,
            driveline,
            wheels,
            throttle: 0.0,
            brake: 0.0,
            steer: 0.0,
            traction: 1.0,
            load_force: (0.0, 0.0),
            contacts: Vec::new(),
            spec,
        };
        sim.place(Vec3::ZERO, 0.0);
        sim
    }

    /// Đặt xe đứng yên ở điểm xuất phát, số P, đầy bình. Chỉ dùng khi bắt đầu hoặc chơi lại.
    pub fn reset(&mut self, position: Vec3, yaw: f64) {
        *self = Self::new(self.spec.clone());
        self.place(position, yaw);
    }

    fn place(&mut self, position: Vec3, yaw: f64) {
        self.state.pose = Pose {
            position,
            yaw,
            ..Pose::default()
        };
        self.previous = self.state.pose;
        for w in &mut self.wheels {
            w.height = position.y;
        }
    }

    pub fn spec(&self) -> &VehicleSpec {
        &self.spec
    }

    pub fn state(&self) -> &VehicleState {
        &self.state
    }

    /// Giá trị ngoài khoảng bị kẹp lại; NaN coi như 0.
    pub fn set_controls(&mut self, c: Controls) {
        let fix = |v: f64, lo: f64| if v.is_nan() { 0.0 } else { v.clamp(lo, 1.0) };
        self.controls = Controls {
            throttle: fix(c.throttle, 0.0),
            brake: fix(c.brake, 0.0),
            steer: fix(c.steer, -1.0),
            handbrake: fix(c.handbrake, 0.0),
        };
    }

    /// Gạt cần số. Trả `false` khi bị khóa: chưa đạp phanh, hoặc xe đang chạy quá nhanh.
    pub fn select(&mut self, to: Selector) -> bool {
        let ok = self
            .driveline
            .select(to, self.state.speed, self.controls.brake);
        self.state.selector = self.driveline.selector;
        self.state.gear = self.driveline.gear;
        ok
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
        let t = (self.accumulator / TICK).clamp(0.0, 1.0);
        self.previous.lerp(&self.state.pose, t)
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
        self.previous = self.state.pose;
        self.follow_ground(world);

        let speed = self.forward_speed();
        self.throttle += (self.controls.throttle - self.throttle) * lag(TICK, THROTTLE_LAG);
        self.brake += (self.controls.brake - self.brake) * lag(TICK, BRAKE_LAG);
        self.update_steering(speed);
        self.driveline.update_gear(
            &self.spec.transmission,
            self.spec.tire.radius,
            speed,
            self.throttle,
            TICK,
        );
        self.driveline.fuel_burned_l = 0.0;
        for _ in 0..SUBSTEPS {
            self.substep();
        }
        let burned = self.driveline.fuel_burned_l.min(self.state.fuel_l);
        self.state.fuel_l -= burned;
        self.state.fuel_used_l += burned;

        self.resolve_collisions(world);

        let moved = self.state.pose.position - self.previous.position;
        self.state.distance += moved.x.hypot(moved.z);
        self.state.speed = self.forward_speed();
        self.state.engine_rpm = self.driveline.engine_speed * RPM;
        self.state.gear = self.driveline.gear;
        self.state.steering_wheel = self.steer * self.spec.steering.ratio;
        for (angle, speed) in self
            .state
            .wheel_angle
            .iter_mut()
            .zip(self.state.wheel_speed)
        {
            *angle = (*angle + speed * TICK).rem_euclid(2.0 * PI);
        }
    }

    /// Từ trọng tâm tới gốc tọa độ xe (giữa thân), dương là gốc nằm phía trước.
    fn origin_ahead_of_com(&self) -> f64 {
        let b = &self.spec.body;
        self.wheels[0].x + b.front_overhang - 0.5 * b.length
    }

    fn forward_speed(&self) -> f64 {
        let (f, _) = horizontal_axes(self.state.pose.yaw);
        self.state.velocity.dot(f)
    }

    /// Cho xe bám theo mặt đường dưới bốn bánh, hoặc rơi tự do khi không còn bánh nào chạm đất.
    /// Chưa có lò xo: hệ thống treo là việc của v0.2.
    fn follow_ground(&mut self, world: &impl World) {
        let ahead = self.origin_ahead_of_com();
        let pose = self.state.pose;
        let (f, l) = horizontal_axes(pose.yaw);
        let speed = self.state.velocity.x.hypot(self.state.velocity.z);
        // Đủ nhanh để bám dốc 30%, nhưng lên gờ thì nâng dần chứ không nhảy một phát.
        let max_step = (1.5 + 0.3 * speed) * TICK;

        let falling = self.state.wheels_on_ground == 0;
        for w in &mut self.wheels {
            let (x, y) = (w.x - ahead, w.y);
            let here = pose.position + f * x + l * y;
            let plane = pose.position.y + pose.grade_forward * x + pose.grade_left * y;
            // Độ cao bánh nếu thân xe cứ bay theo quán tính trong tick này.
            let free = plane + (self.state.velocity.y - GRAVITY * TICK) * TICK;
            let droop = if falling { 0.0 } else { WHEEL_DROOP };
            let bottom = free.min(plane) - droop;
            let hit = world.ground_height(here.x, here.z, plane + WHEEL_CLIMB, bottom);
            w.grounded = hit.is_some();
            w.height = match hit {
                Some(h) => plane + (h - plane).clamp(-max_step.max(plane - free), max_step),
                // Bánh hẫng thì góc xe đó hạ xuống dần.
                None => plane - max_step,
            };
        }
        let on_ground = self.wheels.iter().filter(|w| w.grounded).count();
        self.state.wheels_on_ground = on_ground;

        if on_ground == 0 {
            self.state.velocity.y -= GRAVITY * TICK;
            self.state.pose.position.y += self.state.velocity.y * TICK;
            return;
        }
        let h = [0, 1, 2, 3].map(|i| self.wheels[i].height);
        let b = &self.spec.body;
        let track = 0.5 * (b.track_front + b.track_rear);
        let limit = |grade: f64| grade.clamp(-MAX_GRADE, MAX_GRADE);
        let grade_forward = limit((h[0] + h[1] - h[2] - h[3]) / (2.0 * b.wheelbase));
        let grade_left = limit((h[0] + h[2] - h[1] - h[3]) / (2.0 * track));
        // Thân xe tựa lên các bánh đang chạm đất.
        let y = self
            .wheels
            .iter()
            .filter(|w| w.grounded)
            .map(|w| w.height - grade_forward * (w.x - ahead) - grade_left * w.y)
            .sum::<f64>()
            / on_ground as f64;
        let p = &mut self.state.pose;
        self.state.velocity.y = (y - p.position.y) / TICK;
        p.position.y = y;
        p.grade_forward = grade_forward;
        p.grade_left = grade_left;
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

    /// Tải trên từng bánh, gồm chuyển tải khi tăng tốc, phanh và vào cua.
    fn wheel_loads(&self) -> [f64; 4] {
        let b = &self.spec.body;
        let up = self.state.pose.axes()[1].y;
        let weight = b.mass * GRAVITY * up;
        let (fx, fy) = self.load_force;
        let to_rear = fx * b.com_height / b.wheelbase;
        [0, 1, 2, 3].map(|i| {
            let w = &self.wheels[i];
            if !w.grounded {
                return 0.0;
            }
            let (axle, share) = if w.front {
                (weight * b.front_weight_share - to_rear, FRONT_ROLL_SHARE)
            } else {
                (
                    weight * (1.0 - b.front_weight_share) + to_rear,
                    1.0 - FRONT_ROLL_SHARE,
                )
            };
            // Lực lốp hướng trái (rẽ trái) thì tải dồn sang phải.
            let to_right = share * fy * b.com_height / (2.0 * w.y.abs());
            (0.5 * axle - w.y.signum() * to_right).max(0.0)
        })
    }

    fn substep(&mut self) {
        let spec = &self.spec;
        let (b, t) = (&spec.body, &spec.tire);
        let nominal_load = 0.25 * b.mass * GRAVITY;
        let (f, l) = horizontal_axes(self.state.pose.yaw);
        let velocity = self.state.velocity;
        let (u, v, r) = (velocity.dot(f), velocity.dot(l), self.state.yaw_rate);
        let loads = self.wheel_loads();

        // Trượt của từng bánh.
        let mut along = [0.0; 4];
        let mut across = [0.0; 4];
        let mut stiffness = [SlipStiffness::default(); 4];
        for (i, w) in self.wheels.iter().enumerate() {
            let (sin, cos) = self.state.wheel_steer[i].sin_cos();
            let (vx, vy) = (u - r * w.y, v + r * w.x);
            along[i] = vx * cos + vy * sin;
            across[i] = vy * cos - vx * sin;
            let rim = self.state.wheel_speed[i] * t.radius;
            stiffness[i] = slip_stiffness(
                t,
                w.cornering,
                nominal_load,
                loads[i],
                along[i],
                across[i],
                rim,
            );
            self.state.wheel_slip[i] = if w.grounded {
                (rim - along[i]).hypot(across[i])
            } else {
                0.0
            };
        }

        let resistance = self.brake_torques(&loads, &along);
        let throttle = self.limit_throttle(&along);
        let spins = self.spin_wheels(throttle, &along, &stiffness, &resistance);

        // Lực lốp theo trục xe.
        let spec = &self.spec;
        let (b, t) = (&spec.body, &spec.tire);
        let (mut fx, mut fy, mut mz) = (0.0, 0.0, 0.0);
        let (mut free_fx, mut free_fy) = (0.0, 0.0);
        let mut holding = 0.0;
        for (i, w) in self.wheels.iter().enumerate() {
            let long = stiffness[i].long * (spins[i].speed * t.radius - along[i]);
            let lat = -stiffness[i].lat * across[i];
            let (sin, cos) = self.state.wheel_steer[i].sin_cos();
            let (x, y) = (long * cos - lat * sin, long * sin + lat * cos);
            fx += x;
            fy += y;
            mz += w.x * y - w.y * x;
            if spins[i].held {
                let tire_limit = loads[i] * grip(t, nominal_load, loads[i]);
                holding += tire_limit.min(resistance[i] / t.radius);
            } else {
                free_fx += x;
                free_fy += y;
            }
            self.state.wheel_speed[i] = spins[i].speed;
        }
        let k = lag(DT, LOAD_LAG);
        self.load_force.0 += (fx - self.load_force.0) * k;
        self.load_force.1 += (fy - self.load_force.1) * k;

        // Trọng lực kéo xuống dốc, chỉ khi còn tựa trên đường.
        let pose = &self.state.pose;
        let slope = if self.state.wheels_on_ground > 0 {
            let up = pose.axes()[1];
            Vec3::new(up.x, 0.0, up.z) * (b.mass * GRAVITY * up.y)
        } else {
            Vec3::ZERO
        };
        let air = velocity
            * (-0.5 * AIR_DENSITY * b.drag_coefficient * b.frontal_area * velocity.length());

        // Bánh bị giữ bằng phanh hay cản lăn mà đủ sức cản lại thì xe đứng hẳn, không bò theo độ trượt nhỏ của mô hình lốp.
        let pull = f * free_fx + l * free_fy + slope;
        let at_rest = u.hypot(v) < 0.05 && r.abs() < 0.05;
        if at_rest && holding > 0.0 && pull.length() < 0.9 * holding {
            self.state.velocity.x = 0.0;
            self.state.velocity.z = 0.0;
            self.state.yaw_rate = 0.0;
            return;
        }

        let force = f * fx + l * fy + slope + air;
        let s = &mut self.state;
        s.velocity.x += force.x / b.mass * DT;
        s.velocity.z += force.z / b.mass * DT;
        s.yaw_rate += mz / b.yaw_inertia * DT;

        // Trọng tâm đi theo vận tốc, gốc xe quay quanh trọng tâm.
        let ahead = self.origin_ahead_of_com();
        let s = &mut self.state;
        let yaw = s.pose.yaw + s.yaw_rate * DT;
        let (f2, _) = horizontal_axes(yaw);
        let shift = (f2 - f) * ahead;
        s.pose.position.x += s.velocity.x * DT + shift.x;
        s.pose.position.z += s.velocity.z * DT + shift.z;
        s.pose.yaw = yaw;
    }

    /// Mô-men cản quay tối đa của phanh, phanh tay, chốt P và cản lăn trên từng bánh.
    fn brake_torques(&mut self, loads: &[f64; 4], along: &[f64; 4]) -> [f64; 4] {
        let (b, t) = (&self.spec.brakes, &self.spec.tire);
        let mut out = [0.0; 4];
        for (i, w) in self.wheels.iter_mut().enumerate() {
            let speed = along[i].abs();
            let slip = 1.0 - self.state.wheel_speed[i] * t.radius * along[i].signum() / speed;
            if !b.abs || self.brake < 0.01 || speed < ABS_MIN_SPEED {
                w.abs = 1.0;
            } else {
                // Nhả nhanh khi trượt quá, ép lại từ từ.
                let rate = ((ABS_SLIP - slip) * 200.0).clamp(-25.0, 6.0);
                w.abs = (w.abs + rate * DT).clamp(0.05, 1.0);
            }
            let max = if w.front {
                b.max_torque_front
            } else {
                b.max_torque_rear
            };
            out[i] = self.brake * max * w.abs + t.rolling_resistance * loads[i] * t.radius;
            if !w.front {
                out[i] += self.controls.handbrake * b.handbrake_torque;
            }
            if w.driven && self.driveline.selector == Selector::P {
                out[i] = f64::INFINITY;
            }
        }
        out
    }

    /// Kiểm soát lực kéo: giảm ga khi bánh chủ động trượt quá mức.
    fn limit_throttle(&mut self, along: &[f64; 4]) -> f64 {
        if !self.spec.assist.traction_control {
            return self.throttle;
        }
        let radius = self.spec.tire.radius;
        let excess = (0..4)
            .filter(|&i| self.wheels[i].driven)
            .map(|i| {
                let slip = (self.state.wheel_speed[i] * radius).abs() - along[i].abs();
                slip - (0.4 + TRACTION_SLIP * along[i].abs())
            })
            .fold(f64::MIN, f64::max);
        // Phần tỉ lệ dập dao động do quán tính động cơ, phần tích phân tìm mức ga vừa đủ bám.
        self.traction = (self.traction - (8.0 * excess).clamp(-3.0, 6.0) * DT).clamp(0.0, 1.0);
        self.throttle * (self.traction - 0.35 * excess.max(0.0)).max(0.0)
    }

    /// Tốc độ mới của bốn bánh và động cơ. Lốp và biến mô rất cứng so với quán tính bánh nên giải ẩn.
    fn spin_wheels(
        &mut self,
        throttle: f64,
        along: &[f64; 4],
        stiffness: &[SlipStiffness; 4],
        resistance: &[f64; 4],
    ) -> [Spin; 4] {
        let (inertia, radius) = (self.spec.tire.wheel_inertia, self.spec.tire.radius);
        let old = self.state.wheel_speed;
        // Bánh không phanh: diag·ω' = rhs.
        let diag = [0, 1, 2, 3].map(|i| inertia + DT * stiffness[i].long * radius * radius);
        let rhs =
            [0, 1, 2, 3].map(|i| inertia * old[i] + DT * stiffness[i].long * radius * along[i]);
        let mut spins = [Spin::default(); 4];

        let driven: [usize; 2] = if self.wheels[0].driven {
            [0, 1]
        } else {
            [2, 3]
        };
        for i in 0..4 {
            if !driven.contains(&i) {
                spins[i] = brake_wheel(rhs[i], diag[i], DT * resistance[i]);
            }
        }

        let g = &self.spec.transmission;
        let ratio = self.driveline.ratio(g);
        let turbine = 0.5 * ratio * (old[driven[0]] + old[driven[1]]);
        let c = self.driveline.coupling(&self.spec, turbine);
        // Tổn hao luôn làm giảm công suất: chia khi bánh kéo ngược động cơ.
        let efficiency = if c.turbine * turbine >= 0.0 {
            g.efficiency
        } else {
            1.0 / g.efficiency
        };
        let has_fuel = self.state.fuel_l > 0.0;
        let engine_torque = self
            .driveline
            .engine_torque(&self.spec.engine, throttle, has_fuel, DT);
        let engine = self.driveline.engine_speed;
        let engine_inertia = self.spec.engine.inertia;
        let to_wheel = 0.5 * ratio * efficiency;

        // Khử tốc độ động cơ: ω_e' = (e0 + e1·ω_t') / ed, với ω_t' = ratio/2·(ω_a' + ω_b').
        let ed = engine_inertia + DT * c.pump_by_engine;
        let e0 = ed * engine + DT * (engine_torque - c.pump) - DT * c.pump_by_turbine * turbine;
        let e1 = DT * c.pump_by_turbine;
        // Mô-men ra mỗi bánh = w0 - w1·(ω_a' + ω_b').
        let w0 = to_wheel
            * (c.turbine
                + c.turbine_by_engine * (e0 / ed - engine)
                + c.turbine_by_turbine * turbine);
        let w1 = to_wheel * 0.5 * ratio * (c.turbine_by_turbine - c.turbine_by_engine * e1 / ed);
        let k = DT * w1.max(0.0);

        // Hai bánh ràng buộc qua vi sai; lặp để cả hai cùng thỏa phanh. Hệ trội chéo nên hội tụ nhanh.
        let [a, b] = driven;
        spins[a].speed = old[a];
        spins[b].speed = old[b];
        for _ in 0..DIFFERENTIAL_ITERATIONS {
            for (i, other) in [(a, b), (b, a)] {
                let push = rhs[i] + DT * w0 - k * spins[other].speed;
                spins[i] = brake_wheel(push, diag[i] + k, DT * resistance[i]);
            }
        }
        let turbine = 0.5 * ratio * (spins[a].speed + spins[b].speed);
        self.driveline.engine_speed = ((e0 + e1 * turbine) / ed).max(0.0);
        spins
    }

    /// Bật ra khỏi vật cản bằng xung lực, rồi đẩy phần còn lún ra để cuối tick xe không nằm trong vật cản.
    fn resolve_collisions(&mut self, world: &impl World) {
        let mut contacts = std::mem::take(&mut self.contacts);
        for _ in 0..4 {
            contacts.clear();
            world.contacts(&self.body_box(), &mut contacts);
            // Chuyển động là phẳng nên chỉ giữ phần nằm ngang; mặt đường đã xử lý ở `follow_ground`.
            contacts.retain_mut(|c| {
                let flat = c.normal.x.hypot(c.normal.z);
                if c.normal.y.abs() > GROUND_NORMAL_Y || flat < 1e-6 || c.depth <= CONTACT_SLOP {
                    return false;
                }
                c.normal = Vec3::new(c.normal.x / flat, 0.0, c.normal.z / flat);
                c.depth /= flat;
                true
            });
            if contacts.is_empty() {
                break;
            }
            self.apply_impulses(&contacts);
            self.push_out(&contacts);
        }
        self.contacts = contacts;
    }

    fn apply_impulses(&mut self, contacts: &[Contact]) {
        let b = &self.spec.body;
        let c = &self.spec.collision;
        let (f, _) = horizontal_axes(self.state.pose.yaw);
        let com = self.state.pose.position - f * self.origin_ahead_of_com();
        let s = &mut self.state;
        // Vận tốc bật lại tính một lần từ trước va chạm.
        let point_velocity =
            |s: &VehicleState, r: Vec3| s.velocity + Vec3::new(r.z, 0.0, -r.x) * s.yaw_rate;
        let arms: Vec<Vec3> = contacts.iter().map(|k| k.point - com).collect();
        let bounce: Vec<f64> = contacts
            .iter()
            .zip(&arms)
            .map(|(k, r)| -c.restitution * point_velocity(s, *r).dot(k.normal).min(0.0))
            .collect();
        let mut pushed = vec![(0.0_f64, 0.0_f64); contacts.len()];
        for _ in 0..10 {
            for (i, k) in contacts.iter().enumerate() {
                let r = arms[i];
                let push = |s: &mut VehicleState, dir: Vec3, impulse: f64| {
                    s.velocity = s.velocity + dir * (impulse / b.mass);
                    s.yaw_rate += turn(r, dir) * impulse / b.yaw_inertia;
                };
                let mass_along =
                    |dir: Vec3| 1.0 / (1.0 / b.mass + turn(r, dir).powi(2) / b.yaw_inertia);
                let n = k.normal;
                let approach = point_velocity(s, r).dot(n);
                let total = (pushed[i].0 + (bounce[i] - approach) * mass_along(n)).max(0.0);
                push(s, n, total - pushed[i].0);
                pushed[i].0 = total;

                let side = Vec3::new(n.z, 0.0, -n.x);
                let limit = c.friction * total;
                let slide = point_velocity(s, r).dot(side);
                let total = (pushed[i].1 - slide * mass_along(side)).clamp(-limit, limit);
                push(s, side, total - pushed[i].1);
                pushed[i].1 = total;
            }
        }
    }

    fn push_out(&mut self, contacts: &[Contact]) {
        let mut moved = Vec3::ZERO;
        for c in contacts {
            // Bỏ phần đã được đẩy bởi điểm chạm khác cùng hướng.
            let left = c.depth - moved.dot(c.normal);
            if left > 0.0 {
                moved = moved + c.normal * left;
            }
        }
        self.state.pose.position = self.state.pose.position + moved;
    }
}

const DIFFERENTIAL_ITERATIONS: usize = 12;

/// Giải `diag·ω = rhs ∓ hold` với ma sát khô: đủ lớn thì giữ bánh đứng yên, không bao giờ làm bánh quay ngược.
fn brake_wheel(rhs: f64, diag: f64, hold: f64) -> Spin {
    if rhs.abs() <= hold {
        Spin {
            speed: 0.0,
            held: true,
        }
    } else {
        Spin {
            speed: (rhs - hold * rhs.signum()) / diag,
            held: false,
        }
    }
}

/// Mô-men quanh trục Y của lực đơn vị `dir` đặt tại `r`.
fn turn(r: Vec3, dir: Vec3) -> f64 {
    r.z * dir.x - r.x * dir.z
}

/// Hướng đầu xe và hướng trái trên mặt phẳng ngang.
fn horizontal_axes(yaw: f64) -> (Vec3, Vec3) {
    let (sin, cos) = yaw.sin_cos();
    (Vec3::new(-sin, 0.0, -cos), Vec3::new(-cos, 0.0, sin))
}

/// Hệ số lọc bậc một cho bước `dt`, đúng với mọi `dt`.
fn lag(dt: f64, time_constant: f64) -> f64 {
    1.0 - (-dt / time_constant).exp()
}
