//! Xe máy: xe hẹp đi chung làn với ô tô. Vị trí ngang là số mét liên tục, đổi dần theo quãng đường đi được.
//!
//! Điều giữ cho xe máy không chạm ai:
//! - Muốn dời sang bên, xe giữ chỗ cả dải ngang từ chỗ đang đứng tới chỗ sẽ tới (`Traffic::band`), và chỉ được giữ khi không ai ở ngang
//!   trong dải đó và xe phía sau còn phanh êm kịp (`may_take`). Dải ấy nằm trong `Slot` nên mọi xe khác thấy ngay.
//! - Sau khi đã giữ chỗ, ai ở sau thì bám theo người ở trước như trên một làn thường.
//! - Hai xe cùng làn vào mà đường đi cắt nhau ở nút (`conflict`) thì đi lần lượt (`precedes`). Xe rẽ phải nhường xe máy bên phải mình
//!   (`hooked_by`).
//!
//! `Thing` là mọi vật quanh một xe, đã đổi về hệ tọa độ của đường xe đó đi. Vật cản mới (người đi bộ, xe hỏng) chỉ cần đặt được `Slot` là
//! xe máy lẫn ô tô đều bám và nhường.

use super::follow::{self, Style};
use super::junction::Grant;
use super::map::{ASTRIDE, INSIDE, Meeting, PathId, PathKind, own_room};
use super::sim::{Slot, TICK, Traffic, Who, Why};
use super::spec::BikeKind;
use crate::road::Turn;
use crate::road::curve::{right_of, wrap};
use crate::signals::Light;
use serde::{Deserialize, Serialize};

/// Đánh lái gắt nhất khi chạy chậm, 1/m, chưa cộng độ cong của đường. Trong nút giao cũng một mức này: đổi mức giữa chừng thì chỗ đã giữ
/// phình ra đột ngột, xe sau phải phanh gấp.
const BEND: f64 = 0.17;
/// Lệch ngang nhiều nhất trên mỗi mét đi tới, và trên mỗi giây.
const SLANT: f64 = 0.22;
const SIDEWAYS: f64 = 1.3;
/// Chừa thêm chừng này (m) ngoài khe hở an toàn, để xe bên cạnh không coi là vướng.
const SPARE: f64 = 0.03;
/// Hở ngang thiếu chừng này (m) so với mức phải chừa thì vẫn coi là đi lọt, để hai xe đứng sát nhau không cùng chờ nhau vì vài cm.
const SLACK: f64 = 0.05;
/// Hai dải đã chồng lên nhau quá chừng này (m, trừ đi khe hở) mới tính là đang bám nhau.
const DEEP: f64 = 0.45;
/// Cách vạch dừng dưới mức này (m) thì hướng rẽ của xe trước là điều phải tính tới.
const NEAR_LINE: f64 = 45.0;
/// Cách vạch dừng dưới mức này (m) thì thôi sang làn khác, thôi cưỡi vạch nếu ở nút hai làn tách nhau. Phải từ xa: tới sát vạch mà còn cưỡi vạch
/// thì ô tô lấp kín làn, không về được nữa.
const COMMITTED: f64 = 45.0;
/// Cách vạch dưới mức này (m) mà không có đường rẽ nào hợp với đích thì đổi đích.
const GIVE_UP: f64 = 14.0;
/// Ô tô đứng quá chừng này giây, không kể lúc đèn đỏ, thì thôi nhường dòng xe máy len bên cạnh.
const IMPATIENT: f64 = 8.0;
/// Xe ngang hông đứng yên quá chừng này giây mà lại đang chờ xe máy này, hay chờ nhập làn, thì xe máy thôi chờ nó [ước].
pub(super) const STOOD: f64 = 3.0;
/// Mũi xe cách vạch dưới mức này, m, là đang đứng đầu hàng.
const FRONT: f64 = 4.0;
/// Lệch ra ngoài chỗ lọt chừng này, m, thì vẫn đi được: mép đường đã chừa rộng hơn thế.
const TIGHT: f64 = 0.12;
/// Tâm xe qua vạch quá chừng này, m, thì tính là đã sang làn bên.
const OVER: f64 = 0.06;
/// Lách sang làn bên cần chừng này mét.
const MERGE: f64 = 22.0;
/// Đi sau ô tô thì chỗ lệch sang khe bên cạnh nó đáng giá hơn chỗ ngay sau đuôi, bằng chừng này mét đường trống.
const STAGGER: f64 = 12.0;
/// Bắt đầu dời về bên sẽ rẽ khi còn cách vạch chừng này, m; còn phải sang làn khác thì dời ngay từ đầu đoạn.
const PREPARE: f64 = 60.0;
/// Đường rẽ đổi hướng hơn mức này (rad) là rẽ, xe dài cắt góc.
pub(super) const TURNING: f64 = 0.6;
/// Xe sau phải phanh hơn mức này (m/s²) thì không chen vào trước nó.
const CUT_IN: f64 = 1.8;
/// Vùng điểm mù của người chơi: dọc xe tính từ tâm (sau, trước) và ngang (gần, xa), m [ước].
const BLIND_ALONG: (f64, f64) = (-6.5, -0.3);
const BLIND_ASIDE: (f64, f64) = (0.9, 3.6);
/// Xe máy bật xi nhan chừng này giây rồi mới bắt đầu dời sang làn bên [ước]. Ngắn hơn ô tô vì nó dời ngang chậm, tối đa 1,2-1,3 m/s: đứng sát
/// lề thì thêm hơn hai giây nữa bánh mới tới vạch. Dời chỗ trong làn mình thì không xi nhan.
pub(super) const WARN: f64 = 1.5;
/// Ở đó quá chừng này giây thì ghi sự kiện.
pub(super) const BLIND_AFTER: f64 = 1.0;

/// Phần riêng của xe máy trong trạng thái một xe.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Ride {
    /// Tâm xe lệch khỏi tim đường đang đi, m, dương là bên phải.
    pub x: f64,
    /// Chỗ đang dời tới.
    pub target: f64,
    /// Chỗ phải tới để đi tiếp được mà chưa giữ được, vì có người ở đó; không có gì vướng thì bằng `target`.
    pub(super) wish: f64,
    /// Muốn sang làn bên: (bên, bật xi nhan từ lúc nào).
    pub(super) leaving: Option<(i32, f64)>,
    /// Lệch thêm bao nhiêu mét ngang trên mỗi mét đi tới.
    pub slant: f64,
    /// Thích đi cách mép đường bao xa, 0 là sát nhất, 1 là xa nhất.
    pub(super) habit: f64,
    /// Đã ở điểm mù của người chơi bao lâu, giây.
    pub hidden: f64,
}

/// Một vật quanh xe đang xét: dọc từ `from` tới `to` so với tâm xe, ngang từ `lo` tới `hi` so với tim đường của xe.
#[derive(Clone, Copy, Debug)]
pub(super) struct Thing {
    pub from: f64,
    pub to: f64,
    pub lo: f64,
    pub hi: f64,
    /// Phần thân thật, chưa kể chỗ nó sắp quét qua.
    body: (f64, f64),
    pub v: f64,
    pub slowing: f64,
    pub who: Who,
    pub bike: bool,
    /// Đi trước mình ở chỗ hai đường cắt nhau.
    first: bool,
}

impl Thing {
    fn ahead(&self) -> bool {
        self.from + self.to > 0.0
    }

    fn meets(&self, (lo, hi): (f64, f64), room: f64) -> bool {
        self.lo - room < hi && self.hi + room > lo
    }

    fn touches(&self, (lo, hi): (f64, f64), room: f64) -> bool {
        self.body.0 - room < hi && self.body.1 + room > lo
    }

    /// Hở ngang tới dải này; âm là chồng lên nhau.
    fn aside(&self, (lo, hi): (f64, f64)) -> f64 {
        (self.lo - hi).max(lo - self.hi)
    }
}

/// Xe đang tới hay đang ở trong một nút giao.
#[derive(Clone, Copy, Debug)]
pub(super) struct Approach {
    pub link: PathId,
    /// Tâm xe so với đầu đường rẽ.
    pub position: f64,
}

/// Làn nên đi để tới đích: tim làn ấy lệch `x` mét, có phải làn ngoài cùng không, đường có nhiều làn không.
struct Aim {
    lane: PathId,
    x: f64,
    outermost: bool,
    many: bool,
}

/// Quãng cần để lệch sang ngang `aside` mét ở tốc độ `v`.
fn room_to_shift(aside: f64, bend: f64) -> f64 {
    let most = SLANT * SLANT / bend;
    let along = if aside <= most {
        2.0 * (aside / bend).sqrt()
    } else {
        aside / SLANT + SLANT / bend
    };
    1.15 * along + 0.5
}

impl Traffic {
    /// Nửa chiều dài xe máy đo theo tim đường: đi phía trong khúc cua thì một mét thật dài hơn một mét trên tim đường.
    fn half_along(&self, i: usize) -> f64 {
        let car = &self.cars[i];
        let bends = self.map.paths[car.path].curve.curvature(car.u);
        let x = car.ride.map_or(0.0, |r| r.x);
        self.half(i) / (1.0 - bends * x).clamp(0.5, 1.0)
    }

    pub(super) fn is_bike(&self, i: usize) -> bool {
        self.cars[i].ride.is_some()
    }

