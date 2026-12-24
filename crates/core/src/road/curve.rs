//! Đường cong trong không gian, lưu bằng các điểm cách đều. Tim đường, đường xe chạy qua nút giao và đường gốc của tuyến đi
//! đều dùng kiểu này.
//!
//! Hướng (heading) tính bằng rad: 0 là hướng -Z, dương là quay phải (nhìn từ trên). `x` là lệch ngang, dương sang phải.

use crate::vehicle::Vec3;
use std::f64::consts::PI;

/// Khoảng cách mong muốn giữa hai điểm, m.
pub const STEP: f64 = 1.0;
/// Số bước con khi tích phân đường cong vẽ theo đỉnh và bán kính.
const FINE: usize = 16;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Frame {
    pub origin: Vec3,
    pub right: Vec3,
    pub up: Vec3,
    pub forward: Vec3,
}

impl Frame {
    pub fn at(&self, x: f64, y: f64) -> Vec3 {
        self.origin + self.right * x + self.up * y
    }
}

/// Một phần của đường cong: độ cong đổi đều từ `k0` tới `k1` (1/m, dương là cong phải).
#[derive(Clone, Copy, Debug)]
pub struct Piece {
    pub length: f64,
    pub k0: f64,
    pub k1: f64,
}

#[derive(Clone, Debug, Default)]
pub struct Curve {
    pub step: f64,
    pub points: Vec<Vec3>,
    /// Liên tục, không nhảy qua ±π.
    pub headings: Vec<f64>,
}

pub fn direction(heading: f64) -> Vec3 {
    Vec3::new(heading.sin(), 0.0, -heading.cos())
}

pub fn right_of(heading: f64) -> Vec3 {
    Vec3::new(heading.cos(), 0.0, heading.sin())
}

pub fn heading_of(v: Vec3) -> f64 {
    v.x.atan2(-v.z)
}

/// Đưa góc về (-π, π].
pub fn wrap(angle: f64) -> f64 {
    let a = angle.rem_euclid(2.0 * PI);
    if a > PI { a - 2.0 * PI } else { a }
}

pub fn flat_distance(a: Vec3, b: Vec3) -> f64 {
    (a.x - b.x).hypot(a.z - b.z)
}

pub fn flat(at: [f64; 2]) -> Vec3 {
    Vec3::new(at[0], 0.0, at[1])
}

impl Curve {
    pub fn length(&self) -> f64 {
        self.step * (self.points.len().saturating_sub(1)) as f64
    }

    /// Đi theo các phần `pieces` từ một điểm, mỗi phần chia thành số chẵn mét. Đây là cách vẽ của `alignment`.
    pub fn from_alignment(initial_radius: f64, parts: &[[f64; 2]]) -> Self {
        let mut points = vec![Vec3::ZERO];
        let mut headings = vec![0.0];
        let (mut at, mut heading, mut k0) = (Vec3::ZERO, 0.0, curvature(initial_radius));
        for &[length, radius] in parts {
            let n = (length / STEP).round() as usize;
            let k1 = curvature(radius);
            for i in 0..n {
                let k = k0 + (k1 - k0) * (i as f64 + 0.5) / n as f64;
                at = at + direction(heading + k * STEP / 2.0) * STEP;
                heading += k * STEP;
                points.push(at);
                headings.push(heading);
            }
            k0 = k1;
        }
        Self {
            step: STEP,
            points,
            headings,
        }
    }

    /// Dời và xoay để lý trình `s` nằm tại `at`, hướng `heading`.
    pub fn anchor(&mut self, s: f64, at: Vec3, heading: f64) {
        let i = ((s / self.step) as usize).min(self.points.len() - 1);
        let (from, h0) = (self.points[i], self.headings[i]);
        let turn = heading - h0;
        for p in &mut self.points {
            let d = *p - from;
            *p = at + turned(d, turn);
        }
        for h in &mut self.headings {
            *h += turn;
        }
    }

    /// Đi theo `pieces` từ `from`, rồi khép sai số nhỏ của tích phân để kết thúc đúng tại `to`.
    pub fn trace(from: Vec3, heading: f64, pieces: &[Piece], to: Vec3) -> Self {
        let length: f64 = pieces.iter().map(|p| p.length).sum();
        let n = (length / STEP).ceil().max(1.0) as usize;
        let step = length / n as f64;
        let fine = step / FINE as f64;
        let mut points = vec![from];
        let mut headings = vec![heading];
        let mut at = from;
        for i in 0..n {
            for j in 0..FINE {
                let s = (i as f64 + (j as f64 + 0.5) / FINE as f64) * step;
                at = at + direction(heading + turn_until(pieces, s)) * fine;
            }
            points.push(at);
            headings.push(heading + turn_until(pieces, (i + 1) as f64 * step));
        }
        let miss = to - at;
        for (i, p) in points.iter_mut().enumerate() {
            *p = *p + miss * (i as f64 / n as f64);
        }
        Self {
            step,
            points,
            headings,
        }
    }

