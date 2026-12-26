//! Tình huống bất ngờ (mục 41 "Đột ngột nhưng luôn có khoảng phản ứng"): một kịch bản là dữ liệu, máy ở đây chỉ xét điều kiện, giao vai, làm từng bước
//! rồi trả vai về dòng xe thường. Định dạng ở data/scenarios/README.md.
//!
//! - **Không bao giờ không thể tránh**: trước khi bắt đầu, tính xem người chơi cứ chạy, hay cứ tăng tốc, như đang làm thêm `reaction` giây rồi mới phanh có kịp không
//!   (`margin.rs`, mức phanh lấy từ thông số xe). Không kịp thì không bắt đầu.
//! - **Tái hiện được**: dãy ngẫu nhiên riêng theo seed, cùng nhịp với giao thông; mọi trạng thái nằm trong `TrafficSnapshot`.
//! - **Không hiện ra trước mắt**: xe lấy từ dòng xe đang chạy; người hiện ra sau xe đỗ khi người chơi còn xa hơn tầm người được hiện ra.
//! - Mỗi lúc một tình huống, cách nhau ít nhất `rhythm.apart` giây.
//!
//! Vai diễn được làm điều xe thường không làm, và chỉ vai diễn: tạt vào sát đầu người chơi, có khi không báo trước (`lanes::cut_in`), chết máy giữa làn,
//! bước xuống ngoài chỗ qua đường (`walkers/stray.rs`). Mọi xe khác giữ đúng luật của chúng.

mod actors;
pub mod data;
pub mod margin;

pub use actors::Act;
pub use data::{Action, Book, Case, Do, End, LEAST_REACTION, Parked, Place, Role, Trigger};

use super::sim::{Event, TICK, Traffic};
use super::spawn::Random;
use crate::road::LaneId;
use crate::road::curve::{direction, right_of};
use margin::Threat;
use serde::{Deserialize, Serialize};
use std::sync::Arc;

/// Trộn vào seed để dãy ngẫu nhiên của tình huống khác dãy của xe và của người.
const SCENES: u64 = 0x7475_7068;
/// Người chơi đổi vận tốc hơn mức này, m/s², là đang phanh; lệch ngang hơn mức này, m/s, là đang sang làn `[ước]`.
const BRAKING: f64 = 1.5;
const SIDEWAYS: f64 = 0.5;
/// Không xe nào của người chơi tăng tốc quá mức này, m/s²; hơn là do vừa đâm hay vừa được đặt vào chỗ khác `[ước]`.
const HARDEST_PULL: f64 = 6.0;
/// Không có file thông số xe thì tính người chơi phanh được chừng này, m/s² `[ước]`.
const USUAL_BRAKE: f64 = 7.0;
/// Người chuẩn bị bước xuống mà người chơi chưa tới sau chừng này giây thì thôi.
const LONGEST_WAIT: f64 = 40.0;
/// Đang chờ mà hỏng chuyện thì chừng này giây sau mới xét lại.
const TRY_AGAIN: f64 = 10.0;
/// Xe tạt sang mà không xi nhan: đi được chừng này phần thời gian sang làn thì nhìn ra được `[ước]`.
const DRIFT_SEEN: f64 = 0.25;
/// Xe máy thì dời ngang theo cách riêng của nó (`bike.rs`): chừng này giây mới lệch được nửa mét, đủ để nhìn ra.
const BIKE_DRIFT_SEEN: f64 = 1.0;

/// Ai đang đóng một vai.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Actor {
    Car(u32),
    Person(u32),
}

/// Một tình huống đang diễn ra, hay đang chờ đúng lúc.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Run {
    /// Số thứ tự trong `Book::cases` và `Case::places`.
    pub case: usize,
    pub place: usize,
    /// Theo thứ tự `Case::roles`; vai xe còn trống trong lúc chờ.
    pub actors: Vec<Option<Actor>>,
    /// Lúc bắt đầu, giây đồng hồ giao thông; trống là đang chờ.
    pub began: Option<f64>,
    /// Bắt đầu chờ từ lúc nào.
    since: f64,
    /// Bước kế tiếp.
    step: usize,
    /// Tốc độ người chơi lúc bắt đầu.
    speed: f64,
}

/// Người chơi đang ở đâu, nhìn theo làn.
#[derive(Clone, Copy, Debug)]
struct Me {
    lane: LaneId,
    path: usize,
    /// Tâm xe dọc làn, và lệch khỏi tim làn.
    u: f64,
    x: f64,
    s: f64,
    v: f64,
    /// Đang tăng tốc bao nhiêu, m/s²; đang chậm lại thì tính là 0.
    pull: f64,
    half: f64,
    half_width: f64,
}