    fn who_is_bike(&self, who: Who) -> bool {
        matches!(who, Who::Car(k) if self.is_bike(k))
    }

    pub(super) fn bike_kind(&self, i: usize) -> &BikeKind {
        let kind = &self.spec.vehicles[self.cars[i].kind];
        kind.bike.as_ref().expect("chỉ hỏi cho xe máy")
    }

    /// Khe hở ngang phải chừa giữa hai xe này.
    fn side_room(&self, i: usize, other_is_bike: bool) -> f64 {
        if self.is_bike(i) {
            let kind = self.bike_kind(i);
            if other_is_bike {
                kind.bike_gap
            } else {
                kind.side_gap
            }
        } else {
            super::sim::SIDE_ROOM
        }
    }

    /// Đánh lái được gắt tới mức nào ở tốc độ `v`, 1/m.
    fn sharpest_bend(&self, i: usize, v: f64) -> f64 {
        BEND.min(self.bike_kind(i).side_accel / (v * v).max(0.01))
    }

    /// Dải ngang mà xe đang chiếm và đã giữ chỗ, so với tim đường nó đi.
    pub(super) fn band(&self, i: usize) -> (f64, f64) {
        let car = &self.cars[i];
        let w = self.half_width(i);
        let Some(ride) = &car.ride else {
            let turn = wrap(car.trail.heading - self.map.paths[car.path].curve.heading(car.u));
            let wide = w * turn.cos().abs() + self.half(i) * turn.sin().abs();
            return match &car.change {
                Some(change) => {
                    let x = change.offset();
                    (x.min(0.0) - wide, x.max(0.0) + wide)
                }
                None => (-w, w),
            };
        };
        let (lo, hi) = self.reserved(i, ride.target);
        let turn = wrap(car.trail.heading - self.map.paths[car.path].curve.heading(car.u));
        let wide = w * turn.cos().abs() + self.half(i) * turn.sin().abs();
        (lo.min(ride.x - wide), hi.max(ride.x + wide))
    }

    /// Dải ngang sẽ quét khi dời tới `target`, kể cả đà đang lệch.
    fn reserved(&self, i: usize, target: f64) -> (f64, f64) {
        let car = &self.cars[i];
        let ride = car.ride.as_ref().expect("chỉ hỏi cho xe máy");
        let w = self.half_width(i);
        let drift = ride.slant * ride.slant.abs() / (2.0 * self.sharpest_bend(i, car.v));
        let on = ride.x + drift;
        (
            ride.x.min(target).min(on) - w,
            ride.x.max(target).max(on) + w,
        )
    }

    pub(super) fn approach(&self, i: usize) -> Option<Approach> {
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        if let PathKind::Link(_) = path.kind {
            return Some(Approach {
                link: car.path,
                position: car.u,
            });
        }
        let line = path.stop?.1;
        if line - car.u - self.half(i) > NEAR_LINE {
            return None;
        }
        let link = self.next_path(i, car.path)?;
        matches!(self.map.paths[link].kind, PathKind::Link(_)).then_some(Approach {
            link,
            position: car.u - path.length(),
        })
    }

    /// Hai xe vào nút từ cùng một làn.
    fn same_way_in(&self, a: Approach, b: Approach) -> bool {
        self.map.paths[a.link].previous[0] == self.map.paths[b.link].previous[0]
    }

    fn center(&self, i: usize) -> f64 {
        let car = &self.cars[i];
        match (&car.ride, &car.change) {
            (Some(ride), _) => ride.x,
            (_, Some(change)) => change.offset(),
            _ => 0.0,
        }
    }

    /// Dải ngang của hai xe cùng làn vào có hở đủ để đi cạnh nhau không.
    fn apart(&self, i: usize, j: usize) -> bool {
        let (one, other) = (self.is_bike(i), self.is_bike(j));
        // Chặt hơn mức xe máy dùng khi đi: đã coi là đi lọt thì nó phải đi được thật, nếu không ô tô nhường mà nó vẫn đứng.
        let room = self.side_room(if one { i } else { j }, one && other) - SLACK / 5.0;
        // Xe còn phải dời mới vào nút được thì tính cả chỗ nó cần, để xe sau nó không cứ thế đi qua mãi.
        let needs = |k: usize| {
            let (lo, hi) = self.band(k);
            match &self.cars[k].ride {
                Some(r) if self.cars[k].grant.is_none() => {
                    let w = self.half_width(k);
                    (lo.min(r.wish - w), hi.max(r.wish + w))
                }
                _ => (lo, hi),
            }
        };
        let (a, b) = (needs(i), needs(j));
        a.0 >= b.1 + room || b.0 >= a.1 + room
    }

    /// Dải ngang của ô tô `i`, kể cả phần đuôi sẽ cắt vào góc trong khi rẽ ở nút.
    fn cutting_band(&self, i: usize) -> (f64, f64) {
        let mut band = self.band(i);
        if let Some(a) = self.approach(i)
            && a.position > -self.half(i) - 3.0
        {
            let bearing = self.map.paths[a.link].bearing;
            let wheelbase = self.spec.vehicles[self.cars[i].kind].wheelbase;
            let cut = 0.3 + wheelbase * wheelbase / 24.0;
            if bearing > TURNING {
                band.1 += cut;
            } else if bearing < -TURNING {
                band.0 -= cut;
            }
        }
        band
    }

    /// Ô tô `i` đang xi nhan rẽ phải ở nút phía trước, xe máy `j` còn ở hẳn sau đuôi nó và phanh êm kịp: `j` không len vào bên phải nữa.
    /// Cũng chính điều này cho ô tô biết khỏi phải nhường, nên không bao giờ hai xe chờ nhau.
    fn held_off(&self, j: usize, i: usize) -> bool {
        let (car, bike) = (&self.cars[i], &self.cars[j]);
        if self.is_bike(i) || !self.is_bike(j) || car.signal != 1 || bike.grant.is_some() {
            return false;
        }
        let (Some(a), Some(b)) = (self.approach(i), self.approach(j)) else {
            return false;
        };
        let gap = a.position - self.half(i) - b.position - self.half(j);
        self.same_way_in(a, b)
            && self.map.paths[a.link].bearing > TURNING
            && gap >= 0.0
            && bike.v * bike.v <= 2.0 * bike.style.brake * gap
    }

    /// Chỗ `x` nằm bên phải một ô tô sắp rẽ phải mà xe `i` phải ở lại phía sau.
    fn shut(&self, i: usize, t: &Thing, x: f64) -> bool {
        x > (t.body.0 + t.body.1) / 2.0 && matches!(t.who, Who::Car(k) if self.held_off(i, k))
    }

    /// Xe `i` sắp rẽ phải mà bên phải nó có xe máy `j` đang đi tới, hay đang ở ngang: `j` được đi trước.
    pub(super) fn hooked_by(&self, i: usize, j: usize) -> bool {
        if !self.is_bike(j) || i == j {
            return false;
        }
        let (Some(a), Some(b)) = (self.approach(i), self.approach(j)) else {
            return false;
        };
        if !self.same_way_in(a, b) {
            return false;
        }
        let bearing = |link: PathId| self.map.paths[link].bearing;
        if bearing(a.link) < TURNING
            || bearing(b.link) > bearing(a.link)
            || (a.link == b.link && self.is_bike(i))
            || self.center(j) < self.center(i)
            || !self.apart(i, j)
            || self.held_off(j, i)
        {
            return false;
        }
        let (car, bike) = (&self.cars[i], &self.cars[j]);
        let (half, half_bike) = (self.half(i), self.half(j));
        let line = self.line_position(a);
        let gone_in = car.grant.is_some() && a.position + half > line;
        // Dòng xe máy dài thì người lái chờ một lúc rồi cũng lấn ra: từ đó chỉ còn nhường xe đã được đi.
        if car.held_up > IMPATIENT {
            let before = |b: Grant| car.grant.is_none_or(|a| b.order < a.order);
            if !bike.grant.is_some_and(before) {
                return false;
            }
        }
        let window = 0.5 + 0.8 * bike.v + bike.v * bike.v / 6.0;
        let nose = b.position + half_bike;
        !gone_in
            && nose > a.position - half - window
            && b.position - half_bike < a.position + half + 1.0
    }

    /// Vạch dừng ở đâu so với đầu đường rẽ.
    fn line_position(&self, a: Approach) -> f64 {
        let from = &self.map.paths[self.map.paths[a.link].previous[0]];
        from.stop.map_or(0.0, |s| s.1) - from.length()
    }

    /// Có xe máy chưa được đi đứng chắn phía trước ô tô này, mũi xe gần vạch hơn.
    fn bike_in_front(&self, car: usize) -> bool {
        let Some(a) = self.approach(car) else {
            return false;
        };
        let lane = self.map.paths[a.link].previous[0];
        self.slots[lane].iter().any(|s| {
            let Who::Car(j) = s.who else { return false };
            j != car
                && self.is_bike(j)
                && self.cars[j].grant.is_none()
                && self.approach(j).is_some_and(|b| {
                    self.same_way_in(a, b)
                        && b.position + self.half(j) > a.position + self.half(car)
                })
                && !self.apart(car, j)
        })
    }

