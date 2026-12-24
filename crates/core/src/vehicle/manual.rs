//! Hộp số sàn: côn, vào số, và các hỗ trợ cho người mới.

use super::driveline::{Coupling, DriverAids, RPM, Refusal, Situation};
use super::engine::Motor;
use super::spec::{Clutch, Transmission};
use serde::{Deserialize, Serialize};

/// Côn phải xuống quá điểm bắt đầu bám chừng này thì mới vào được số.
const FREE_MARGIN: f64 = 0.03;
/// Độ cứng của đĩa côn khi đã dính, N·m mỗi rad/s, và khoảng trượt nhỏ nhất coi là đã trượt hẳn, rad/s.
const STIFFNESS: f64 = 100.0;
const MIN_SLIP: f64 = 0.4;
/// Xe đang trôi ngược nhanh hơn mức này thì không vào số tiến, m/s. Tụt dốc chậm vẫn vào số 1 để đề-pa được.
const ROLLING_BACK: f64 = 3.0;
const ROLLING_FORWARD: f64 = 1.4;
/// Bộ hỗ trợ không cho về số làm máy quay quá vòng tối đa chừng này lần.
const OVER_REV: f64 = 1.05;

/// Côn tự động: vòng tua bắt đầu bám và bám hết khi đề-pa; trục vào hộp số nhanh hơn mức trên thì nhả hẳn côn, chậm hơn mức
/// dưới thì đạp lại (rpm).
const LAUNCH_RPM: [f64; 2] = [950.0, 2450.0];
const CLOSE_RPM: [f64; 2] = [1000.0, 1200.0];
/// Thời gian nhả côn sau khi sang số, s.
const CLOSE_TIME: f64 = 0.35;
/// Chống chết máy: vòng tua bắt đầu cắt côn và cắt hẳn, rpm.
const ANTI_STALL_RPM: [f64; 2] = [520.0, 760.0];

/// Côn và cần số. Độ bám 0 là đạp hết, 1 là dính hẳn.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct ManualBox {
    pub grip: f64,
    auto_grip: f64,
    closed: bool,
    /// Đang sang số bằng côn tự động: thời gian còn lại, và vòng tua máy cần đạt.
    shift_left: f64,
    match_rpm: f64,
}

impl ManualBox {
    /// Xin vào số `to` (-1 lùi, 0 mo). `input_rpm` là vòng tua của trục vào hộp số khi ở số đó.
    pub fn check(
        &self,
        c: &Clutch,
        aids: DriverAids,
        to: i32,
        now: &Situation,
        input_rpm: f64,
        max_rpm: f64,
    ) -> Result<(), Refusal> {
        if to == 0 {
            return Ok(());
        }
        if (to < 0 && now.speed > ROLLING_FORWARD) || (to > 0 && now.speed < -ROLLING_BACK) {
            return Err(Refusal::Moving);
        }
        if aids.clutch_is_automatic() {
            return if input_rpm > OVER_REV * max_rpm {
                Err(Refusal::OverRev)
            } else {
                Ok(())
            };
        }
        if now.clutch < c.bite[0] + FREE_MARGIN {
            return Err(Refusal::Clutch);
        }
        Ok(())
    }

    /// Số vừa đổi: côn tự động đạp xuống rồi nhả dần.
    pub fn shifted(&mut self, c: &Clutch, input_rpm: f64) {
        self.auto_grip = 0.0;
        self.closed = false;
        self.shift_left = c.assisted_shift_time;
        self.match_rpm = input_rpm;
    }

    /// Bàn đạp ga sau khi hộp số xen vào: đang sang số tự động thì bỏ ga, hoặc nhấp ga cho kịp vòng tua của số thấp.
    pub fn throttle(&self, aids: DriverAids, engine_rpm: f64, throttle: f64) -> f64 {
        if self.shift_left == 0.0 || !aids.clutch_is_automatic() {
            throttle
        } else if engine_rpm < self.match_rpm - 100.0 {
            0.4
        } else {
            0.0
        }
    }

    /// Độ bám của côn ở bước này, gom chân côn và các hỗ trợ. `input` là tốc độ trục vào hộp số, rad/s.
    #[allow(clippy::too_many_arguments)]
    pub fn update(
        &mut self,
        c: &Clutch,
        aids: DriverAids,
        gear: i32,
        pedal: f64,
        motor: &Motor,
        input: f64,
        dt: f64,
    ) {
        self.shift_left = (self.shift_left - dt).max(0.0);
        let [free, full] = c.bite;
        self.grip = ((free - pedal) / (free - full)).clamp(0.0, 1.0);
        let rpm = motor.speed * RPM;
        if aids.clutch_is_automatic() {
            let input_rpm = input * RPM;
            self.closed = input_rpm > CLOSE_RPM[usize::from(!self.closed)];
            let want = if gear == 0 || !motor.is_running() || self.shift_left > 0.0 {
                0.0
            } else if self.closed {
                1.0
            } else {
                ((rpm - LAUNCH_RPM[0]) / (LAUNCH_RPM[1] - LAUNCH_RPM[0])).clamp(0.0, 1.0)
            };
            self.auto_grip = if want > self.auto_grip {
                (self.auto_grip + dt / CLOSE_TIME).min(want)
            } else {
                want
            };
            self.grip = self.grip.min(self.auto_grip);
        }
        if aids.anti_stall && motor.is_running() {
            let safe = (rpm - ANTI_STALL_RPM[0]) / (ANTI_STALL_RPM[1] - ANTI_STALL_RPM[0]);
            self.grip = self.grip.min(safe.clamp(0.0, 1.0));
        }
    }

