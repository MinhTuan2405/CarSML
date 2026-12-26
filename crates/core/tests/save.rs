//! Bảo vệ: V03-07 "thoát giữa đường, mở lại đúng vị trí và trạng thái xe"; mục 44.
//! Lưu chuyến đi: chụp xe giữa chừng, qua file, nạp vào một xe mới rồi chạy tiếp phải trùng khít từng nhịp với xe không dừng.

mod common;

use carsml_core::lights::{CarLights, Inputs, Side};
use carsml_core::save::{Loaded, Trip, TripStore, decode, encode};
use carsml_core::vehicle::{
    Controls, DriverAids, EngineState, Selector, TICK, VehicleSim, VehicleSpec,
};
use common::*;
use std::path::Path;

const AUTO: &str = include_str!("../../../data/vehicles/sedan_d.toml");
const MANUAL: &str = include_str!("../../../data/vehicles/sedan_d_mt.toml");

fn spec_of(vehicle: &str) -> VehicleSpec {
    VehicleSpec::from_toml(vehicle).unwrap()
}

/// Đường lượn lên xuống, để treo, tải và hướng thân xe luôn đổi.
fn wavy() -> TestWorld {
    hill(|x, z| Some(0.4 * (z * 0.05).sin() + 0.02 * x))
}

fn trip(car: &VehicleSim, vehicle: &str) -> Trip {
    Trip {
        game_version: "0.3.0".into(),
        saved_at: 1_800_000_000,
        road: "cao_toc_mau".into(),
        route: "Cao tốc mẫu".into(),
        route_id: "cao_toc_mau".into(),
        station: Some(812.5),
        segments: Vec::new(),
        vehicle: vehicle.into(),
        seconds: 20.0,
        distance_m: car.state().distance,
        signal_seconds: Some(431.25),
        density: "binh_thuong".into(),
        car: car.snapshot(),
        lights: CarLights::new(),
        traffic: None,
    }
}

/// Kịch bản của người lái: `t` là giây từ đầu.
type Script = fn(&mut VehicleSim, f64);

/// Chạy `script` tới `stop`, chụp qua file, rồi cho xe cũ và xe nạp lại chạy tiếp 10 giây với cùng kịch bản.
fn check(name: &str, vehicle: &str, aids: DriverAids, script: Script, stop: f64) -> VehicleSim {
    let world = wavy();
    let mut car = VehicleSim::with_aids(spec_of(vehicle), aids);
    // Khung hình 144 FPS: lúc chụp còn phần lẻ của nhịp chưa chạy.
    let frame = 1.0 / 144.0;
    let frames = |seconds: f64| (seconds / frame).round() as usize;
    for i in 0..frames(stop) {
        script(&mut car, i as f64 * frame);
        car.advance(frame, &world);
    }
    let text = encode(&trip(&car, "xe")).unwrap();
    let saved = decode(&text).unwrap().car;
    let mut again = VehicleSim::new(spec_of(vehicle));
    again.restore(&saved).unwrap();
    assert_eq!(again.snapshot(), car.snapshot(), "{name}: ngay sau khi nạp");
    let at_save = car.state().clone();
    for i in frames(stop)..frames(stop + 10.0) {
        for c in [&mut car, &mut again] {
            script(c, i as f64 * frame);
            c.advance(frame, &world);
        }
        assert_eq!(again.state(), car.state(), "{name}: khung hình {i}");
        assert_eq!(again.render_pose(), car.render_pose(), "{name}: hình {i}");
    }
    println!(
        "{name}: lưu ở {:.1} km/h, số {:?}{}, máy {:?}; 10 giây sau hai xe trùng khít ở {:.1} km/h; file {} byte",
        at_save.speed * 3.6,
        at_save.selector,
        at_save.gear,
        at_save.engine,
        car.state().speed * 3.6,
        text.len(),
    );
    again.restore(&saved).unwrap();
    again
}

fn drive_automatic(car: &mut VehicleSim, t: f64) {
    if t < 0.5 {
        car.set_controls(pedals(0.0, 1.0));
        car.select(Selector::D);
        return;
    }
    car.set_controls(Controls {
        throttle: if (12.0..14.0).contains(&t) { 0.0 } else { 0.7 },
        brake: if (12.0..14.0).contains(&t) { 0.5 } else { 0.0 },
        steer: 0.05 * (t * 0.7).sin(),
        ..Controls::default()
    });
}

