//! Thông số loại xe và kiểu tài xế, đọc từ `data/traffic/vehicles.toml`.

use crate::road::data::Class;
use serde::Deserialize;

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Spec {
    pub vehicles: Vec<VehicleKind>,
    pub drivers: Vec<DriverKind>,
}

/// Một loại xe. Ý nghĩa từng số ghi ở đầu file dữ liệu.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct VehicleKind {
    pub model: String,
    pub length: f64,
    pub width: f64,
    pub height: f64,
    pub wheelbase: f64,
    pub wheel_radius: f64,
    pub top_kmh: f64,
    pub accel: f64,
    pub brake: f64,
    pub hard_brake: f64,
    pub headway: f64,
    pub share: f64,
    pub roads: Vec<Class>,
    /// Chỉ xe máy mới có: cách đi chung làn.
    pub bike: Option<BikeKind>,
}

/// Cách một loại xe máy len và nép. Ý nghĩa từng số ghi ở đầu file dữ liệu.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BikeKind {
    pub side_gap: f64,
    pub bike_gap: f64,
    pub filter_kmh: f64,
    pub squeeze_kmh: f64,
    pub side_accel: f64,
    pub stand: f64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DriverKind {
    pub name: String,
    pub share: f64,
    pub speed: f64,
    pub accel: f64,
    pub headway: f64,
    pub gap: f64,
    pub margin: f64,
    pub patience: f64,
    pub politeness: f64,
    pub change_seconds: f64,
}

impl Spec {
    pub fn from_toml(text: &str) -> Result<Self, String> {
        let spec: Self = toml::from_str(text).map_err(|e| e.to_string())?;
        spec.check()?;
        Ok(spec)
    }

    pub fn find(&self, model: &str) -> Option<usize> {
        self.vehicles.iter().position(|v| v.model == model)
    }

    /// Xe dài nhất và rộng nhất: nút giao chừa chỗ theo nó.
    pub(super) fn largest(&self) -> (f64, f64, f64) {
        let cars = self.vehicles.iter().filter(|v| v.bike.is_none());
        cars.fold((0.0, 0.0, 0.0), |m, v| {
            (
                f64::max(m.0, v.length),
                f64::max(m.1, v.width),
                f64::max(m.2, v.wheelbase),
            )
        })
    }

    fn check(&self) -> Result<(), String> {
        if self.vehicles.is_empty() || self.drivers.is_empty() {
            return Err("cần ít nhất một loại xe và một kiểu tài xế".into());
        }
        for v in &self.vehicles {
            let sizes = [v.length, v.width, v.height, v.wheelbase, v.wheel_radius];
            let motion = [v.top_kmh, v.accel, v.brake, v.hard_brake, v.headway];
            if sizes.iter().chain(&motion).any(|n| *n <= 0.0) || v.share < 0.0 {
                return Err(format!("xe \"{}\" có số không dương", v.model));
            }
            if v.wheelbase >= v.length || v.brake >= v.hard_brake || v.roads.is_empty() {
                return Err(format!("xe \"{}\" có số không hợp nhau", v.model));
            }
            if let Some(b) = &v.bike {
                let all = [
                    b.side_gap,
                    b.bike_gap,
                    b.filter_kmh,
                    b.squeeze_kmh,
                    b.side_accel,
                    b.stand,
                ];
                if all.iter().any(|n| *n <= 0.0) {
                    return Err(format!("xe máy \"{}\" có số không dương", v.model));
                }
                if v.width > 1.0 || v.roads.contains(&Class::Expressway) {
                    return Err(format!(
                        "xe máy \"{}\": rộng quá 1 m, hoặc được phép lên cao tốc",
                        v.model
                    ));
                }
            }
        }
        for d in &self.drivers {
            let all = [
                d.accel,
                d.headway,
                d.gap,
                d.margin,
                d.patience,
                d.change_seconds,
            ];
            if all.iter().any(|n| *n <= 0.0) || d.share < 0.0 || d.politeness < 0.0 {
                return Err(format!("tài xế \"{}\" có số không dương", d.name));
            }
            if d.speed <= 0.0 || d.speed > 1.0 {
                return Err(format!(
                    "tài xế \"{}\": speed phải trong (0, 1], vì xe máy lái không vượt tốc độ",
                    d.name
                ));
            }
        }
        let total = |shares: &mut dyn Iterator<Item = f64>| shares.sum::<f64>() > 0.0;
        let cars = self.vehicles.iter().filter(|v| v.bike.is_none());
        if !total(&mut cars.map(|v| v.share)) || !total(&mut self.drivers.iter().map(|d| d.share)) {
            return Err("tổng share phải lớn hơn 0".into());
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const TEXT: &str = include_str!("../../../../data/traffic/vehicles.toml");

    #[test]
    fn shipped_file_is_valid() {
        let spec = Spec::from_toml(TEXT).unwrap();
        assert_eq!(spec.vehicles.len(), 9);
        let bikes = spec.vehicles.iter().filter(|v| v.bike.is_some());
        assert_eq!(bikes.count(), 2);
        assert!(spec.find("citybus").is_some() && spec.find("tank").is_none());
        assert_eq!(spec.largest().0, 9.96);
    }

    #[test]
    fn nonsense_is_refused() {
        for (from, to) in [
            ("speed = 1.0 ", "speed = 1.2 "),
            ("length = 9.96", "length = -9.96"),
            ("wheelbase = 6.04", "wheelbase = 60.4"),
            ("top_kmh = 80 ", "topkmh = 80 "),
            ("width = 0.75", "width = 1.75"),
            (
                "roads = [\"street\"] # xe số",
                "roads = [\"street\", \"expressway\"]",
            ),
        ] {
            assert_eq!(TEXT.matches(from).count(), 1, "{from}");
            assert!(Spec::from_toml(&TEXT.replace(from, to)).is_err(), "{to}");
        }
    }
}
