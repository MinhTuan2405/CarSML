//! Truyền động: cần số, hộp số tự động có biến mô, và phần chung với hộp số sàn (`manual.rs`). Động cơ ở `engine.rs`.

use super::engine::{EngineState, Motor, full_torque};
use super::manual::{ManualBox, grinds, linearize, simple_gear};
use super::spec::{Automatic, Gearbox, Transmission, VehicleSpec};
use serde::{Deserialize, Serialize};
use std::f64::consts::PI;

pub const RPM: f64 = 60.0 / (2.0 * PI);

/// Mô-men truyền qua ly hợp khóa trên mỗi rad/s chênh lệch. Ở 350 N·m thì trượt khoảng 55 vòng/phút.
const LOCKUP_STIFFNESS: f64 = 60.0;
/// Biến mô chỉ khóa từ số 2, khi trục vào hộp số quay nhanh hơn ngưỡng trên; mở khi chậm hơn ngưỡng dưới (rpm).
const LOCKUP_RPM: [f64; 2] = [1050.0, 1250.0];
/// Thời gian vào khớp khi gạt sang R hoặc D, s.
const ENGAGE_TIME: f64 = 0.4;
/// Khoảng nghỉ sau mỗi lần sang số, s.
const SHIFT_COOLDOWN: f64 = 0.6;
/// Phần ga còn lại trong lúc lên số.
const UPSHIFT_THROTTLE: f64 = 0.4;
/// Tốc độ tối đa để gạt vào P, và để đổi chiều giữa D và R, m/s.
const PARK_SPEED: f64 = 0.8;
const REVERSE_SPEED: f64 = 1.4;
/// Mức đạp phanh tối thiểu để rời P hoặc vào R, D khi xe đứng yên, và để đề máy.
const BRAKE_TO_SHIFT: f64 = 0.1;
/// Số S đổi số như thể chân ga luôn đạp thêm chừng này phần (tính trên bình phương chân ga).
const SPORT: f64 = 0.35;
/// Tự chọn số (M): lên số hộ khi chạm phần này của vòng tua tối đa, về số hộ khi máy sắp ì.
const HOLD_LIMIT: f64 = 0.985;
const HOLD_DOWN: f64 = 0.9;
/// Hỗ trợ tự nổ lại máy: chờ chừng này giây sau khi chết máy.
const RESTART_DELAY: f64 = 0.6;
/// Bàn phím xin lại số mỗi khung hình tới khi được: các lần nghiến cách nhau chưa tới chừng này giây là cùng một lần gạt.
const SAME_ATTEMPT: f64 = 0.2;

/// Cần số. Xe số sàn dùng R, N và D, với D là đang ở một số tiến bất kỳ.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Selector {
    P,
    R,
    N,
    D,
    /// Thể thao: giữ số thấp lâu hơn.
    S,
    /// Tự chọn số trên hộp số tự động.
    M,
}

impl Selector {
    fn is_forward(self) -> bool {
        matches!(self, Self::D | Self::S | Self::M)
    }
}

/// Vì sao một thao tác bị từ chối.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Refusal {
    /// Phải đạp phanh.
    Brake,
    /// Phải đạp côn.
    Clutch,
    /// Xe còn đang chạy.
    Moving,
    /// Số đó làm máy quay quá vòng tối đa.
    OverRev,
    /// Phải về P hoặc N.
    Neutral,
    /// Không có số đó, hoặc cần số đang ở chỗ không lên xuống số được.
    NoGear,
}

/// Hỗ trợ cho người mới, bật tắt từng cái. Tắt hết là lái như xe thật.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DriverAids {
    /// Số sàn: máy tự đạp và nhả côn.
    pub auto_clutch: bool,
    /// Vào xe là máy đã nổ, chết máy thì tự nổ lại.
    pub auto_start: bool,
    /// Số sàn: tự cắt côn khi máy sắp chết.
    pub anti_stall: bool,
    /// Giữ phanh thêm vài giây khi đề-pa ngang dốc.
    pub hill_start: bool,
    /// Số sàn: tự lên xuống số, gồm cả côn.
    pub simple_gearbox: bool,
}

impl DriverAids {
    pub const NONE: Self = Self {
        auto_clutch: false,
        auto_start: false,
        anti_stall: false,
        hill_start: false,
        simple_gearbox: false,
    };

    pub fn clutch_is_automatic(self) -> bool {
        self.auto_clutch || self.simple_gearbox
    }
}

