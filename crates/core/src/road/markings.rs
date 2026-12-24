//! Kích thước từng loại vạch. Vạch của đường cao tốc giữ như đoạn mẫu v0.1; số của đường phố là số ước, V05-01 sẽ đối
//! chiếu với quy chuẩn báo hiệu đường bộ.

use super::data::{CenterLine, Class, LaneLine};

/// Bề rộng vạch dừng.
pub const STOP_WIDTH: f64 = 0.4;
/// Bề rộng một nét của vạch người đi bộ, cũng là khoảng trống mong muốn giữa hai nét.
pub const ZEBRA: f64 = 0.4;
/// Bề dày một nét chữ V ở mũi tách, tính dọc đường.
pub const CHEVRON: f64 = 1.0;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Stripe {
    pub width: f64,
    /// Chiều dài nét, 0 là vạch liền.
    pub dash: f64,
    /// Từ đầu nét này tới đầu nét kế.
    pub period: f64,
    pub yellow: bool,
}

const fn white(width: f64, dash: f64, period: f64) -> Stripe {
    Stripe {
        width,
        dash,
        period,
        yellow: false,
    }
}

const fn yellow(width: f64, dash: f64, period: f64) -> Stripe {
    Stripe {
        width,
        dash,
        period,
        yellow: true,
    }
}

/// Vạch giữa hai chiều xe chạy: (lệch ngang, kiểu nét).
pub fn center(line: CenterLine, class: Class) -> Vec<(f64, Stripe)> {
    let solid = yellow(0.15, 0.0, 0.0);
    match line {
        CenterLine::None => Vec::new(),
        CenterLine::YellowDashed if class == Class::Street => vec![(0.0, yellow(0.15, 2.0, 6.0))],
        CenterLine::YellowDashed => vec![(0.0, yellow(0.15, 3.0, 9.0))],
        CenterLine::YellowSolid => vec![(0.0, solid)],
        CenterLine::YellowDouble => vec![(-0.15, solid), (0.15, solid)],
    }
}

/// Vạch mép phần xe chạy.
pub fn edge(line: LaneLine) -> Option<Stripe> {
    match line {
        LaneLine::None => None,
        LaneLine::Solid => Some(white(0.2, 0.0, 0.0)),
        LaneLine::Dashed => Some(white(0.2, 1.0, 3.0)),
    }
}

/// Vạch giữa hai làn cùng chiều. `auxiliary`: làn ngoài là làn tăng tốc hoặc giảm tốc.
pub fn lane(line: LaneLine, class: Class, auxiliary: bool) -> Option<Stripe> {
    match line {
        LaneLine::None => None,
        LaneLine::Dashed if auxiliary => Some(white(0.3, 3.0, 6.0)),
        LaneLine::Solid => Some(white(0.15, 0.0, 0.0)),
        LaneLine::Dashed if class == Class::Street => Some(white(0.15, 2.0, 6.0)),
        LaneLine::Dashed => Some(white(0.15, 6.0, 15.0)),
    }
}