    /// Đường từ (p0, h0) tới (p1, h1): thẳng rồi một cung tròn rồi thẳng khi hai hướng cắt nhau ở phía trước, không thì một
    /// đường cong Bézier. Dùng cho đường xe chạy trong nút giao.
    pub fn joining(p0: Vec3, h0: f64, p1: Vec3, h1: f64) -> Self {
        let turn = wrap(h1 - h0);
        let gap = p1 - p0;
        let (d0, d1) = (direction(h0), direction(h1));
        let cross = turn.sin();
        if turn.abs() > 0.05 && turn.abs() < 2.8 {
            // p0 + d0·a = p1 - d1·b
            let a = (right_of(h1).dot(gap)) / right_of(h1).dot(d0);
            let b = (right_of(h0).dot(gap)) / right_of(h0).dot(d1);
            if a > 0.5 && b > 0.5 {
                let t = a.min(b);
                let radius = t / (turn.abs() / 2.0).tan();
                let k = cross.signum() / radius;
                let mut pieces = Vec::new();
                for (length, k) in [(a - t, 0.0), (radius * turn.abs(), k), (b - t, 0.0)] {
                    if length > 1e-9 {
                        pieces.push(Piece {
                            length,
                            k0: k,
                            k1: k,
                        });
                    }
                }
                return Self::trace(p0, h0, &pieces, p1);
            }
        }
        let reach = gap.length() * 0.4;
        Self::bezier([p0, p0 + d0 * reach, p1 - d1 * reach, p1], h0, h0 + turn)
    }

    fn bezier(c: [Vec3; 4], h0: f64, h1: f64) -> Self {
        let point = |t: f64| {
            let u = 1.0 - t;
            c[0] * (u * u * u)
                + c[1] * (3.0 * u * u * t)
                + c[2] * (3.0 * u * t * t)
                + c[3] * (t * t * t)
        };
        const DENSE: usize = 400;
        let mut lengths = vec![0.0];
        let mut dense = vec![c[0]];
        for i in 1..=DENSE {
            let p = point(i as f64 / DENSE as f64);
            lengths.push(lengths[i - 1] + flat_distance(p, dense[i - 1]));
            dense.push(p);
        }
        let length = lengths[DENSE];
        let n = (length / STEP).ceil().max(1.0) as usize;
        let mut points = Vec::with_capacity(n + 1);
        let mut j = 0;
        for i in 0..=n {
            let want = length * i as f64 / n as f64;
            while j + 2 <= DENSE && lengths[j + 1] < want {
                j += 1;
            }
            let part = (lengths[j + 1] - lengths[j]).max(1e-12);
            points.push(dense[j] + (dense[j + 1] - dense[j]) * ((want - lengths[j]) / part));
        }
        points[n] = c[3];
        let mut headings = vec![h0];
        for i in 1..n {
            let last = headings[i - 1];
            headings.push(last + wrap(heading_of(points[i + 1] - points[i - 1]) - last));
        }
        headings.push(h1);
        Self {
            step: length / n as f64,
            points,
            headings,
        }
    }

    fn cell(&self, s: f64) -> (usize, f64) {
        let last = self.points.len() - 2;
        let t = (s / self.step).clamp(0.0, (last + 1) as f64);
        let i = (t as usize).min(last);
        (i, t - i as f64)
    }

    pub fn heading(&self, s: f64) -> f64 {
        let (i, f) = self.cell(s);
        self.headings[i] + (self.headings[i + 1] - self.headings[i]) * f
    }

    pub fn point(&self, s: f64) -> Vec3 {
        let (i, f) = self.cell(s);
        self.points[i] + (self.points[i + 1] - self.points[i]) * f
    }

    /// Độ cong trung bình quanh `s`, 1/m.
    pub fn curvature(&self, s: f64) -> f64 {
        let (i, _) = self.cell(s);
        (self.headings[i + 1] - self.headings[i]) / self.step
    }

    /// Độ dốc dọc tại `s`, m/m.
    pub fn grade(&self, s: f64) -> f64 {
        let (i, _) = self.cell(s);
        (self.points[i + 1].y - self.points[i].y) / self.step
    }

    /// Hệ trục tại lý trình `s`. `right` luôn nằm ngang, `up` ngả theo dốc.
    pub fn frame(&self, s: f64) -> Frame {
        let (i, f) = self.cell(s);
        let forward = (self.points[i + 1] - self.points[i]).normalized();
        let right = right_of(self.headings[i] + (self.headings[i + 1] - self.headings[i]) * f);
        Frame {
            origin: self.points[i] + (self.points[i + 1] - self.points[i]) * f,
            right,
            up: right.cross(forward).normalized(),
            forward,
        }
    }