/// Phần lưu được.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SceneState {
    pub on: bool,
    run: Option<Run>,
    random: Random,
    /// Chưa bắt đầu tình huống nào trước lúc này.
    next_at: f64,
    /// Lần tới chỗ này đã rút được số nào, theo từng cách và từng chỗ; trống là người chơi đang ở ngoài.
    drawn: Vec<Vec<Option<f64>>>,
    /// Chỉ diễn các cách này, bỏ qua `chance`, `after` và nhịp. Cho `--scenario`, bài học, bài thử.
    forced: Vec<usize>,
    /// Xi nhan của người chơi: -1 trái, 1 phải.
    pub signal: i32,
    /// Các cách đã diễn trong chuyến, theo thứ tự, và lúc bắt đầu.
    played: Vec<(usize, f64)>,
}

pub(super) struct Scene {
    pub book: Option<Arc<Book>>,
    /// Người chơi phanh được tới đâu, m/s².
    pub brake: f64,
    pub state: SceneState,
}

impl Default for Scene {
    fn default() -> Self {
        Self {
            book: None,
            brake: USUAL_BRAKE,
            state: SceneState::new(0, 0.0, None),
        }
    }
}

impl SceneState {
    fn new(seed: u64, time: f64, book: Option<&Book>) -> Self {
        let places = |c: &Case| vec![None; c.places.len()];
        Self {
            on: true,
            run: None,
            random: Random::new(seed ^ SCENES),
            next_at: time + book.map_or(0.0, |b| b.rhythm.first),
            drawn: book.map_or(Vec::new(), |b| b.cases.iter().map(places).collect()),
            forced: Vec::new(),
            signal: 0,
            played: Vec::new(),
        }
    }

    /// Có dùng được với bảng tình huống này không.
    pub(super) fn fits(&self, book: Option<&Book>) -> bool {
        let cases = book.map_or(&[][..], |b| &b.cases);
        self.drawn.len() == cases.len()
            && self
                .drawn
                .iter()
                .zip(cases)
                .all(|(d, c)| d.len() == c.places.len())
            && self.forced.iter().all(|&c| c < cases.len())
            && self.played.iter().all(|p| p.0 < cases.len())
            && self.run.as_ref().is_none_or(|r| {
                cases.get(r.case).is_some_and(|c| {
                    r.place < c.places.len()
                        && r.actors.len() == c.roles.len()
                        && r.step <= c.steps.len()
                })
            })
    }
}

impl Traffic {
    /// Đưa bảng tình huống của mạng này vào. `brake`: mức phanh dùng để tính của xe người chơi (`margin::usable_brake`). Gọi trước `clear`, `populate`.
    pub fn open_scenarios(&mut self, book: Arc<Book>, brake: f64) {
        let on = self.scene.state.on;
        self.scene.state = SceneState::new(0, self.time, Some(&book));
        self.scene.state.on = on;
        (self.scene.book, self.scene.brake) = (Some(book), brake);
    }

    pub fn scenario_book(&self) -> Option<&Arc<Book>> {
        self.scene.book.as_ref()
    }

    /// Bật tắt tình huống. Tắt giữa chừng thì tình huống đang diễn vẫn đi tới hết, để không ai kẹt lại giữa đường.
    pub fn set_scenarios(&mut self, on: bool) {
        self.scene.state.on = on;
    }

    pub fn scenarios_on(&self) -> bool {
        self.scene.state.on
    }

    /// Xi nhan của người chơi, cho điều kiện `action`.
    pub fn set_player_signal(&mut self, signal: i32) {
        self.scene.state.signal = signal;
    }

    /// Tình huống đang diễn ra hay đang chờ.
    pub fn scenario(&self) -> Option<&Run> {
        self.scene.state.run.as_ref()
    }

    /// Các cách đã diễn từ lúc `clear`.
    pub fn scenarios_played(&self) -> &[(usize, f64)] {
        &self.scene.state.played
    }

    pub(super) fn reset_scenes(&mut self, seed: u64, time: f64) {
        let on = self.scene.state.on;
        self.scene.state = SceneState::new(seed, time, self.scene.book.as_deref());
        self.scene.state.on = on;
    }

    /// Chỉ diễn các cách này, ngay lần đầu đủ điều kiện, rồi thôi.
    pub fn force_scenario(&mut self, cases: Vec<usize>) {
        self.scene.state.forced = cases;
    }