/// Mặc định của lõi: máy nổ sẵn, còn lại không can thiệp.
impl Default for DriverAids {
    fn default() -> Self {
        Self {
            auto_start: true,
            ..Self::NONE
        }
    }
}

/// Mô-men qua biến mô, ly hợp khóa hoặc côn, kèm đạo hàm để giải ẩn. Mọi đạo hàm đều không âm:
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

/// Điều người lái và mặt đường đang cho biết khi xin đổi số.
#[derive(Clone, Copy, Debug, Default)]
pub struct Situation {
    /// Tốc độ tiến, m/s.
    pub speed: f64,
    pub brake: f64,
    /// Bàn đạp côn, 1 là đạp hết.
    pub clutch: f64,
    pub wheel_radius: f64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Driveline {
    pub selector: Selector,
    /// -1 lùi, 0 không gài, 1.. số tiến.
    pub gear: i32,
    pub motor: Motor,
    pub aids: DriverAids,
    pub manual: ManualBox,
    /// Số lần bánh răng nghiến vào nhau vì vào số sai, đếm từ lúc đặt xe. Chỉ để game phát tiếng, không ảnh hưởng chuyển động.
    pub grinds: u32,
    grind_left: f64,
    from_ratio: f64,
    shift_left: f64,
    upshifting: bool,
    cooldown: f64,
    engaged: f64,
    locked: bool,
    lockup: f64,
}

impl Driveline {
    pub fn new(spec: &VehicleSpec, aids: DriverAids) -> Self {
        Self {
            selector: match spec.transmission.gearbox {
                Gearbox::Automatic(_) => Selector::P,
                Gearbox::Manual(_) => Selector::N,
            },
            gear: 0,
            motor: if aids.auto_start {
                Motor::running(&spec.engine)
            } else {
                Motor::off(&spec.engine)
            },
            aids,
            manual: ManualBox::default(),
            grinds: 0,
            grind_left: 0.0,
            from_ratio: 0.0,
            shift_left: 0.0,
            upshifting: false,
            cooldown: 0.0,
            engaged: 0.0,
            locked: false,
            lockup: 0.0,
        }
    }

    /// Gạt cần số. Từ chối và giữ nguyên khi thao tác có thể hỏng hộp số, hoặc chưa đạp phanh, chưa đạp côn.
    pub fn select(
        &mut self,
        spec: &VehicleSpec,
        to: Selector,
        now: Situation,
    ) -> Result<(), Refusal> {
        if to == self.selector {
            return Ok(());
        }
        if let Gearbox::Manual(_) = spec.transmission.gearbox {
            return match to {
                Selector::N => self.shift_to(spec, 0, now),
                Selector::R => self.shift_to(spec, -1, now),
                Selector::D => self.shift_to(spec, 1, now),
                _ => Err(Refusal::NoGear),
            };
        }
        if self.selector.is_forward() && to.is_forward() {
            self.selector = to;
            return Ok(());
        }
        let braked = now.brake >= BRAKE_TO_SHIFT;
        let speed = now.speed;
        let (slow, ready) = match to {
            Selector::N => (true, self.selector != Selector::P || braked),
            Selector::P => (speed.abs() < PARK_SPEED, true),
            Selector::R => (speed < REVERSE_SPEED, braked || speed < -PARK_SPEED),
            _ => (speed > -REVERSE_SPEED, braked || speed > PARK_SPEED),
        };
        if !slow {
            return Err(Refusal::Moving);
        }
        if !ready {
            return Err(Refusal::Brake);
        }
        self.selector = to;
        self.shift_left = 0.0;
        self.engaged = 0.0;
        self.lockup = 0.0;
        self.locked = false;
        self.gear = match to {
            Selector::P | Selector::N => 0,
            Selector::R => -1,
            _ => 1,
        };
        Ok(())
    }

    /// Lên (`by` = 1) hoặc xuống (-1) một số. Hộp số tự động đang ở D, S thì chuyển sang tự chọn số.
    pub fn shift(&mut self, spec: &VehicleSpec, by: i32, now: Situation) -> Result<(), Refusal> {
        let to = self.gear + by;
        if let Gearbox::Manual(_) = spec.transmission.gearbox {
            return self.shift_to(spec, to, now);
        }
        if !self.selector.is_forward() {
            return Err(Refusal::NoGear);
        }
        self.selector = Selector::M;
        self.shift_to(spec, to, now)
    }

