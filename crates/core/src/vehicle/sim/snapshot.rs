//! Ảnh chụp trạng thái xe để lưu chuyến đi: nạp lại vào một `VehicleSim` cùng thông số thì chạy tiếp trùng khít từng nhịp.

use super::super::body::RigidBody;
use super::super::driveline::{Driveline, Selector};
use super::super::spec::Gearbox;
use super::super::world::Vec3;
use super::{Controls, Pose, TICK, VehicleSim, VehicleState};
use serde::{Deserialize, Serialize};

/// Mọi thứ thay đổi khi xe chạy. Thông số xe không nằm ở đây; người lưu ghi tên file thông số.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct VehicleSnapshot {
    controls: Controls,
    state: VehicleState,
    body: RigidBody,
    previous: Pose,
    previous_travel: [f64; 4],
    accumulator: f64,
    driveline: Driveline,
    wheels: [WheelMotion; 4],
    throttle: f64,
    brake: f64,
    steer: f64,
    traction: f64,
    drive_force: f64,
    road_up: Vec3,
    just_placed: bool,
    wheel_torque: f64,
    parked: bool,
    hill_hold: f64,
}

/// Phần thay đổi khi chạy của `Wheel`; phần còn lại tính từ thông số xe.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
struct WheelMotion {
    ground: Option<(Vec3, Vec3)>,
    surface: f64,
    lift: f64,
    travel: f64,
    touching: bool,
    side_force: f64,
    abs: f64,
}

impl VehicleSnapshot {
    /// Trạng thái như `VehicleSim::state` ở lúc chụp.
    pub fn state(&self) -> &VehicleState {
        &self.state
    }
}

impl VehicleSim {
    pub fn snapshot(&self) -> VehicleSnapshot {
        // Liệt kê đủ trường, không dùng `..`: thêm trường mới vào VehicleSim mà quên lưu thì không biên dịch được.
        let Self {
            spec: _,
            inertia: _,
            contacts: _,
            controls,
            state,
            body,
            previous,
            previous_travel,
            accumulator,
            driveline,
            wheels,
            throttle,
            brake,
            steer,
            traction,
            drive_force,
            road_up,
            just_placed,
            wheel_torque,
            parked,
            hill_hold,
        } = self;
        VehicleSnapshot {
            controls: *controls,
            state: state.clone(),
            body: *body,
            previous: *previous,
            previous_travel: *previous_travel,
            accumulator: *accumulator,
            driveline: driveline.clone(),
            wheels: [0, 1, 2, 3].map(|i| {
                let w = &wheels[i];
                WheelMotion {
                    ground: w.ground,
                    surface: w.surface,
                    lift: w.lift,
                    travel: w.travel,
                    touching: w.touching,
                    side_force: w.side_force,
                    abs: w.abs,
                }
            }),
            throttle: *throttle,
            brake: *brake,
            steer: *steer,
            traction: *traction,
            drive_force: *drive_force,
            road_up: *road_up,
            just_placed: *just_placed,
            wheel_torque: *wheel_torque,
            parked: *parked,
            hill_hold: *hill_hold,
        }
    }

    /// Đưa xe về đúng lúc chụp. Trả lỗi và giữ nguyên xe khi ảnh chụp không hợp với thông số xe này, ví dụ thông số đã đổi ở bản
    /// game mới và không còn số đang gài.
    pub fn restore(&mut self, saved: &VehicleSnapshot) -> Result<(), String> {
        self.check(saved)?;
        let s = saved.clone();
        self.controls = s.controls;
        self.state = s.state;
        self.state.fuel_l = self.state.fuel_l.clamp(0.0, self.spec.fuel.capacity_l);
        self.body = s.body;
        self.previous = s.previous;
        self.previous_travel = s.previous_travel;
        self.accumulator = s.accumulator;
        self.driveline = s.driveline;
        for (w, m) in self.wheels.iter_mut().zip(s.wheels) {
            w.ground = m.ground;
            w.surface = m.surface;
            w.lift = m.lift;
            w.travel = m.travel;
            w.touching = m.touching;
            w.side_force = m.side_force;
            w.abs = m.abs;
        }
        self.throttle = s.throttle;
        self.brake = s.brake;
        self.steer = s.steer;
        self.traction = s.traction;
        self.drive_force = s.drive_force;
        self.road_up = s.road_up;
        self.just_placed = s.just_placed;
        self.wheel_torque = s.wheel_torque;
        self.parked = s.parked;
        self.hill_hold = s.hill_hold;
        Ok(())
    }

    fn check(&self, saved: &VehicleSnapshot) -> Result<(), String> {
        let d = &saved.driveline;
        let gears = self.spec.transmission.ratios.len() as i32;
        let manual = matches!(self.spec.transmission.gearbox, Gearbox::Manual(_));
        let fits = match d.selector {
            Selector::P => !manual && d.gear == 0,
            Selector::N => d.gear == 0,
            Selector::R => d.gear == -1,
            Selector::D => (1..=gears).contains(&d.gear),
            Selector::S | Selector::M => !manual && (1..=gears).contains(&d.gear),
        };
        if !fits {
            return Err(format!("xe này không có số {} ở {:?}", d.gear, d.selector));
        }
        let turned = saved.body.rotation.axes().map(|a| a.length());
        if turned.iter().any(|l| (l - 1.0).abs() > 1e-6) {
            return Err("hướng thân xe không hợp lệ".into());
        }
        if !(-TICK..=TICK).contains(&saved.accumulator) {
            return Err("phần lẻ của nhịp không hợp lệ".into());
        }
        Ok(())
    }
}