    /// Một nhịp của tình huống. Gọi khi `slots` đã đúng với chỗ hiện tại.
    pub(super) fn direct(&mut self) {
        let Some(book) = self.scene.book.clone() else {
            return;
        };
        let me = self.me();
        match self.scene.state.run.take() {
            None => self.look_for_a_start(&book, me),
            Some(run) if run.began.is_none() => self.wait_for_the_moment(&book, run, me),
            Some(run) => self.play_on(&book, run, me),
        }
    }

    fn me(&self) -> Option<Me> {
        let player = self.player?;
        let place = self.net.locate(player.body.at, Some(player.body.heading))?;
        let lane = place.lane.filter(|_| place.junction.is_none())?;
        let path = self.map.lane(lane)?;
        let curve = &self.map.paths[path].curve;
        let u = self.map.paths[path].at_station(place.s);
        let along = direction(curve.heading(u));
        // Đang chạy ngược chiều hay quay ngang thì không phải lúc.
        if direction(player.body.heading).dot(along) < 0.9 {
            return None;
        }
        Some(Me {
            lane,
            path,
            u,
            x: (player.body.at - curve.point(u)).dot(right_of(curve.heading(u))),
            s: place.s,
            v: player.velocity.dot(along).max(0.0),
            pull: self.player_was.map_or(0.0, |was| {
                ((player.velocity - was).dot(along) / TICK).clamp(0.0, HARDEST_PULL)
            }),
            half: player.body.half_length,
            half_width: player.body.half_width,
        })
    }

    /// Người chơi vừa làm việc này.
    fn has_done(&self, action: Action, me: &Me) -> bool {
        let signal = self.scene.state.signal;
        match action {
            Action::SignalLeft => signal < 0,
            Action::SignalRight => signal > 0,
            Action::Brake => {
                let now = self.player.map_or(0.0, |p| p.velocity.length());
                let was = self.player_was.map_or(now, |v| v.length());
                (was - now) / TICK > BRAKING
            }
            Action::ChangeLane => self.player.is_some_and(|p| {
                let curve = &self.map.paths[me.path].curve;
                p.velocity.dot(right_of(curve.heading(me.u))).abs() > SIDEWAYS
            }),
        }
    }

    fn look_for_a_start(&mut self, book: &Book, me: Option<Me>) {
        let forced = self.scene.state.forced.clone();
        let mut open: Vec<(f64, usize, usize)> = Vec::new();
        for (c, case) in book.cases.iter().enumerate() {
            let tired = self.scene.state.played.iter().any(|(old, at)| {
                book.cases[*old].scenario == case.scenario && self.time < at + book.rhythm.again
            });
            for (p, place) in case.places.iter().enumerate() {
                let here = me
                    .is_some_and(|m| m.lane == place.lane && m.s >= place.from && m.s <= place.to);
                let state = &mut self.scene.state;
                let drawn = &mut state.drawn[c][p];
                if !here {
                    *drawn = None;
                    continue;
                }
                // Rút số một lần cho mỗi lần tới chỗ này, kể cả khi chưa tới lượt: đổi nhịp thì không đổi các số sau.
                let number = *drawn.get_or_insert_with(|| state.random.unit());
                if forced.contains(&c)
                    || (forced.is_empty() && !tired && number < case.trigger.chance)
                {
                    open.push((number, c, p));
                }
            }
        }
        let state = &self.scene.state;
        let ready = state.on && self.time >= state.next_at || !forced.is_empty();
        // Nhịp đầu tiên thấy người chơi thì chưa biết họ có đang tăng tốc không.
        let Some(me) = me.filter(|_| ready && self.player_was.is_some()) else {
            return;
        };
        open.sort_by(|a, b| a.0.total_cmp(&b.0));
        for (_, c, p) in open {
            let case = &book.cases[c];
            let t = &case.trigger;
            let kmh = me.v * 3.6;
            let fits = (t.speed_kmh[0]..=t.speed_kmh[1]).contains(&kmh)
                && (!forced.is_empty() || self.tick as f64 * TICK >= t.after)
                && t.action.is_none_or(|a| self.has_done(a, &me));
            if fits && self.prepare(case, c, p, &me) {
                return;
            }
        }
    }

