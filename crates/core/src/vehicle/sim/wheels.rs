//! Tốc độ quay của bánh: phanh, ABS, kiểm soát lực kéo, vi sai và truyền động.

use super::super::driveline::{RPM, Selector};
use super::super::engine::EngineState;
use super::super::tire::SlipStiffness;
use super::{DT, VehicleSim};
use crate::units::kmh_to_ms;

/// Độ trượt ABS và kiểm soát lực kéo giữ quanh đó trên đường khô, sát dưới đỉnh lực dọc. Đường trơn thì đỉnh đến sớm hơn.
const ABS_SLIP: f64 = 0.11;
const TRACTION_SLIP: f64 = 0.09;
/// Giới hạn tốc độ điện tử giảm ga dần từ hết ga về 0 trong khoảng này quanh mức giới hạn, m/s.
const SPEED_LIMIT_BAND: f64 = 1.0;
/// Dưới tốc độ này ABS không can thiệp để xe dừng hẳn được, m/s.
const ABS_MIN_SPEED: f64 = 2.0;
const DIFFERENTIAL_ITERATIONS: usize = 12;

/// Kết quả giải tốc độ một bánh trong một bước con.
#[derive(Clone, Copy, Default)]
pub(super) struct Spin {
    pub speed: f64,
    pub held: bool,
}

impl VehicleSim {
    /// Mô-men cản quay tối đa của phanh, phanh tay, chốt P và cản lăn trên từng bánh.
    pub(super) fn brake_torques(&mut self, loads: &[f64; 4], along: &[f64; 4]) -> [f64; 4] {
        let (b, t) = (&self.spec.brakes, &self.spec.tire);
        let mut out = [0.0; 4];
        for (i, w) in self.wheels.iter_mut().enumerate() {
            let speed = along[i].abs();
            let slip = 1.0 - self.state.wheel_speed[i] * t.radius * along[i].signum() / speed;
            if !b.abs || self.brake < 0.01 || speed < ABS_MIN_SPEED {
                w.abs = 1.0;
            } else {
                // Nhả nhanh khi trượt quá, ép lại từ từ.
                let rate = ((ABS_SLIP * w.surface - slip) * 200.0).clamp(-25.0, 6.0);
                w.abs = (w.abs + rate * DT).clamp(0.05, 1.0);
                self.state.abs_active |= w.abs < 0.95;
            }
            let max = if w.front {
                b.max_torque_front
            } else {
                b.max_torque_rear
            };
            let rolling = t.rolling_resistance + t.rolling_resistance_speed * speed * speed;
            out[i] = self.brake * max * w.abs + rolling * loads[i] * t.radius;
            if !w.front {
                let pulled = if self.parked {
                    1.0
                } else {
                    self.controls.handbrake
                };
                out[i] += pulled * b.handbrake_torque;
            }
            if w.driven && self.driveline.selector == Selector::P {
                out[i] = f64::INFINITY;
            }
        }
        out
    }

    /// Mức ga sau giới hạn tốc độ điện tử. Chỉ bớt ga chứ không phanh, nên xuống dốc xe vẫn vượt mức giới hạn được.
    fn limit_speed(&self) -> f64 {
        let left = kmh_to_ms(self.spec.engine.speed_limit_kmh) - self.state.speed;
        self.throttle
            .min((0.5 + left / SPEED_LIMIT_BAND).clamp(0.0, 1.0))
    }

    /// Kiểm soát lực kéo: giảm ga khi bánh chủ động trượt quá mức.
    pub(super) fn limit_throttle(&mut self, along: &[f64; 4]) -> f64 {
        let throttle = self.limit_speed();
        if !self.spec.assist.traction_control {
            return throttle;
        }
        let radius = self.spec.tire.radius;
        let excess = (0..4)
            .filter(|&i| self.wheels[i].driven)
            .map(|i| {
                let slip = (self.state.wheel_speed[i] * radius).abs() - along[i].abs();
                slip - self.wheels[i].surface * (0.4 + TRACTION_SLIP * along[i].abs())
            })
            .fold(f64::MIN, f64::max);
        // Phần tỉ lệ dập dao động do quán tính động cơ, phần tích phân tìm mức ga vừa đủ bám.
        self.traction = (self.traction - (8.0 * excess).clamp(-3.0, 6.0) * DT).clamp(0.0, 1.0);
        let allowed = (self.traction - 0.35 * excess.max(0.0)).max(0.0);
        self.state.traction_control_active |= allowed < 0.95 && self.throttle > 0.05;
        throttle * allowed
    }

    /// Tốc độ mới của bốn bánh và động cơ. Lốp và biến mô rất cứng so với quán tính bánh nên giải ẩn.
    pub(super) fn spin_wheels(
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
        let has_fuel = self.state.fuel_l > 0.0;
        self.driveline
            .update_clutch(&self.spec, self.controls.clutch, turbine, has_fuel, DT);
        let c = self.driveline.coupling(&self.spec, turbine);
        // Tổn hao luôn làm giảm công suất: chia khi bánh kéo ngược động cơ.
        let efficiency = if c.turbine * turbine >= 0.0 {
            g.efficiency
        } else {
            1.0 / g.efficiency
        };
        self.wheel_torque = ratio * efficiency * c.turbine;
        let throttle = self.driveline.throttle(&self.spec, throttle);
        let idle_rpm = self.driveline.idle_rpm(&self.spec);
        let motor = &mut self.driveline.motor;
        let engine_torque = motor.drive(&self.spec.engine, throttle, idle_rpm, c.pump, DT);
        let engine = motor.speed;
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
        self.state.input_rpm = turbine * RPM;
        let speed = (e0 + e1 * turbine) / ed;
        // Máy đang nổ hay đang đề không quay ngược; máy tắt thì xe trôi ngược kéo nó quay theo được.
        let motor = &mut self.driveline.motor;
        motor.speed = if matches!(motor.state, EngineState::Running | EngineState::Cranking) {
            speed.max(0.0)
        } else {
            speed
        };
        spins
    }
}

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