    /// Chưa kể quyền đã cấp: xe `j` được đi trước xe `i`, khi hai xe vào nút từ cùng một làn.
    pub(super) fn goes_first(&self, j: usize, i: usize) -> bool {
        if self.hooked_by(i, j) {
            return true;
        }
        if self.hooked_by(j, i) {
            return false;
        }
        // Ô tô đứng đầu hàng đã chờ lâu mà xe máy cứ len lên trước thì tới lượt ô tô, miễn là nó không bị chắn ngay trước mũi.
        // Đang đứng sau xe khác thì chưa phải đầu hàng: xe ấy lại chờ xe máy này thì ba bên chờ vòng tròn. Xe trước đang chạy đi thì không tính:
        // ô tô vừa được quyền là nối theo xe ấy, coi đó là đứng sau thì nó mất quyền ngay, nhịp sau lại được, và cả làn đứng mãi.
        let stands_behind = |car: usize| match self.cars[car].why {
            Why::Behind(id) => self.car(id).is_some_and(|front| front.v < 0.5),
            _ => false,
        };
        let had_enough = |car: usize, bike: usize| {
            !self.is_bike(car)
                && self.is_bike(bike)
                && self.cars[car].held_up > IMPATIENT
                && !stands_behind(car)
                && !self.bike_in_front(car)
                && self
                    .approach(car)
                    .is_some_and(|a| a.position + self.half(car) > self.line_position(a) - FRONT)
                && self.apart(car, bike)
        };
        if had_enough(i, j) {
            return false;
        }
        if had_enough(j, i) {
            return true;
        }
        let nose = |k: usize| match self.approach(k) {
            Some(a) => a.position + self.half(k),
            None => self.cars[k].u - self.map.paths[self.cars[k].path].length() + self.half(k),
        };
        let (a, b) = (nose(j), nose(i));
        a > b || (a == b && self.cars[j].id < self.cars[i].id)
    }

    fn precedes(&self, j: usize, i: usize) -> bool {
        match (self.cars[j].grant, self.cars[i].grant) {
            (Some(a), Some(b)) if a.junction == b.junction => a.order < b.order,
            (Some(_), None) => true,
            (None, Some(_)) => false,
            _ => self.goes_first(j, i),
        }
    }

    /// Hai xe vào nút từ cùng một làn mà không thể đi cùng lúc: chồng dải ngang, đường rẽ cắt nhau, hoặc ô tô sẽ cắt góc.
    pub(super) fn conflict(&self, i: usize, j: usize) -> bool {
        let (one, other) = (self.is_bike(i), self.is_bike(j));
        if !one && !other {
            return true;
        }
        if !self.apart(i, j) {
            return true;
        }
        let (Some(p), Some(q)) = (self.approach(i), self.approach(j)) else {
            return false;
        };
        let bearing = |link: PathId| self.map.paths[link].bearing;
        if p.link == q.link {
            return bearing(p.link).abs() > TURNING && !(one && other);
        }
        self.same_way_in(p, q)
            && (bearing(p.link) > bearing(q.link)) != (self.center(i) > self.center(j))
    }

    /// Phần đường bên trái và bên phải mà vật `k` sắp quét qua ở nút giao, nhìn từ xe `i`; và nó có đi trước không.
    fn sweeps(&self, i: usize, k: usize) -> (bool, bool, bool) {
        let none = (false, false, false);
        if !self.is_bike(i) && !self.is_bike(k) {
            return none;
        }
        let other = &self.cars[k];
        // Đuôi xe vừa rẽ còn quét trong nút.
        if !self.is_bike(k)
            && let PathKind::Lane(_) = self.map.paths[other.path].kind
            && let Some(g) = other.grant
            && self.map.paths[g.link].next[0] == other.path
            && self.map.paths[g.link].bearing.abs() > TURNING
            && other.u < self.half(k) + 1.0
        {
            return (true, true, false);
        }
        let (Some(a), Some(b)) = (self.approach(i), self.approach(k)) else {
            return none;
        };
        if !self.same_way_in(a, b) {
            return none;
        }
        // Chưa được đi thì đằng nào cũng dừng ở vạch, nên cứ đi cạnh nhau tới đó.
        if self.cars[i].grant.is_none() || other.grant.is_none() {
            return none;
        }
        // Đã vào nút mà hai xe không còn ngang nhau thì xe ở trước đi trước, dù được cấp quyền sau.
        let apart = b.position - a.position;
        let leads = if apart.abs() > self.half(i) + self.half(k)
            && (if apart > 0.0 { other } else { &self.cars[i] })
                .grant
                .is_some()
        {
            apart > 0.0
        } else {
            self.precedes(k, i)
        };
        if !leads {
            return none;
        }
        let bearing = |link: PathId| self.map.paths[link].bearing;
        if a.link == b.link {
            let cuts = bearing(a.link).abs() > TURNING && !(self.is_bike(i) && self.is_bike(k));
            return (cuts, cuts, cuts);
        }
        let right = bearing(b.link) > bearing(a.link);
        (!right, right, true)
    }

    /// Mọi vật quanh chỗ `u` của `path`, từ `back` mét phía sau tới `reach` mét phía trước, nhìn theo đường mà xe `i` sẽ đi.
    pub(super) fn view(&self, i: usize, path: PathId, u: f64, back: f64, reach: f64) -> Vec<Thing> {
        let mut out = Vec::with_capacity(16);
        let (mut at, mut base) = (path, -u);
        loop {
            self.gather(i, at, base, (back, reach), &mut out);
            self.gather_split(i, at, base, reach, &mut out);
            base += self.map.paths[at].length();
            if base > reach {
                break;
            }
            let Some(next) = self.next_path(i, at) else {
                break;
            };
            at = next;
        }
        let mut open = vec![(path, -u)];
        while let Some((p, start)) = open.pop() {
            if start < -back {
                continue;
            }
            for &q in &self.map.paths[p].previous {
                let base = start - self.map.paths[q].length();
                self.gather(i, q, base, (back, reach), &mut out);
                open.push((q, base));
            }
        }
        out
    }

    /// `shift`: tim đường của xe `i` lệch bao nhiêu so với tim đường mà `slot` ghi theo.
    fn thing(&self, i: usize, slot: &Slot, along: f64, shift: f64) -> Thing {
        let (lo, hi) = (slot.soon.0 - shift, slot.soon.1 - shift);
        let (left, right, first) = match slot.who {
            Who::Car(k) => self.sweeps(i, k),
            Who::Player | Who::Walker { .. } => (false, false, false),
        };
        Thing {
            from: along - slot.half,
            to: along + slot.half,
            lo: if left { f64::NEG_INFINITY } else { lo },
            hi: if right { f64::INFINITY } else { hi },
            body: (slot.wide.0 - shift, slot.wide.1 - shift),
            v: slot.v,
            slowing: slot.slowing,
            who: slot.who,
            bike: self.who_is_bike(slot.who),
            first,
        }
    }

    /// Các vật trên `path` và trên làn sát bên. `base` là chỗ đầu đường so với xe đang xét.
    fn gather(
        &self,
        i: usize,
        path: PathId,
        base: f64,
        (back, reach): (f64, f64),
        out: &mut Vec<Thing>,
    ) {
        /// Nửa chiều dài xe dài nhất, để không bỏ sót xe có tâm ở ngoài khoảng xét.
        const LONG: f64 = 6.0;
        let within = |slots: &[Slot], from: f64, to: f64| {
            let a = slots.partition_point(|s| s.u < from);
            let b = slots.partition_point(|s| s.u <= to);
            (a, b.max(a))
        };
        let (from, to) = (-back - LONG - base, reach + LONG - base);
        let here = &self.slots[path];
        let (a, b) = within(here, from, to);
        for slot in &here[a..b] {
            let gap = base + slot.u - slot.half - self.half(i);
            if slot.who != Who::Car(i) && self.heeds(i, slot.who, gap) {
                out.push(self.thing(i, slot, base + slot.u, 0.0));
            }
        }
        for near in self.map.paths[path].near.iter().flatten() {
            let step = self.map.paths[near.path].curve.step;
            let Some(back_here) = self.map.paths[near.path]
                .near
                .iter()
                .flatten()
                .find(|n| n.path == path)
            else {
                continue;
            };
            let there = &self.slots[near.path];
            if there.is_empty() {
                continue;
            }
            // Hai làn chênh chiều dài vài mét ở khúc cua, nên nới khoảng dò.
            let slack =
                8.0 + (self.map.paths[near.path].length() - self.map.paths[path].length()).abs();
            let (a, b) = within(there, from - slack, to + slack);
            for slot in &there[a..b] {
                // Người chơi chỉ được ghi vào làn mà thân họ lấn tới (`place_player`): ở giữa làn bên thì phải lấy từ đó.
                let twice = || here.iter().any(|s| s.who == Who::Player);
                let skip = match slot.who {
                    Who::Car(k) => k == i,
                    Who::Player => twice(),
                    Who::Walker { .. } => true,
                };
                if skip {
                    continue;
                }
                // Xe đã có chỗ ở chính làn này thì không tính hai lần.
                if matches!(slot.who, Who::Car(k) if self.cars[k].path == path) {
                    continue;
                }
                if let Some((u, shift)) = back_here.across(slot.u, step) {
                    out.push(self.thing(i, slot, base + u, shift));
                }
            }
        }
    }