    /// Mô-men qua côn: bằng nhau ở hai phía, tối đa theo lực ép của đĩa. Độ dốc là mô-men chia cho độ trượt chứ không phải tiếp
    /// tuyến: côn trượt hẳn thì tiếp tuyến bằng 0, mô-men của bước này đẩy hai trục vọt qua nhau rồi đảo chiều, dao động mãi.
    pub fn coupling(&self, c: &Clutch, engine: f64, input: f64) -> Coupling {
        // Lực ép tăng chậm lúc đĩa vừa chạm, nên quanh điểm bám dễ ga côn hơn.
        let most = c.max_torque * self.grip * self.grip;
        if most <= 0.0 {
            return Coupling::default();
        }
        let width = (most / STIFFNESS).max(MIN_SLIP);
        let slip = engine - input;
        let x = (slip / width).abs().min(1.0);
        // Trong khoảng `width` thì mô-men là most·(1.5x - 0.5x³), ngoài khoảng đó là `most`.
        let slope = most * (1.5 - 0.5 * x * x) / slip.abs().max(width);
        let torque = slope * slip;
        Coupling {
            pump: torque,
            turbine: torque,
            pump_by_engine: slope,
            pump_by_turbine: slope,
            turbine_by_engine: slope,
            turbine_by_turbine: slope,
        }
    }
}

/// Bánh răng có nghiến vào nhau ở lần gạt số này không: chưa cắt côn mà máy hoặc xe đang quay, vào số ngược chiều đang chạy,
/// hoặc vào được nhưng số đó bắt trục quay quá vòng tối đa của máy. `over_rev` là vòng tua trục ở số mới so với mức tối đa.
/// Côn tự động thì bộ hỗ trợ chặn cần số từ trước nên không nghiến.
pub fn grinds(
    aids: DriverAids,
    answer: Result<(), Refusal>,
    speed: f64,
    engine_rpm: f64,
    over_rev: f64,
) -> bool {
    const TURNING_RPM: f64 = 100.0;
    const TURNING_SPEED: f64 = 0.5;
    if aids.clutch_is_automatic() {
        return false;
    }
    match answer {
        Ok(()) => over_rev > OVER_REV,
        Err(Refusal::Clutch) => engine_rpm > TURNING_RPM || speed.abs() > TURNING_SPEED,
        Err(refusal) => refusal == Refusal::Moving,
    }
}

/// Số mà chế độ "hộp số đơn giản" muốn đi, theo vòng tua trục vào hộp số và chân ga.
pub fn simple_gear(
    g: &Transmission,
    c: &Clutch,
    gear: i32,
    throttle: f64,
    input_rpm: impl Fn(i32) -> f64,
) -> i32 {
    let at = |r: [f64; 2]| r[0] + (r[1] - r[0]) * throttle * throttle;
    let (up, down) = (at(c.upshift_rpm), at(c.downshift_rpm));
    let mut to = gear;
    if input_rpm(to) > up && to < g.ratios.len() as i32 {
        to += 1;
    } else {
        while to > 1 && input_rpm(to) < down && input_rpm(to - 1) < 0.92 * up {
            to -= 1;
        }
    }
    to
}

/// Đạo hàm số quanh điểm làm việc để giải ẩn. Mọi đạo hàm đều không âm.
pub fn linearize(engine: f64, input: f64, at: impl Fn(f64, f64) -> (f64, f64)) -> Coupling {
    const H: f64 = 0.05;
    let slope = |hi: f64, lo: f64| ((hi - lo) / (2.0 * H)).max(0.0);
    let (e1, e0) = (at(engine + H, input), at(engine - H, input));
    let (t1, t0) = (at(engine, input + H), at(engine, input - H));
    let now = at(engine, input);
    Coupling {
        pump: now.0,
        turbine: now.1,
        pump_by_engine: slope(e1.0, e0.0),
        pump_by_turbine: slope(t0.0, t1.0),
        turbine_by_engine: slope(e1.1, e0.1),
        turbine_by_turbine: slope(t0.1, t1.1),
    }
}
