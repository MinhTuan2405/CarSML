//! Mặt cắt ngang của một bên đường tại từng lý trình, kể cả chỗ vuốt khi số làn hay bề rộng đổi ở nút.

use super::data::{self, Border};

pub const MAX_LANES: usize = 8;
/// Nhựa kéo dài thêm sau mặt hộ lan chừng này.
pub const RAIL_BACK: f64 = 0.4;
/// Bên phải và bên trái theo chiều từ `from` tới `to`.
pub const RIGHT: usize = 0;
pub const LEFT: usize = 1;

/// Bề rộng các phần của một bên, tính từ tim đường ra.
#[derive(Clone, Debug, PartialEq)]
pub struct SideSpec {
    pub median: f64,
    pub inner: f64,
    pub widths: Vec<f64>,
    pub shoulder: f64,
    pub strip: f64,
    pub border: Border,
    pub sidewalk: f64,
}

impl SideSpec {
    pub fn new(side: &data::Side, median: f64) -> Self {
        Self {
            median,
            inner: side.inner,
            widths: vec![side.lane_width; side.lanes],
            shoulder: side.shoulder,
            strip: side.strip,
            border: side.border,
            sidewalk: if matches!(side.border, Border::Kerb | Border::Town) {
                side.sidewalk
            } else {
                0.0
            },
        }
    }
}

#[derive(Clone, Debug)]
pub struct Blend {
    pub length: f64,
    /// Mặt cắt của đoạn kề, ở đúng nút.
    pub other: SideSpec,
}

#[derive(Clone, Debug)]
pub struct SideShape {
    pub own: SideSpec,
    /// Vuốt ở đầu đoạn và ở cuối đoạn.
    pub blends: [Option<Blend>; 2],
    /// Làn (đếm từ 1) trở ra là làn tăng tốc hoặc giảm tốc của đường dẫn.
    pub auxiliary: Option<usize>,
}

/// Các vị trí ngang (m, luôn dương) của một bên tại một lý trình.
#[derive(Clone, Copy, Debug)]
pub struct SideAt {
    pub median: f64,
    pub lanes: usize,
    bounds: [f64; MAX_LANES + 1],
    /// Mặt bó vỉa hoặc hộ lan.
    pub border: f64,
    /// Mép nhựa.
    pub edge: f64,
    /// Mép ngoài cùng, gồm cả vỉa hè.
    pub walk: f64,
}

impl SideAt {
    /// Vạch trong cùng.
    pub fn inner_line(&self) -> f64 {
        self.bounds[0]
    }

    pub fn outer_line(&self) -> f64 {
        self.bounds[self.lanes]
    }

    /// Ranh giới sau `i` làn tính từ trong ra.
    pub fn bound(&self, i: usize) -> f64 {
        self.bounds[i.min(self.lanes)]
    }

    /// Tim làn thứ `lane` (từ 1).
    pub fn center(&self, lane: usize) -> f64 {
        (self.bound(lane - 1) + self.bound(lane)) / 2.0
    }

    pub fn width(&self, lane: usize) -> f64 {
        self.bound(lane) - self.bound(lane - 1)
    }

    /// Làn chứa vị trí ngang `x`.
    pub fn lane_at(&self, x: f64) -> Option<usize> {
        (1..=self.lanes).find(|&i| x >= self.bound(i - 1) && x < self.bound(i))
    }
}

impl SideShape {
    pub fn new(own: SideSpec) -> Self {
        Self {
            own,
            blends: [None, None],
            auxiliary: None,
        }
    }

    pub fn lanes(&self) -> usize {
        self.own.widths.len()
    }

    /// `before`, `after`: khoảng cách tới đầu và tới cuối đoạn.
    pub fn at(&self, before: f64, after: f64) -> SideAt {
        let own = &self.own;
        let mut v = [own.median, own.inner, own.shoulder, own.strip, own.sidewalk];
        let mut widths = [0.0; MAX_LANES];
        widths[..own.widths.len()].copy_from_slice(&own.widths);
        for (blend, d) in self.blends.iter().zip([before, after]) {
            let Some(b) = blend else { continue };
            if d >= b.length {
                continue;
            }
            let t = smooth(d / b.length);
            let o = &b.other;
            let others = [o.median, o.inner, o.shoulder, o.strip, o.sidewalk];
            for (x, o) in v.iter_mut().zip(others) {
                *x = o + (*x - o) * t;
            }
            for (i, w) in widths[..own.widths.len()].iter_mut().enumerate() {
                let o = o.widths.get(i).copied().unwrap_or(0.0);
                *w = o + (*w - o) * t;
            }
        }
        let [median, inner, shoulder, strip, sidewalk] = v;
        let mut bounds = [median + inner; MAX_LANES + 1];
        for i in 0..own.widths.len() {
            bounds[i + 1] = bounds[i] + widths[i];
        }
        let border = bounds[own.widths.len()] + shoulder + strip;
        let edge = border
            + if own.border == Border::Guardrail {
                RAIL_BACK
            } else {
                0.0
            };
        SideAt {
            median,
            lanes: own.widths.len(),
            bounds,
            border,
            edge,
            walk: edge + sidewalk,
        }
    }
}

pub fn smooth(t: f64) -> f64 {
    let t = t.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}