    /// Xe đã vào đường rẽ khác tách ra từ cùng làn mà còn vướng đường của xe `i`.
    fn gather_split(&self, i: usize, link: PathId, base: f64, reach: f64, out: &mut Vec<Thing>) {
        let path = &self.map.paths[link];
        if !matches!(path.kind, PathKind::Link(_)) {
            return;
        }
        /// Các đường rẽ từ làn bên thì còn sát nhau trong chừng này mét đầu.
        const SIDE_BY_SIDE: f64 = 12.0;
        let junction = &self.map.junctions[self.junction_of(link)];
        let from = path.previous[0];
        let beside = self.map.paths[from].near.iter().flatten();
        let parallel = |p: PathId| path.near.iter().flatten().any(|n| n.path == p);
        let others = self.map.siblings(link).map(|p| (p, true)).chain(
            beside
                .flat_map(|n| self.map.paths[n.path].next.iter())
                .filter(|&&p| !parallel(p))
                .map(|&p| (p, false)),
        );
        for (other, same_lane) in others {
            for slot in &self.slots[other] {
                let Who::Car(k) = slot.who else { continue };
                if k == i || base + slot.u - slot.half > reach || self.cars[k].path != other {
                    continue;
                }
                let bikes = (self.is_bike(i), self.is_bike(k));
                if !bikes.0 && !bikes.1 {
                    continue;
                }
                let until = match junction.meeting_of((link, bikes.0), (other, bikes.1)) {
                    Some(Meeting::Split { until }) => until,
                    _ if !same_lane => SIDE_BY_SIDE,
                    _ => continue,
                };
                // Dư ba mét: mũi ô tô dài đang rẽ còn văng ra phía xe máy vừa qua chỗ tách. Xe đã xa thì dải ngang tự loại.
                if slot.u > until + 3.0 {
                    continue;
                }
                let body = self.body(&self.cars[k]);
                let (u, x) = path.curve.project(body.at, 0.0, path.length());
                let (deep, wide) = body.extents(path.curve.heading(u));
                let beside = Slot {
                    wide: (x - wide, x + wide),
                    soon: (x - wide, x + wide),
                    ..*slot
                };
                let thing = self.thing(i, &beside, base + u, 0.0);
                out.push(Thing {
                    from: base + u - deep,
                    to: base + u + deep,
                    ..thing
                });
            }
        }
    }

    /// Hai mép của phần đường cho thân xe máy, ở chỗ cách tâm xe `along` mét về phía trước. Trong nút và từ `committed` mét trước vạch thì
    /// chỉ còn làn của mình.
    fn room_at(
        &self,
        i: usize,
        next: Option<PathId>,
        along: f64,
        committed: f64,
    ) -> Option<(f64, f64)> {
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        let (path, u) = if car.u + along <= path.length() {
            (path, car.u + along)
        } else {
            (&self.map.paths[next?], car.u + along - path.length())
        };
        if u > path.length() {
            return None;
        }
        let left = match path.kind {
            PathKind::Link(_) => f64::NEG_INFINITY,
            PathKind::Lane(_) => path.stop.map_or(f64::INFINITY, |s| s.1 - u),
        };
        Some(if left < committed && !self.is_trapped(i) {
            let link = if matches!(path.kind, PathKind::Link(_)) {
                Some(path)
            } else {
                next.map(|n| &self.map.paths[n])
            };
            let own = own_room(path, u, [ASTRIDE; 2]);
            // Đường rẽ hẹp hơn làn vào thì nép lại từ trước vạch.
            let ahead = link.filter(|l| l.is_street()).map(|l| l.room(0.0));
            ahead.map_or(own, |a| (own.0.max(a.0), own.1.min(a.1)))
        } else {
            path.room(u)
        })
    }

    /// Từ làn đang đi không có đường rẽ nào cho xe máy, thí dụ làn chỉ dẫn lên cao tốc: phải sang làn khác trước vạch.
    fn is_trapped(&self, i: usize) -> bool {
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        path.stop.is_some()
            && self.map.next(car.kind, car.exit, car.path).is_none()
            && (0..self.map.gates.len()).all(|e| self.map.next(car.kind, e, car.path).is_none())
    }

    /// Phần đường xe máy được đứng ngang trong `ahead` mét tới: khoảng cho tâm xe.
    fn corridor(&self, i: usize, ahead: f64) -> (f64, f64) {
        let car = &self.cars[i];
        let w = self.half_width(i);
        let next = self.next_path(i, car.path);
        // Đích còn ở làn khác thì được sang tới sát hơn.
        let settled = self.aim(i).is_none_or(|a| a.lane == car.path);
        let committed = if settled { COMMITTED } else { GIVE_UP };
        let (mut lo, mut hi) = (f64::NEG_INFINITY, f64::INFINITY);
        let mut along = 0.0;
        while along <= ahead {
            let Some(room) = self.room_at(i, next, along, committed) else {
                break;
            };
            lo = lo.max(room.0 + w);
            hi = hi.min(room.1 - w);
            along += 2.0;
        }
        if lo > hi {
            let middle = (lo + hi) / 2.0;
            return (middle, middle);
        }
        (lo, hi)
    }

    /// Làn nhanh nhất tới đích trong các làn cùng chiều; ngang nhau thì làn ngoài. Không có là làn nào cũng không tới được.
    fn aim(&self, i: usize) -> Option<Aim> {
        let car = &self.cars[i];
        let mut lanes = vec![(car.path, 0.0)];
        for side in 0..2 {
            let (mut at, mut x, mut u) = (car.path, 0.0, car.u);
            while let Some(near) = &self.map.paths[at].near[side] {
                let Some((there, shift)) = near.across(u, self.map.paths[at].curve.step) else {
                    break;
                };
                (at, x, u) = (near.path, x + shift, there);
                lanes.push((at, x));
            }
        }
        let cost = |&(lane, x): &(PathId, f64)| {
            self.map.after(car.kind, car.exit, lane) - 1.5 * x + 0.5 * x.abs()
        };
        let best = lanes
            .iter()
            .copied()
            .min_by(|a, b| cost(a).total_cmp(&cost(b)));
        let (lane, x) = best.filter(|b| cost(b).is_finite())?;
        Some(Aim {
            lane,
            x,
            outermost: lanes.iter().all(|l| l.1 <= x),
            many: lanes.len() > 1,
        })
    }

    /// Chỗ muốn đi khi đường trống: sát lề phải, hoặc dời dần về bên sẽ rẽ khi tới gần nút.
    fn preferred(&self, i: usize) -> f64 {
        let car = &self.cars[i];
        let ride = car.ride.as_ref().expect("chỉ hỏi cho xe máy");
        let path = &self.map.paths[car.path];
        let w = self.half_width(i);
        let edge = {
            let hi = path.room(car.u).1 - w;
            hi - off_the_edge(ride.habit, hi)
        };
        if let PathKind::Link(_) = path.kind {
            let own = own_room(path, car.u, [INSIDE; 2]).1 - w;
            return if path.bearing < -TURNING {
                0.4
            } else {
                edge.min(own)
            };
        }
        let Some((_, line)) = path.stop else {
            return edge;
        };
        let distance = line - car.u - self.half(i);
        let Some(aim) = self.aim(i) else {
            return edge;
        };
        let (x, outermost, many) = (aim.x, aim.outermost, aim.many);
        let turn = self
            .map
            .next(car.kind, car.exit, aim.lane)
            .map_or(Turn::Straight, |l| self.map.paths[l].turn);
        match turn {
            Turn::Left | Turn::UTurn if many => x + 0.4 * ride.habit,
            Turn::Left | Turn::UTurn if distance < PREPARE => x - 0.3 - 0.4 * ride.habit,
            _ if outermost => edge,
            _ => x + 1.0,
        }
    }

