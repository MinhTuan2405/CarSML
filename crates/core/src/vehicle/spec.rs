//! Thông số xe đọc từ `data/vehicles/*.toml`.

use serde::Deserialize;
use std::fmt;

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct VehicleSpec {
    pub name: String,
    pub body: Body,
    pub tire: Tire,
    pub suspension: Suspension,
    pub engine: Engine,
    pub transmission: Transmission,
    pub brakes: Brakes,
    pub steering: Steering,
    pub assist: Assist,
    pub collision: Collision,
    pub fuel: Fuel,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Body {
    pub length: f64,
    pub width: f64,
    pub height: f64,
    pub ground_clearance: f64,
    pub wheelbase: f64,
    pub front_overhang: f64,
    pub track_front: f64,
    pub track_rear: f64,
    pub mass: f64,
    pub front_weight_share: f64,
    pub com_height: f64,
    pub yaw_inertia: f64,
    pub pitch_inertia: f64,
    pub roll_inertia: f64,
    pub drag_coefficient: f64,
    pub frontal_area: f64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Tire {
    pub radius: f64,
    pub wheel_inertia: f64,
    /// Hệ số bám cực đại theo hướng lăn (phanh, kéo) và theo hướng ngang (cua) trên nhựa khô.
    pub grip: f64,
    pub lateral_grip: f64,
    pub load_sensitivity: f64,
    pub longitudinal_stiffness: f64,
    pub cornering_stiffness_front: f64,
    pub cornering_stiffness_rear: f64,
    pub rolling_resistance: f64,
    /// Phần cản lăn tăng thêm theo bình phương tốc độ, trên mỗi (m/s)².
    pub rolling_resistance_speed: f64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Suspension {
    /// Phần mô-men chúi/ngóc do hình học cần treo gánh thẳng, không qua lò xo, 0..1.
    pub anti_pitch: f64,
    pub front: AxleSuspension,
    pub rear: AxleSuspension,
}

/// Hệ treo của một bánh, hai bánh cùng cầu giống nhau. Hành trình tính từ vị trí xe đứng yên.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct AxleSuspension {
    /// N/m tại bánh.
    pub spring_rate: f64,
    /// N·s/m khi nén và khi hồi.
    pub bump_damping: f64,
    pub rebound_damping: f64,
    /// Thanh cân bằng: N trên mỗi mét chênh độ nén giữa hai bánh.
    pub anti_roll_rate: f64,
    /// Hành trình nén tới khi chạm cao su, và hành trình hồi tới khi bánh rời đất, m.
    pub bump_travel: f64,
    pub droop_travel: f64,
    /// Độ cứng cao su chặn, N/m.
    pub bump_stop_rate: f64,
    /// Độ cao tâm lắc, m: càng cao thì phần chuyển tải ngang đi thẳng qua cần treo càng nhiều.
    pub roll_center: f64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Engine {
    /// Các điểm [rpm, N·m] khi mở hết ga, rpm tăng dần.
    pub torque_curve: Vec<[f64; 2]>,
    pub idle_rpm: f64,
    pub max_rpm: f64,
    /// Máy đang nổ mà quay chậm hơn mức này thì chết máy.
    pub stall_rpm: f64,
    /// Chạy tới tốc độ này thì hộp điều khiển máy tự giảm ga, km/h.
    pub speed_limit_kmh: f64,
    pub inertia: f64,
    pub friction_torque: f64,
    pub friction_torque_per_krpm: f64,
    pub indicated_efficiency: f64,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Axle {
    Front,
    Rear,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Transmission {
    pub driven_axle: Axle,
    pub ratios: Vec<f64>,
    pub reverse_ratio: f64,
    pub final_drive: f64,
    pub efficiency: f64,
    pub gearbox: Gearbox,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Gearbox {
    Automatic(Automatic),
    Manual(Clutch),
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Automatic {
    /// Vòng tua không tải khi đang gài R hay D: hộp điều khiển máy hạ xuống cho xe bớt chồm. Ở P, N dùng `engine.idle_rpm`.
    pub idle_rpm_in_gear: f64,
    pub stall_rpm: f64,
    pub stall_torque_ratio: f64,
    pub shift_time: f64,
    /// Ngưỡng khi nhả ga và khi đạp hết ga.
    pub upshift_rpm: [f64; 2],
    pub downshift_rpm: [f64; 2],
}

/// Hộp số sàn với côn một đĩa.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Clutch {
    /// Mô-men lớn nhất côn giữ được khi nhả hẳn, N·m.
    pub max_torque: f64,
    /// Vị trí bàn đạp (1 là đạp hết) lúc đĩa bắt đầu bám và lúc bám hết.
    pub bite: [f64; 2],
    /// Thời gian cắt côn khi máy sang số hộ, s.
    pub assisted_shift_time: f64,
    /// Ngưỡng đổi số của chế độ hộp số đơn giản, khi nhả ga và khi đạp hết ga.
    pub upshift_rpm: [f64; 2],
    pub downshift_rpm: [f64; 2],
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Brakes {
    pub max_torque_front: f64,
    pub max_torque_rear: f64,
    pub handbrake_torque: f64,
    pub abs: bool,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Steering {
    pub max_angle_deg: f64,
    pub ratio: f64,
    pub rate_deg: f64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Assist {
    pub traction_control: bool,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Collision {
    pub restitution: f64,
    pub friction: f64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Fuel {
    pub capacity_l: f64,
}

#[derive(Debug)]
pub struct SpecError(String);

impl fmt::Display for SpecError {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for SpecError {}

impl VehicleSpec {
    pub fn from_toml(text: &str) -> Result<Self, SpecError> {
        let spec: Self = toml::from_str(text).map_err(|e| SpecError(e.to_string()))?;
        spec.validate()?;
        Ok(spec)
    }

    /// Chặn các giá trị làm mô phỏng chia cho 0 hoặc nổ số.
    fn validate(&self) -> Result<(), SpecError> {
        let (b, t, e, g) = (&self.body, &self.tire, &self.engine, &self.transmission);
        let positive = [
            ("body.length", b.length),
            ("body.width", b.width),
            ("body.height", b.height),
            ("body.ground_clearance", b.ground_clearance),
            ("body.wheelbase", b.wheelbase),
            ("body.front_overhang", b.front_overhang),
            ("body.track_front", b.track_front),
            ("body.track_rear", b.track_rear),
            ("body.mass", b.mass),
            ("body.com_height", b.com_height),
            ("body.yaw_inertia", b.yaw_inertia),
            ("body.pitch_inertia", b.pitch_inertia),
            ("body.roll_inertia", b.roll_inertia),
            ("body.drag_coefficient", b.drag_coefficient),
            ("body.frontal_area", b.frontal_area),
            ("tire.radius", t.radius),
            ("tire.wheel_inertia", t.wheel_inertia),
            ("tire.grip", t.grip),
            ("tire.lateral_grip", t.lateral_grip),
            ("tire.longitudinal_stiffness", t.longitudinal_stiffness),
            (
                "tire.cornering_stiffness_front",
                t.cornering_stiffness_front,
            ),
            ("tire.cornering_stiffness_rear", t.cornering_stiffness_rear),
            ("tire.rolling_resistance", t.rolling_resistance),
            ("engine.idle_rpm", e.idle_rpm),
            ("engine.stall_rpm", e.stall_rpm),
            ("engine.speed_limit_kmh", e.speed_limit_kmh),
            ("engine.inertia", e.inertia),
            ("engine.friction_torque", e.friction_torque),
            (
                "engine.friction_torque_per_krpm",
                e.friction_torque_per_krpm,
            ),
            ("engine.indicated_efficiency", e.indicated_efficiency),
            ("transmission.reverse_ratio", g.reverse_ratio),
            ("transmission.final_drive", g.final_drive),
            ("transmission.efficiency", g.efficiency),
            ("brakes.max_torque_front", self.brakes.max_torque_front),
            ("brakes.max_torque_rear", self.brakes.max_torque_rear),
            ("brakes.handbrake_torque", self.brakes.handbrake_torque),
            ("steering.max_angle_deg", self.steering.max_angle_deg),
            ("steering.ratio", self.steering.ratio),
            ("steering.rate_deg", self.steering.rate_deg),
            ("fuel.capacity_l", self.fuel.capacity_l),
        ];
        let bad = |msg: String| Err(SpecError(msg));
        self.suspension.validate(&self.body)?;
        g.gearbox.validate(e)?;
        for (name, value) in positive {
            if !(value.is_finite() && value > 0.0) {
                return bad(format!("{name} phải lớn hơn 0 (đang là {value})"));
            }
        }
        let rising = |v: &[f64]| v.windows(2).all(|w| w[0] < w[1]);
        let rpms: Vec<f64> = e.torque_curve.iter().map(|p| p[0]).collect();
        let checks = [
            (
                b.front_overhang + b.wheelbase < b.length,
                "hai cầu phải nằm trong chiều dài xe",
            ),
            (
                b.ground_clearance < b.height,
                "body.ground_clearance phải nhỏ hơn body.height",
            ),
            (
                (0.2..=0.8).contains(&b.front_weight_share),
                "body.front_weight_share phải trong 0.2-0.8",
            ),
            (
                (0.0..0.5).contains(&t.load_sensitivity),
                "tire.load_sensitivity phải trong 0-0.5",
            ),
            (
                rpms.len() >= 2 && rising(&rpms) && e.torque_curve.iter().all(|p| p[1] >= 0.0),
                "engine.torque_curve cần ít nhất hai điểm, rpm tăng dần, mô-men không âm",
            ),
            (
                e.max_rpm > e.idle_rpm && e.stall_rpm < 0.8 * e.idle_rpm,
                "engine: max_rpm phải lớn hơn idle_rpm, stall_rpm phải dưới 80% idle_rpm",
            ),
            (
                !g.ratios.is_empty() && g.ratios.iter().all(|r| *r > 0.0),
                "transmission.ratios phải có số và đều dương",
            ),
            (
                g.ratios.windows(2).all(|w| w[0] > w[1]),
                "transmission.ratios phải giảm dần",
            ),
            (
                t.rolling_resistance_speed >= 0.0 && t.rolling_resistance_speed < 1e-3,
                "tire.rolling_resistance_speed phải trong 0-0.001",
            ),
            (
                g.efficiency <= 1.0 && e.indicated_efficiency <= 1.0,
                "hiệu suất không được quá 1",
            ),
            (
                self.steering.max_angle_deg < 60.0,
                "steering.max_angle_deg phải dưới 60",
            ),
            (
                (0.0..=1.0).contains(&self.collision.restitution)
                    && (0.0..=2.0).contains(&self.collision.friction),
                "collision: restitution trong 0-1, friction trong 0-2",
            ),
        ];
        for (ok, msg) in checks {
            if !ok {
                return bad(msg.into());
            }
        }
        Ok(())
    }
}

impl Gearbox {
    fn validate(&self, e: &Engine) -> Result<(), SpecError> {
        let (times, up, down) = match self {
            Self::Automatic(a) => (a.shift_time, a.upshift_rpm, a.downshift_rpm),
            Self::Manual(c) => (c.assisted_shift_time, c.upshift_rpm, c.downshift_rpm),
        };
        let own = match self {
            Self::Automatic(a) => {
                a.stall_rpm > 0.0
                    && a.stall_torque_ratio >= 1.0
                    && a.idle_rpm_in_gear <= e.idle_rpm
                    && e.stall_rpm < 0.8 * a.idle_rpm_in_gear
            }
            Self::Manual(c) => {
                let [free, full] = c.bite;
                c.max_torque > 0.0
                    && c.max_torque < 5000.0
                    && 0.0 < full
                    && full + 0.05 < free
                    && free < 0.95
            }
        };
        let checks = [
            (
                times > 0.01 && times < 5.0,
                "thời gian sang số phải trong 0.01-5 s",
            ),
            (
                up[0] > down[0] && up[1] > down[1],
                "ngưỡng lên số phải cao hơn ngưỡng xuống số",
            ),
            (
                up[0] < up[1] && down[0] < down[1] && down[0] > 0.0 && up[1] < e.max_rpm,
                "ngưỡng sang số phải dương, tăng theo ga và thấp hơn engine.max_rpm",
            ),
            (
                own,
                "biến mô: stall_rpm dương, stall_torque_ratio từ 1, idle_rpm_in_gear không quá engine.idle_rpm và cách xa engine.stall_rpm; côn: max_torque trong 0-5000, bite giảm dần trong 0-0.95",
            ),
        ];
        for (ok, msg) in checks {
            if !ok {
                return Err(SpecError(format!("transmission.gearbox: {msg}")));
            }
        }
        Ok(())
    }
}

/// Trên mức này (rad/s) lò xo và giảm chấn rung nhanh tới mức bước tính 480 Hz không theo kịp.
const STIFFEST: f64 = 120.0;

impl Suspension {
    fn validate(&self, body: &Body) -> Result<(), SpecError> {
        if !(0.0..=0.8).contains(&self.anti_pitch) {
            return Err(SpecError("suspension.anti_pitch phải trong 0-0.8".into()));
        }
        for (name, axle) in [("front", &self.front), ("rear", &self.rear)] {
            for (field, value) in [
                ("spring_rate", axle.spring_rate),
                ("bump_damping", axle.bump_damping),
                ("rebound_damping", axle.rebound_damping),
                ("bump_travel", axle.bump_travel),
                ("droop_travel", axle.droop_travel),
                ("bump_stop_rate", axle.bump_stop_rate),
            ] {
                if !(value.is_finite() && value > 0.0) {
                    return Err(SpecError(format!(
                        "suspension.{name}.{field} phải lớn hơn 0 (đang là {value})"
                    )));
                }
            }
            let quarter = body.mass * 0.25 * 0.5;
            let stiffness = axle.spring_rate + axle.bump_stop_rate + 2.0 * axle.anti_roll_rate;
            let damping = axle.bump_damping.max(axle.rebound_damping);
            let checks = [
                (axle.anti_roll_rate >= 0.0, "anti_roll_rate không được âm"),
                (
                    (0.0..body.com_height).contains(&axle.roll_center),
                    "roll_center phải từ 0 tới dưới trọng tâm",
                ),
                (
                    (stiffness / quarter).sqrt() < STIFFEST && damping / quarter < STIFFEST,
                    "lò xo, cao su chặn hoặc giảm chấn quá cứng so với khối lượng xe",
                ),
                (axle.droop_travel > 0.03, "droop_travel phải trên 0.03"),
            ];
            for (ok, msg) in checks {
                if !ok {
                    return Err(SpecError(format!("suspension.{name}: {msg}")));
                }
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SEDAN: &str = include_str!("../../../../data/vehicles/sedan_d.toml");
    const SEDAN_MT: &str = include_str!("../../../../data/vehicles/sedan_d_mt.toml");

    #[test]
    fn loads_shipped_vehicle() {
        let spec = VehicleSpec::from_toml(SEDAN).unwrap();
        assert!((spec.body.length - 4.96).abs() < 0.01);
        assert_eq!(spec.transmission.ratios.len(), 8);
    }

    /// Hai file chỉ khác hộp số: sửa thân xe ở một file mà quên file kia thì báo ở đây.
    #[test]
    fn manual_version_is_the_same_car() {
        let spec = VehicleSpec::from_toml(SEDAN_MT).unwrap();
        assert!(matches!(spec.transmission.gearbox, Gearbox::Manual(_)));
        assert_eq!(spec.transmission.ratios.len(), 6);
        let parse = |text: &str| {
            let mut t: toml::Table = text.parse().unwrap();
            t.remove("name");
            t.remove("transmission");
            t
        };
        assert_eq!(parse(SEDAN), parse(SEDAN_MT));
    }

    #[test]
    fn rejects_bad_files() {
        for (from, to) in [
            ("mass = 1850.0", "mass = 0.0"),
            ("mass = 1850.0", "mass = nan"),
            ("mass = 1850.0", "weight = 1850.0"),
            ("[600, 130], [1000, 220]", "[1000, 130], [600, 220]"),
            ("front_overhang = 0.873", "front_overhang = 3.0"),
            ("name =", "name"),
            ("spring_rate = 32500.0", "spring_rate = 0.0"),
            ("spring_rate = 32500.0", "spring_rate = 1e8"),
            ("anti_pitch = 0.25", "anti_pitch = 3.0"),
            ("lateral_grip = 1.09", "lateral_grip = 0.0"),
            ("idle_rpm_in_gear = 780.0", "idle_rpm_in_gear = 500.0"),
        ] {
            assert!(SEDAN.contains(from), "{from}");
            let error = VehicleSpec::from_toml(&SEDAN.replacen(from, to, 1)).unwrap_err();
            assert!(!error.to_string().is_empty());
        }
        for (from, to) in [
            ("bite = [0.70, 0.30]", "bite = [0.30, 0.70]"),
            ("max_torque = 520.0", "max_torque = nan"),
            (
                "[transmission.gearbox.manual]",
                "[transmission.gearbox.cvt]",
            ),
        ] {
            assert!(SEDAN_MT.contains(from), "{from}");
            assert!(VehicleSpec::from_toml(&SEDAN_MT.replacen(from, to, 1)).is_err());
        }
    }
}
