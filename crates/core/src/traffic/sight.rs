//! Người chơi có thể thấy chỗ này không: để xe chỉ hiện ra và biến mất ở chỗ khuất. Hình học đơn giản và luôn nghiêng về phía "thấy": quá tầm
//! vẽ, hoặc bị dãy nhà phố che hẳn. Không xét hướng nhìn, vì người chơi quay đầu, nhìn gương hay đổi sang camera sau xe lúc nào cũng được.

use super::body::Body;
use super::player::Player;
use super::sim::Traffic;
use crate::road::curve::{direction, flat_distance, right_of};
use crate::road::data::{Border, Zone};
use crate::road::{LEFT, Network, NodeKind, RIGHT};
use crate::vehicle::Vec3;

/// Mặt nhà lùi vào so với mép trong vỉa hè nhiều nhất chừng này, m (`setback` và cửa hàng mở ở world/town).
const FRONT: f64 = 1.5;
/// Nhà nông nhất sâu 10,5 m; chỉ tin chừng này.
const DEPTH: f64 = 9.0;
/// Hai đầu dãy ở nút giao lùi lại chừng này, m: nhà góc có khi đứng xa góc.
const CORNER: f64 = 12.0;
/// Nhà thấp nhất cao 3,5 m; tia nhìn cao hơn mức này thì coi như qua được nóc.
const HEIGHT: f64 = 3.2;
/// Tia nhìn phải đi trong dãy nhà ít nhất chừng này mét dọc theo phố: giữa hai nhà có khe rộng tới 2,6 m.
const ALONG: f64 = 5.0;
/// Mắt cao nhất (camera sau xe) và nóc xe cao nhất, m.
const EYE_HEIGHT: f64 = 3.0;
const ROOF: f64 = 2.6;
/// Đi tới một mét thì có thể đã lệch sang bên chừng này mét, vì rẽ ở nút `[ước]`.
const TURNING: f64 = 0.4;
/// Dọc quãng sắp đi, cách chừng này mét thì ngắm thử một lần.
const STEP: f64 = 5.0;
/// Camera sau xe lùi chừng này, m.
const BEHIND: f64 = 8.0;
/// Dư thêm ngoài tầm vẽ, m: khoảng mờ dần và quãng đi trong một nhịp.
const BEYOND: f64 = 20.0;

/// Tầm vẽ của mức đồ họa đang dùng, m. Mặc định là mức Cao (`FAR` ở game/traffic/car_model.gd, bike_model.gd).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Sight {
    pub cars: f64,
    pub bikes: f64,
}

impl Default for Sight {
    fn default() -> Self {
        Self {
            cars: 900.0,
            bikes: 500.0,
        }
    }
}

/// Vì sao người chơi không thấy một chỗ.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Hidden {
    NoPlayer,
    Far,
    Houses,
}

/// Dãy nhà của một bên phố: các mặt cắt cách nhau vài mét, mỗi mặt cắt là (mặt trước, mặt sau).
#[derive(Clone, Debug)]
struct Row {
    cuts: Vec<(Vec3, Vec3)>,
    low: (f64, f64),
    high: (f64, f64),
}

#[derive(Clone, Debug, Default)]
pub struct Houses {
    rows: Vec<Row>,
}