    /// Giữ chỗ dải ngang này có an toàn không: không ai ở ngang trong đó, và ai ở sau thì còn phanh êm kịp.
    fn may_take(&self, i: usize, band: (f64, f64), things: &[Thing]) -> bool {
        let car = &self.cars[i];
        let half = self.half_along(i);
        let now = self.band(i);
        // Không lấy `now`: nó đã phình ra theo thân xe chéo trong cua, xe sẽ nhích dần vào sát xe bên cạnh.
        let held = self.reserved(i, car.ride.map_or(0.0, |r| r.target));
        let turning = matches!(self.map.paths[car.path].kind, PathKind::Link(_));
        let waiting = |k: usize| matches!((self.approach(i), self.approach(k)), (Some(a), Some(b)) if self.same_way_in(a, b));
        things.iter().all(|t| {
            // Đang rời xa nó thì chỉ đuôi xe văng lại một chút, `band` đã tính phần ấy.
            let away = if band.1 - now.1 > now.0 - band.0 {
                t.hi <= now.0
            } else {
                t.lo >= now.1
            };
            // Hai xe máy cùng bò thì lách sát nhau được, như khi dồn lại ở vạch.
            let creeping = t.bike && car.v < 1.0 && t.v < 1.0;
            let room = if away {
                0.05
            } else if creeping && turning {
                // Trong cua hai thân xe chéo nhau.
                0.2
            } else if creeping {
                0.1
            } else {
                self.side_room(i, t.bike) + SPARE / 2.0
            };
            if !t.meets(band, room) || (band.0 >= held.0 - 0.01 && band.1 <= held.1 + 0.01) {
                return true;
            }
            // Đã vướng nhau thì xe sau đang bám xe trước rồi. Nhưng hai xe ngang hông mà cùng đòi chỗ của nhau thì không ai được lấn thêm.
            // Xe đứng ngay sát đuôi thì đã dừng chờ mình rồi, không phải đang ngang hông.
            let tail = -half - if creeping { 0.0 } else { 0.2 };
            let abreast = t.from < half + 0.2 && t.to > tail;
            if !abreast && t.meets(now, room - DEEP) {
                // Nó giữ cả bề ngang đường rẽ nhưng thân còn ở bên cạnh thì phải còn đủ chỗ phanh mới dời ra sau nó.
                return t.touches(now, room - DEEP)
                    || !t.ahead()
                    || car.v <= follow::safe(&car.style, t.from - half, t.v, car.dt);
            }
            // Đã có thứ tự vào nút thì không chen ngược thứ tự ấy, nếu không hai bên và xe hướng khác chờ vòng tròn.
            if let Who::Car(k) = t.who {
                let inside = matches!(self.map.paths[car.path].kind, PathKind::Link(_));
                let turned = match (car.grant, self.cars[k].grant) {
                    // Đã ở trong nút, xe kia còn ở sau: nó đằng nào cũng phải theo sau mình.
                    _ if inside && !t.ahead() => false,
                    (Some(a), Some(b)) => {
                        a.junction == b.junction
                            && (a.order < b.order) == t.ahead()
                            && self.someone_between(a, b)
                            // Phía trước hẹp không lọt mà xe cạnh đang chạy đi: nhập vào sau nó, nếu không thì đứng mãi ở đó.
                            && !(self.cars[k].v > 0.5
                                && self.room_before_narrow(i).is_some_and(|room| room < 1.0))
                    }
                    // Xe đã qua khỏi nút cũng không còn quyền, nhưng nó không chờ gì nữa.
                    (Some(_), None) => t.ahead() && waiting(k),
                    (None, Some(_)) => !t.ahead() && waiting(i),
                    _ => false,
                };
                if turned {
                    return false;
                }
            }
            if t.from > half + 0.2 {
                // Phía trước: miễn là dừng kịp sau nó.
                return fits_behind(&car.style, car.v, t.from - half, t.v, car.dt);
            }
            if t.to < tail {
                return self.lets_in(t, -half - t.to, car.v);
            }
            false
        })
    }

    /// Vai diễn tạt sang chỗ người chơi sẽ đi, `x` mét lệch khỏi tim làn: không kể người chơi, mọi xe khác vẫn phải đủ khoảng như một lần dời thường.
    pub(super) fn may_swerve(&self, i: usize, x: f64) -> bool {
        let car = &self.cars[i];
        let mut things = self.view(i, car.path, car.u, 30.0, 60.0);
        things.retain(|t| t.who != Who::Player);
        let (lo, hi) = self.corridor(i, 20.0);
        x >= lo && x <= hi && self.may_take(i, self.reserved(i, x), &things)
    }

    /// Chỗ `at` lệch khỏi tim làn xe `i` đang đi bao nhiêu mét.
    pub(super) fn aside_of(&self, i: usize, at: crate::vehicle::Vec3) -> Option<f64> {
        super::map::beside_path(&self.map.paths[self.cars[i].path], at, 8.0).map(|p| p.1)
    }

    /// Có xe hướng khác được cấp quyền xen giữa hai xe này, nên thứ tự của chúng là điều xe kia đang dựa vào.
    fn someone_between(&self, a: Grant, b: Grant) -> bool {
        let (first, last) = (a.order.min(b.order), a.order.max(b.order));
        let from = self.map.paths[a.link].previous[0];
        self.holders[a.junction].iter().any(|&c| {
            self.cars[c].grant.is_some_and(|g| {
                (first..last).contains(&g.order) && self.map.paths[g.link].previous[0] != from
            })
        })
    }

    /// Xe `t` ở sau `gap` mét có kịp phanh êm khi mình vào trước nó ở tốc độ `v` không.
    pub(super) fn lets_in(&self, t: &Thing, gap: f64, v: f64) -> bool {
        let (style, dt) = match t.who {
            Who::Car(k) => (self.cars[k].style, self.cars[k].dt),
            Who::Player | Who::Walker { .. } => (super::lanes::PLAYER_STYLE, TICK),
        };
        fits_behind(&style, t.v, gap, v, dt)
    }

    pub(super) fn choose_sides(&mut self) {
        for i in 0..self.cars.len() {
            let every = self.cars[i].detail.side_ticks();
            if self.is_bike(i) && (self.tick + u64::from(self.cars[i].id)).is_multiple_of(every) {
                self.choose_side(i);
            }
        }
    }

    fn choose_side(&mut self, i: usize) {
        let map = self.map.clone();
        let car = &self.cars[i];
        if car.why == Why::Hit {
            return;
        }
        if let Some(act) = car.act {
            // Vai diễn: tới đúng chỗ kịch bản bảo, không thì đứng nguyên hàng đang đi.
            if let (Some(x), Some(ride)) = (act.side, &mut self.cars[i].ride) {
                (ride.target, ride.wish) = (x, x);
                self.reslot(i);
            }
            return;
        }
        let ride = car.ride.expect("chỉ gọi cho xe máy");
        let (half, w) = (self.half_along(i), self.half_width(i));
        let want = self.cruise(i).max(2.0);
        let far = (4.0 * want).max(25.0);
        let things = self.view(i, car.path, car.u, 30.0, far);
        let (lo, hi) = self.corridor(i, self.narrow_ahead(i) + half);
        let preferred = self.preferred(i).clamp(lo, hi);
        // Trước vạch mà chưa được đi thì chỉ còn chừng ấy đường để dùng.
        let line = map.paths[car.path].stop.filter(|_| car.grant.is_none());
        let end = line.map_or(far, |s| (s.1 - car.u - half).clamp(0.5, far));
        let bend = self.sharpest_bend(i, car.v);
        let filter = self.bike_kind(i).filter_kmh / 3.6;
        // Đang giữ chỗ dở thì dừng lại ở đâu cũng được trong dải đã giữ.
        let mut open = vec![
            ride.target,
            ride.x.clamp(lo, hi),
            ride.target.clamp(lo, hi),
            preferred,
        ];
        for t in &things {
            if t.to < -half || t.from > far {
                continue;
            }
            let room = self.side_room(i, t.bike) + SPARE + w;
            for x in [t.lo - room, t.hi + room] {
                if x >= lo && x <= hi {
                    open.push(x);
                }
            }
        }
        let score = |x: f64| -> f64 {
            let spot = (x - w, x + w);
            let mut free = end;
            let mut useless = 0.0;
            for t in things.iter().filter(|t| t.ahead()) {
                let room = self.side_room(i, t.bike);
                let gap = (t.from - half).max(0.0);
                let shift = (x - ride.x).abs();
                let late = t.meets((ride.x - w, ride.x + w), room)
                    && gap < room_to_shift(shift.min(2.0), bend)
                    && t.from > half - 0.3;
                let squeezes = !t.bike
                    && t.v > filter
                    && t.aside(spot) < 0.8
                    && t.from > half
                    && (x - preferred).abs() > 0.35;
                if late && car.v < 1.0 && shift > 0.05 {
                    // Đang đứng sát sau nó, không đủ đường để lách: giữ chỗ bên cạnh chỉ chắn người khác.
                    useless = 3.0;
                }
                if t.meets(spot, room) || late || self.shut(i, t, x) {
                    free = free.min(gap + 4.0 * t.v.max(0.0));
                } else if squeezes {
                    // Chưa vượt được, nhưng đi lệch sang khe bên cạnh nó thì nó chậm lại là lách lên ngay.
                    free = free.min(gap + 4.0 * t.v.max(0.0) + STAGGER);
                }
            }
            5.0 * (1.0 + free / 3.0).ln()
                - 0.5 * (x - preferred).abs()
                - 0.2 * (x - ride.x).abs()
                - useless
        };
        // Dời ít thì nghiêng ít, xem `ride_on`.
        let tilt = |aside: f64| {
            half * SLANT
                .min(SIDEWAYS / car.v.max(0.1))
                .min((1.6 * bend * aside).sqrt())
        };
        let borders = self.borders(i);
        let mut best: Option<(f64, f64)> = None;
        // Chỗ tốt nhất mà chưa phải sang làn khác, để đi trong lúc báo trước.
        let mut best_here: Option<(f64, f64)> = None;
        for (n, &x) in open.iter().enumerate() {
            let (a, b) = self.reserved(i, x);
            let aside = (x - ride.x).abs();
            let pad = if aside > 0.05 { tilt(aside) } else { 0.0 };
            if n > 0 && !self.may_take(i, (a - pad, b + pad), &things) {
                continue;
            }
            // Giữ ý cũ trừ khi chỗ khác hơn hẳn.
            let bonus = if (x - ride.target).abs() < 0.1 {
                0.25
            } else {
                0.0
            };
            // Đường sắp hẹp lại thì phải dời, dù chỗ đang giữ trông thoáng hơn.
            let outside = (lo - x).max(x - hi).max(0.0);
            let value = score(x) + bonus - 20.0 * outside;
            if best.is_none_or(|b| value > b.0) {
                best = Some((value, x));
            }
            let stays = n == 0 || (x >= borders.0 && x <= borders.1);
            if stays && best_here.is_none_or(|b| value > b.0) {
                best_here = Some((value, x));
            }
        }
        let mut target = best.map_or(ride.x, |b| b.1);
        let side = i32::from(target > borders.1) - i32::from(target < borders.0);
        let leaving = (side != 0).then_some(match ride.leaving {
            Some((s, since)) if s == side => (side, since),
            _ => (side, self.time),
        });
        // Chưa báo đủ lâu thì chưa sang; đang sang dở thì cứ đi tiếp.
        if leaving.is_some_and(|l| self.time - l.1 < WARN) && target != ride.target {
            target = best_here.map_or(ride.target, |b| b.1);
        }
        // Không tới được đích từ làn này nữa mà đã ở vạch: đi hướng khác.
        let missed = car.grant.is_none() && self.missed_the_turn(i);
        let lost = (missed || map.next(car.kind, car.exit, car.path).is_none())
            && !map.paths[car.path].is_dead_end()
            && map.paths[car.path].exit.is_none()
            && line.is_some_and(|s| s.1 - car.u - half < GIVE_UP);
        let signal = leaving.map_or(0, |l| l.0);
        let car = &mut self.cars[i];
        let ride = car.ride.as_mut().expect("chỉ gọi cho xe máy");
        ride.target = target;
        ride.wish = target.clamp(lo, hi);
        ride.leaving = leaving;
        if signal != 0 {
            car.signal = signal;
        }
        if lost {
            self.choose_other_exit(i);
        }
        self.reslot(i);
    }

