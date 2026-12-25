//! Bảo vệ: V06-01 "năm bài đều đạt được, trượt được và tập lại được", phần luật; mục 40 (trường của bài học).
//! Mỗi điều kiện một ca nhỏ; mỗi bài trong `data/lessons/` một lượt đạt và một lượt trượt trên quỹ đạo tính sẵn: xe đi theo cung
//! tròn và đường thẳng của cầu sau, không qua vật lý xe. Lái bằng xe thật thì xem bài Godot `lessons`.

mod road_common;

use carsml_core::lesson::{
    Body, Fault, FaultKind, InGear, Lesson, Observation, Part, Session, Status,
};
use carsml_core::road::Network;
use carsml_core::road::yard::axes;
use carsml_core::vehicle::{Vec3, VehicleSpec};
use std::path::PathBuf;
use std::sync::OnceLock;

const DT: f64 = 1.0 / 60.0;

fn data(path: &str) -> String {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../data")
        .join(path);
    std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{path:?}: {e}"))
}

fn yard() -> &'static Network {
    static NET: OnceLock<Network> = OnceLock::new();
    NET.get_or_init(|| road_common::load("san_tap"))
}

fn spec() -> VehicleSpec {
    VehicleSpec::from_toml(&data("vehicles/sedan_d.toml")).unwrap()
}

/// Xe đi theo cung tròn của cầu sau.
struct Learner {
    session: Session,
    rear: Vec3,
    heading: f64,
    /// Từ cầu sau tới giữa thân xe.
    to_center: f64,
    gear: InGear,
    parked: bool,
    stalled: bool,
}

impl Learner {
    fn new(lesson: Lesson) -> Self {
        let spec = spec();
        let b = &spec.body;
        let place = lesson.restart();
        let heading = place.heading_deg.to_radians();
        let to_center = b.length / 2.0 - (b.length - b.front_overhang - b.wheelbase);
        let center = Vec3::new(place.at[0], 0.0, place.at[1]);
        let net = yard();
        Self {
            session: Session::new(lesson, net.yard.as_ref().unwrap(), Body::of(&spec)).unwrap(),
            rear: center - axes(heading).0 * to_center,
            heading,
            to_center,
            gear: InGear::Forward,
            parked: false,
            stalled: false,
        }
    }

    fn lesson(id: &str) -> Self {
        Self::new(Lesson::from_json(&data(&format!("lessons/{id}.json"))).unwrap())
    }

    /// Bài chỉ có một điều kiện trượt, xe đứng ở `at`.
    fn with(limit: &str, success: &str, at: [f64; 2], heading_deg: f64) -> Self {
        let text = data("lessons/do_vao_chuong.json");
        let mut v: serde_json::Value = serde_json::from_str(&text).unwrap();
        v["failure"] = serde_json::from_str(&format!("[{limit}]")).unwrap();
        v["success"] = serde_json::from_str(&format!("[{success}]")).unwrap();
        v["steps"] = serde_json::json!([{"text": "x"}]);
        v["course"] =
            serde_json::json!([{"stop": {"area": "dung_1", "seconds": 1}}, {"gate": "roi_o_1"}]);
        v["spawn"] = serde_json::json!({"at": at, "heading_deg": heading_deg});
        Self::new(Lesson::from_json(&v.to_string()).unwrap())
    }

    fn tick(&mut self, speed: f64) {
        self.session.advance(&Observation {
            dt: DT,
            position: self.rear + axes(self.heading).0 * self.to_center,
            heading: self.heading,
            speed,
            gear: self.gear,
            parked: self.parked,
            engine_running: !self.stalled,
            stalled: self.stalled,
        });
    }

    /// Đi `meters` (âm là lùi) theo bán kính `radius`: dương là vòng sang phải, 0 là thẳng.
    fn go(&mut self, meters: f64, radius: f64) -> &mut Self {
        const STEP: f64 = 0.02;
        self.gear = if meters < 0.0 {
            InGear::Reverse
        } else {
            InGear::Forward
        };
        let n = (meters.abs() / STEP).round() as usize;
        let step = STEP * meters.signum();
        for _ in 0..n {
            let bend = if radius == 0.0 { 0.0 } else { step / radius };
            self.heading += bend / 2.0;
            self.rear = self.rear + axes(self.heading).0 * step;
            self.heading += bend / 2.0;
            self.tick(step / DT);
        }
        self
    }

    /// Quay `degrees` độ (dương là đầu xe sang phải) theo cung `radius`, tiến hoặc lùi.
    fn turn(&mut self, degrees: f64, radius: f64, forward: bool) -> &mut Self {
        let way = if forward { 1.0 } else { -1.0 };
        let length = degrees.to_radians().abs() * radius;
        self.go(length * way, radius * degrees.signum() * way)
    }

