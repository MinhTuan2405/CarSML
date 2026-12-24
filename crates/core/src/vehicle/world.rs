//! Những gì lõi cần hỏi thế giới bên ngoài. Trong game là Jolt, trong test là hình đơn giản.

use serde::{Deserialize, Serialize};
use std::ops::{Add, Mul, Sub};

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Vec3 {
    pub x: f64,
    pub y: f64,
    pub z: f64,
}

impl Vec3 {
    pub const ZERO: Self = Self::new(0.0, 0.0, 0.0);
    pub const UP: Self = Self::new(0.0, 1.0, 0.0);

    pub const fn new(x: f64, y: f64, z: f64) -> Self {
        Self { x, y, z }
    }

    pub fn dot(self, o: Self) -> f64 {
        self.x * o.x + self.y * o.y + self.z * o.z
    }

    pub fn cross(self, o: Self) -> Self {
        Self::new(
            self.y * o.z - self.z * o.y,
            self.z * o.x - self.x * o.z,
            self.x * o.y - self.y * o.x,
        )
    }

    pub fn length(self) -> f64 {
        self.dot(self).sqrt()
    }

    pub fn normalized(self) -> Self {
        self * (1.0 / self.length())
    }
}

impl Add for Vec3 {
    type Output = Self;
    fn add(self, o: Self) -> Self {
        Self::new(self.x + o.x, self.y + o.y, self.z + o.z)
    }
}

impl Sub for Vec3 {
    type Output = Self;
    fn sub(self, o: Self) -> Self {
        Self::new(self.x - o.x, self.y - o.y, self.z - o.z)
    }
}

impl Mul<f64> for Vec3 {
    type Output = Self;
    fn mul(self, k: f64) -> Self {
        Self::new(self.x * k, self.y * k, self.z * k)
    }
}

/// Hộp va chạm của thân xe, nhún và nghiêng theo thân. Lúc xe đứng yên, đáy hộp cao hơn mặt đường bằng khoảng sáng gầm.
#[derive(Clone, Copy, Debug)]
pub struct BodyBox {
    pub center: Vec3,
    /// Ba trục đơn vị: phải, lên, sau. Trùng với ba cột của `Basis` trong Godot.
    pub axes: [Vec3; 3],
    pub half_extents: Vec3,
}

#[derive(Clone, Copy, Debug)]
pub struct Contact {
    pub point: Vec3,
    /// Hướng đẩy xe ra khỏi vật cản, dài 1.
    pub normal: Vec3,
    /// Độ lún của hộp vào vật cản, m.
    pub depth: f64,
}

/// Mặt đường tại một điểm.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ground {
    pub height: f64,
    /// Hướng lên vuông góc mặt đường, dài 1.
    pub normal: Vec3,
    /// Độ bám so với nhựa khô: 1 là khô, nhựa ướt khoảng 0.7.
    pub grip: f64,
}

impl Ground {
    /// Mặt đường nhựa khô, nằm ngang.
    pub const fn flat(height: f64) -> Self {
        Self {
            height,
            normal: Vec3::UP,
            grip: 1.0,
        }
    }
}

pub trait World {
    /// Mặt đường tại (x, z), chỉ tìm trong khoảng độ cao `bottom..=top`.
    fn ground(&self, x: f64, z: f64, top: f64, bottom: f64) -> Option<Ground>;

    /// Thêm vào `out` các điểm thân xe đang lún vào vật cản hoặc mặt đường.
    fn contacts(&self, body: &BodyBox, out: &mut Vec<Contact>);
}
