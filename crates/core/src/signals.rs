//! Đèn tín hiệu: chu kỳ của một nút giao. Màu đèn là hàm của thời gian mô phỏng và không giữ trạng thái nào khác, nên mở lại chuyến
//! với đúng số giây đã lưu thì đèn đúng pha. Dữ liệu nằm ở `junction.signals` của `data/roads/*.json`.

use crate::road::Turn;

/// Nhịp của đồng hồ đèn. Số giây được làm tròn về nhịp này để cộng dồn từ các khung hình lẻ không làm lệch chỗ đổi màu.
pub const TICKS_PER_SECOND: f64 = 60.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum Light {
    Green,
    Yellow,
    Red,
}

impl Light {
    pub fn name(self) -> &'static str {
        match self {
            Self::Green => "green",
            Self::Yellow => "yellow",
            Self::Red => "red",
        }
    }
}

/// Màu đang sáng và còn bao nhiêu giây thì đổi; vô cực khi không bao giờ đổi.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct State {
    pub light: Light,
    pub left: f64,
}

/// Một luồng xe: nhánh đi vào (số thứ tự đoạn) và hướng rẽ.
pub type Movement = (usize, Turn);

#[derive(Clone, Debug, PartialEq)]
pub struct Phase {
    pub green: f64,
    /// Các luồng được đi trong pha này.
    pub moves: Vec<Movement>,
}

/// Chu kỳ của một nút: các pha nối nhau, sau mỗi pha là vàng rồi mọi hướng cùng đỏ.
#[derive(Clone, Debug, PartialEq)]
pub struct Plan {
    /// Chu kỳ chạy sớm hơn đồng hồ chung chừng này giây, để các nút lệch pha nhau.
    pub offset: f64,
    pub yellow: f64,
    pub all_red: f64,
    pub phases: Vec<Phase>,
}

impl Plan {
    pub fn cycle(&self) -> f64 {
        let clear = self.yellow + self.all_red;
        self.phases.iter().map(|p| p.green + clear).sum()
    }

    fn has(&self, phase: usize, movement: Movement) -> bool {
        self.phases[phase % self.phases.len()]
            .moves
            .contains(&movement)
    }

    /// Ba quãng của một pha (xanh, vàng, cùng đỏ): độ dài và màu mà luồng này thấy. Pha sau vẫn cho đi thì xanh suốt.
    fn parts(&self, phase: usize, movement: Movement) -> [(f64, Light); 3] {
        let green = self.phases[phase].green;
        let [a, b, c] = match (self.has(phase, movement), self.has(phase + 1, movement)) {
            (true, true) => [Light::Green; 3],
            (true, false) => [Light::Green, Light::Yellow, Light::Red],
            _ => [Light::Red; 3],
        };
        [(green, a), (self.yellow, b), (self.all_red, c)]
    }

    /// Đèn của một luồng ở giây `time` của đồng hồ mô phỏng.
    pub fn state(&self, movement: Movement, time: f64) -> State {
        let time = (time * TICKS_PER_SECOND).round() / TICKS_PER_SECOND;
        let mut at = (time + self.offset).rem_euclid(self.cycle());
        let parts: Vec<(f64, Light)> = (0..self.phases.len())
            .flat_map(|i| self.parts(i, movement))
            .collect();
        let mut now = 0;
        // Sai số làm tròn ở đúng chỗ đổi màu không được giữ lại màu cũ.
        while at >= parts[now].0 - 1e-9 {
            at -= parts[now].0;
            now = (now + 1) % parts.len();
        }
        let light = parts[now].1;
        let mut left = parts[now].0 - at;
        for i in 1..=parts.len() {
            let next = parts[(now + i) % parts.len()];
            if next.1 != light {
                return State { light, left };
            }
            left += next.0;
        }
        State {
            light,
            left: f64::INFINITY,
        }
    }

    /// Hai luồng luôn cùng màu thì dùng chung một cụm đèn.
    pub fn same_light(&self, a: Movement, b: Movement) -> bool {
        (0..self.phases.len()).all(|i| self.has(i, a) == self.has(i, b))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan() -> Plan {
        let phase = |green, moves: &[Movement]| Phase {
            green,
            moves: moves.to_vec(),
        };
        Plan {
            offset: 0.0,
            yellow: 3.0,
            all_red: 2.0,
            phases: vec![
                phase(20.0, &[(0, Turn::Straight), (0, Turn::Left)]),
                phase(15.0, &[(0, Turn::Left)]),
                phase(25.0, &[(1, Turn::Straight)]),
            ],
        }
    }

    #[test]
    fn light_and_time_left_through_the_cycle() {
        let p = plan();
        assert_eq!(p.cycle(), 75.0);
        let at = |m, t| {
            let s = p.state(m, t);
            (s.light, s.left)
        };
        let straight = (0, Turn::Straight);
        assert_eq!(at(straight, 0.0), (Light::Green, 20.0));
        assert_eq!(at(straight, 20.0), (Light::Yellow, 3.0));
        assert_eq!(at(straight, 23.0), (Light::Red, 52.0));
        assert_eq!(at(straight, 75.0), (Light::Green, 20.0));
        // Rẽ trái được đi ở hai pha liền nhau thì không nháy vàng ở giữa.
        let left = (0, Turn::Left);
        assert_eq!(at(left, 21.0), (Light::Green, 19.0));
        assert_eq!(at(left, 41.0), (Light::Yellow, 2.0));
        assert_eq!(at((1, Turn::Straight), 72.0), (Light::Yellow, 1.0));
        // Luồng không có trong pha nào thì đỏ mãi.
        assert_eq!(at((2, Turn::Left), 5.0), (Light::Red, f64::INFINITY));
    }

    #[test]
    fn offset_and_summed_frames_do_not_shift_the_change() {
        let mut p = plan();
        p.offset = 10.0;
        assert_eq!(p.state((0, Turn::Straight), 10.0).light, Light::Yellow);
        let mut t = 0.0;
        for _ in 0..600 {
            t += 1.0 / 60.0;
        }
        assert_eq!(p.state((0, Turn::Straight), t).light, Light::Yellow);
    }

    #[test]
    fn time_left_is_the_time_until_the_light_changes() {
        let p = plan();
        for tick in 0..(75 * 60) {
            let t = f64::from(tick) / 60.0;
            for m in [(0, Turn::Straight), (0, Turn::Left), (1, Turn::Straight)] {
                let s = p.state(m, t);
                assert!(s.left > 0.0);
                assert_eq!(p.state(m, t + s.left - 1.0 / 60.0).light, s.light, "{t}");
                assert_ne!(p.state(m, t + s.left).light, s.light, "{t}");
            }
        }
    }
}