    pub fn at(&self, s: f64, x: f64) -> Vec3 {
        self.point(s) + right_of(self.heading(s)) * x
    }

    /// (lý trình, lệch ngang) của `p`, tìm trong khoảng `from..=to`. Chỉ tính theo mặt bằng.
    pub fn project(&self, p: Vec3, from: f64, to: f64) -> (f64, f64) {
        let lo = self.cell(from).0;
        let hi = (self.cell(to).0 + 1).min(self.points.len() - 1);
        let stride = ((hi - lo) / 64).clamp(1, 8);
        let distance = |i: usize| flat_distance(self.points[i], p);
        let nearest = |range: &mut dyn Iterator<Item = usize>| {
            range
                .map(|i| (i, distance(i)))
                .min_by(|a, b| a.1.total_cmp(&b.1))
                .map_or(lo, |a| a.0)
        };
        let coarse = nearest(&mut (lo..=hi).step_by(stride).chain([hi]));
        let best =
            nearest(&mut (coarse.saturating_sub(stride).max(lo)..=(coarse + stride).min(hi)));
        let mut s = best as f64 * self.step;
        for _ in 0..4 {
            let along = (p - self.point(s)).dot(direction(self.heading(s)));
            let k = self.curvature(s);
            let x = (p - self.point(s)).dot(right_of(self.heading(s)));
            // Trên đường cong, một mét dọc ở lệch ngang x ứng với (1 - k·x) mét ở tim.
            s = (s + along / (1.0 - k * x).max(0.2)).clamp(from, to);
        }
        let x = (p - self.point(s)).dot(right_of(self.heading(s)));
        (s, x)
    }
}

pub fn turned(d: Vec3, turn: f64) -> Vec3 {
    let (sin, cos) = turn.sin_cos();
    Vec3::new(d.x * cos - d.z * sin, d.y, d.x * sin + d.z * cos)
}

fn curvature(radius: f64) -> f64 {
    if radius == 0.0 { 0.0 } else { 1.0 / radius }
}

/// Góc đã quay sau quãng `s`.
fn turn_until(pieces: &[Piece], s: f64) -> f64 {
    let mut left = s;
    let mut turn = 0.0;
    for p in pieces {
        let d = left.min(p.length);
        turn += d * (p.k0 + (p.k1 - p.k0) * d / p.length / 2.0);
        left -= d;
        if left <= 0.0 {
            break;
        }
    }
    turn
}

/// Một đỉnh cần vuốt tròn.
#[derive(Clone, Copy, Debug)]
pub struct Corner {
    pub at: Vec3,
    pub radius: f64,
    pub spiral: f64,
    /// Số thứ tự trong `points` của file, `None` là đỉnh tự sinh.
    pub source: Option<usize>,
}

/// Đường gãy khúc `from`, các đỉnh, `to`, mỗi đỉnh vuốt bằng cung tròn có hai đường cong chuyển tiếp.
/// Lỗi kèm số thứ tự đỉnh trong file.
pub fn through(from: Vec3, corners: &[Corner], to: Vec3) -> Result<Curve, (Option<usize>, String)> {
    let mut stops: Vec<Vec3> = vec![from];
    stops.extend(corners.iter().map(|c| c.at));
    stops.push(to);
    for (i, pair) in stops.windows(2).enumerate() {
        if flat_distance(pair[0], pair[1]) < 0.5 {
            let which = corners.get(i).or(corners.last()).and_then(|c| c.source);
            return Err((which, "hai điểm liền nhau trùng chỗ".into()));
        }
    }
    let headings: Vec<f64> = stops.windows(2).map(|w| heading_of(w[1] - w[0])).collect();
    let mut pieces = Vec::new();
    let mut used = 0.0;
    for (i, c) in corners.iter().enumerate() {
        let straight = flat_distance(stops[i], stops[i + 1]);
        let turn = wrap(headings[i + 1] - headings[i]);
        let (bend, tangent) = if turn.abs() < 1e-4 {
            (Vec::new(), 0.0)
        } else {
            rounded(c, turn).map_err(|e| (c.source, e))?
        };
        let left = straight - used - tangent;
        if left < -1e-6 {
            return Err((
                c.source,
                format!(
                    "đường cong không đủ chỗ: cần {:.1} m trước đỉnh này mà chỉ có {straight:.1} m; giảm bán kính hoặc dời điểm",
                    used + tangent
                ),
            ));
        }
        pieces.push(line(left.max(0.0)));
        pieces.extend(bend);
        used = tangent;
    }
    let last = flat_distance(stops[stops.len() - 2], to);
    if last - used < -1e-6 {
        return Err((
            corners.last().and_then(|c| c.source),
            format!(
                "đường cong không đủ chỗ: cần {used:.1} m sau đỉnh này mà chỉ có {last:.1} m; giảm bán kính hoặc dời điểm"
            ),
        ));
    }
    pieces.push(line((last - used).max(0.0)));
    pieces.retain(|p| p.length > 1e-9);
    Ok(Curve::trace(from, headings[0], &pieces, to))
}

