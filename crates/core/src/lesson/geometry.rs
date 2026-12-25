//! Thân xe nhìn từ trên xuống, và chạm với ô, vạch, cọc, xe khác.

use crate::road::yard::axes;
use crate::vehicle::{Vec3, VehicleSpec};

/// Kích thước thân xe, m.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Body {
    pub length: f64,
    pub width: f64,
}

/// Phần thân xe ở gần chỗ có chuyện nhất.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Part {
    FrontLeft,
    FrontRight,
    RearRight,
    RearLeft,
    Front,
    Right,
    Rear,
    Left,
}

impl Part {
    pub const CORNERS: [Self; 4] = [
        Self::FrontLeft,
        Self::FrontRight,
        Self::RearRight,
        Self::RearLeft,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::FrontLeft => "front_left",
            Self::FrontRight => "front_right",
            Self::RearRight => "rear_right",
            Self::RearLeft => "rear_left",
            Self::Front => "front",
            Self::Right => "right",
            Self::Rear => "rear",
            Self::Left => "left",
        }
    }
}

impl Body {
    pub fn of(spec: &VehicleSpec) -> Self {
        Self {
            length: spec.body.length,
            width: spec.body.width,
        }
    }
}

/// Hình chữ nhật trên mặt bằng.
#[derive(Clone, Copy, Debug)]
pub(super) struct Rect {
    pub center: Vec3,
    ahead: Vec3,
    right: Vec3,
    /// Nửa rộng, nửa dài.
    pub half: [f64; 2],
}

impl Rect {
    pub fn new(center: Vec3, heading: f64, half: [f64; 2]) -> Self {
        let (ahead, right) = axes(heading);
        Self {
            center,
            ahead,
            right,
            half,
        }
    }

    /// Dải mỏng quanh đoạn thẳng `a`-`b`.
    pub fn along(a: Vec3, b: Vec3, width: f64) -> Self {
        let d = b - a;
        let heading = d.x.atan2(-d.z);
        let length = d.x.hypot(d.z);
        Self::new((a + b) * 0.5, heading, [width / 2.0, length / 2.0])
    }

    /// (sang phải, tới trước) so với tâm.
    pub fn local(&self, p: Vec3) -> [f64; 2] {
        let d = p - self.center;
        [flat_dot(d, self.right), flat_dot(d, self.ahead)]
    }

    /// Trước trái, trước phải, sau phải, sau trái: cùng thứ tự với `Part::CORNERS`.
    pub fn corners(&self) -> [Vec3; 4] {
        let [w, l] = self.half;
        [(-w, l), (w, l), (w, -l), (-w, -l)]
            .map(|(r, a)| self.center + self.right * r + self.ahead * a)
    }

    /// Điểm ngoài hình cách mép bao nhiêu; âm là ở trong, sâu chừng đó.
    pub fn distance(&self, p: Vec3) -> f64 {
        let [x, y] = self.local(p);
        let (dx, dy) = (x.abs() - self.half[0], y.abs() - self.half[1]);
        if dx > 0.0 && dy > 0.0 {
            dx.hypot(dy)
        } else {
            dx.max(dy)
        }
    }

    /// Hai hình chồng nhau hoặc cách nhau dưới `margin` (đo theo bốn trục của chúng).
    pub fn meets(&self, other: &Self, margin: f64) -> bool {
        [self.ahead, self.right, other.ahead, other.right]
            .into_iter()
            .all(|axis| {
                let gap = flat_dot(other.center - self.center, axis).abs();
                gap <= self.reach(axis) + other.reach(axis) + margin
            })
    }

    fn reach(&self, axis: Vec3) -> f64 {
        self.half[0] * flat_dot(self.right, axis).abs()
            + self.half[1] * flat_dot(self.ahead, axis).abs()
    }

    /// Phần của thân xe gần điểm `p` nhất.
    pub fn part_near(&self, p: Vec3) -> Part {
        // Cách góc dưới 0,6 m thì gọi là góc.
        const CORNER: f64 = 0.6;
        let [x, y] = self.local(p);
        let (side, end) = (self.half[0] - x.abs(), self.half[1] - y.abs());
        if side < CORNER && end < CORNER {
            return match (y >= 0.0, x >= 0.0) {
                (true, false) => Part::FrontLeft,
                (true, true) => Part::FrontRight,
                (false, true) => Part::RearRight,
                (false, false) => Part::RearLeft,
            };
        }
        match (side < end, y >= 0.0, x >= 0.0) {
            (true, _, true) => Part::Right,
            (true, _, false) => Part::Left,
            (false, true, _) => Part::Front,
            (false, false, _) => Part::Rear,
        }
    }

    /// Chỗ `other` chạm vào hình này: điểm của một hình nằm sâu nhất trong hình kia.
    pub fn contact(&self, other: &Self) -> Vec3 {
        let mine = self.corners().map(|p| (other.distance(p), p));
        // Vạch dài có thể cắt ngang thân xe mà không góc nào nằm trong nhau, nên xét cả các điểm dọc theo nó.
        let steps = (other.half[1] / 0.1).ceil().max(1.0);
        let line = (0..=(2.0 * steps) as usize).map(|i| {
            let p = other.center + other.ahead * (other.half[1] * (i as f64 / steps - 1.0));
            (self.distance(p), p)
        });
        let theirs = other.corners().map(|p| (self.distance(p), p));
        mine.into_iter()
            .chain(theirs)
            .chain(line)
            .min_by(|a, b| a.0.total_cmp(&b.0))
            .map_or(self.center, |c| c.1)
    }
}

pub(super) fn flat_dot(a: Vec3, b: Vec3) -> f64 {
    a.x * b.x + a.z * b.z
}

/// Góc trong -π..π.
pub(super) fn turn(angle: f64) -> f64 {
    let (s, c) = angle.sin_cos();
    s.atan2(c)
}