    /// Vào thẳng một số: -1 là lùi, 0 là mo.
    pub fn shift_to(&mut self, spec: &VehicleSpec, to: i32, now: Situation) -> Result<(), Refusal> {
        let g = &spec.transmission;
        if to < -1 || to > g.ratios.len() as i32 {
            return Err(Refusal::NoGear);
        }
        if to == self.gear {
            return Ok(());
        }
        let input_rpm = now.speed / now.wheel_radius * RPM * g.final_drive * ratio_of(g, to);
        match &g.gearbox {
            Gearbox::Manual(c) => {
                let max_rpm = spec.engine.max_rpm;
                let answer = self
                    .manual
                    .check(c, self.aids, to, &now, input_rpm, max_rpm);
                if grinds(
                    self.aids,
                    answer,
                    now.speed,
                    self.motor.rpm(),
                    input_rpm / max_rpm,
                ) {
                    self.grinds += u32::from(self.grind_left == 0.0);
                    self.grind_left = SAME_ATTEMPT;
                }
                answer?;
                self.gear = to;
                self.selector = match to {
                    0 => Selector::N,
                    ..0 => Selector::R,
                    _ => Selector::D,
                };
                self.manual.shifted(c, input_rpm);
            }
            Gearbox::Automatic(a) => {
                if self.selector != Selector::M || to < 1 {
                    return Err(Refusal::NoGear);
                }
                if input_rpm > HOLD_LIMIT * spec.engine.max_rpm {
                    return Err(Refusal::OverRev);
                }
                self.change(g, a, to);
            }
        }
        Ok(())
    }

    /// Nút khởi động. Đang nổ thì tắt; chưa nổ mà đạp đúng chân (côn, hoặc phanh ở P, N) thì đề; không đạp thì bật, tắt điện.
    pub fn press_start(&mut self, spec: &VehicleSpec, now: Situation) -> Result<(), Refusal> {
        match self.motor.state {
            EngineState::Running | EngineState::Cranking => {
                if now.speed.abs() > REVERSE_SPEED {
                    return Err(Refusal::Moving);
                }
                self.motor.set(EngineState::Off);
                Ok(())
            }
            state => {
                let ready = self.may_crank(spec, now);
                match (state, ready) {
                    (_, Ok(())) => self.motor.set(EngineState::Cranking),
                    (EngineState::Off, _) => self.motor.set(EngineState::On),
                    (EngineState::On, _) => self.motor.set(EngineState::Off),
                    _ => return ready,
                }
                Ok(())
            }
        }
    }

    /// Đề máy mà bánh còn nối với máy thì xe chồm lên, nên phải cắt truyền động trước.
    fn may_crank(&self, spec: &VehicleSpec, now: Situation) -> Result<(), Refusal> {
        match &spec.transmission.gearbox {
            Gearbox::Manual(c) => {
                if self.gear == 0 || self.aids.clutch_is_automatic() || now.clutch > c.bite[0] {
                    Ok(())
                } else {
                    Err(Refusal::Clutch)
                }
            }
            Gearbox::Automatic(_) if self.gear != 0 => Err(Refusal::Neutral),
            Gearbox::Automatic(_) if now.brake < BRAKE_TO_SHIFT => Err(Refusal::Brake),
            Gearbox::Automatic(_) => Ok(()),
        }
    }

    /// Chọn số cho một tick. Dùng tốc độ tiến của xe thay cho tốc độ bánh để bánh quay trơn không làm hộp số nhảy số.
    pub fn update_gear(
        &mut self,
        spec: &VehicleSpec,
        now: Situation,
        throttle: f64,
        has_fuel: bool,
        dt: f64,
    ) {
        let g = &spec.transmission;
        self.grind_left = (self.grind_left - dt).max(0.0);
        if self.aids.auto_start
            && self.motor.state == EngineState::Stalled
            && self.motor.since() > RESTART_DELAY
            && has_fuel
        {
            let free = match g.gearbox {
                Gearbox::Manual(_) => self.may_crank(spec, now).is_ok(),
                Gearbox::Automatic(_) => true,
            };
            if free {
                self.motor.set(EngineState::Cranking);
            }
        }
        let input_rpm = |gear: i32| {
            now.speed.max(0.0) / now.wheel_radius * RPM * g.final_drive * ratio_of(g, gear)
        };
        match &g.gearbox {
            Gearbox::Automatic(a) => {
                self.update_automatic(g, a, spec.engine.max_rpm, input_rpm, throttle, dt);
            }
            Gearbox::Manual(c) => {
                self.cooldown = (self.cooldown - dt).max(0.0);
                if self.aids.simple_gearbox && self.gear > 0 && self.cooldown == 0.0 {
                    let to = simple_gear(g, c, self.gear, throttle, input_rpm);
                    if to != self.gear && self.shift_to(spec, to, now).is_ok() {
                        self.cooldown = c.assisted_shift_time + SHIFT_COOLDOWN;
                    }
                }
            }
        }
    }