fn line(length: f64) -> Piece {
    Piece {
        length,
        k0: 0.0,
        k1: 0.0,
    }
}

/// Các phần của góc vuốt và chiều dài tiếp tuyến.
fn rounded(c: &Corner, turn: f64) -> Result<(Vec<Piece>, f64), String> {
    let k = turn.signum() / c.radius;
    let arc = c.radius * turn.abs() - c.spiral;
    if arc < 0.0 {
        return Err(format!(
            "đường cong chuyển tiếp {:.0} m dài quá góc rẽ {:.1}° với bán kính {:.0} m (nhiều nhất {:.0} m)",
            c.spiral,
            turn.to_degrees().abs(),
            c.radius,
            c.radius * turn.abs()
        ));
    }
    let mut pieces = vec![
        Piece {
            length: c.spiral,
            k0: 0.0,
            k1: k,
        },
        Piece {
            length: arc,
            k0: k,
            k1: k,
        },
        Piece {
            length: c.spiral,
            k0: k,
            k1: 0.0,
        },
    ];
    pieces.retain(|p| p.length > 1e-9);
    // Đo điểm cuối trong hệ trục có đầu cong ở gốc, hướng -Z, rồi tìm chỗ hai tiếp tuyến cắt nhau.
    let length: f64 = pieces.iter().map(|p| p.length).sum();
    let n = (length / 0.05).ceil() as usize;
    let fine = length / n as f64;
    let mut at = Vec3::ZERO;
    for i in 0..n {
        at = at + direction(turn_until(&pieces, (i as f64 + 0.5) * fine)) * fine;
    }
    let tangent = -at.z - at.x / turn.tan();
    Ok((pieces, tangent))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rounded_corner_has_the_asked_radius_and_ends_on_target() {
        for (radius, spiral) in [(80.0, 0.0), (80.0, 30.0), (15.0, 5.0)] {
            let to = Vec3::new(150.0, 0.0, -200.0);
            let bend = Corner {
                at: Vec3::new(0.0, 0.0, -200.0),
                radius,
                spiral,
                source: Some(0),
            };
            let c = through(Vec3::ZERO, &[bend], to).unwrap();
            let last = c.points.len() - 1;
            assert!((c.points[last] - to).length() < 1e-9);
            assert!(
                (c.headings[last] - PI / 2.0).abs() < 1e-6,
                "{}",
                c.headings[last]
            );
            let tightest = (0..last)
                .map(|i| ((c.headings[i + 1] - c.headings[i]) / c.step).abs())
                .fold(0.0, f64::max);
            assert!((1.0 / tightest - radius).abs() < 0.01 * radius);
            // Tiếp tuyến cuối phải trùng đường thẳng tới đích: điểm trước đích nằm đúng trên z = -200.
            assert!((c.points[last - 3].z + 200.0).abs() < 2e-3);
        }
    }

    #[test]
    fn project_inverts_at() {
        let bend = Corner {
            at: Vec3::new(0.0, 0.0, -60.0),
            radius: 30.0,
            spiral: 10.0,
            source: None,
        };
        let c = through(Vec3::ZERO, &[bend], Vec3::new(-80.0, 0.0, -60.0)).unwrap();
        for i in 0..40 {
            let s = c.length() * (i as f64 + 0.3) / 40.0;
            for x in [-6.0, -1.0, 0.0, 3.0, 9.0] {
                let (s2, x2) = c.project(c.at(s, x), 0.0, c.length());
                assert!(
                    (s - s2).abs() < 0.05 && (x - x2).abs() < 0.02,
                    "{s} {x} {s2} {x2}"
                );
            }
        }
    }

    #[test]
    fn joining_keeps_both_headings() {
        let goal = Vec3::new(12.0, 0.0, -14.0);
        for h in [PI / 2.0, 0.0, 0.3, -0.4] {
            let c = Curve::joining(Vec3::ZERO, 0.0, goal, h);
            let last = c.points.len() - 1;
            assert!((c.points[last] - goal).length() < 1e-6);
            let end = heading_of(c.points[last] - c.points[last - 1]);
            assert!(wrap(end - h).abs() < 0.12, "{h} {end}");
        }
    }
}