    /// Vạch hai bên làn. Nhắm tâm xe ra ngoài khoảng này là muốn sang làn bên; quá thêm `OVER` thì `rebase` tính là đã sang.
    fn borders(&self, i: usize) -> (f64, f64) {
        let car = &self.cars[i];
        // Trong nút thì tính theo làn sẽ ra: ra khỏi nút, báo trước rồi mới sang làn bên.
        let (path, u) = match self.map.paths[car.path].kind {
            PathKind::Link(_) => (self.map.paths[car.path].next[0], 0.0),
            PathKind::Lane(_) => (car.path, car.u),
        };
        let path = &self.map.paths[path];
        let border = |side: usize| {
            let near = path.near[side].as_ref()?;
            near.across(u, path.curve.step).map(|n| n.1 / 2.0)
        };
        (
            border(0).unwrap_or(f64::NEG_INFINITY),
            border(1).unwrap_or(f64::INFINITY),
        )
    }

    /// Ghi lại chỗ của xe `i` trong danh sách của mọi đường nó chạm tới.
    pub(super) fn reslot(&mut self, i: usize) {
        let path = self.cars[i].path;
        let near = self.map.paths[path].near.clone().map(|n| n.map(|n| n.path));
        for p in near.into_iter().flatten().chain([path]) {
            self.slots[p].retain(|s| s.who != Who::Car(i));
        }
        for (p, slot) in self.bike_slots(i) {
            let slots = &mut self.slots[p];
            slots.insert(slots.partition_point(|s| s.u < slot.u), slot);
        }
    }

    /// Chỗ của xe máy trên đường nó đi, và trên làn bên nếu có lấn sang.
    pub(super) fn bike_slots(&self, i: usize) -> Vec<(PathId, Slot)> {
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        let band = self.band(i);
        let slot = Slot {
            u: car.u,
            half: self.half_along(i),
            lo: band.0,
            hi: band.1,
            wide: band,
            soon: band,
            v: car.v,
            slowing: (-car.a).max(0.0),
            who: Who::Car(i),
        };
        let mut out = vec![(car.path, slot)];
        for near in path.near.iter().flatten() {
            let Some((u, shift)) = near.across(car.u, path.curve.step) else {
                continue;
            };
            let there = (band.0 - shift, band.1 - shift);
            if there.0 < shift.abs() / 2.0 + 0.3 && there.1 > -shift.abs() / 2.0 - 0.3 {
                out.push((
                    near.path,
                    Slot {
                        u,
                        lo: there.0,
                        hi: there.1,
                        wide: there,
                        soon: there,
                        ..slot
                    },
                ));
            }
        }
        out
    }

    /// Tốc độ của xe máy ở nhịp sau, và điều gì đang giữ nó lại.
    pub(super) fn bike_speed(&self, i: usize) -> (f64, Why) {
        let car = &self.cars[i];
        let ride = car.ride.expect("chỉ gọi cho xe máy");
        let kind = self.bike_kind(i);
        let path = &self.map.paths[car.path];
        let (half, w, v, style) = (
            self.half_along(i),
            self.half_width(i),
            car.v,
            car.eager(car.style),
        );
        let (want, dt) = (self.cruise(i), car.dt);
        let mut best = v + follow::free(&style, v, want) * dt;
        if dt > TICK && v > want {
            // `want` đã là mức ở cuối quãng này, nên phải về tới đó chứ không chỉ bắt đầu chậm.
            best = best.min(want.max(v - style.brake * dt));
        }
        let mut why = Why::Free;
        let mut limit = |speed: f64, reason: Why| {
            if speed < best {
                best = speed;
                why = reason;
            }
        };
        if car.hit_until > self.time {
            limit(0.0, Why::Hit);
        }
        if let Some(speed) = self.acted_speed(i) {
            limit(speed, Why::Scripted);
        }
        if let Some(room) = self.someone_before(i) {
            limit(follow::stop_within(v, room, style.brake, dt), Why::Walker);
        }
        if self.lets_player_by(i) {
            limit((v - 1.6 * style.brake * dt).max(0.0), Why::Player);
        }
        let now = {
            let turn = wrap(car.trail.heading - path.curve.heading(car.u));
            let wide = w * turn.cos().abs() + half * turn.sin().abs();
            (ride.x - wide, ride.x + wide)
        };
        let (band, spot) = (self.band(i), (ride.target - w, ride.target + w));
        let bend = self.sharpest_bend(i, v);
        for t in self.view(i, car.path, car.u, 3.0, 15.0 + 2.0 * v + v * v / 4.0) {
            let reason = match t.who {
                Who::Car(k) => Why::Behind(self.cars[k].id),
                Who::Player => Why::Player,
                Who::Walker { .. } => Why::Walker,
            };
            let room = self.side_room(i, t.bike) - SLACK;
            let gap = t.from - half;
            if !t.ahead() && !(t.first && t.meets(now, room) && !self.waits_behind(&t, now, room)) {
                continue;
            }
            // Đang lách khỏi nó và còn đủ đường để lách.
            let passing = !t.meets(spot, room) && {
                let need = if ride.target > ride.x {
                    t.hi + room - now.0
                } else {
                    now.1 - (t.lo - room)
                };
                need <= 0.0 || gap > room_to_shift(need, bend)
            };
            if let Who::Car(k) = t.who
                && self.goes_round(i, k)
            {
                limit((kind.squeeze_kmh / 3.6).max(v - style.brake * dt), reason);
                continue;
            }
            if t.meets(band, room) && !passing {
                if gap < 0.1 && !t.touches(band, 0.05) {
                    // Đang ngang nhau mà chưa chạm, chỉ là chỗ hai bên giữ lấn nhau hay nó sắp quét qua: tụt lại êm. Nó đứng yên đã lâu vì chờ
                    // chính mình thì lách chậm qua, kẻo hai xe nhường nhau mãi.
                    let slower = if self.stands_for(&t, car.id) {
                        kind.squeeze_kmh / 3.6
                    } else {
                        (t.v - 2.0).max(0.0)
                    };
                    limit(slower.max(v - 1.2 * style.brake * dt), reason);
                    continue;
                }
                let a = follow::follow(&style, v, want.max(0.1), gap, t.v, t.slowing);
                let safe = follow::safe(&style, gap, t.v, dt);
                limit((v + a * dt).min(safe), reason);
                continue;
            }
            if gap >= 0.0 && self.shut(i, &t, ride.x) {
                let a = follow::follow(&style, v, want.max(0.1), gap, t.v, t.slowing);
                limit(v + a * dt, reason);
                continue;
            }
            // Đi sát bên: qua xe đang đứng hay bò thì chậm, và không vượt sát sườn xe đang chạy.
            let aside = t.aside(now).min(t.aside(spot));
            if aside < 0.75 && t.from > -half {
                let faster = if t.v < kind.filter_kmh / 3.6 || t.bike {
                    kind.squeeze_kmh / 3.6
                } else {
                    0.3
                };
                let most = t.v.max(0.0) + faster;
                let most = (most * most + 2.0 * style.brake * gap.max(0.0)).sqrt();
                limit(most.max(v - style.brake * dt), reason);
            }
        }
        if let Some((junction, line)) = path.stop
            && car.grant.is_none_or(|g| g.junction != junction)
        {
            let reason = match car.why {
                w @ (Why::Yield | Why::Room(_) | Why::Closed | Why::Walker) => w,
                _ => Why::Light,
            };
            // Còn phải sang làn khác thì đợi ở chỗ còn đủ đường để lách sang.
            let crossing = (ride.target - ride.x).abs() > 1.0;
            let line = if !crossing && self.is_trapped(i) {
                line - MERGE
            } else {
                line
            };
            let room = line - 0.35 - car.u - half;
            limit(follow::stop_within(v, room, style.brake, dt), reason);
        }
        if path.is_dead_end() {
            let room = path.length() - 1.0 - car.u - half;
            limit(follow::stop_within(v, room, style.brake, dt), Why::Merge);
        }
        if let Some(room) = self.room_before_earlier(i) {
            let speed = follow::stop_within(v, room, style.brake * 1.25, dt);
            limit(speed, Why::Yield);
        }
        if let Some(room) = self.room_before_standing_player(i) {
            limit(follow::stop_within(v, room, style.brake, dt), Why::Player);
        }
        if let Some(room) = self.room_before_narrow(i) {
            // Đã dời vào chỗ còn đủ rộng thì vẫn được bò tới.
            let speed = follow::stop_within(v, room, style.brake, dt);
            let red = |l: PathId| self.lights[l].0 != Light::Green;
            let reason = match self.next_path(i, car.path) {
                Some(link) if car.grant.is_none() && red(link) => Why::Light,
                _ => Why::Merge,
            };
            limit(speed.max(if room > 0.3 { 1.0 } else { 0.0 }), reason);
        }
        if let Some(room) = self.room_before_the_end(i) {
            limit(follow::stop_within(v, room, style.brake, dt), Why::Seen);
        }
        let next = best.max(v - style.hard_brake * dt).max(0.0);
        if (next < 0.1 && next <= v) || (v == 0.0 && next < 0.1 * dt) {
            (0.0, why)
        } else {
            (next, why)
        }
    }