    /// Giao vai. Có người thì người ra đứng chờ trước, chưa thì bắt đầu ngay khi có đủ xe.
    fn prepare(&mut self, case: &Case, c: usize, p: usize, me: &Me) -> bool {
        let mut run = Run {
            case: c,
            place: p,
            actors: vec![None; case.roles.len()],
            began: None,
            since: self.time,
            step: 0,
            speed: me.v,
        };
        let Some(at) = case.places[p].at else {
            return self.start(case, run, me);
        };
        // Vai xe phải có sẵn xe hợp, không thì để dành chỗ này cho cách khác.
        let suits = case.roles.iter().all(|r| match r {
            Role::Person {} => true,
            _ => self.find_car(r, me).is_some(),
        });
        if !suits {
            return false;
        }
        let lane = case.places[p].lane;
        let Some(id) = self.add_stray(lane.segment, at, lane.lane > 0) else {
            return false;
        };
        for (actor, role) in run.actors.iter_mut().zip(&case.roles) {
            if role.is_person() {
                *actor = Some(Actor::Person(id));
            }
        }
        self.scene.state.run = Some(run);
        true
    }

    /// Người đã đứng sau xe đỗ: chờ tới lúc người chơi còn vừa đủ thời gian.
    fn wait_for_the_moment(&mut self, book: &Book, run: Run, me: Option<Me>) {
        let case = &book.cases[run.case];
        let place = case.places[run.place];
        let on_the_way = me.filter(|m| {
            m.lane == place.lane && m.u < at_line(self, m, place.at.unwrap_or(m.s)) - m.half
        });
        let late = self.time - run.since > LONGEST_WAIT;
        if let Some(me) = on_the_way.filter(|_| !late)
            && self.missed(case, &run, &me) == Some(false)
        {
            let speed = case.trigger.speed_kmh;
            let speed = (speed[0]..=speed[1]).contains(&(me.v * 3.6));
            if !speed || !self.start(case, run.clone(), &me) {
                self.scene.state.run = Some(run);
            }
            return;
        }
        self.give_up(run);
    }

    /// Đã lỡ lúc chưa: người chơi tới gần hơn mức còn tránh được. Trống là không còn người chờ.
    fn missed(&self, case: &Case, run: &Run, me: &Me) -> Option<bool> {
        let at = case.places[run.place].at?;
        let there = run.actors.iter().flatten();
        let mut people = there.filter_map(|a| match a {
            Actor::Person(id) => Some(self.stray_beyond(*id)),
            Actor::Car(_) => None,
        });
        people.next()??;
        let gap = at_line(self, me, at) - me.u - me.half;
        // Đang tăng tốc thì chưa phải là lỡ: chờ họ thôi đạp ga, `start` tự xét lại.
        let left = Threat::standing(gap).leeway((me.v, 0.0), self.scene.brake);
        Some(left - self.cue(case, run) < case.reaction)
    }

    /// Từ lúc bắt đầu tới dấu hiệu đầu tiên mà người chơi nhìn thấy được, giây: đèn của xe, xe bắt đầu lấn sang, hay người ló ra khỏi xe đỗ.
    fn cue(&self, case: &Case, run: &Run) -> f64 {
        let with_car = case.roles.iter().any(|r| !r.is_person());
        let seen = |s: &data::Step| {
            let ahead = matches!(case.roles[s.who], Role::CarAhead { .. });
            match s.act {
                // Xi nhan không tính: xe bên báo sang làn chưa phải là nguy hiểm.
                Do::Hazard {} => Some(s.at),
                Do::Brake { .. } if ahead => Some(s.at),
                Do::CutIn { .. } if matches!(case.roles[s.who], Role::BikeAtKerb { .. }) => {
                    Some(s.at + BIKE_DRIFT_SEEN)
                }
                Do::CutIn { seconds } => Some(s.at + DRIFT_SEEN * seconds),
                Do::Walk { speed, .. } if !with_car => match run.actors[s.who] {
                    Some(Actor::Person(id)) => Some(s.at + self.stray_shows_after(id, speed)),
                    _ => Some(s.at),
                },
                _ => None,
            }
        };
        let times = case.steps.iter().filter_map(seen);
        times.min_by(f64::total_cmp).unwrap_or(0.0)
    }

    fn give_up(&mut self, run: Run) {
        self.release(&run);
        // Đừng thử lại ngay ở chính chỗ này.
        self.scene.state.drawn[run.case][run.place] = Some(1.0);
        self.scene.state.next_at = self.scene.state.next_at.max(self.time + TRY_AGAIN);
    }

