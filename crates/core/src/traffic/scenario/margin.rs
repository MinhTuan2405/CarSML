//! Người chơi còn bao nhiêu giây trước khi phải phanh: tình huống chỉ được bắt đầu khi số ấy đủ lớn, nên không bao giờ có tình huống không thể tránh.

use crate::vehicle::VehicleSpec;

/// Chỉ tính người chơi phanh được chừng này phần mức hết sức của xe `[ước]`: người lái thường đạp chưa hết, và mặt đường có chỗ kém hơn.
const PART: f64 = 0.8;
/// Dừng cách vật cản ít nhất chừng này, m `[ước]`.
pub const SPARE: f64 = 2.0;
const STEP: f64 = 0.05;
/// Dư hơn mức này thì không cần tính chính xác nữa, giây.
const PLENTY: f64 = 6.0;
const GRAVITY: f64 = 9.81;

/// Mức phanh dùng để tính, m/s², từ hệ số bám trong file thông số của xe người chơi.
pub fn usable_brake(spec: &VehicleSpec) -> f64 {
    PART * spec.tire.grip * GRAVITY
}

/// Vật mà người chơi phải tránh: đang chạy `v` m/s ở phía trước `gap` mét, sau `delay` giây thì phanh `rate` tới tốc độ `to`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Threat {
    pub gap: f64,
    pub v: f64,
    pub delay: f64,
    pub rate: f64,
    pub to: f64,
}

impl Threat {
    pub fn standing(gap: f64) -> Self {
        Self {
            gap,
            v: 0.0,
            delay: 0.0,
            rate: 0.0,
            to: 0.0,
        }
    }

    /// Người chơi đang chạy `v`, còn tăng tốc `pull` m/s², cứ thế thêm `wait` giây rồi phanh `brake` thì có dừng, hay chậm lại, kịp không.
    fn leaves_room(&self, (v, pull): (f64, f64), brake: f64, wait: f64) -> bool {
        let (mut gap, mut mine, mut its, mut time) = (self.gap - SPARE, v, self.v, 0.0);
        // Dừng xem khi người chơi đã chậm hơn mức cuối cùng của vật ấy.
        while gap > 0.0
            && (time < wait && pull > 0.0
                || mine > 0.0 && (time < self.delay || mine > its || its > self.to + 1e-6))
        {
            time += STEP;
            mine = if time > wait {
                (mine - brake * STEP).max(0.0)
            } else {
                mine + pull * STEP
            };
            if time > self.delay && its > self.to {
                its = (its - self.rate * STEP).max(self.to);
            }
            gap += (its - mine) * STEP;
            if time > 60.0 {
                break;
            }
        }
        gap > 0.0
    }

    /// Người chơi đang chạy `v` m/s và còn tăng tốc `pull` m/s² được chậm trễ nhiều nhất bao nhiêu giây trước khi phanh `brake`. Âm là phanh ngay cũng
    /// không kịp. Phải tính cả `pull`: người đang đề-pa ở 30 km/h thì 2 giây sau đã 60 km/h.
    pub fn leeway(&self, (v, pull): (f64, f64), brake: f64) -> f64 {
        let v = (v, pull);
        if !self.leaves_room(v, brake, 0.0) {
            return -1.0;
        }
        let (mut enough, mut late) = (0.0, PLENTY);
        if self.leaves_room(v, brake, late) {
            return PLENTY;
        }
        while late - enough > STEP {
            let middle = (enough + late) / 2.0;
            if self.leaves_room(v, brake, middle) {
                enough = middle;
            } else {
                late = middle;
            }
        }
        enough
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn leeway_to_a_standing_thing_matches_the_formula() {
        let (v, brake) = (50.0 / 3.6, 9.0);
        for gap in [15.0, 30.0, 45.0] {
            let expected = (gap - SPARE - v * v / (2.0 * brake)) / v;
            let got = Threat::standing(gap).leeway((v, 0.0), brake);
            let expected = expected.max(-1.0);
            assert!(
                (got - expected).abs() < 0.12 || (got < 0.0 && expected < 0.0),
                "{gap}: {got} và {expected}"
            );
        }
        assert!(Threat::standing(10.0).leeway((v, 0.0), brake) < 0.0);
    }

    #[test]
    fn a_car_that_only_slows_down_leaves_more_time_than_one_that_stops() {
        let lead = |to: f64| Threat {
            gap: 12.0,
            v: 16.0,
            delay: 0.0,
            rate: 3.0,
            to,
        };
        let (slows, stops) = (
            lead(10.0).leeway((16.0, 0.0), 9.0),
            lead(0.0).leeway((16.0, 0.0), 9.0),
        );
        assert!(slows >= stops, "{slows} {stops}");
        assert_eq!(lead(16.0).leeway((15.0, 0.0), 9.0), PLENTY);
    }
}
