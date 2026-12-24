//! Động cơ: khóa điện, đề, nổ, chết máy và mô-men trên trục khuỷu.

use super::driveline::RPM;
use super::spec::Engine;
use serde::{Deserialize, Serialize};

/// Độ cứng giữ vòng không tải, N·m mỗi rad/s, và mô-men tối đa dành cho việc đó.
const IDLE_GAIN: f64 = 4.0;
const IDLE_MAX_TORQUE: f64 = 120.0;
/// Nhiệt trị xăng, J/kg, và khối lượng riêng, kg/l.
const FUEL_HEAT: f64 = 43.0e6;
const FUEL_DENSITY: f64 = 0.745;
/// Bướm ga hé một chút đã cho nhiều mô-men ở vòng tua thấp, vì máy hút ít khí. Số mũ ở 0 rpm; ở vòng tua
/// tối đa thì mô-men tỉ lệ với bàn đạp. Ước lượng.
const LOW_RPM_THROTTLE: f64 = 3.0;
/// Củ đề: vòng tua kéo được (rpm), độ mạnh (N·m mỗi rad/s, tối đa N·m). Ước lượng.
const CRANK_RPM: f64 = 250.0;
const CRANK_GAIN: f64 = 12.0;
const CRANK_TORQUE: f64 = 160.0;
/// Đề chừng này giây thì máy bắt nổ; đề mãi không nổ thì thôi. Khớp `CRANK_TIME` của audio/car_audio.gd.
const FIRES_AFTER: f64 = 0.7;
const CRANK_LIMIT: f64 = 2.0;
/// Vừa nổ thì vòng tua còn thấp, chừng này giây đầu chưa xét chết máy.
const CATCH_TIME: f64 = 0.5;
/// Xe lăn kéo máy quay tới vòng tua này (rpm) thì máy tự nổ lại: nổ máy bằng cách thả trôi rồi nhả côn.
const BUMP_START_RPM: f64 = 700.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum EngineState {
    /// Tắt khóa điện.
    Off,
    /// Bật điện, máy chưa nổ.
    On,
    /// Đang đề.
    Cranking,
    Running,
    /// Chết máy, khóa điện còn bật.
    Stalled,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Motor {
    pub state: EngineState,
    /// Vận tốc góc trục khuỷu, rad/s. Âm được khi máy tắt mà xe trôi ngược kéo máy quay theo.
    pub speed: f64,
    /// Lít đã đốt trong tick đang chạy.
    pub fuel_burned_l: f64,
    /// Tải máy 0..1 và mô-men trên trục khuỷu (N·m) của bước vừa tính.
    pub load: f64,
    pub torque: f64,
    /// Số giây ở trạng thái hiện tại.
    since: f64,
}

impl Motor {
    pub fn running(e: &Engine) -> Self {
        Self {
            state: EngineState::Running,
            speed: e.idle_rpm / RPM,
            fuel_burned_l: 0.0,
            load: 0.0,
            torque: 0.0,
            since: CATCH_TIME,
        }
    }

    pub fn off(e: &Engine) -> Self {
        Self {
            state: EngineState::Off,
            speed: 0.0,
            ..Self::running(e)
        }
    }

    pub fn is_running(&self) -> bool {
        self.state == EngineState::Running
    }

    pub fn rpm(&self) -> f64 {
        self.speed.abs() * RPM
    }

    pub fn set(&mut self, state: EngineState) {
        self.state = state;
        self.since = 0.0;
    }

    /// Đã ở trạng thái hiện tại bao lâu, s.
    pub fn since(&self) -> f64 {
        self.since
    }

    /// Đổi trạng thái theo vòng tua và xăng, gọi mỗi bước con.
    pub fn update(&mut self, e: &Engine, has_fuel: bool, dt: f64) {
        self.since += dt;
        let rpm = self.speed * RPM;
        match self.state {
            EngineState::Running if !has_fuel => self.set(EngineState::Stalled),
            EngineState::Running if rpm < e.stall_rpm && self.since > CATCH_TIME => {
                self.set(EngineState::Stalled);
            }
            EngineState::Cranking => {
                if has_fuel && self.since >= FIRES_AFTER && rpm > 0.5 * CRANK_RPM {
                    self.set(EngineState::Running);
                } else if self.since > CRANK_LIMIT {
                    self.set(EngineState::Stalled);
                }
            }
            EngineState::On | EngineState::Stalled if has_fuel && rpm > BUMP_START_RPM => {
                self.set(EngineState::Running);
            }
            _ => {}
        }
    }

    /// Mô-men trên trục khuỷu, có giữ không tải ở `idle_rpm` và cắt nhiên liệu. `load` là mô-men mà côn hay biến mô đang lấy đi.
    pub fn drive(&mut self, e: &Engine, throttle: f64, idle_rpm: f64, load: f64, dt: f64) -> f64 {
        let rpm = self.speed * RPM;
        let drag = e.friction_torque + e.friction_torque_per_krpm * rpm.abs() / 1000.0;
        self.load = 0.0;
        self.torque = match self.state {
            EngineState::Running => self.burn(e, throttle, idle_rpm, drag, dt) - drag,
            EngineState::Cranking => {
                (CRANK_GAIN * (CRANK_RPM - rpm) / RPM).clamp(0.0, CRANK_TORQUE) - drag
            }
            // Ma sát khô: hãm máy lại, đủ sức thì giữ trục đứng yên, không bao giờ làm nó quay ngược.
            _ => (load - e.inertia * self.speed / dt).clamp(-drag, drag),
        };
        self.torque
    }

    /// Mô-men khí cháy sinh ra; cộng luôn nhiên liệu đã đốt.
    fn burn(&mut self, e: &Engine, throttle: f64, idle_rpm: f64, drag: f64, dt: f64) -> f64 {
        let rpm = self.speed.max(0.0) * RPM;
        // Cắt nhiên liệu dần trong 100 vòng/phút cuối để không giật ở vòng tua tối đa.
        let limiter = ((e.max_rpm - rpm) / 100.0).clamp(0.0, 1.0);
        let exponent = LOW_RPM_THROTTLE + (1.0 - LOW_RPM_THROTTLE) * (rpm / e.max_rpm).min(1.0);
        let opening = 1.0 - (1.0 - throttle).powf(exponent);
        let most = full_torque(e, rpm) + drag;
        let pedal = opening * most * limiter;
        let idle = (drag + IDLE_GAIN * (idle_rpm - rpm) / RPM).clamp(0.0, IDLE_MAX_TORQUE);
        let indicated = pedal.max(idle);
        let power = indicated * self.speed.max(0.0);
        self.fuel_burned_l += power * dt / (e.indicated_efficiency * FUEL_HEAT * FUEL_DENSITY);
        self.load = (indicated / most).min(1.0);
        indicated
    }
}

/// Mô-men khi mở hết ga, nội suy tuyến tính trên đường đặc tính.
pub fn full_torque(e: &Engine, rpm: f64) -> f64 {
    let c = &e.torque_curve;
    let i = c.partition_point(|p| p[0] < rpm).clamp(1, c.len() - 1);
    let ([x0, y0], [x1, y1]) = (c[i - 1], c[i]);
    y0 + (y1 - y0) * ((rpm - x0) / (x1 - x0)).clamp(0.0, 1.0)
}
