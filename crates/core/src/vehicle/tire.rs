//! Lực lốp trượt kết hợp dọc và ngang, bị chặn bởi giới hạn bám.

use super::spec::Tire;

/// Dưới tốc độ này (m/s) độ trượt tính theo vận tốc thay vì theo tỉ lệ, để không chia cho 0 khi xe đứng yên.
const LOW_SPEED: f64 = 1.0;
/// Độ cong của đường lực theo độ trượt: 1.4 cho lực khi trượt hẳn còn khoảng 80% đỉnh. Ước lượng cho nhựa khô.
const SHAPE: f64 = 1.4;

/// Lực viết dưới dạng hệ số nhân với vận tốc trượt, để bước bánh xe giải ẩn được và không dao động.
#[derive(Clone, Copy, Debug, Default)]
pub struct SlipStiffness {
    /// N trên mỗi m/s trượt dọc: `Fx = long * (tốc độ mặt lốp - v_dọc)`.
    pub long: f64,
    /// N trên mỗi m/s trượt ngang: `Fy = -lat * v_ngang`.
    pub lat: f64,
}

/// Hệ số bám cực đại khi chỉ trượt dọc (phanh, kéo) và khi chỉ trượt ngang (cua). Lốp thật bám dọc tốt hơn ngang.
#[derive(Clone, Copy, Debug, Default)]
pub struct Grip {
    pub long: f64,
    pub lat: f64,
}

/// `peak` là hệ số bám cực đại (xem `grip`), `v_long`, `v_lat` là vận tốc điểm chạm theo hướng bánh, `v_rim` là tốc độ
/// mặt lốp, `load` là tải (N). Lực gộp dọc và ngang không ra ngoài elip ma sát có hai bán trục `peak.long * load`, `peak.lat * load`.
pub fn slip_stiffness(
    tire: &Tire,
    cornering: f64,
    peak: Grip,
    load: f64,
    v_long: f64,
    v_lat: f64,
    v_rim: f64,
) -> SlipStiffness {
    if load <= 0.0 {
        return SlipStiffness::default();
    }
    let v_ref = v_long.hypot(LOW_SPEED);
    let x = tire.longitudinal_stiffness * (v_rim - v_long) / v_ref;
    let y = cornering * v_lat / v_ref;
    let demand = (x / peak.long).hypot(y / peak.lat);
    // f(d)/d với f = sin(C·atan(d/C)): dốc 1 tại gốc, đỉnh 1, rồi giảm khi trượt nhiều.
    let ratio = if demand < 1e-6 {
        1.0
    } else {
        (SHAPE * (demand / SHAPE).atan()).sin() / demand
    };
    let k = load * ratio / v_ref;
    SlipStiffness {
        long: tire.longitudinal_stiffness * k,
        lat: cornering * k,
    }
}

/// Hệ số bám cực đại ở mức tải này, trên mặt đường có độ bám `surface` so với nhựa khô.
pub fn grip(tire: &Tire, nominal_load: f64, load: f64, surface: f64) -> Grip {
    let scale =
        surface * (1.0 - tire.load_sensitivity * (load / nominal_load - 1.0)).clamp(0.5, 1.5);
    Grip {
        long: scale * tire.grip,
        lat: scale * tire.lateral_grip,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tire() -> Tire {
        Tire {
            radius: 0.33,
            wheel_inertia: 1.3,
            grip: 1.1,
            lateral_grip: 1.0,
            load_sensitivity: 0.1,
            longitudinal_stiffness: 22.0,
            cornering_stiffness_front: 14.0,
            cornering_stiffness_rear: 14.0,
            rolling_resistance: 0.01,
            rolling_resistance_speed: 0.0,
        }
    }

    fn force(v_long: f64, v_lat: f64, v_rim: f64) -> (f64, f64) {
        let peak = grip(&tire(), 4500.0, 4500.0, 1.0);
        let k = slip_stiffness(&tire(), 14.0, peak, 4500.0, v_long, v_lat, v_rim);
        (k.long * (v_rim - v_long), -k.lat * v_lat)
    }

    #[test]
    fn linear_at_small_slip() {
        let (fx, _) = force(20.0, 0.0, 20.02);
        assert!((fx / (22.0 * 4500.0 * 0.001) - 1.0).abs() < 0.01, "{fx}");
        let (_, fy) = force(20.0, 0.02, 20.0);
        assert!((fy / (-14.0 * 4500.0 * 0.001) - 1.0).abs() < 0.01, "{fy}");
    }

    #[test]
    fn combined_force_never_exceeds_grip() {
        for v_long in [-30.0, -1.0, 0.0, 0.5, 5.0, 40.0] {
            for v_lat in [-20.0, -1.0, 0.0, 0.3, 8.0] {
                for v_rim in [-30.0, 0.0, 2.0, 60.0] {
                    let (fx, fy) = force(v_long, v_lat, v_rim);
                    assert!((fx / 1.1).hypot(fy) <= 4500.0 + 1e-6);
                }
            }
        }
    }

    #[test]
    fn grips_harder_along_than_across() {
        let best =
            |f: &dyn Fn(f64) -> f64| (1..200).map(|i| f(f64::from(i) * 0.05)).fold(0.0, f64::max);
        let along = best(&|slip| force(20.0, 0.0, 20.0 + slip).0);
        let across = best(&|slip| -force(20.0, slip, 20.0).1);
        assert!((along / 4950.0 - 1.0).abs() < 0.001, "{along}");
        assert!((across / 4500.0 - 1.0).abs() < 0.001, "{across}");
    }

    #[test]
    fn braking_uses_up_cornering_grip() {
        let (_, free) = force(20.0, 1.5, 20.0);
        let (_, locked) = force(20.0, 1.5, 0.0);
        assert!(locked.abs() < 0.2 * free.abs(), "{locked} {free}");
        // Khóa bánh thì lực còn khoảng 80% đỉnh.
        assert!((0.75..0.9).contains(&(force(20.0, 0.0, 0.0).0.abs() / 4950.0)));
    }
}