    fn update_automatic(
        &mut self,
        g: &Transmission,
        a: &Automatic,
        max_rpm: f64,
        input_rpm: impl Fn(i32) -> f64,
        throttle: f64,
        dt: f64,
    ) {
        if !self.motor.is_running() {
            // Bơm dầu do máy quay: máy tắt thì mọi ly hợp trong hộp số nhả ra.
            self.engaged = 0.0;
        } else if self.gear != 0 {
            self.engaged = (self.engaged + dt / ENGAGE_TIME).min(1.0);
        }
        self.shift_left = (self.shift_left - dt).max(0.0);
        self.cooldown = (self.cooldown - dt).max(0.0);
        if self.gear < 1 {
            return;
        }

        let last = g.ratios.len() as i32;
        if self.engaged < 1.0 {
            // Vừa vào D khi xe đang trôi: gài thẳng số hợp với tốc độ.
            while self.gear < last && input_rpm(self.gear) > a.upshift_rpm[0] {
                self.gear += 1;
            }
        } else if self.shift_left == 0.0 {
            let mut target = self.gear;
            if self.selector == Selector::M {
                if input_rpm(target) > HOLD_LIMIT * max_rpm && target < last {
                    target += 1;
                } else if target > 1 && input_rpm(target) < HOLD_DOWN * a.downshift_rpm[0] {
                    target -= 1;
                }
            } else {
                let push = throttle * throttle;
                let push = if self.selector == Selector::S {
                    SPORT + (1.0 - SPORT) * push
                } else {
                    push
                };
                let by_throttle = |r: [f64; 2]| r[0] + (r[1] - r[0]) * push;
                let up = by_throttle(a.upshift_rpm);
                let down = by_throttle(a.downshift_rpm);
                if input_rpm(target) > up && target < last {
                    if self.cooldown == 0.0 {
                        target += 1;
                    }
                } else {
                    // Xuống nhiều số một lần khi đạp lút ga; số thấp hơn vẫn phải còn cách ngưỡng lên số.
                    while target > 1
                        && input_rpm(target) < down
                        && input_rpm(target - 1) < 0.92 * up
                    {
                        target -= 1;
                    }
                }
            }
            if target != self.gear {
                self.change(g, a, target);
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

    /// Hộp số tự động bắt đầu sang số: tỉ số trượt dần sang số mới trong `shift_time`.
    fn change(&mut self, g: &Transmission, a: &Automatic, to: i32) {
        self.upshifting = to > self.gear;
        self.from_ratio = ratio_of(g, self.gear);
        self.gear = to;
        self.shift_left = a.shift_time;
        self.cooldown = a.shift_time + SHIFT_COOLDOWN;
    }

    /// Tỉ số truyền từ bánh lên trục vào hộp số, gồm truyền lực cuối. 0 là không gài, âm là lùi.
    pub fn ratio(&self, g: &Transmission) -> f64 {
        let to = ratio_of(g, self.gear);
        let left = match &g.gearbox {
            Gearbox::Automatic(a) => self.shift_left / a.shift_time,
            Gearbox::Manual(_) => 0.0,
        };
        g.final_drive * (to + (self.from_ratio - to) * left)
    }

    /// Chân ga sau khi hộp số xen vào.
    pub fn throttle(&self, spec: &VehicleSpec, throttle: f64) -> f64 {
        match spec.transmission.gearbox {
            Gearbox::Automatic(_) if self.shift_left > 0.0 && self.upshifting => {
                throttle * UPSHIFT_THROTTLE
            }
            Gearbox::Automatic(_) => throttle,
            Gearbox::Manual(_) => self.manual.throttle(self.aids, self.motor.rpm(), throttle),
        }
    }

    /// Vòng tua mà máy tự giữ khi không đạp ga.
    pub fn idle_rpm(&self, spec: &VehicleSpec) -> f64 {
        match &spec.transmission.gearbox {
            Gearbox::Automatic(a) if self.gear != 0 => a.idle_rpm_in_gear,
            _ => spec.engine.idle_rpm,
        }
    }

    /// Cập nhật máy và côn cho một bước con. `turbine_speed` là tốc độ trục vào hộp số.
    pub fn update_clutch(
        &mut self,
        spec: &VehicleSpec,
        pedal: f64,
        turbine_speed: f64,
        has_fuel: bool,
        dt: f64,
    ) {
        self.motor.update(&spec.engine, has_fuel, dt);
        if let Gearbox::Manual(c) = &spec.transmission.gearbox {
            self.manual.update(
                c,
                self.aids,
                self.gear,
                pedal,
                &self.motor,
                turbine_speed,
                dt,
            );
        }
    }

    /// Mô-men qua biến mô hoặc côn khi trục vào hộp số quay ở `turbine_speed`.
    pub fn coupling(&self, spec: &VehicleSpec, turbine_speed: f64) -> Coupling {
        if self.gear == 0 {
            return Coupling::default();
        }
        match &spec.transmission.gearbox {
            Gearbox::Automatic(a) => {
                linearize(self.motor.speed, turbine_speed, |engine, turbine| {
                    self.converter_torque(spec, a, engine, turbine)
                })
            }
            Gearbox::Manual(c) => self.manual.coupling(c, self.motor.speed, turbine_speed),
        }
    }

    fn converter_torque(
        &self,
        spec: &VehicleSpec,
        a: &Automatic,
        engine: f64,
        turbine: f64,
    ) -> (f64, f64) {
        let stall = a.stall_rpm / RPM;
        let k = full_torque(&spec.engine, a.stall_rpm) / (stall * stall);
        let faster = engine.abs().max(turbine.abs()).max(1.0);
        let slip = (engine - turbine) / faster;
        let (pump, gain) = if engine >= turbine {
            // Khả năng truyền gần như không đổi tới khi hai trục gần bằng tốc độ.
            let speed_ratio = (turbine / faster).max(0.0);
            let gain = 1.0 + (a.stall_torque_ratio - 1.0) * (1.0 - speed_ratio / 0.85).max(0.0);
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

#[cfg(test)]
mod tests {
    use super::*;

    fn spec() -> VehicleSpec {
        VehicleSpec::from_toml(include_str!("../../../../data/vehicles/sedan_d.toml")).unwrap()
    }

    fn at(speed: f64, brake: f64) -> Situation {
        Situation {
            speed,
            brake,
            clutch: 0.0,
            wheel_radius: 0.335,
        }
    }

    #[test]
    fn peak_power_matches_the_data_sheet() {
        let watts = full_torque(&spec().engine, 5500.0) * 5500.0 / RPM;
        assert!((watts / 187_000.0 - 1.0).abs() < 0.01, "{watts}");
    }

    #[test]
    fn selector_blocks_dangerous_moves() {
        use Selector::*;
        let spec = spec();
        let mut d = Driveline::new(&spec, DriverAids::default());
        let mut try_ = |to, speed, brake| d.select(&spec, to, at(speed, brake)).map(|()| d.gear);
        assert_eq!(
            try_(D, 0.0, 0.0),
            Err(Refusal::Brake),
            "rời P mà không đạp phanh"
        );
        assert_eq!(try_(D, 0.0, 1.0), Ok(1));
        assert_eq!(try_(R, 10.0, 1.0), Err(Refusal::Moving));
        assert_eq!(try_(P, 10.0, 1.0), Err(Refusal::Moving));
        assert_eq!(try_(N, 10.0, 0.0), Ok(0));
        assert_eq!(try_(D, 10.0, 0.0), Ok(1));
        assert_eq!(try_(S, 10.0, 0.0), Ok(1));
        assert_eq!(try_(R, 0.0, 1.0), Ok(-1));
        assert_eq!(try_(D, -5.0, 1.0), Err(Refusal::Moving));
    }

    #[test]
    fn converter_multiplies_torque_only_when_slipping() {
        let spec = spec();
        let mut d = Driveline::new(&spec, DriverAids::default());
        d.select(&spec, Selector::D, at(0.0, 1.0)).unwrap();
        d.engaged = 1.0;
        d.motor.speed = 2500.0 / RPM;
        let stall = d.coupling(&spec, 0.0);
        assert!((stall.pump - 350.0).abs() < 1.0);
        assert!((stall.turbine / stall.pump - 1.8).abs() < 0.01);
        let equal = d.coupling(&spec, d.motor.speed);
        assert!(equal.pump.abs() < 1e-6);
        assert!(d.coupling(&spec, 1.2 * d.motor.speed).turbine < 0.0);
    }
}
