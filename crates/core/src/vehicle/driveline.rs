//! Động cơ, biến mô, ly hợp khóa biến mô và hộp số tự động.

use super::spec::{Engine, Transmission, VehicleSpec};
use std::f64::consts::PI;

pub const RPM: f64 = 60.0 / (2.0 * PI);

/// Mô-men truyền qua ly hợp khóa trên mỗi rad/s chênh lệch. Ở 350 N·m thì trượt khoảng 55 vòng/phút.
const LOCKUP_STIFFNESS: f64 = 60.0;
/// Biến mô chỉ khóa từ số 2, khi trục vào hộp số quay nhanh hơn ngưỡng trên; mở khi chậm hơn ngưỡng dưới (rpm).
const LOCKUP_RPM: [f64; 2] = [1050.0, 1250.0];
/// Độ cứng giữ vòng không tải, N·m mỗi rad/s, và mô-men tối đa dành cho việc đó.
const IDLE_GAIN: f64 = 4.0;
const IDLE_MAX_TORQUE: f64 = 120.0;
/// Thời gian vào khớp khi gạt sang R hoặc D, s.
const ENGAGE_TIME: f64 = 0.4;
/// Khoảng nghỉ sau mỗi lần sang số, s.
const SHIFT_COOLDOWN: f64 = 0.6;
/// Phần ga còn lại trong lúc lên số.
const UPSHIFT_THROTTLE: f64 = 0.4;
/// Tốc độ tối đa để gạt vào P, và để đổi chiều giữa D và R, m/s.
const PARK_SPEED: f64 = 0.8;
const REVERSE_SPEED: f64 = 1.4;
/// Mức đạp phanh tối thiểu để rời P hoặc vào R, D khi xe đứng yên.
const BRAKE_TO_SHIFT: f64 = 0.1;
/// Nhiệt trị xăng, J/kg, và khối lượng riêng, kg/l.
const FUEL_HEAT: f64 = 43.0e6;
const FUEL_DENSITY: f64 = 0.745;
/// Bướm ga hé một chút đã cho nhiều mô-men ở vòng tua thấp, vì máy hút ít khí. Số mũ ở 0 rpm; ở vòng tua
/// tối đa thì mô-men tỉ lệ với bàn đạp. Ước lượng.
const LOW_RPM_THROTTLE: f64 = 3.0;

/// Cần số.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Selector {
    P,
    R,
    N,
    D,
}

/// Mô-men qua biến mô và ly hợp khóa, kèm đạo hàm để giải ẩn. Mọi đạo hàm đều không âm:
/// động cơ nhanh hơn thì truyền nhiều hơn, trục ra nhanh hơn thì truyền ít đi.
#[derive(Clone, Copy, Debug, Default)]
pub struct Coupling {
    /// Tải lên động cơ.
    pub pump: f64,
    /// Mô-men ra trục vào hộp số.
    pub turbine: f64,
    pub pump_by_engine: f64,
    pub pump_by_turbine: f64,
    pub turbine_by_engine: f64,
    pub turbine_by_turbine: f64,
}

#[derive(Clone, Debug)]
pub struct Driveline {
    pub selector: Selector,
    /// -1 lùi, 0 không gài, 1.. số tiến.
    pub gear: i32,
    /// Vận tốc góc động cơ, rad/s.
    pub engine_speed: f64,
    /// Lít đã đốt trong tick đang chạy.
    pub fuel_burned_l: f64,
    /// Tải máy 0..1 và mô-men trên trục khuỷu (N·m) của bước vừa tính.
    pub load: f64,
    pub torque: f64,
    from_ratio: f64,
    shift_left: f64,
    upshifting: bool,
    cooldown: f64,
    engaged: f64,
    locked: bool,
    lockup: f64,
}

impl Driveline {
    pub fn new(spec: &VehicleSpec) -> Self {
        Self {
            selector: Selector::P,
            gear: 0,
            engine_speed: spec.engine.idle_rpm / RPM,
            fuel_burned_l: 0.0,
            load: 0.0,
            torque: 0.0,
            from_ratio: 0.0,
            shift_left: 0.0,
            upshifting: false,
            cooldown: 0.0,
            engaged: 0.0,
            locked: false,
            lockup: 0.0,
        }
    }

    /// Gạt cần số. Trả `false` và giữ nguyên khi thao tác có thể hỏng hộp số hoặc chưa đạp phanh.
    pub fn select(&mut self, to: Selector, speed: f64, brake: f64) -> bool {
        if to == self.selector {
            return true;
        }
        let braked = brake >= BRAKE_TO_SHIFT;
        let leaving_park = self.selector == Selector::P;
        let ok = match to {
            Selector::N => !leaving_park || braked,
            Selector::P => speed.abs() < PARK_SPEED,
            Selector::R => speed < REVERSE_SPEED && (braked || speed < -PARK_SPEED),
            Selector::D => speed > -REVERSE_SPEED && (braked || speed > PARK_SPEED),
        };
        if ok {
            self.selector = to;
            self.shift_left = 0.0;
            self.engaged = 0.0;
            self.lockup = 0.0;
            self.locked = false;
            self.gear = match to {
                Selector::P | Selector::N => 0,
                Selector::R => -1,
                Selector::D => 1,
            };
        }
        ok
    }

