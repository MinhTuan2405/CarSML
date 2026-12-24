//! Thân xe là vật rắn 6 bậc tự do: hướng quay (quaternion), vận tốc, vận tốc góc và tích phân.

use super::world::Vec3;
use serde::{Deserialize, Serialize};

/// Hướng quay của thân xe. Quaternion đơn vị (w, x, y, z).
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Rotation {
    w: f64,
    v: Vec3,
}

impl Default for Rotation {
    fn default() -> Self {
        Self {
            w: 1.0,
            v: Vec3::ZERO,
        }
    }
}

impl Rotation {
    /// Quay quanh trục Y, dương là sang trái.
    pub fn from_yaw(yaw: f64) -> Self {
        Self::from_vector(Vec3::new(0.0, yaw, 0.0))
    }

    /// Quay quanh hướng của `angle`, độ lớn là góc, rad.
    pub fn from_vector(angle: Vec3) -> Self {
        let half = 0.5 * angle.length();
        // sin(h)/h khai triển quanh 0 để không chia cho 0.
        let k = if half < 1e-6 {
            0.5
        } else {
            0.5 * half.sin() / half
        };
        Self {
            w: half.cos(),
            v: angle * k,
        }
    }

    /// Quay thêm `self` sau `first`.
    pub fn after(self, first: Self) -> Self {
        let v = first.v * self.w + self.v * first.w + self.v.cross(first.v);
        Self {
            w: self.w * first.w - self.v.dot(first.v),
            v,
        }
        .normalized()
    }

    pub fn apply(self, p: Vec3) -> Vec3 {
        let t = self.v.cross(p) * 2.0;
        p + t * self.w + self.v.cross(t)
    }

    /// Ba trục của thân xe trong thế giới: phải, lên, sau.
    pub fn axes(self) -> [Vec3; 3] {
        [
            self.apply(Vec3::new(1.0, 0.0, 0.0)),
            self.apply(Vec3::new(0.0, 1.0, 0.0)),
            self.apply(Vec3::new(0.0, 0.0, 1.0)),
        ]
    }

    /// Nội suy theo đường ngắn nhất. Hai hướng liền nhau chỉ lệch rất ít nên nội suy thẳng rồi chuẩn hóa là đủ.
    pub fn lerp(self, to: Self, t: f64) -> Self {
        let sign = if self.w * to.w + self.v.dot(to.v) < 0.0 {
            -1.0
        } else {
            1.0
        };
        Self {
            w: self.w + (sign * to.w - self.w) * t,
            v: self.v + (to.v * sign - self.v) * t,
        }
        .normalized()
    }

    fn normalized(self) -> Self {
        let k = 1.0 / (self.w * self.w + self.v.dot(self.v)).sqrt();
        Self {
            w: self.w * k,
            v: self.v * k,
        }
    }
}

/// Khối lượng và mô-men quán tính quanh ba trục của thân xe (phải, lên, sau).
#[derive(Clone, Copy, Debug)]
pub struct Inertia {
    pub mass: f64,
    pub about: Vec3,
}

/// Chuyển động của trọng tâm.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct RigidBody {
    /// Trọng tâm.
    pub center: Vec3,
    pub rotation: Rotation,
    pub velocity: Vec3,
    /// rad/s, trong hệ trục thế giới.
    pub spin: Vec3,
}

impl RigidBody {
    /// Vận tốc của điểm thuộc thân xe, cách trọng tâm một đoạn `arm`.
    pub fn point_velocity(&self, arm: Vec3) -> Vec3 {
        self.velocity + self.spin.cross(arm)
    }

    /// Gia tốc góc do mô-men `torque`, gồm cả phần con quay.
    pub fn angular_acceleration(&self, inertia: &Inertia, torque: Vec3) -> Vec3 {
        let axes = self.rotation.axes();
        let w = Vec3::new(
            self.spin.dot(axes[0]),
            self.spin.dot(axes[1]),
            self.spin.dot(axes[2]),
        );
        let i = inertia.about;
        let momentum = Vec3::new(i.x * w.x, i.y * w.y, i.z * w.z);
        let gyro = w.cross(momentum);
        axes[0] * ((torque.dot(axes[0]) - gyro.x) / i.x)
            + axes[1] * ((torque.dot(axes[1]) - gyro.y) / i.y)
            + axes[2] * ((torque.dot(axes[2]) - gyro.z) / i.z)
    }

    /// Vận tốc góc thêm vào khi có xung lực `impulse` đặt cách trọng tâm `arm`.
    pub fn spin_from_impulse(&self, inertia: &Inertia, arm: Vec3, impulse: Vec3) -> Vec3 {
        let turn = arm.cross(impulse);
        let i = inertia.about;
        let axes = self.rotation.axes();
        axes[0] * (turn.dot(axes[0]) / i.x)
            + axes[1] * (turn.dot(axes[1]) / i.y)
            + axes[2] * (turn.dot(axes[2]) / i.z)
    }

    /// Đi tới bằng vận tốc hiện tại. Vận tốc phải được cập nhật trước, để lò xo không tự thêm năng lượng.
    pub fn drift(&mut self, dt: f64) {
        self.center = self.center + self.velocity * dt;
        self.rotation = Rotation::from_vector(self.spin * dt).after(self.rotation);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f64::consts::FRAC_PI_2;

    fn near(a: Vec3, b: Vec3) -> bool {
        (a - b).length() < 1e-9
    }

    #[test]
    fn yaw_turns_left() {
        let r = Rotation::from_yaw(FRAC_PI_2);
        // Đầu xe từ -Z sang -X.
        assert!(near(
            r.apply(Vec3::new(0.0, 0.0, -1.0)),
            Vec3::new(-1.0, 0.0, 0.0)
        ));
        let twice = r.after(r);
        assert!(near(
            twice.apply(Vec3::new(1.0, 0.0, 0.0)),
            Vec3::new(-1.0, 0.0, 0.0)
        ));
    }

    #[test]
    fn lerp_meets_both_ends() {
        let (a, b) = (Rotation::from_yaw(3.1), Rotation::from_yaw(3.2));
        let p = Vec3::new(0.3, 0.4, -1.0);
        assert!(near(a.lerp(b, 0.0).apply(p), a.apply(p)));
        assert!(near(a.lerp(b, 1.0).apply(p), b.apply(p)));
    }

    #[test]
    fn free_spin_keeps_energy() {
        // Quay lệch trục trong không trung: động năng quay phải gần như không đổi.
        let inertia = Inertia {
            mass: 1850.0,
            about: Vec3::new(3000.0, 3250.0, 680.0),
        };
        let mut body = RigidBody {
            center: Vec3::ZERO,
            rotation: Rotation::default(),
            velocity: Vec3::ZERO,
            spin: Vec3::new(0.6, 0.4, 1.2),
        };
        let energy = |b: &RigidBody| {
            let a = b.rotation.axes();
            0.5 * (3000.0 * b.spin.dot(a[0]).powi(2)
                + 3250.0 * b.spin.dot(a[1]).powi(2)
                + 680.0 * b.spin.dot(a[2]).powi(2))
        };
        let start = energy(&body);
        let dt = 1.0 / 480.0;
        for _ in 0..4800 {
            body.spin = body.spin + body.angular_acceleration(&inertia, Vec3::ZERO) * dt;
            body.drift(dt);
        }
        assert!(
            (energy(&body) / start - 1.0).abs() < 0.03,
            "{}",
            energy(&body) / start
        );
    }
}