/// Tự nổ máy, sang số bằng côn: số 1 ở giây 3, rồi 5 giây một số. Đạp côn 0,3 giây, vào số, nhả côn trong 0,8 giây.
fn drive_manual(car: &mut VehicleSim, t: f64) {
    if t < 3.0 {
        car.set_controls(Controls {
            clutch: 1.0,
            ..pedals(0.0, 1.0)
        });
        if car.state().engine == EngineState::Off {
            car.press_start();
        }
        return;
    }
    let gear = 1 + ((t - 3.0) / 5.0) as i32;
    let into = (t - 3.0) % 5.0;
    let clutch = if into < 0.3 {
        1.0
    } else {
        (1.0 - (into - 0.3) / 0.8).max(0.0)
    };
    car.set_controls(Controls {
        clutch,
        steer: 0.03 * t.sin(),
        ..pedals(if into < 0.3 { 0.0 } else { 0.6 }, 0.0)
    });
    if into >= 0.2 && gear <= 6 {
        car.shift_to(gear);
    }
}

#[test]
fn automatic_continues_exactly() {
    let car = check(
        "số tự động",
        AUTO,
        DriverAids::default(),
        drive_automatic,
        20.0,
    );
    assert!(car.state().speed > 10.0);
}

/// Giây 0,1 tới 0,5 của một lần sang số là lúc hộp số đang trượt dần sang tỉ số mới, biến mô đang khóa hay mở.
#[test]
fn automatic_continues_exactly_from_any_moment() {
    for tenths in (1..120).step_by(7) {
        let stop = f64::from(tenths) * 0.1;
        check(
            "số tự động",
            AUTO,
            DriverAids::default(),
            drive_automatic,
            stop,
        );
    }
}

#[test]
fn manual_continues_exactly_with_the_clutch_half_way() {
    // Giây 18 vào số 4; 18,65 là đang nhả côn dở.
    let car = check(
        "số sàn, côn dở",
        MANUAL,
        DriverAids::NONE,
        drive_manual,
        18.65,
    );
    let grip = car.state().clone().clutch_grip;
    assert!(grip > 0.0 && grip < 1.0, "côn phải đang bám dở: {grip}");
    let car = check(
        "số sàn, cắt côn",
        MANUAL,
        DriverAids::NONE,
        drive_manual,
        18.15,
    );
    assert_eq!(car.state().clutch_grip, 0.0);
    let car = check("số sàn, 20 s", MANUAL, DriverAids::NONE, drive_manual, 20.0);
    assert_eq!(
        (car.state().gear, car.state().engine),
        (4, EngineState::Running)
    );
}

#[test]
fn manual_with_every_aid_continues_exactly() {
    let aids = DriverAids {
        auto_clutch: true,
        auto_start: true,
        anti_stall: true,
        hill_start: true,
        simple_gearbox: true,
    };
    fn drive(car: &mut VehicleSim, t: f64) {
        car.set_controls(pedals(if t < 0.5 { 0.0 } else { 0.8 }, 0.0));
        if car.state().gear == 0 {
            car.shift_to(1);
        }
    }
    let car = check("số sàn, đủ hỗ trợ", MANUAL, aids, drive, 20.0);
    assert_eq!(car.aids(), aids);
}

#[test]
fn stalled_engine_stays_stalled() {
    /// Nhả côn đột ngột không ga ở giây 5: chết máy. Giây 24 đề lại, là sau lúc lưu.
    fn drive(car: &mut VehicleSim, t: f64) {
        let clutch = if t < 5.0 || t > 23.0 { 1.0 } else { 0.0 };
        car.set_controls(Controls {
            clutch,
            ..pedals(0.0, if t < 4.0 { 1.0 } else { 0.0 })
        });
        if car.state().engine == EngineState::Off
            || (t > 24.0 && car.state().engine == EngineState::Stalled)
        {
            car.press_start();
        }
        if t > 3.0 {
            car.shift_to(1);
        }
    }
    let car = check("chết máy", MANUAL, DriverAids::NONE, drive, 20.0);
    assert_eq!(car.state().engine, EngineState::Stalled);
}