    /// Vật `t` là xe đứng yên đã lâu, chờ xe `id` hoặc chờ chỗ để nhập làn.
    fn stands_for(&self, t: &Thing, id: u32) -> bool {
        let Who::Car(k) = t.who else { return false };
        let other = &self.cars[k];
        let waits = match other.why {
            Why::Behind(front) => front == id,
            Why::Merge => true,
            _ => false,
        };
        waits && other.still > STOOD
    }

    /// Sắp rẽ cắt ngang đầu người chơi đang chạy tới bên cạnh mà thân còn chưa lấn vào đường của họ: đứng lại cho họ qua. Đã qua vạch thì không còn bị
    /// thu quyền nữa, nên phải tự dừng.
    fn lets_player_by(&self, i: usize) -> bool {
        let (Some(a), Some(player)) = (self.approach(i), &self.player) else {
            return false;
        };
        let to = self.body(&self.cars[i]).at - player.body.at;
        let aside = to.dot(right_of(player.body.heading)).abs();
        let clear = player.body.half_width + self.half_width(i) + 0.2;
        self.cars[i].grant.is_some() && aside > clear && self.turns_across_player(i, a.link)
    }

    /// Sắp rẽ, hay đang rẽ, mà thân sẽ quẹt vào người chơi đang đứng yên: còn đi được bao nhiêu mét. Chỗ hở tính theo làn thì đủ lúc đi thẳng, nhưng
    /// vào cua thì thân xe máy quay vào góc xe họ, còn mũi xe buýt thò sang làn bên.
    pub(super) fn room_before_standing_player(&self, i: usize) -> Option<f64> {
        /// Nhìn tới trước chừng này mét, và chừa chừng này mét `[ước]`.
        const LOOK: f64 = 8.0;
        const CLEAR: f64 = 0.15;
        let player = self.player.filter(|p| p.velocity.length() < 0.5)?;
        let a = self.approach(i)?;
        self.cars[i].grant?;
        if self.map.paths[a.link].bearing.abs() < TURNING {
            return None;
        }
        if crate::road::curve::flat_distance(player.body.at, self.cars[i].trail.at)
            > 2.0 * LOOK + self.half(i)
        {
            return None;
        }
        let there = player.body.grown(CLEAR);
        let past = if self.is_bike(i) { 0.0 } else { self.half(i) };
        let ours = self.bodies_beyond(i, a.position + LOOK, past);
        let (here, first) = ours.first()?;
        if first.overlaps(&there) {
            return None;
        }
        let touch = ours.iter().find(|(_, body)| body.overlaps(&there))?;
        // Còn ở trên làn thì dừng trên làn, để người chơi đứng mãi thì còn đổi được hướng (`go_another_way_round_the_player`).
        let stop = if *here < 0.0 {
            (touch.0 - 0.6).min(-0.1)
        } else {
            touch.0 - 0.6
        };
        Some(stop - here)
    }

    /// Vật `t` có tâm ở sau mình mà cũng đang chờ mình đi: mình nằm ngay trên phần đường của nó.
    fn waits_behind(&self, t: &Thing, now: (f64, f64), room: f64) -> bool {
        let cut = match t.who {
            Who::Car(k) if !t.bike => self.cutting_band(k),
            _ => t.body,
        };
        t.touches(now, room) || (cut.0 - room < now.1 && cut.1 + room > now.0)
    }

    /// Đường phía trước hẹp lại mà chỗ đang đi, và cả chỗ đã giữ, không lọt: còn bao nhiêu mét tới chỗ phải bắt đầu dời.
    pub(super) fn room_before_narrow(&self, i: usize) -> Option<f64> {
        let car = &self.cars[i];
        let ride = car.ride.as_ref()?;
        let (half, w) = (self.half(i), self.half_width(i));
        let next = self.next_path(i, car.path);
        let path = &self.map.paths[car.path];
        let bend = self.sharpest_bend(i, car.v);
        let mut worst: Option<f64> = None;
        for n in 1..=self.narrow_ahead(i) as u32 {
            // Chỉ mép đường mới chặn được xe. Phần thuộc làn khác thì `corridor` đã tránh khi chọn chỗ; ở nút mà lỡ còn đứng bên ấy thì
            // cứ đi tới, vượt khỏi xe cạnh rồi dời vào, chứ đứng lại là hai xe chờ nhau mãi.
            let ahead = car.u + half + f64::from(n) - path.length();
            let (lo, hi) = if ahead <= 0.0 {
                path.hard_room(path.length() + ahead)
            } else if let Some(next) = next.filter(|&p| ahead <= self.map.paths[p].length()) {
                self.map.paths[next].hard_room(ahead)
            } else {
                break;
            };
            let out = |x: f64| (x + w - hi).max(lo - x + w);
            let shift = room_to_shift(out(ride.x).max(0.0), bend);
            let room = f64::from(n) - shift;
            // Đã giữ được chỗ lọt thì chỉ chậm lại khi dời không kịp.
            let least = if out(ride.target) > TIGHT {
                room
            } else if out(ride.x) > 0.06 && room < -0.5 {
                // Đang dời vào chỗ lọt: bò tới cho dời xong, đứng im thì không bao giờ dời được.
                0.4
            } else {
                continue;
            };
            worst = Some(worst.map_or(least, |w| w.min(least)));
        }
        worst
    }

    /// Nhìn chỗ hẹp trước bao xa: đủ để phanh êm.
    fn narrow_ahead(&self, i: usize) -> f64 {
        let car = &self.cars[i];
        8.0 + car.v * (1.0 + car.v / (2.0 * car.style.brake))
    }

    /// Dời xe máy đi `step` mét: lệch ngang dần về chỗ đã chọn. Trả về quãng đi được tính trên tim đường.
    pub(super) fn ride_on(&mut self, i: usize, v: f64, step: f64) -> f64 {
        if step <= 0.0 {
            return 0.0;
        }
        let bend = self.sharpest_bend(i, v);
        let car = &mut self.cars[i];
        let bends = self.map.paths[car.path].curve.curvature(car.u);
        let ride = car.ride.as_mut().expect("chỉ gọi cho xe máy");
        let away = ride.target - ride.x;
        let most = SLANT.min(SIDEWAYS / v.max(0.1));
        let slant = (away.signum() * (1.6 * bend * away.abs()).sqrt()).clamp(-most, most);
        let turn = bend * step;
        // Nghiêng thêm về phía đường đang cua thì hai lần quay cộng lại: chừa phần của khúc cua ra.
        let curve = bends / (1.0 - bends * ride.x).max(0.3);
        let spare = turn.min((0.2 - curve.abs()).max(0.03) * step);
        let (left, right) = if curve > 0.0 {
            (turn, spare)
        } else {
            (spare, turn)
        };
        ride.slant += (slant - ride.slant).clamp(-left, right);
        if away.abs() < 0.01 && ride.slant.abs() < 0.01 {
            ride.slant = 0.0;
        }
        let along = step / (1.0 + ride.slant * ride.slant).sqrt();
        ride.x += ride.slant * along;
        // Ở khúc cua, đi lệch ra ngoài thì đường dài hơn tim đường.
        along / (1.0 - bends * ride.x).max(0.3)
    }