    fn wait(&mut self, seconds: f64) -> &mut Self {
        for _ in 0..(seconds / DT).round() as usize {
            self.tick(0.0);
        }
        self
    }

    fn park(&mut self) -> &mut Self {
        self.parked = true;
        self.wait(2.0)
    }

    fn fault(&self) -> &Fault {
        match self.session.status() {
            Status::Failed(f) => f,
            s => panic!("cần trượt, đang {s:?}"),
        }
    }

    fn passed(&self) {
        assert_eq!(self.session.status(), &Status::Passed);
    }
}

#[test]
fn every_lesson_file_opens_and_names_real_things() {
    let folder = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../data/lessons");
    let mut ids = Vec::new();
    for file in std::fs::read_dir(folder).unwrap() {
        let path = file.unwrap().path();
        if path.extension().is_some_and(|e| e == "json") {
            let id = path.file_stem().unwrap().to_str().unwrap().to_owned();
            let l = Learner::lesson(&id);
            assert_eq!(l.session.lesson().id, id);
            ids.push((l.session.lesson().order, id));
        }
    }
    ids.sort();
    let ids: Vec<&str> = ids.iter().map(|i| i.1.as_str()).collect();
    assert_eq!(
        ids,
        [
            "do_vao_chuong",
            "do_song_song",
            "con_so_san",
            "de_pa_doc",
            "quay_dau"
        ]
    );
}

#[test]
fn a_lesson_that_names_a_missing_stall_is_refused() {
    let text = data("lessons/do_vao_chuong.json")
        .replace("\"stall\": \"chuong_dich\"", "\"stall\": \"khong_co\"");
    let lesson = Lesson::from_json(&text).unwrap();
    let error = Session::new(lesson, yard().yard.as_ref().unwrap(), Body::of(&spec())).err();
    assert!(error.unwrap().contains("khong_co"));
    assert!(Lesson::from_json("{}").is_err());
}

// --- Từng điều kiện

const NEVER: &str = r#"{"type": "gear", "is": "neutral"}"#;
const PARKED: &str = r#"{"type": "in_stall", "stall": "chuong_dich", "angle_deg": 6}, {"type": "parked"}, {"type": "still", "seconds": 1.5}"#;
const BADLY: &str =
    r#"{"type": "parked_badly", "stall": "chuong_dich", "angle_deg": 6, "seconds": 1.5}"#;

#[test]
fn in_stall_needs_four_corners_a_straight_car_and_the_right_way_round() {
    // Ô rộng 2,8 m, xe rộng 1,88 m: lệch ngang 0,4 m còn trong, 0,55 m là một góc ra ngoài.
    let park = |x: f64, z: f64, heading: f64| {
        let mut l = Learner::with(BADLY, PARKED, [x, z], heading);
        l.park();
        l
    };
    park(-26.0, 20.0, 90.0).passed();
    park(-26.0, 20.4, 90.0).passed();
    let l = park(-26.0, 20.55, 90.0);
    assert_eq!(l.fault().kind, FaultKind::NotInside);
    assert!((l.fault().value - 9.0).abs() < 1.0, "{:?}", l.fault());
    // Thò mũi ra 0,1 m.
    let l = park(-25.48, 20.0, 90.0);
    assert!(matches!(
        l.fault().part,
        Some(Part::FrontLeft | Part::FrontRight)
    ));
    let l = park(-26.0, 20.0, 97.0);
    assert_eq!(l.fault().kind, FaultKind::Crooked);
    assert!((l.fault().value - 7.0).abs() < 0.01);
    assert_eq!(park(-26.0, 20.0, 270.0).fault().kind, FaultKind::Crooked);
}

#[test]
fn still_and_parked_must_hold_together_long_enough() {
    let mut l = Learner::with(BADLY, PARKED, [-26.0, 20.0], 90.0);
    l.wait(3.0);
    assert_eq!(l.session.status(), &Status::Running, "chưa về P");
    l.go(0.1, 0.0);
    l.parked = true;
    l.wait(1.4);
    assert_eq!(l.session.status(), &Status::Running, "chưa đủ 1,5 giây");
    l.wait(0.2);
    l.passed();
}