#[test]
fn hand_brake_and_fuel_are_kept() {
    let mut car = VehicleSim::new(spec());
    car.set_fuel(12.5);
    car.set_controls(Controls {
        handbrake: 1.0,
        ..Controls::default()
    });
    run(&mut car, &flat(), 1.0);
    let mut again = VehicleSim::new(spec());
    again.restore(&car.snapshot()).unwrap();
    assert_eq!(again.state(), car.state());
    assert!((again.state().fuel_l - 12.5).abs() < 0.01);
}

#[test]
fn a_car_that_does_not_fit_is_refused_and_left_alone() {
    // Chạy đều ở tốc độ cao, ga nhẹ: hộp số tự động lên các số mà hộp số sàn không có.
    let mut automatic = cruising(120.0);
    automatic.set_controls(pedals(0.15, 0.0));
    run(&mut automatic, &flat(), 5.0);
    let high = automatic.state().gear;
    assert!(high > 6, "cần số cao hơn hộp số sàn: {high}");
    let mut manual = VehicleSim::new(spec_of(MANUAL));
    let before = manual.snapshot();
    let error = manual.restore(&automatic.snapshot()).unwrap_err();
    println!("{error}");
    assert_eq!(manual.snapshot(), before);
    // Xe tự động ở P không nạp vào xe số sàn được.
    assert!(manual.restore(&VehicleSim::new(spec()).snapshot()).is_err());
}

#[test]
fn lights_continue_as_they_were() {
    let mut lights = CarLights::new();
    lights.cycle_headlamps();
    lights.toggle_high();
    lights.press_turn(Side::Right);
    lights.cycle_wiper();
    lights.cycle_wiper();
    let inputs = Inputs::default();
    for _ in 0..100 {
        lights.advance(TICK, inputs);
    }
    let mut saved = trip(&VehicleSim::new(spec()), "xe");
    saved.lights = lights.clone();
    let saved = decode(&encode(&saved).unwrap()).unwrap().lights;
    let mut again = CarLights::new();
    again.toggle_hazard();
    let heard = again.output().clicks;
    again.restore(&saved);
    assert_eq!(
        again.output().clicks,
        heard,
        "nạp lại không được thành tiếng tích"
    );
    for _ in 0..600 {
        lights.advance(TICK, inputs);
        again.advance(TICK, inputs);
        let (mut a, b) = (again.output(), lights.output());
        (a.clicks, a.strokes) = (b.clicks, b.strokes);
        assert_eq!(a, b);
    }
}

/// File do phiên bản định dạng 1 ghi phải đọc được mãi. Đừng sửa file này: định dạng đổi thì tăng `VERSION`, viết bước chuyển đổi.
/// Tạo file cho một phiên bản mới: `CARSML_WRITE_SAVE=<đường dẫn> cargo test -p carsml-core --test save golden`.
#[test]
fn golden_file_of_version_1_still_loads() {
    if let Ok(path) = std::env::var("CARSML_WRITE_SAVE") {
        let world = flat();
        let mut car = VehicleSim::new(spec());
        for i in 0..60 * 20 {
            drive_automatic(&mut car, f64::from(i) * TICK);
            car.advance(TICK, &world);
        }
        std::fs::write(path, encode(&trip(&car, "sedan_d")).unwrap()).unwrap();
    }
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/data");
    let trip = decode(&std::fs::read_to_string(dir.join("trip_v1.json")).unwrap()).unwrap();
    assert_eq!(
        (trip.road.as_str(), trip.vehicle.as_str()),
        ("cao_toc_mau", "sedan_d")
    );
    assert!(trip.distance_m > 100.0);
    VehicleSim::new(spec()).restore(&trip.car).unwrap();
}

#[test]
fn saving_is_quick() {
    let dir = std::env::temp_dir().join(format!("carsml-save-time-{}", std::process::id()));
    let mut store = TripStore::new(&dir);
    let trip = trip(&cruising(80.0), "sedan_d");
    let start = std::time::Instant::now();
    for _ in 0..100 {
        encode(&trip).unwrap();
    }
    let build = start.elapsed() / 100;
    let start = std::time::Instant::now();
    for _ in 0..20 {
        store.save(&trip).unwrap();
    }
    println!(
        "Dựng nội dung file {build:?}, ghi xuống đĩa {:?}",
        start.elapsed() / 20
    );
    assert!(matches!(store.load(|_| Ok(())), Loaded::Trip { .. }));
    std::fs::remove_dir_all(dir).unwrap();
}
