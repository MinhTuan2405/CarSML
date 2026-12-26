//! Hình chữ nhật có hướng trên mặt bằng: thân xe nhìn từ trên.

use crate::road::curve::{direction, right_of};
use crate::vehicle::Vec3;
use serde::{Deserialize, Serialize};

/// Hai xe chênh cao quá mức này (m) thì ở hai đường khác mức.
const TALL: f64 = 3.0;

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Body {
    pub at: Vec3,
    pub heading: f64,
    pub half_length: f64,
    pub half_width: f64,
}

impl Body {
    pub fn grown(self, by: f64) -> Self {
        Self {
            half_length: self.half_length + by,
            half_width: self.half_width + by,
            ..self
        }
    }

    pub fn overlaps(&self, other: &Self) -> bool {
        let gap = other.at - self.at;
        let reach = self.half_length + self.half_width + other.half_length + other.half_width;
        if gap.x.abs() > reach || gap.z.abs() > reach || gap.y.abs() > TALL {
            return false;
        }
        let axes = |b: &Self| [direction(b.heading), right_of(b.heading)];
        let (a, b) = (axes(self), axes(other));
        let extent = |axes: &[Vec3; 2], body: &Self, on: Vec3| {
            axes[0].dot(on).abs() * body.half_length + axes[1].dot(on).abs() * body.half_width
        };
        a.iter()
            .chain(&b)
            .all(|&on| gap.dot(on).abs() < extent(&a, self, on) + extent(&b, other, on))
    }

    /// Từ một điểm trên mặt bằng tới thân xe, 0 là ở trong.
    pub fn distance(&self, point: Vec3) -> f64 {
        let to = point - self.at;
        let beyond = |axis: Vec3, half: f64| (to.dot(axis).abs() - half).max(0.0);
        beyond(direction(self.heading), self.half_length)
            .hypot(beyond(right_of(self.heading), self.half_width))
    }

    /// Nửa bề dọc và nửa bề ngang mà thân xe chiếm khi nhìn theo hướng `heading`.
    pub fn extents(&self, heading: f64) -> (f64, f64) {
        let (sin, cos) = (self.heading - heading).sin_cos();
        let (sin, cos) = (sin.abs(), cos.abs());
        (
            cos * self.half_length + sin * self.half_width,
            sin * self.half_length + cos * self.half_width,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn body(x: f64, z: f64, degrees: f64) -> Body {
        Body {
            at: Vec3::new(x, 0.0, z),
            heading: degrees.to_radians(),
            half_length: 2.5,
            half_width: 1.0,
        }
    }

    #[test]
    fn boxes_touch_only_where_they_really_overlap() {
        let a = body(0.0, 0.0, 0.0);
        assert!(a.overlaps(&body(1.9, 0.0, 0.0)));
        assert!(!a.overlaps(&body(2.1, 0.0, 0.0)));
        assert!(a.overlaps(&body(0.0, 4.9, 0.0)));
        assert!(!a.overlaps(&body(0.0, 5.1, 0.0)));
        // Quay ngang thì với tới xa hơn; chéo thì góc nhọn không chạm dù tâm gần.
        assert!(a.overlaps(&body(3.4, 0.0, 90.0)));
        assert!(!a.overlaps(&body(3.6, 0.0, 90.0)));
        assert!(!a.overlaps(&body(2.5, 2.5, 45.0)));
        assert!(a.overlaps(&body(2.4, 2.4, 45.0)));
        // Khác mức.
        let mut above = body(0.0, 0.0, 0.0);
        above.at.y = 5.0;
        assert!(!a.overlaps(&above));
        assert!(a.grown(0.2).overlaps(&body(2.1, 0.0, 0.0)));
    }
}
