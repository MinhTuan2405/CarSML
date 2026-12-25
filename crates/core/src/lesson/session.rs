//! Một lượt tập: nhận trạng thái xe từng nhịp, xét điều kiện, dẫn các bước hướng dẫn.

use super::data::{Goal, InGear, Leg, Lesson, Limit};
use super::geometry::{Body, Part, Rect, flat_dot, turn};
use crate::road::yard::{CONE_RADIUS, Yard, axes};
use crate::vehicle::{EngineState, Selector, Vec3, VehicleState};

/// Chậm hơn mức này là đứng yên, m/s.
const STANDING: f64 = 0.05;
/// Đi ngược lại quá chừng này mới tính là đã đổi giữa tiến và lùi, để rung nhẹ lúc dừng không bị đếm, m.
const REVERSAL: f64 = 0.10;
/// Vật lý chặn xe ngay trước mặt vật cản, nên gần hơn mức này là đã chạm, m.
const TOUCHING: f64 = 0.03;
/// Đỗ cách ô không quá chừng này thì coi như định đỗ vào ô đó, m.
const AROUND_STALL: f64 = 1.0;

/// Trạng thái xe ở một nhịp.
#[derive(Clone, Copy, Debug)]
pub struct Observation {
    /// Giây từ nhịp trước.
    pub dt: f64,
    /// Giữa thân xe.
    pub position: Vec3,
    /// rad, 0 là -Z, dương là quay phải.
    pub heading: f64,
    /// m/s, âm là lùi.
    pub speed: f64,
    pub gear: InGear,
    /// Ở P, kéo phanh tay hoặc phanh đỗ đang giữ.
    pub parked: bool,
    pub engine_running: bool,
    pub stalled: bool,
}