    /// Chọn số cho một tick. `speed` là tốc độ tiến của xe; dùng nó thay cho tốc độ bánh để bánh quay trơn
    /// không làm hộp số nhảy số.
    pub fn update_gear(
        &mut self,
        g: &Transmission,
        wheel_radius: f64,
        speed: f64,
        throttle: f64,
        dt: f64,
    ) {
        if self.gear != 0 {
            self.engaged = (self.engaged + dt / ENGAGE_TIME).min(1.0);
        }
        self.shift_left = (self.shift_left - dt).max(0.0);
        self.cooldown = (self.cooldown - dt).max(0.0);
        if self.gear < 1 {
            return;
        }

        let input_rpm =
            |gear: i32| speed.max(0.0) / wheel_radius * RPM * g.final_drive * ratio_of(g, gear);
        if self.engaged < 1.0 {
            // Vừa vào D khi xe đang trôi: gài thẳng số hợp với tốc độ.
            while self.gear < g.ratios.len() as i32 && input_rpm(self.gear) > g.upshift_rpm[0] {
                self.gear += 1;
            }
        } else if self.shift_left == 0.0 {
            let by_throttle = |r: [f64; 2]| r[0] + (r[1] - r[0]) * throttle * throttle;
            let up = by_throttle(g.upshift_rpm);
            let down = by_throttle(g.downshift_rpm);
            let mut target = self.gear;
            if input_rpm(target) > up && target < g.ratios.len() as i32 {
                if self.cooldown == 0.0 {
                    target += 1;
                }
            } else {
                // Xuống nhiều số một lần khi đạp lút ga; số thấp hơn vẫn phải còn cách ngưỡng lên số.
                while target > 1 && input_rpm(target) < down && input_rpm(target - 1) < 0.92 * up {
                    target -= 1;
                }
            }
            if target != self.gear {
                self.upshifting = target > self.gear;
                self.from_ratio = ratio_of(g, self.gear);
                self.gear = target;
                self.shift_left = g.shift_time;
                self.cooldown = g.shift_time + SHIFT_COOLDOWN;
            }
        }

        let rpm = input_rpm(self.gear);
        self.locked = self.gear >= 2 && rpm > LOCKUP_RPM[usize::from(!self.locked)];
        self.lockup = if self.locked && self.shift_left == 0.0 {
            (self.lockup + 4.0 * dt).min(1.0)
        } else {
            (self.lockup - 12.0 * dt).max(0.0)
        };
    }

    /// Tỉ số truyền từ bánh lên trục vào hộp số, gồm truyền lực cuối. 0 là không gài, âm là lùi.
    pub fn ratio(&self, g: &Transmission) -> f64 {
        let to = ratio_of(g, self.gear);
        let left = self.shift_left / g.shift_time;
        g.final_drive * (to + (self.from_ratio - to) * left)
    }

    /// Mô-men động cơ trên trục khuỷu, có giữ không tải và cắt nhiên liệu. Cộng luôn nhiên liệu đã đốt.
    pub fn engine_torque(&mut self, e: &Engine, throttle: f64, has_fuel: bool, dt: f64) -> f64 {
        let rpm = self.engine_speed * RPM;
        let drag = if self.engine_speed > 0.0 {
            e.friction_torque + e.friction_torque_per_krpm * rpm / 1000.0
        } else {
            0.0
        };
        if !has_fuel {
            self.load = 0.0;
            self.torque = -drag;
            return -drag;
        }
        let throttle = if self.shift_left > 0.0 && self.upshifting {
            throttle * UPSHIFT_THROTTLE
        } else {
            throttle
        };
        // Cắt nhiên liệu dần trong 100 vòng/phút cuối để không giật ở vòng tua tối đa.
        let limiter = ((e.max_rpm - rpm) / 100.0).clamp(0.0, 1.0);
        let exponent = LOW_RPM_THROTTLE + (1.0 - LOW_RPM_THROTTLE) * (rpm / e.max_rpm).min(1.0);
        let opening = 1.0 - (1.0 - throttle).powf(exponent);
        let pedal = opening * (full_torque(e, rpm) + drag) * limiter;
        let idle = (drag + IDLE_GAIN * (e.idle_rpm - rpm) / RPM).clamp(0.0, IDLE_MAX_TORQUE);
        let indicated = pedal.max(idle);
        let power = indicated * self.engine_speed;
        self.fuel_burned_l += power * dt / (e.indicated_efficiency * FUEL_HEAT * FUEL_DENSITY);
        self.load = (indicated / (full_torque(e, rpm) + drag)).min(1.0);
        self.torque = indicated - drag;
        self.torque
    }