    /// Đủ vai, đủ thời gian cho người chơi thì bắt đầu ngay ở nhịp này. False là chưa.
    fn start(&mut self, case: &Case, mut run: Run, me: &Me) -> bool {
        let line = case.places[run.place].at.map(|at| at_line(self, me, at));
        let mut threat =
            line.map(|l| Threat::standing(l - me.u - me.half - super::walkers::ways::RADIUS));
        for (r, role) in case.roles.iter().enumerate() {
            if role.is_person() {
                continue;
            }
            let Some((id, gap)) = self.find_car(role, me) else {
                return false;
            };
            let Some(car) = self.car(id) else {
                return false;
            };
            run.actors[r] = Some(Actor::Car(id));
            let steps = case.steps.iter().filter(|s| s.who == r);
            let braking = steps.filter_map(|s| match s.act {
                Do::Brake { rate, share } => Some((s.at, rate, share)),
                _ => None,
            });
            let (delay, rate, share) = braking.clone().next().unwrap_or((0.0, 0.0, 1.0));
            // Xe này phải tự dừng được trước người bước xuống.
            if let Some(line) = line {
                let room = line - me.u - me.half - gap - 2.0 * self.body(car).half_length;
                let need = car.v * delay + car.v * car.v / (2.0 * rate.max(0.1));
                if room < need + 2.0 || room > need + 9.0 {
                    return false;
                }
            }
            threat = Some(Threat {
                gap,
                v: car.v,
                delay,
                rate,
                to: (share * me.v).min(car.v),
            });
        }
        let Some(threat) = threat else { return false };
        // Phải kịp cả khi họ cứ đạp ga như bây giờ; còn bất ngờ thì phải đủ bất ngờ cả khi họ thôi tăng tốc.
        let cue = self.cue(case, &run);
        let left = |pull: f64| threat.leeway((me.v, pull), self.scene.brake) - cue;
        if left(me.pull) < case.reaction || left(0.0) > case.within {
            return false;
        }
        if case.trigger.clear_ahead && !line.is_none_or(|l| self.is_clear_to(me, l)) {
            return false;
        }
        if !self.others_have_room(case, &run, me) {
            return false;
        }
        (run.began, run.speed) = (Some(self.time), me.v);
        let event = Event::Scenario {
            case: run.case,
            place: run.place,
            ended: false,
        };
        self.events.push(event);
        self.scene.state.played.push((run.case, self.time));
        self.scene.state.forced.clear();
        for actor in run.actors.iter().flatten() {
            if let Actor::Car(id) = actor {
                self.cast(*id);
            }
        }
        self.do_steps(case, &mut run);
        self.scene.state.run = Some(run);
        true
    }

    fn do_steps(&mut self, case: &Case, run: &mut Run) {
        let began = run.began.unwrap_or(self.time);
        while let Some(step) = case.steps.get(run.step) {
            if self.time - began < step.at - 1e-9 {
                return;
            }
            if let Some(actor) = run.actors[step.who]
                && !self.act(actor, step.act, run.speed)
            {
                // Chưa làm được ngay (làn bên vừa có xe máy): nhịp sau thử lại.
                return;
            }
            run.step += 1;
        }
    }

    fn play_on(&mut self, book: &Book, mut run: Run, me: Option<Me>) {
        let case = &book.cases[run.case];
        self.do_steps(case, &mut run);
        let time = self.time - run.began.unwrap_or(self.time);
        let actors = || run.actors.iter().flatten();
        let waiting =
            actors().any(|a| matches!(a, Actor::Person(id) if self.stray_beyond(*id).is_some()));
        let passed = case.end.passed.is_none_or(|far| {
            let ahead = |id: u32| {
                let (Some(car), Some(player)) = (self.car(id), self.player) else {
                    return false;
                };
                let body = self.body(car);
                (body.at - player.body.at).dot(direction(body.heading)) > -far
            };
            me.is_none() || !actors().any(|a| matches!(a, Actor::Car(id) if ahead(*id)))
        });
        let steps_done = run.step == case.steps.len();
        let over = (time >= case.end.least && steps_done && passed) || time >= case.end.most;
        if over && !waiting {
            self.release(&run);
            self.scene.state.next_at = self.time + book.rhythm.apart;
            self.events.push(Event::Scenario {
                case: run.case,
                place: run.place,
                ended: true,
            });
            return;
        }
        if time >= case.end.most {
            // Hết giờ mà người còn dưới đường: đi về vỉa hè gần nhất.
            for actor in run.actors.iter().flatten() {
                if let Actor::Person(id) = actor
                    && (time - TICK) < case.end.most
                {
                    self.free_stray(*id);
                }
            }
        }
        self.scene.state.run = Some(run);
    }
}

/// Lý trình `at` của đoạn ở chỗ nào dọc làn người chơi đang đi.
fn at_line(t: &Traffic, me: &Me, at: f64) -> f64 {
    t.map.paths[me.path].at_station(at)
}
