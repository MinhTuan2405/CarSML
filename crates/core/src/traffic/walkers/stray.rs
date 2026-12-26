//! Người băng qua đường ngoài chỗ qua, chỉ do tình huống (`scenario/`) gọi ra. **Ở đây luật được nới có chủ ý, chỉ cho người này**: bước xuống mà
//! không xét người chơi còn dừng êm được không. `scenario` đã tính trước rằng người chơi còn đủ thời gian. Xe do máy lái vẫn thấy người này như mọi
//! người qua đường khác, và người này không bước vào trước mũi xe nào không còn dừng kịp.

use super::spawn::Avoid;
use super::ways::{Cell, RADIUS, Ways};
use super::{Doing, People, TOUCH, Walker, around};
use crate::road::curve::{direction, flat_distance, heading_of, right_of, wrap};
use crate::road::{LEFT, RIGHT};
use crate::traffic::map::beside_path;
use crate::traffic::scenario::Actor;
use crate::traffic::sim::{Slot, TICK, Traffic, Who};
use crate::vehicle::Vec3;
use serde::{Deserialize, Serialize};

/// Lấy đà, dừng lại và xoay người nhanh nhất `[ước]`: người bước vội.
const PACE_CHANGE: f64 = 3.0;
const TURN: f64 = 6.0;
/// Bị chặn quá chừng này giây thì đi về phía kia.
const PATIENCE: f64 = 6.0;
/// Đứng cách bó vỉa chừng này, m, khi chờ sau xe đỗ và khi sang tới bên kia.
const ASIDE: f64 = 0.5;

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub enum Leg {
    /// Đứng yên.
    Stand,
    /// Bước xuống, tới chỗ cách bó vỉa chừng này mét.
    Out(f64),
    /// Quay lại vỉa hè đã đi ra.
    Back,
    /// Sang hẳn bên kia.
    Over,
}

/// Đường đi của người này: một đường thẳng cắt ngang phố.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Stray {
    pub leg: Leg,
    pub speed: f64,
    /// Mép bó vỉa bên này, và hướng từ đó ra lòng đường.
    kerb: Vec3,
    out: Vec3,
    /// Bề rộng lòng đường.
    width: f64,
    /// Cao độ vỉa hè hai bên so với mặt đường.
    lift: [f64; 2],
    /// Ô trên vỉa hè bên này và bên kia: tới đó thì thành người đi bộ thường.
    home: (usize, Cell),
    over: (usize, Cell),
}

impl Stray {
    /// Đã ra khỏi bó vỉa bao nhiêu mét; âm là còn trên vỉa hè.
    fn beyond(&self, at: Vec3) -> f64 {
        (at - self.kerb).dot(self.out)
    }

    fn on_road(&self, at: Vec3) -> bool {
        let x = self.beyond(at);
        x > -RADIUS && x < self.width + RADIUS
    }

    fn height(&self, at: Vec3) -> f64 {
        let x = self.beyond(at);
        let near = (-x / 0.2).clamp(0.0, 1.0) * self.lift[0];
        let far = ((x - self.width) / 0.2).clamp(0.0, 1.0) * self.lift[1];
        self.kerb.y + near + far
    }

    fn target(&self, ways: &Ways) -> Option<Vec3> {
        match self.leg {
            Leg::Stand => None,
            Leg::Out(beyond) => Some(self.kerb + self.out * beyond),
            Leg::Back => Some(ways.ways[self.home.0].point(self.home.1)),
            Leg::Over => Some(ways.ways[self.over.0].point(self.over.1)),
        }
    }
}

impl Walker {
    /// Đang đóng vai trong một tình huống, đi ngoài chỗ qua đường.
    pub fn is_stray(&self) -> bool {
        self.stray.is_some()
    }
}

impl Traffic {
    /// Cho một người đứng trên vỉa hè bên phải làn đi theo chiều `forward`, ở lý trình `s`, chờ băng ngang. Không có khi người chơi đang ở gần, chỗ ấy có
    /// người, hay vỉa hè không đi được.
    pub(in crate::traffic) fn add_stray(
        &mut self,
        segment: usize,
        s: f64,
        forward: bool,
    ) -> Option<u32> {
        let mut people = std::mem::take(&mut self.people);
        let made = self.make_stray(&mut people, segment, s, forward);
        let id = made.as_ref().map(|w| w.id);
        people.list.extend(made);
        self.people = people;
        id
    }