    /// Xe máy đã qua nửa bên kia vạch, hoặc làn đang đi sắp hết: từ đây tính theo làn bên. Chỗ của xe trên mặt đường không đổi.
    pub(super) fn rebase(&mut self, i: usize) {
        let car = &self.cars[i];
        let Some(ride) = car.ride else { return };
        let path = &self.map.paths[car.path];
        // Quyền vào nút là của làn đang rời: sang làn khác mà còn dừng êm được thì trả lại, xin cùng các xe của làn mới. Giữ lại thì nó đi thẳng qua sườn xe
        // rẽ phải của làn ấy, vì `Meeting` coi hai làn là đi song song.
        let ours = |g: Grant| self.map.paths[g.link].previous[0] == car.path;
        let held = car.grant.is_some_and(|g| {
            let ahead = path.stop.map_or(0.0, |s| s.1 - car.u - self.half(i));
            !ours(g) || !self.can_still_stop(i, ahead)
        });
        if held || matches!(path.kind, PathKind::Link(_)) {
            return;
        }
        let ending = path.is_dead_end() && path.length() - car.u < 40.0;
        for near in path.near.iter().flatten() {
            let Some((u, shift)) = near.across(car.u, path.curve.step) else {
                continue;
            };
            let other = &self.map.paths[near.path];
            let better = ending && !other.is_dead_end();
            // Lắc qua vạch một chút rồi về thì không tính.
            let beyond = |x: f64| (x - shift / 2.0) * shift.signum();
            let over = beyond(ride.x) > OVER && beyond(ride.target) > OVER;
            let soon_gone = other.is_dead_end() && other.length() - u < 45.0;
            // Làn vừa mở thì mấy mét đầu tim làn còn gãy góc: tính theo nó ngay thì xe lệch tim sẽ giật tới.
            let just_open = other.previous.is_empty() && u < 3.0;
            if better || (over && !soon_gone && !just_open) {
                let to = near.path;
                self.take_back(i);
                let car = &mut self.cars[i];
                let ride = car.ride.as_mut().expect("vừa hỏi ở trên");
                ride.x -= shift;
                ride.target -= shift;
                ride.wish -= shift;
                ride.leaving = None;
                (car.path, car.u) = (to, u);
                return;
            }
        }
    }

    /// Cho ô tô `i`: các xe máy chắn phía trước, kể cả xe máy đi ngang đang được nhường. Mỗi phần tử: (khoảng cách, tốc độ, đang phanh,
    /// xe nào, đã chạm phần đường của mình chưa).
    pub(super) fn bikes_ahead(&self, i: usize) -> Vec<(f64, f64, f64, usize, bool)> {
        let car = &self.cars[i];
        if self.bikes == 0 {
            return Vec::new();
        }
        let half = self.half(i);
        let (plain, band) = (self.band(i), self.cutting_band(i));
        let room = super::sim::SIDE_ROOM - SLACK;
        let things = self.view(i, car.path, car.u, 8.0, self.reach(car.v));
        let soon = self.swing_soon(i);
        let found = things.iter().filter(|t| t.bike).filter_map(|t| {
            let Who::Car(k) = t.who else { return None };
            if self.goes_round(i, k) {
                return None;
            }
            let at = (t.from + t.to) / 2.0;
            let swing = self.swing_beside(i, t) + self.swing_in_turn(i, at);
            let band = (band.0 - swing.max(0.0), band.1 - swing.min(0.0));
            // Xe máy được đi trước mà còn ở sau thì chỉ chờ khi nó có đường để vượt lên.
            let let_by = t.first && !t.touches(plain, room);
            // Sắp văng mũi sang xe máy đang ở ngang bên: chậm lại từ trước, chưa phải phanh gấp.
            let near = t.from < half;
            let later = (band.0 - soon.max(0.0), band.1 - soon.min(0.0));
            let counts = (t.ahead() || let_by) && t.meets(if near { later } else { band }, room);
            counts.then(|| (t.from - half, t.v, t.slowing, k, t.touches(band, room)))
        });
        found.collect()
    }

    /// Như `swing`, ở chỗ xe `i` đi ngang hông xe máy `t`: nó cũng đang chạy, nên khúc cong nằm giữa chỗ nó đang ở và chỗ mình vượt xong cũng tính. Chỉ
    /// xét chỗ nó đang ở thì xe buýt lao tới vượt, ngang hàng rồi mới thấy mũi mình sắp văng vào nó, hết đường phanh.
    fn swing_beside(&self, i: usize, t: &Thing) -> f64 {
        /// Vượt lâu hơn chừng này giây thì chỉ nhìn tới đây `[ước]`: đủ để phanh êm từ 50 km/h.
        const PASSING: f64 = 6.0;
        const STEPS: i32 = 4;
        let car = &self.cars[i];
        let here = car.u + (t.from + t.to) / 2.0;
        let mut most = self.swing(i, car.path, here);
        let closing = car.v - t.v;
        if closing < 0.5 || t.v <= 0.0 {
            return most;
        }
        let far = t.v * ((t.to + self.half(i)) / closing).min(PASSING);
        for k in 1..=STEPS {
            let u = here + far * f64::from(k) / f64::from(STEPS);
            if u > self.map.paths[car.path].length() {
                break;
            }
            let swing = self.swing(i, car.path, u);
            if swing.abs() > most.abs() {
                most = swing;
            }
        }
        most
    }

    /// Như `swing`, cho khúc rẽ trong nút: mũi xe đi thẳng thêm một đoạn rồi mới quay theo, nên văng về phía xe máy đứng bên ngoài.
    fn swing_in_turn(&self, i: usize, along: f64) -> f64 {
        let car = &self.cars[i];
        let here = &self.map.paths[car.path];
        let (path, u) = if matches!(here.kind, PathKind::Link(_)) {
            (here, car.u + along)
        } else {
            let Some(next) = self.next_path(i, car.path) else {
                return 0.0;
            };
            (&self.map.paths[next], car.u + along - here.length())
        };
        let half = self.half(i);
        // Mũi xe đã ra tới làn bên kia thì thân vẫn còn chéo.
        let over = u > path.length() + 2.0 * half;
        if !matches!(path.kind, PathKind::Link(_)) || u <= 0.0 || over {
            return 0.0;
        }
        let wheelbase = self.spec.vehicles[car.kind].wheelbase;
        let along = (0..=4).map(|k| {
            path.curve
                .curvature((u - half * 0.5 * f64::from(k)).clamp(0.0, path.length()))
        });
        let most = along.fold(0.0, |a: f64, b| if b.abs() > a.abs() { b } else { a });
        most * (half * (half + wheelbase)).min(u * u) / 2.0
    }

    /// Ô tô `i` dời ngang từ làn cũ sang chỗ `u` của làn `path` thì có xe máy nào ở ngang hay không kịp phanh không. `from` là tim làn cũ
    /// lệch bao nhiêu so với làn mới.
    pub(super) fn clear_of_bikes(&self, i: usize, path: PathId, u: f64, from: f64) -> bool {
        if self.bikes == 0 {
            return true;
        }
        let car = &self.cars[i];
        let (half, w) = (self.half(i), self.half_width(i) + 0.35);
        // Phía đang rời đi thì chỉ cần chừa phần đuôi xe văng ra: xe máy sát sườn bên ấy không cản mình dời sang bên kia.
        let left_behind = self.half_width(i) + 0.1 - super::sim::SIDE_ROOM;
        let band = if from > 0.0 {
            (-w, from + left_behind)
        } else {
            (from - left_behind, w)
        };
        let things = self.view(i, path, u, 40.0, 40.0);
        things
            .iter()
            .filter(|t| t.bike && t.touches(band, super::sim::SIDE_ROOM))
            .all(|t| {
                if t.from > half + 0.5 {
                    car.v <= follow::safe(&calm(&car.style), t.from - half, t.v, car.dt)
                } else {
                    // Đứng yên đã lâu sau đuôi mình để chừa chỗ cho mình thì không vướng: nó không tiến lên, và đuôi xe chỉ đi tới trước.
                    let waits = self.stands_for(t, car.id) && t.to < -half - SLACK;
                    waits || t.to < -half - 0.4 && self.lets_in(t, -half - t.to, car.v)
                }
            })
    }

    /// Cộng thời gian xe máy `i` nằm trong điểm mù của người chơi; trả về bên nào khi vừa đủ lâu để ghi sự kiện.
    pub(super) fn watch_blind_spot(&mut self, i: usize) -> Option<i32> {
        let player = self.player?;
        let body = self.body(&self.cars[i]);
        let ride = self.cars[i].ride.as_mut()?;
        let to = body.at - player.body.at;
        let along = to.dot(crate::road::curve::direction(player.body.heading));
        let aside = to.dot(crate::road::curve::right_of(player.body.heading));
        let hidden = (BLIND_ALONG.0..BLIND_ALONG.1).contains(&along)
            && (BLIND_ASIDE.0..BLIND_ASIDE.1).contains(&aside.abs())
            && to.y.abs() < 3.0
            && wrap(body.heading - player.body.heading).abs() < 0.8;
        if !hidden {
            ride.hidden = 0.0;
            return None;
        }
        let before = ride.hidden;
        ride.hidden += TICK;
        (before < BLIND_AFTER && ride.hidden >= BLIND_AFTER).then_some(if aside > 0.0 {
            1
        } else {
            -1
        })
    }
}

/// Người lái này đang chạy `v` và `dt` giây mới nghĩ một lần, vừa có xe chạy `ahead` ở trước `gap` mét: chỉ phải phanh êm thôi chứ.
fn fits_behind(style: &Style, v: f64, gap: f64, ahead: f64, dt: f64) -> bool {
    let then = follow::follow(style, v, v.max(2.0), gap, ahead, 0.0);
    v <= follow::safe(&calm(style), gap, ahead, dt) && (then > -CUT_IN || v < 0.3)
}

/// Đi cách chỗ sát lề nhất bao xa. Lề rộng thì đi xa mép hơn; đường hẹp thì ai cũng phải nép sát để ô tô đi lọt.
pub(super) fn off_the_edge(habit: f64, edge: f64) -> f64 {
    habit * (0.45 * (edge - 1.7)).clamp(0.03, 0.7)
}

/// Như người lái này, nhưng không tính tới việc phải phanh gấp.
fn calm(style: &Style) -> Style {
    Style {
        hard_brake: style.hard_brake.min(5.0),
        ..*style
    }
}