impl Observation {
    pub fn of(s: &VehicleState, handbrake: f64, dt: f64) -> Self {
        Self {
            dt,
            position: s.pose.position,
            heading: -s.pose.yaw,
            speed: s.speed,
            gear: match (s.selector, s.gear) {
                (Selector::R, _) | (_, ..=-1) => InGear::Reverse,
                (Selector::P | Selector::N, _) => InGear::Neutral,
                _ => InGear::Forward,
            },
            parked: s.selector == Selector::P || handbrake > 0.5 || s.parking_brake,
            engine_running: s.engine == EngineState::Running,
            stalled: s.engine == EngineState::Stalled,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FaultKind {
    TouchCone,
    TouchLine,
    Hit,
    Rollback,
    Stalls,
    Time,
    DirectionChanges,
    Outside,
    /// Đỗ mà một góc xe còn ngoài ô.
    NotInside,
    /// Đỗ trong ô mà chéo hoặc ngược đầu.
    Crooked,
    WrongOrder,
}

impl FaultKind {
    pub fn name(self) -> &'static str {
        match self {
            Self::TouchCone => "touch_cone",
            Self::TouchLine => "touch_line",
            Self::Hit => "hit",
            Self::Rollback => "rollback",
            Self::Stalls => "stalls",
            Self::Time => "time",
            Self::DirectionChanges => "direction_changes",
            Self::Outside => "outside",
            Self::NotInside => "not_inside",
            Self::Crooked => "crooked",
            Self::WrongOrder => "wrong_order",
        }
    }
}

/// Vì sao trượt và ở đâu.
#[derive(Clone, Debug, PartialEq)]
pub struct Fault {
    pub kind: FaultKind,
    /// Tên vật liên quan trong dữ liệu sân, rỗng là không có.
    pub object: String,
    /// Số đo được và mức cho phép, đơn vị theo loại lỗi (cm, lần, giây, độ).
    pub value: f64,
    pub limit: f64,
    pub part: Option<Part>,
    pub at: Vec3,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Status {
    Running,
    Passed,
    Failed(Fault),
}

struct Line {
    id: String,
    rect: Rect,
}

struct Named {
    id: String,
    rect: Rect,
    heading: f64,
}

struct GateLine {
    id: String,
    center: Vec3,
    heading: f64,
    half: f64,
}

pub struct Session {
    lesson: Lesson,
    body: Body,
    stalls: Vec<Named>,
    lines: Vec<Line>,
    cones: Vec<(String, Vec3)>,
    gates: Vec<GateLine>,
    cars: Vec<Line>,
    status: Status,
    now: Now,
}

/// Những gì đã xảy ra từ đầu lượt.
#[derive(Clone, Debug, Default)]
struct Now {
    last: Option<Observation>,
    time: f64,
    still: f64,
    /// Quãng đã đi theo hướng đầu xe, m, và điểm xa nhất từng tới kể từ lần lùi có chủ ý cuối.
    travel: f64,
    furthest: f64,
    /// Chiều đang đi (1 tiến, -1 lùi, 0 chưa đi) và điểm xa nhất theo chiều đó.
    way: i32,
    turning_point: f64,
    changes: u32,
    stalls: u32,
    legs: usize,
    wrong_order: Option<String>,
    step: usize,
    cones: Vec<usize>,
}

impl Session {
    /// Lỗi khi bài nhắc tới vật không có trong sân, mỗi lỗi một dòng.
    pub fn new(lesson: Lesson, yard: &Yard, body: Body) -> Result<Self, String> {
        let stalls = yard.stalls.iter().map(|s| Named {
            id: s.id.clone(),
            rect: Rect::new(s.center, s.heading, s.half),
            heading: s.heading,
        });
        let lines = yard.lines.iter().flat_map(|l| {
            l.points.windows(2).map(|w| Line {
                id: l.id.clone(),
                rect: Rect::along(w[0], w[1], l.width),
            })
        });
        let gates = yard.gates.iter().map(|g| GateLine {
            id: g.id.clone(),
            center: g.center,
            heading: g.heading,
            half: g.half,
        });
        let cars = yard.cars.iter().map(|c| Line {
            id: c.name.clone(),
            rect: Rect::new(c.at, c.heading, [c.size[0] / 2.0, c.size[2] / 2.0]),
        });
        let out = Self {
            body,
            stalls: stalls.collect(),
            lines: lines.collect(),
            cones: yard.cones.iter().map(|c| (c.row.clone(), c.at)).collect(),
            gates: gates.collect(),
            cars: cars.collect(),
            status: Status::Running,
            now: Now::default(),
            lesson,
        };
        let missing = out.missing();
        if missing.is_empty() {
            Ok(out)
        } else {
            Err(format!("sân tập không có: {}", missing.join(", ")))
        }
    }

    fn missing(&self) -> Vec<String> {
        let l = &self.lesson;
        let mut areas: Vec<&String> = l.target.iter().collect();
        let mut gates = Vec::new();
        for leg in &l.course {
            match leg {
                Leg::Gate(id) => gates.push(id),
                Leg::Stop { area, .. } => areas.push(area),
            }
        }
        for goal in l
            .success
            .iter()
            .chain(l.steps.iter().flat_map(|s| &s.until))
        {
            if let Goal::InStall { stall, .. } = goal {
                areas.push(stall);
            }
        }
        let mut lines = Vec::new();
        for limit in &l.failure {
            match limit {
                Limit::ParkedBadly { stall, .. } => areas.push(stall),
                Limit::TouchLine { lines: list } => lines.extend(list),
                _ => {}
            }
        }
        areas.retain(|id| self.stall(id).is_none());
        gates.retain(|id| !self.gates.iter().any(|g| g.id == **id));
        lines.retain(|id| !self.lines.iter().any(|x| x.id == **id));
        areas
            .into_iter()
            .map(|id| format!("ô \"{id}\""))
            .chain(gates.into_iter().map(|id| format!("cổng \"{id}\"")))
            .chain(lines.into_iter().map(|id| format!("vạch \"{id}\"")))
            .collect()
    }

    pub fn lesson(&self) -> &Lesson {
        &self.lesson
    }

    pub fn status(&self) -> &Status {
        &self.status
    }

    /// Bước hướng dẫn đang hiện.
    pub fn step_index(&self) -> usize {
        self.now.step
    }

    /// Số chặng của `course` đã xong.
    pub fn legs_done(&self) -> usize {
        self.now.legs
    }

    /// Các cọc đã bị chạm, theo thứ tự trong `Yard::cones`.
    pub fn cones_hit(&self) -> &[usize] {
        &self.now.cones
    }

    pub fn seconds(&self) -> f64 {
        self.now.time
    }

    /// Làm lại từ đầu.
    pub fn restart(&mut self) {
        self.now = Now::default();
        self.status = Status::Running;
    }

    /// Có kết quả rồi thì giữ nguyên cho tới `restart`.
    pub fn advance(&mut self, o: &Observation) -> &Status {
        if self.status != Status::Running {
            return &self.status;
        }
        let car = Rect::new(
            o.position,
            o.heading,
            [self.body.width / 2.0, self.body.length / 2.0],
        );
        self.follow(o, &car);
        let fault = self
            .lesson
            .failure
            .iter()
            .find_map(|limit| self.broken(limit, o, &car));
        if let Some(fault) = fault {
            self.status = Status::Failed(fault);
            return &self.status;
        }
        while let Some(step) = self.lesson.steps.get(self.now.step) {
            let last = self.now.step + 1 == self.lesson.steps.len();
            let done = !step.until.is_empty() && step.until.iter().all(|g| self.met(g, o, &car));
            if last || !done {
                break;
            }
            self.now.step += 1;
        }
        if self.lesson.success.iter().all(|g| self.met(g, o, &car)) {
            self.status = Status::Passed;
        }
        &self.status
    }

    /// Cập nhật các số đếm.
    fn follow(&mut self, o: &Observation, car: &Rect) {
        let before = self.now.last.replace(*o);
        self.now.time += o.dt;
        self.now.still = if o.speed.abs() < STANDING {
            self.now.still + o.dt
        } else {
            0.0
        };
        if o.stalled && !before.is_some_and(|b| b.stalled) {
            self.now.stalls += 1;
        }
        if let Some(b) = before {
            self.now.travel += flat_dot(o.position - b.position, axes(o.heading).0);
        }
        self.count_changes();
        self.now.furthest = if o.gear == InGear::Reverse {
            self.now.travel
        } else {
            self.now.furthest.max(self.now.travel)
        };
        for (i, (_, at)) in self.cones.iter().enumerate() {
            if car.distance(*at) < CONE_RADIUS && !self.now.cones.contains(&i) {
                self.now.cones.push(i);
            }
        }
        self.follow_course(before.as_ref(), o, car);
    }

    fn count_changes(&mut self) {
        let n = &mut self.now;
        if n.way == 0 {
            if n.travel.abs() > REVERSAL {
                n.way = if n.travel > 0.0 { 1 } else { -1 };
                n.turning_point = n.travel;
            }
            return;
        }
        let ahead = (n.travel - n.turning_point) * f64::from(n.way);
        if ahead > 0.0 {
            n.turning_point = n.travel;
        } else if ahead < -REVERSAL {
            n.way = -n.way;
            n.turning_point = n.travel;
            n.changes += 1;
        }
    }

    fn follow_course(&mut self, before: Option<&Observation>, o: &Observation, car: &Rect) {
        let done = |leg: &Leg| match leg {
            Leg::Gate(id) => before.is_some_and(|b| self.crossed(id, b, o)),
            Leg::Stop { area, seconds } => {
                self.now.still >= *seconds
                    && self
                        .stall(area)
                        .is_some_and(|s| outside_corner(&s.rect, car).is_none())
            }
        };
        let Some(leg) = self.lesson.course.get(self.now.legs) else {
            return;
        };
        if done(leg) {
            self.now.legs += 1;
            return;
        }
        let early = self.lesson.course[self.now.legs + 1..]
            .iter()
            .find(|later| done(later));
        if early.is_some() && self.now.wrong_order.is_none() {
            let id = match leg {
                Leg::Gate(id) | Leg::Stop { area: id, .. } => id.clone(),
            };
            self.now.wrong_order = Some(id);
        }
    }

    /// Giữa thân xe vừa qua cổng theo chiều của cổng, đầu xe cũng hướng theo chiều đó.
    fn crossed(&self, id: &str, before: &Observation, o: &Observation) -> bool {
        self.gates.iter().filter(|g| g.id == id).any(|g| {
            let (ahead, right) = axes(g.heading);
            let depth = |p: Vec3| flat_dot(p - g.center, ahead);
            depth(before.position) < 0.0
                && depth(o.position) >= 0.0
                && flat_dot(o.position - g.center, right).abs() <= g.half
                && turn(o.heading - g.heading).abs() < std::f64::consts::FRAC_PI_2
        })
    }

    fn stall(&self, id: &str) -> Option<&Named> {
        self.stalls.iter().find(|s| s.id == id)
    }

    fn met(&self, goal: &Goal, o: &Observation, car: &Rect) -> bool {
        match goal {
            Goal::InStall { stall, angle_deg } => self.stall(stall).is_some_and(|s| {
                outside_corner(&s.rect, car).is_none()
                    && turn(o.heading - s.heading).abs() <= angle_deg.to_radians()
            }),
            Goal::Still { seconds } => self.now.still >= *seconds,
            Goal::Parked {} => o.parked,
            Goal::EngineRunning {} => o.engine_running,
            Goal::Gear { is } => o.gear == *is,
            Goal::Course { legs } => self.now.legs >= legs.unwrap_or(self.lesson.course.len()),
            Goal::Near { at, radius } => {
                (o.position.x - at[0]).hypot(o.position.z - at[1]) <= *radius
            }
        }
    }

    fn broken(&self, limit: &Limit, o: &Observation, car: &Rect) -> Option<Fault> {
        let n = &self.now;
        let fault = |kind, value: f64, limit: f64| Fault {
            kind,
            object: String::new(),
            value,
            limit,
            part: None,
            at: o.position,
        };
        let touch = |kind, object: &str, at: Vec3| Fault {
            object: object.into(),
            part: Some(car.part_near(at)),
            at,
            ..fault(kind, 0.0, 0.0)
        };
        let count = |kind, value: u32, most: u32| {
            (value > most).then(|| fault(kind, f64::from(value), f64::from(most)))
        };
        match limit {
            Limit::TouchCone {} => {
                let (row, at) = &self.cones[*n.cones.first()?];
                Some(touch(FaultKind::TouchCone, row, *at))
            }
            Limit::TouchLine { lines } => {
                let hit = self
                    .lines
                    .iter()
                    .find(|l| lines.contains(&l.id) && car.meets(&l.rect, 0.0))?;
                Some(touch(FaultKind::TouchLine, &hit.id, car.contact(&hit.rect)))
            }
            Limit::Hit {} => {
                let hit = self.cars.iter().find(|c| car.meets(&c.rect, TOUCHING))?;
                Some(touch(FaultKind::Hit, &hit.id, car.contact(&hit.rect)))
            }
            Limit::Rollback { cm } => {
                let back = (n.furthest - n.travel) * 100.0;
                (back > *cm).then(|| fault(FaultKind::Rollback, back, *cm))
            }
            Limit::Stalls { most } => count(FaultKind::Stalls, n.stalls, *most),
            Limit::Time { seconds } => {
                (n.time > *seconds).then(|| fault(FaultKind::Time, n.time, *seconds))
            }
            Limit::DirectionChanges { most } => {
                count(FaultKind::DirectionChanges, n.changes, *most)
            }
            Limit::Outside {
                area: [x0, z0, x1, z1],
            } => {
                let p = o.position;
                let inside = (*x0..=*x1).contains(&p.x) && (*z0..=*z1).contains(&p.z);
                (!inside).then(|| fault(FaultKind::Outside, 0.0, 0.0))
            }
            Limit::ParkedBadly {
                stall,
                angle_deg,
                seconds,
            } => {
                let s = self.stall(stall)?;
                if n.still < *seconds || !o.parked || s.rect.distance(o.position) > AROUND_STALL {
                    return None;
                }
                let angle = turn(o.heading - s.heading).to_degrees().abs();
                let corner = outside_corner(&s.rect, car);
                // Chéo quá mức thì nói chéo trước: góc thò ra ngoài thường là vì thế.
                if angle > *angle_deg {
                    Some(Fault {
                        object: stall.clone(),
                        ..fault(FaultKind::Crooked, angle, *angle_deg)
                    })
                } else {
                    let (part, at, out) = corner?;
                    Some(Fault {
                        object: stall.clone(),
                        part: Some(part),
                        at,
                        ..fault(FaultKind::NotInside, out * 100.0, 0.0)
                    })
                }
            }
            Limit::WrongOrder {} => {
                let id = n.wrong_order.as_ref()?;
                Some(Fault {
                    object: id.clone(),
                    ..fault(FaultKind::WrongOrder, 0.0, 0.0)
                })
            }
        }
    }
}

/// Góc thân xe nằm ngoài ô xa nhất: góc nào, ở đâu, xa bao nhiêu mét.
fn outside_corner(stall: &Rect, car: &Rect) -> Option<(Part, Vec3, f64)> {
    Part::CORNERS
        .into_iter()
        .zip(car.corners())
        .map(|(part, p)| (part, p, stall.distance(p)))
        .filter(|c| c.2 > 0.0)
        .max_by(|a, b| a.2.total_cmp(&b.2))
}