impl Houses {
    /// Cùng điều kiện với world/route_scenery.gd: bên có `border` là `town`, ở khu phố.
    pub fn new(net: &Network) -> Self {
        let mut rows = Vec::new();
        for seg in &net.segments {
            if !matches!(seg.zone, Zone::TrungTam | Zone::DanCu | Zone::VenDo) {
                continue;
            }
            let (from, to) = seg.surface_range();
            let inset = |node: usize| match net.nodes[node].kind {
                NodeKind::Junction(_) => CORNER,
                _ => 0.0,
            };
            let (from, to) = (from + inset(seg.from), to - inset(seg.to));
            for (side, sign) in [(RIGHT, 1.0), (LEFT, -1.0)] {
                if seg.sides[side].own.border != Border::Town || to - from < ALONG {
                    continue;
                }
                let steps = ((to - from) / 8.0).ceil();
                let cuts = (0..=steps as usize).map(|i| {
                    let s = from + (to - from) * i as f64 / steps;
                    let walk = seg.side_at(s, side).walk + FRONT;
                    let at = |x: f64| seg.curve.at(s, sign * x);
                    (at(walk), at(walk + DEPTH))
                });
                let cuts: Vec<_> = cuts.collect();
                let all = || cuts.iter().flat_map(|c| [c.0, c.1]);
                let least = |of: fn(&Vec3) -> f64| all().map(|p| of(&p)).fold(f64::MAX, f64::min);
                let most = |of: fn(&Vec3) -> f64| all().map(|p| of(&p)).fold(f64::MIN, f64::max);
                rows.push(Row {
                    low: (least(|p| p.x), least(|p| p.z)),
                    high: (most(|p| p.x), most(|p| p.z)),
                    cuts,
                });
            }
        }
        Self { rows }
    }

    /// Đường ngắm từ `a` tới `b` (đã tính độ cao mắt và nóc xe) có bị nhà che không.
    pub fn block(&self, a: Vec3, b: Vec3) -> bool {
        self.rows.iter().any(|row| row.blocks(a, b))
    }
}

impl Row {
    fn blocks(&self, a: Vec3, b: Vec3) -> bool {
        if a.x.max(b.x) < self.low.0
            || a.x.min(b.x) > self.high.0
            || a.z.max(b.z) < self.low.1
            || a.z.min(b.z) > self.high.1
        {
            return false;
        }
        let mut along = 0.0;
        for pair in self.cuts.windows(2) {
            let [(f0, r0), (f1, r1)] = [pair[0], pair[1]];
            let Some((from, to)) = clip(a, b, [f0, f1, r1, r0]) else {
                along = 0.0;
                continue;
            };
            let ground = f0.y.max(f1.y);
            let height = |t: f64| a.y + (b.y - a.y) * t;
            if height(from).max(height(to)) > ground + HEIGHT {
                along = 0.0;
                continue;
            }
            let way = f1 - f0;
            along += ((b - a) * (to - from)).dot(way).abs() / way.length().max(1e-6);
            if along >= ALONG {
                return true;
            }
        }
        false
    }
}

/// Phần của đoạn `a`-`b` nằm trong tứ giác lồi, nhìn từ trên xuống: (đầu, cuối) theo tỉ lệ dọc đoạn.
fn clip(a: Vec3, b: Vec3, corners: [Vec3; 4]) -> Option<(f64, f64)> {
    let cross = |o: Vec3, p: Vec3, q: Vec3| (p.x - o.x) * (q.z - o.z) - (p.z - o.z) * (q.x - o.x);
    let turn = cross(corners[0], corners[1], corners[2]).signum();
    let (mut from, mut to) = (0.0_f64, 1.0_f64);
    for i in 0..4 {
        let (p, q) = (corners[i], corners[(i + 1) % 4]);
        let (da, db) = (turn * cross(p, q, a), turn * cross(p, q, b));
        if da < 0.0 && db < 0.0 {
            return None;
        }
        if da < 0.0 {
            from = from.max(da / (da - db));
        } else if db < 0.0 {
            to = to.min(da / (da - db));
        }
    }
    (to > from).then_some((from, to))
}

/// Các chỗ mắt người chơi có thể ở, từ giờ tới `soon` giây nữa: chạy thẳng tiếp, chậm lại, hay bẻ lái sang một bên.
fn eyes(player: &Player, soon: f64) -> Vec<Vec3> {
    let (ahead, right) = (
        direction(player.body.heading),
        right_of(player.body.heading),
    );
    let up = Vec3::new(0.0, EYE_HEIGHT, 0.0);
    let mut out = Vec::with_capacity(9);
    let here = player.body.at + up;
    out.extend([here + right, here - right, here - ahead * BEHIND]);
    let run = player.velocity * soon;
    // Khe giữa hai dãy nhà chỉ mở ra trong vài mét đường, nên phải dò dày.
    let steps = (run.length() / STEP).ceil() as usize;
    for n in 1..=steps {
        let part = n as f64 / steps as f64;
        let at = here + run * part;
        let aside = right * (run.length() * part * TURNING + 1.0);
        out.extend([at, at + aside, at - aside]);
    }
    out
}

