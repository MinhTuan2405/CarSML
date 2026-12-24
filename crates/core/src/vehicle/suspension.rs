//! Hệ treo của một bánh: lò xo, giảm chấn nén và hồi, cao su chặn ở hai đầu hành trình.
//!
//! Độ nén `c` tính từ vị trí xe đứng yên trên đường bằng: dương là bánh đi lên vào hốc, âm là bánh thòng xuống.

use super::spec::AxleSuspension;

/// Đoạn cuối hành trình hồi, m: cao su kéo lực lò xo về 0 dần, để bánh rời đất không bị giật.
const TOP_OUT: f64 = 0.03;

/// Lực lò xo và cao su chặn, N, khi bánh này gánh `rest` lúc xe đứng yên. Bằng 0 khi bánh thòng hết cỡ.
pub fn spring_force(s: &AxleSuspension, rest: f64, c: f64) -> f64 {
    if c <= -s.droop_travel {
        return 0.0;
    }
    let mut force = rest + s.spring_rate * c;
    let past_bump = c - s.bump_travel;
    if past_bump > 0.0 {
        force += s.bump_stop_rate * past_bump;
    }
    let left = c + s.droop_travel;
    if left < TOP_OUT {
        // Nối liền giá trị tại đầu đoạn cao su với 0 ở cuối hành trình.
        let start = rest + s.spring_rate * (TOP_OUT - s.droop_travel);
        force = force.min(start.max(0.0) * left / TOP_OUT);
    }
    force.max(0.0)
}

/// Lực giảm chấn, N, theo tốc độ nén (m/s, dương là đang nén).
pub fn damper_force(s: &AxleSuspension, speed: f64) -> f64 {
    speed
        * if speed > 0.0 {
            s.bump_damping
        } else {
            s.rebound_damping
        }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn axle() -> AxleSuspension {
        AxleSuspension {
            spring_rate: 32000.0,
            bump_damping: 1900.0,
            rebound_damping: 3600.0,
            anti_roll_rate: 10000.0,
            bump_travel: 0.075,
            droop_travel: 0.09,
            bump_stop_rate: 300000.0,
            roll_center: 0.06,
        }
    }

    #[test]
    fn holds_the_car_at_rest_height() {
        assert_eq!(spring_force(&axle(), 5000.0, 0.0), 5000.0);
    }

    #[test]
    fn force_rises_without_jumps_over_the_whole_travel() {
        let force = |mm: i32| spring_force(&axle(), 5000.0, f64::from(mm) / 1000.0);
        assert_eq!(force(-90), 0.0);
        for mm in -100..200 {
            let step = force(mm + 1) - force(mm);
            assert!((0.0..400.0).contains(&step), "{mm} mm: {step}");
        }
        // Cao su chặn phải gánh nổi cú rơi trước khi gầm chạm đất.
        assert!(force(150) > 5.0 * 5000.0);
    }

    #[test]
    fn damper_resists_both_ways_and_rebounds_firmer() {
        let (down, up) = (damper_force(&axle(), 0.5), damper_force(&axle(), -0.5));
        assert!(down > 0.0 && up < 0.0 && -up > down);
    }
}