    /// Mô-men qua biến mô khi trục vào hộp số quay ở `turbine_speed`.
    pub fn coupling(&self, spec: &VehicleSpec, turbine_speed: f64) -> Coupling {
        if self.gear == 0 {
            return Coupling::default();
        }
        const H: f64 = 0.05;
        let at = |engine, turbine| self.coupling_torque(spec, engine, turbine);
        let (engine, turbine) = (self.engine_speed, turbine_speed);
        let slope = |hi: f64, lo: f64| ((hi - lo) / (2.0 * H)).max(0.0);
        let (e1, e0) = (at(engine + H, turbine), at(engine - H, turbine));
        let (t1, t0) = (at(engine, turbine + H), at(engine, turbine - H));
        let now = at(engine, turbine);
        Coupling {
            pump: now.0,
            turbine: now.1,
            pump_by_engine: slope(e1.0, e0.0),
            pump_by_turbine: slope(t0.0, t1.0),
            turbine_by_engine: slope(e1.1, e0.1),
            turbine_by_turbine: slope(t0.1, t1.1),
        }
    }

    fn coupling_torque(&self, spec: &VehicleSpec, engine: f64, turbine: f64) -> (f64, f64) {
        let g = &spec.transmission;
        let stall = g.stall_rpm / RPM;
        let k = full_torque(&spec.engine, g.stall_rpm) / (stall * stall);
        let faster = engine.abs().max(turbine.abs()).max(1.0);
        let slip = (engine - turbine) / faster;
        let (pump, gain) = if engine >= turbine {
            // Khả năng truyền gần như không đổi tới khi hai trục gần bằng tốc độ.
            let speed_ratio = (turbine / faster).max(0.0);
            let gain = 1.0 + (g.stall_torque_ratio - 1.0) * (1.0 - speed_ratio / 0.85).max(0.0);
            (
                k * faster * faster * (1.0 - (1.0 - slip).max(0.0).powi(6)).min(1.0),
                gain,
            )
        } else {
            (
                -0.5 * k * faster * faster * (1.0 - (1.0 + slip).max(0.0).powi(6)).min(1.0),
                1.0,
            )
        };
        let clutch = self.lockup * LOCKUP_STIFFNESS * (engine - turbine);
        (
            self.engaged * (pump + clutch),
            self.engaged * (pump * gain + clutch),
        )
    }
}

fn ratio_of(g: &Transmission, gear: i32) -> f64 {
    match gear {
        0 => 0.0,
        ..0 => -g.reverse_ratio,
        _ => g.ratios[gear as usize - 1],
    }
}

/// Mô-men khi mở hết ga, nội suy tuyến tính trên đường đặc tính.
fn full_torque(e: &Engine, rpm: f64) -> f64 {
    let c = &e.torque_curve;
    let i = c.partition_point(|p| p[0] < rpm).clamp(1, c.len() - 1);
    let ([x0, y0], [x1, y1]) = (c[i - 1], c[i]);
    y0 + (y1 - y0) * ((rpm - x0) / (x1 - x0)).clamp(0.0, 1.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn spec() -> VehicleSpec {
        VehicleSpec::from_toml(include_str!("../../../../data/vehicles/sedan_d.toml")).unwrap()
    }

    #[test]
    fn peak_power_matches_the_data_sheet() {
        let watts = full_torque(&spec().engine, 5500.0) * 5500.0 / RPM;
        assert!((watts / 187_000.0 - 1.0).abs() < 0.01, "{watts}");
    }

    #[test]
    fn selector_blocks_dangerous_moves() {
        use Selector::*;
        let mut d = Driveline::new(&spec());
        assert!(!d.select(D, 0.0, 0.0), "rời P mà không đạp phanh");
        assert!(d.select(D, 0.0, 1.0));
        assert_eq!(d.gear, 1);
        assert!(!d.select(R, 10.0, 1.0));
        assert!(!d.select(P, 10.0, 1.0));
        assert!(d.select(N, 10.0, 0.0));
        assert!(d.select(D, 10.0, 0.0));
        assert!(d.select(R, 0.0, 1.0));
        assert_eq!(d.gear, -1);
        assert!(!d.select(D, -5.0, 1.0));
    }

    #[test]
    fn converter_multiplies_torque_only_when_slipping() {
        let spec = spec();
        let mut d = Driveline::new(&spec);
        d.select(Selector::D, 0.0, 1.0);
        d.engaged = 1.0;
        d.engine_speed = 2500.0 / RPM;
        let stall = d.coupling(&spec, 0.0);
        assert!((stall.pump - 350.0).abs() < 1.0);
        assert!((stall.turbine / stall.pump - 1.8).abs() < 0.01);
        let equal = d.coupling(&spec, d.engine_speed);
        assert!(equal.pump.abs() < 1e-6);
        assert!(d.coupling(&spec, 1.2 * d.engine_speed).turbine < 0.0);
    }
}