    fn make_stray(
        &self,
        people: &mut People,
        segment: usize,
        s: f64,
        forward: bool,
    ) -> Option<Walker> {
        if people.kinds.is_empty() {
            return None;
        }
        let ways = people.ways.clone();
        let side = if forward { 1 } else { -1 };
        let home = super::spawn::sidewalk_cell(&ways, (segment, side, s), ASIDE)?;
        let over = super::spawn::sidewalk_cell(&ways, (segment, -side, s), ASIDE)?;
        let at = ways.ways[home.0].point(home.1);
        let taken = around(people, 0, at, 2.0 * RADIUS + 0.4).next().is_some();
        if taken || self.player_is_near(at) {
            return None;
        }
        let seg = &self.net.segments[segment];
        let (near, far) = if forward {
            (RIGHT, LEFT)
        } else {
            (LEFT, RIGHT)
        };
        let edge = |side: usize| seg.side_at(s, side).edge;
        let sign = f64::from(side);
        let row = |c: (usize, Cell)| ways.ways[c.0].rows[c.1.0];
        let mut w = self.new_walker(&ways, people, home.0, home.1);
        // Trẻ con và người già không đóng vai này: chọn người đi nhanh nhất trong bảng.
        let quick = |k: &usize| people.kinds[*k].fast;
        w.kind = (0..people.kinds.len()).max_by(|a, b| quick(a).total_cmp(&quick(b)))?;
        w.doing = Doing::Wait;
        w.heading = seg.curve.heading(s) - std::f64::consts::FRAC_PI_2 * sign;
        w.stray = Some(Stray {
            leg: Leg::Stand,
            speed: 1.2,
            kerb: seg.curve.at(row(home).s, sign * edge(near)),
            out: right_of(seg.curve.heading(s)) * -sign,
            width: edge(near) + edge(far),
            lift: [row(home).lift, row(over).lift],
            home,
            over,
        });
        Some(w)
    }

    /// Đổi việc người này đang làm. Tốc độ không vượt quá mức clip của model đi được.
    pub(in crate::traffic) fn send_stray(&mut self, id: u32, leg: Leg, speed: f64) {
        let kinds = &self.people.kinds;
        let found = self.people.list.iter_mut().find(|w| w.id == id);
        if let Some(w) = found
            && let Some(stray) = &mut w.stray
        {
            (stray.leg, stray.speed) = (leg, speed.min(kinds[w.kind].fast));
            w.blocked = 0.0;
        }
        self.dirty = true;
    }

    /// Cho người này về lại vỉa hè gần nhất rồi đi như thường. Còn đứng chờ thì đi luôn.
    pub(in crate::traffic) fn free_stray(&mut self, id: u32) {
        let found = self.people.list.iter().find(|w| w.id == id);
        let Some(stray) = found.and_then(|w| Some((w.stray.as_ref()?, w.at))) else {
            return;
        };
        let nearer = stray.0.beyond(stray.1) * 2.0 < stray.0.width;
        let leg = if nearer { Leg::Back } else { Leg::Over };
        self.send_stray(id, leg, 1.4);
    }

    /// Người này còn ở ngoài vỉa hè hay còn đang đóng vai không, và đã ra khỏi bó vỉa bao nhiêu mét.
    pub(in crate::traffic) fn stray_beyond(&self, id: u32) -> Option<f64> {
        let w = self.walker(id)?;
        Some(w.stray.as_ref()?.beyond(w.at))
    }

    /// Bắt đầu bước với tốc độ này thì bao lâu sau người ra tới mép bó vỉa, giây. Xe đỗ sát mép che tới đó nên đây là lúc người chơi thấy được.
    pub(in crate::traffic) fn stray_shows_after(&self, id: u32, speed: f64) -> f64 {
        let Some(w) = self.walker(id) else { return 0.0 };
        let far = -w.stray.as_ref().map_or(0.0, |s| s.beyond(w.at)).min(0.0);
        let v = speed.min(self.people.kinds[w.kind].fast);
        let run_up = v * v / (2.0 * PACE_CHANGE);
        if far > run_up {
            v / PACE_CHANGE + (far - run_up) / v
        } else {
            (2.0 * far / PACE_CHANGE).sqrt()
        }
    }

    /// Một nhịp của người này.
    pub(super) fn stray_on(&self, ways: &Ways, people: &People, w: &mut Walker) {
        let Some(mut stray) = w.stray.clone() else {
            return;
        };
        w.doing = if stray.on_road(w.at) {
            Doing::Cross
        } else {
            Doing::Wait
        };
        let Some(target) = stray.target(ways) else {
            w.v = (w.v - PACE_CHANGE * TICK).max(0.0);
            return;
        };
        let to = Vec3::new(target.x - w.at.x, 0.0, target.z - w.at.z);
        let left = to.length();
        if left < 0.02 {
            w.v = 0.0;
            match stray.leg {
                Leg::Back => self.settle_stray(ways, people, w, stray.home),
                Leg::Over => self.settle_stray(ways, people, w, stray.over),
                Leg::Stand | Leg::Out(_) => {}
            }
            return;
        }
        let ahead = to * (1.0 / left);
        // Chậm lại vừa kịp để đứng đúng chỗ.
        let want = stray.speed.min((2.0 * PACE_CHANGE * left).sqrt());
        w.v = want.clamp(w.v - PACE_CHANGE * TICK, w.v + PACE_CHANGE * TICK);
        let mut at = w.at + ahead * (w.v * TICK).min(left);
        at.y = stray.height(at);
        let pushes = |o: &Walker| {
            let now = flat_distance(o.at, at);
            now < super::ways::SHOULDERS + 0.01 && now < flat_distance(o.at, w.at)
        };
        let someone = around(people, w.id, at, 1.0).any(pushes);
        if someone || self.stray_is_run_over(w, &stray, at) {
            w.v = 0.0;
            w.blocked += TICK;
            if w.blocked > PATIENCE && !matches!(stray.leg, Leg::Out(_)) {
                w.blocked = 0.0;
                stray.leg = if stray.leg == Leg::Back {
                    Leg::Over
                } else {
                    Leg::Back
                };
                w.stray = Some(stray);
            }
        } else {
            w.at = at;
            w.blocked = 0.0;
        }
        let turn = wrap(heading_of(ahead) - w.heading);
        w.heading += turn.clamp(-TURN * TICK, TURN * TICK);
    }