#[test]
fn a_cone_counts_when_the_body_reaches_its_foot() {
    // Cọc ở (-23, 18,42), đế 0,18 m; xe chạy bắc, sườn phải ở x = tâm + 0,94.
    let run = |x: f64| {
        let mut l = Learner::with(r#"{"type": "touch_cone"}"#, NEVER, [x, 22.0], 0.0);
        l.go(1.5, 0.0);
        l
    };
    assert!(run(-23.0 - 0.94 - 0.22).session.cones_hit().is_empty());
    let l = run(-23.0 - 0.94 - 0.15);
    assert_eq!(l.fault().kind, FaultKind::TouchCone);
    assert_eq!(l.fault().object, "coc_chuong");
    assert_eq!(l.session.cones_hit().len(), 1);
}

#[test]
fn a_line_counts_by_the_body_and_says_which_side() {
    // Vạch ở x = 4,0, rộng 0,12 m.
    let run = |x: f64| {
        let limit = r#"{"type": "touch_line", "lines": ["lan_con_phai"]}"#;
        let mut l = Learner::with(limit, NEVER, [x, 30.0], 0.0);
        l.go(1.0, 0.0);
        l
    };
    assert_eq!(
        run(4.0 - 0.06 - 0.94 - 0.02).session.status(),
        &Status::Running
    );
    let l = run(4.0 - 0.06 - 0.94 + 0.02);
    assert_eq!(
        (l.fault().kind, l.fault().object.as_str()),
        (FaultKind::TouchLine, "lan_con_phai")
    );
    assert!(matches!(
        l.fault().part,
        Some(Part::Right | Part::FrontRight | Part::RearRight)
    ));
}

#[test]
fn touching_a_parked_car_counts() {
    // Đuôi xe đỗ trước ô ghép ở z = 15,68; mũi xe tập ở tâm - 2,48.
    let mut l = Learner::with(r#"{"type": "hit"}"#, NEVER, [26.0, 20.0], 0.0);
    l.go(1.7, 0.0);
    assert_eq!(l.session.status(), &Status::Running);
    l.go(0.2, 0.0);
    assert_eq!(
        (l.fault().kind, l.fault().object.as_str()),
        (FaultKind::Hit, "xe đỗ phía trước")
    );
    assert!(matches!(
        l.fault().part,
        Some(Part::Front | Part::FrontLeft | Part::FrontRight)
    ));
}

#[test]
fn rollback_is_measured_from_the_furthest_point_and_not_in_reverse() {
    let new = || {
        Learner::with(
            r#"{"type": "rollback", "cm": 30}"#,
            NEVER,
            [1.9, -80.0],
            0.0,
        )
    };
    let mut l = new();
    l.go(5.0, 0.0);
    // Lùi có chủ ý bằng số lùi thì không phải tụt dốc.
    l.go(-2.0, 0.0);
    l.gear = InGear::Forward;
    l.wait(1.0);
    assert_eq!(l.session.status(), &Status::Running);
    let mut slide = |meters: f64| {
        for _ in 0..(meters / 0.01) as usize {
            l.rear = l.rear - axes(l.heading).0 * 0.01;
            l.tick(-0.6);
        }
        l.session.status().clone()
    };
    assert_eq!(slide(0.28), Status::Running);
    let Status::Failed(f) = slide(0.05) else {
        panic!("tụt 33 cm mà chưa trượt")
    };
    assert_eq!((f.kind, f.limit), (FaultKind::Rollback, 30.0));
}

#[test]
fn stalls_count_once_each() {
    let mut l = Learner::with(r#"{"type": "stalls", "most": 1}"#, NEVER, [1.9, 40.0], 0.0);
    let mut stall = || {
        l.stalled = true;
        l.wait(1.0);
        l.stalled = false;
        l.wait(1.0);
        l.session.status().clone()
    };
    assert_eq!(stall(), Status::Running);
    assert!(matches!(stall(), Status::Failed(f) if f.kind == FaultKind::Stalls && f.value == 2.0));
}

#[test]
fn time_runs_out() {
    let mut l = Learner::with(r#"{"type": "time", "seconds": 2}"#, NEVER, [1.9, 40.0], 0.0);
    l.wait(1.9);
    assert_eq!(l.session.status(), &Status::Running);
    l.wait(0.2);
    assert_eq!(l.fault().kind, FaultKind::Time);
}

#[test]
fn direction_changes_ignore_a_small_rock_back() {
    let mut l = Learner::with(
        r#"{"type": "direction_changes", "most": 1}"#,
        NEVER,
        [1.9, 40.0],
        0.0,
    );
    l.go(3.0, 0.0).go(-0.06, 0.0).go(1.0, 0.0).go(-1.0, 0.0);
    assert_eq!(l.session.status(), &Status::Running);
    l.go(1.0, 0.0);
    assert_eq!(
        (l.fault().kind, l.fault().value),
        (FaultKind::DirectionChanges, 2.0)
    );
}

#[test]
fn leaving_the_area_counts() {
    let mut l = Learner::with(
        r#"{"type": "outside", "area": [-5, 0, 5, 50]}"#,
        NEVER,
        [1.9, 5.0],
        0.0,
    );
    l.go(4.8, 0.0);
    assert_eq!(l.session.status(), &Status::Running);
    l.go(0.4, 0.0);
    assert_eq!(l.fault().kind, FaultKind::Outside);
}

#[test]
fn the_course_must_be_done_in_order() {
    let new = || {
        Learner::with(
            r#"{"type": "wrong_order"}"#,
            r#"{"type": "course"}"#,
            [1.75, 20.0],
            0.0,
        )
    };
    let mut l = new();
    l.go(6.0, 0.0).wait(1.1).go(16.0, 0.0);
    l.passed();
    // Không dừng trong ô vàng mà đi luôn qua cổng.
    let mut l = new();
    l.go(22.0, 0.0);
    assert_eq!(
        (l.fault().kind, l.fault().object.as_str()),
        (FaultKind::WrongOrder, "dung_1")
    );
    // Đi lùi qua cổng không tính là qua cổng.
    let mut l = new();
    l.go(6.0, 0.0).wait(1.1);
    l.heading += std::f64::consts::PI;
    l.rear = Vec3::new(1.75, 0.0, 10.0);
    l.go(-12.0, 0.0);
    assert_eq!(l.session.status(), &Status::Running);
}

// --- Năm bài: một lượt đạt, một lượt trượt, rồi tập lại

/// Tập lại thì mọi số đếm về đầu.
fn starts_over(l: &mut Learner) {
    l.session.restart();
    assert_eq!(l.session.status(), &Status::Running);
    assert_eq!((l.session.step_index(), l.session.seconds()), (0, 0.0));
    assert!(l.session.cones_hit().is_empty());
}

#[test]
fn reversing_into_the_stall() {
    let into = |past: f64, radius: f64| {
        let mut l = Learner::lesson("do_vao_chuong");
        l.go(past, 0.0).wait(0.5).turn(90.0, radius, false);
        // Cầu sau dừng ở x = -27,33.
        let left = l.rear.x + 27.33;
        l.go(-left, 0.0).park();
        l
    };
    let l = into(22.8, 5.5);
    l.passed();
    assert_eq!(l.session.step_index(), 4, "hướng dẫn phải đi hết các bước");
    // Bắt đầu lùi muộn 0,6 m: vào lệch, quệt cọc.
    let mut l = into(22.2, 5.5);
    assert_eq!(l.fault().kind, FaultKind::TouchCone);
    starts_over(&mut l);
}

#[test]
fn parallel_parking() {
    let into = |first: f64, last: f64| {
        let mut l = Learner::lesson("do_song_song");
        l.go(20.4, 0.0).wait(0.5);
        l.turn(-first, 5.5, false).turn(last, 5.5, false).park();
        l
    };
    let l = into(42.0, 42.0);
    l.passed();
    assert_eq!(l.session.step_index(), 4);
    let mut l = into(42.0, 30.0);
    assert_eq!(l.fault().kind, FaultKind::Crooked);
    starts_over(&mut l);
}

#[test]
fn clutch_control() {
    let drive = |stall: bool| {
        let mut l = Learner::lesson("con_so_san");
        l.go(26.0, 0.0).wait(2.0);
        l.stalled = stall;
        l.wait(0.5).go(34.0, 0.0).wait(2.0);
        l
    };
    drive(false).passed();
    let mut l = drive(true);
    assert_eq!(l.fault().kind, FaultKind::Stalls);
    starts_over(&mut l);
}

#[test]
fn hill_start() {
    let climb = |slide: f64| {
        let mut l = Learner::lesson("de_pa_doc");
        l.go(32.0, 0.0).wait(2.0);
        for _ in 0..(slide / 0.01) as usize {
            l.rear = l.rear - axes(l.heading).0 * 0.01;
            l.tick(-0.6);
        }
        l.go(26.0, 0.0);
        l
    };
    climb(0.2).passed();
    let mut l = climb(0.5);
    assert_eq!(l.fault().kind, FaultKind::Rollback);
    starts_over(&mut l);
}

#[test]
fn turning_round_in_a_narrow_road() {
    let turn = |first: f64| {
        let mut l = Learner::lesson("quay_dau");
        l.go(22.0, 0.0).wait(0.5);
        l.turn(-first, 4.3, true).wait(0.5);
        l.turn(-34.0, 4.3, false).wait(0.5);
        l.turn(first - 146.0, 4.3, true).go(18.0, 0.0);
        l
    };
    turn(60.0).passed();
    let mut l = turn(85.0);
    assert_eq!(
        (l.fault().kind, l.fault().object.as_str()),
        (FaultKind::TouchLine, "hep_trai")
    );
    starts_over(&mut l);
}