impl Traffic {
    /// Tầm vẽ của mức đồ họa. Chỉ dùng để biết người chơi thấy tới đâu; luật chạy của các xe không đổi theo.
    pub fn set_sight(&mut self, sight: Sight) {
        self.sight = sight;
    }

    /// Hai điểm này bị dãy nhà che khỏi nhau; để bài thử so với nhà thật trong cảnh.
    pub fn houses_between(&self, a: Vec3, b: Vec3) -> bool {
        self.houses.block(a, b)
    }

    /// Người chơi không thấy thân xe này, và trong `soon` giây tới cũng chưa thấy. Không có là thấy, hoặc có thể thấy.
    pub fn hidden(&self, body: &Body, bike: bool, soon: f64) -> Option<Hidden> {
        let Some(player) = &self.player else {
            return Some(Hidden::NoPlayer);
        };
        let range = if bike {
            self.sight.bikes
        } else {
            self.sight.cars
        };
        let eyes = eyes(player, soon);
        let away = |e: &Vec3| flat_distance(*e, body.at) > range + body.half_length + BEYOND;
        if eyes.iter().all(away) {
            return Some(Hidden::Far);
        }
        let (ahead, right) = (
            direction(body.heading) * body.half_length,
            right_of(body.heading) * body.half_width,
        );
        let top = body.at + Vec3::new(0.0, ROOF, 0.0);
        let corners = [
            top + ahead + right,
            top + ahead - right,
            top - ahead + right,
            top - ahead - right,
        ];
        let covered = |e: &Vec3| corners.iter().all(|c| self.houses.block(*e, *c));
        eyes.iter().all(covered).then_some(Hidden::Houses)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn town() -> Network {
        let root = env!("CARGO_MANIFEST_DIR");
        let path = format!("{root}/../../data/roads/ha_noi_hai_phong_01.json");
        Network::from_json(&std::fs::read_to_string(path).unwrap()).unwrap()
    }

    /// Nhà che phố ngang khi đứng ở vạch, không che khi đã vào giữa nút; khe hẹp, nóc nhà và đường trống thì không tính là che.
    #[test]
    fn houses_hide_a_side_street_from_the_stop_line_but_not_from_the_junction() {
        let houses = Houses::new(&town());
        let eye = |x: f64, z: f64| Vec3::new(x, 1.2, z);
        // Cuối phố ngang phía nam của ngã tư ở (190, 0).
        let end = Vec3::new(191.8, 1.5, 96.0);
        assert!(houses.block(eye(172.0, 1.8), end));
        assert!(!houses.block(eye(190.0, 1.8), end));
        assert!(!houses.block(end, Vec3::new(188.0, 1.5, -96.0)));
        // Dọc chính con phố đang đi thì thấy hết.
        assert!(!houses.block(eye(-20.0, 1.8), eye(-125.0, 1.8)));
        // Từ trên cao thì thấy qua nóc nhà.
        let high = Vec3::new(172.0, 40.0, 1.8);
        assert!(!houses.block(high, Vec3::new(191.8, 1.5, 30.0)));
        // Ngoại thành không có nhà nào che.
        assert!(!houses.block(eye(1300.0, 250.0), eye(1700.0, 330.0)));
    }

    #[test]
    fn a_line_is_cut_where_it_crosses_the_box() {
        let p = |x: f64, z: f64| Vec3::new(x, 0.0, z);
        let square = [p(0.0, 0.0), p(10.0, 0.0), p(10.0, 10.0), p(0.0, 10.0)];
        assert_eq!(clip(p(-10.0, 5.0), p(30.0, 5.0), square), Some((0.25, 0.5)));
        assert_eq!(clip(p(-10.0, 15.0), p(30.0, 15.0), square), None);
        let turned = [square[3], square[2], square[1], square[0]];
        assert_eq!(clip(p(5.0, 5.0), p(5.0, 25.0), turned), Some((0.0, 0.25)));
    }
}