    /// Không bước vào trước mũi xe không còn dừng kịp. Lúc mới bước xuống (`Leg::Out`) thì chỉ xét xe do máy lái: đây chính là chỗ luật được nới.
    fn stray_is_run_over(&self, w: &Walker, stray: &Stray, at: Vec3) -> bool {
        if matches!(stray.leg, Leg::Out(_)) {
            let into = |p: &super::super::Player| {
                let now = p.body.distance(at);
                now < RADIUS + TOUCH && now < p.body.distance(w.at)
            };
            return self.cars_run_over(w, at) || self.player.as_ref().is_some_and(into);
        }
        self.is_run_over(w, at)
    }

    /// Đã lên vỉa hè: từ đây là người đi bộ thường.
    fn settle_stray(&self, ways: &Ways, people: &People, w: &mut Walker, to: (usize, Cell)) {
        (w.way, w.cell) = to;
        w.at = ways.ways[to.0].point(to.1);
        w.stray = None;
        (w.next, w.go, w.asks) = (None, None, false);
        w.legs.clear();
        (w.blocked, w.waited, w.mark) = (0.0, 0.0, (w.at, self.time));
        self.choose_other_way(ways, people, w, Avoid::Nothing);
    }

    /// Chỗ mà những người này đang chắn hay sắp bước tới, trên mọi làn.
    pub(in crate::traffic) fn place_strays(&mut self) {
        for w in &self.people.list {
            let Some(stray) = &w.stray else { continue };
            let to = stray.target(&self.people.ways).unwrap_or(w.at);
            if !stray.on_road(w.at) && !stray.on_road(to) {
                continue;
            }
            for (path, slots) in self.map.paths.iter().zip(&mut self.slots) {
                let middle = path.curve.point(path.length() / 2.0);
                if flat_distance(middle, w.at) > path.length() / 2.0 + 30.0 {
                    continue;
                }
                let Some((u, x)) = beside_path(path, w.at, 20.0) else {
                    continue;
                };
                let there = x + (to - w.at).dot(right_of(path.curve.heading(u)));
                let room = RADIUS + 0.15;
                let across = (x.min(there) - room, x.max(there) + room);
                if across.0 > 2.2 || across.1 < -2.2 || u <= 0.0 || u >= path.length() {
                    continue;
                }
                let slot = Slot {
                    u,
                    half: RADIUS + 0.3,
                    lo: across.0,
                    hi: across.1,
                    wide: across,
                    soon: across,
                    v: 0.0,
                    slowing: 0.0,
                    who: Who::Walker {
                        asks: false,
                        soon: 0,
                    },
                };
                slots.insert(slots.partition_point(|s| s.u < u), slot);
            }
        }
    }

    /// Người này bước ra cách bó vỉa `beyond` mét thì mọi xe do máy lái có đường cắt qua đó, trừ vai diễn, còn dừng êm được, phanh không quá `brake`
    /// m/s². Xe ngược chiều mà người chưa ra tới làn của nó thì không tính: lúc đi tiếp sang bên kia người này tự xét lại (`is_run_over`).
    pub(in crate::traffic) fn all_can_stop(
        &self,
        id: u32,
        beyond: f64,
        brake: f64,
        but: &[Option<Actor>],
    ) -> bool {
        let Some((at, stray)) = self
            .walker(id)
            .and_then(|w| Some((w.at, w.stray.as_ref()?)))
        else {
            return false;
        };
        let to = stray.kerb + stray.out * beyond;
        let mut others = self
            .cars
            .iter()
            .filter(|c| !but.contains(&Some(Actor::Car(c.id))));
        others.all(|c| {
            let body = self.body(c);
            let (ahead, right) = (direction(body.heading), right_of(body.heading));
            let along = (to - body.at).dot(ahead);
            let sides = [(at - body.at).dot(right), (to - body.at).dot(right)];
            let wide = body.half_width + RADIUS + 0.5;
            let beside = sides[0].min(sides[1]) > wide || sides[0].max(sides[1]) < -wide;
            let gap = along - body.half_length - RADIUS - 1.0;
            let gone = along < -body.half_length - 0.5;
            beside || gone || along > 90.0 || c.v * c.v < 2.0 * brake * gap
        })
    }
}
