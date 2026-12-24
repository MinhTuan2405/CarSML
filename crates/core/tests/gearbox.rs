//! Hộp số tự động, hộp số sàn, côn, chết máy và các hỗ trợ (mục 19).
//! Xem số đo: `cargo test -p carsml-core --test gearbox -- --nocapture`.

mod common;

use carsml_core::units::{kmh_to_ms, ms_to_kmh};
use carsml_core::vehicle::{
    Controls, DriverAids, EngineState, Refusal, Selector, TICK, VehicleSim, VehicleSpec,
};
use common::*;

fn manual_spec() -> VehicleSpec {
    VehicleSpec::from_toml(include_str!("../../../data/vehicles/sedan_d_mt.toml")).unwrap()
}

/// Xe số sàn máy đang nổ, với các hỗ trợ này; `auto_start` tắt sau khi đặt xe nếu `aids` không có.
fn manual(aids: DriverAids) -> VehicleSim {
    let mut car = VehicleSim::new(manual_spec());
    car.set_aids(aids);
    car
}

fn feet(throttle: f64, brake: f64, clutch: f64) -> Controls {
    Controls {
        clutch,
        ..pedals(throttle, brake)
    }
}

/// Giữ phanh, đạp côn, vào số.
fn in_gear(car: &mut VehicleSim, world: &TestWorld, gear: i32) {
    car.set_controls(feet(0.0, 1.0, 1.0));
    run(car, world, 0.5);
    assert!(car.shift_to(gear), "{:?}", car.state().refusal);
    run(car, world, 0.5);
}

/// Nhả côn đều trong `seconds` giây, giữ nguyên ga. Trả vòng tua thấp nhất và cú giật mạnh nhất (m/s²).
fn release_clutch(
    car: &mut VehicleSim,
    world: &TestWorld,
    throttle: f64,
    seconds: f64,
) -> (f64, f64) {
    let steps = (seconds / TICK).round() as usize;
    let (mut low, mut jerk) = (f64::MAX, 0.0_f64);
    for i in 0..steps + (1.0 / TICK) as usize {
        let pedal = 1.0 - (i as f64 / steps as f64).min(1.0);
        car.set_controls(feet(throttle, 0.0, pedal));
        let before = car.state().speed;
        car.advance(TICK, world);
        low = low.min(car.state().engine_rpm);
        jerk = jerk.max((car.state().speed - before) / TICK);
    }
    (low, jerk)
}

/// Người lái biết việc: tăng tốc hết ga, sang số ở `shift_rpm`, tới tốc độ `kmh`. Trả thời gian.
fn drive_to(car: &mut VehicleSim, kmh: f64, shift_rpm: f64) -> f64 {
    in_gear(car, &flat(), 1);
    let mut t = 0.0;
    // Số giây từ lúc bắt đầu đạp côn sang số; âm là không sang số.
    let mut shifting = -1.0;
    let mut start = 0.0;
    while car.state().speed < kmh_to_ms(kmh) {
        assert!(t < 40.0, "{:?}", car.state());
        let s = car.state();
        if shifting < 0.0 && s.engine_rpm > shift_rpm && s.gear < 6 && t > 1.5 {
            shifting = 0.0;
        }
        let c = if shifting >= 0.0 {
            shifting += TICK;
            feet(
                0.0,
                0.0,
                if shifting < 0.25 {
                    1.0
                } else {
                    1.0 - (shifting - 0.25) / 0.2
                },
            )
        } else {
            // Đề-pa: giữ côn quanh điểm bám cho tới khi xe bắt kịp máy.
            start += TICK;
            feet(1.0, 0.0, (0.75 - 0.35 * start).max(0.0))
        };
        car.set_controls(c);
        if (0.12..0.13 + TICK).contains(&shifting) {
            let next = car.state().gear + 1;
            assert!(car.shift_to(next), "{:?}", car.state());
            shifting = 0.13 + TICK;
        }
        if shifting > 0.45 {
            shifting = -1.0;
        }
        car.advance(TICK, &flat());
        t += TICK;
    }
    t
}

fn at_speed_in_gear(kmh: f64, gear: i32) -> VehicleSim {
    let mut car = manual(DriverAids::NONE);
    drive_to(&mut car, kmh, 4000.0);
    car.set_controls(feet(0.0, 0.0, 1.0));
    run(&mut car, &flat(), 0.2);
    assert!(car.shift_to(gear), "{:?}", car.state().refusal);
    car
}

// --- Số sàn: đề-pa, chết máy

#[test]
fn good_start_moves_off() {
    // Như thầy dạy: ga đều quanh 1500 vòng/phút, nhả côn tới điểm bám, giữ ở đó cho xe bắt kịp máy rồi mới nhả hết.
    let mut car = manual(DriverAids::NONE);
    in_gear(&mut car, &flat(), 1);
    let (mut low, mut jerk) = (f64::MAX, 0.0_f64);
    let mut pedal = 0.72;
    for _ in 0..(4.0 / TICK) as usize {
        if pedal > 0.52 || car.state().speed > 3.2 {
            pedal = (pedal - 0.4 * TICK).max(0.0);
        }
        let throttle = ((1500.0 - car.state().engine_rpm) / 1000.0).clamp(0.05, 0.4);
        car.set_controls(feet(throttle, 0.0, pedal));
        let before = car.state().speed;
        car.advance(TICK, &flat());
        low = low.min(car.state().engine_rpm);
        jerk = jerk.max((car.state().speed - before) / TICK);
    }
    let s = car.state();
    println!(
        "Đề-pa đúng: vòng tua thấp nhất {low:.0}, giật {jerk:.1} m/s², sau 4 s chạy {:.1} km/h",
        ms_to_kmh(s.speed)
    );
    assert_eq!(s.engine, EngineState::Running);
    assert!(ms_to_kmh(s.speed) > 10.0 && low > 700.0 && jerk < 3.0);
}

#[test]
fn dumping_the_clutch_jerks_and_stalls() {
    let mut car = manual(DriverAids::NONE);
    in_gear(&mut car, &flat(), 1);
    let (_, jerk) = release_clutch(&mut car, &flat(), 0.0, 0.1);
    println!(
        "Nhả côn nhanh: giật {jerk:.1} m/s², máy {:?}",
        car.state().engine
    );
    assert_eq!(car.state().engine, EngineState::Stalled);
    // Đề-pa đúng thì dưới 3 m/s².
    assert!(jerk > 4.0);
    run(&mut car, &flat(), 5.0);
    let s = car.state();
    assert!(s.speed.abs() < 0.02 && s.engine_rpm < 1.0, "{s:?}");

    // Đạp côn, đề lại rồi đi tiếp được.
    car.set_controls(feet(0.0, 0.0, 1.0));
    assert!(car.press_start());
    run(&mut car, &flat(), 1.5);
    assert_eq!(car.state().engine, EngineState::Running);
    release_clutch(&mut car, &flat(), 0.25, 1.5);
    assert!(ms_to_kmh(car.state().speed) > 6.0, "{:?}", car.state());
}

#[test]
fn stalled_car_stops_however_the_clutch_was_dumped() {
    // Lỗi cũ: tùy tốc độ nhả côn, mô-men côn đảo chiều mỗi bước con, bánh trước quay ngược và xe trôi mấy giây sau khi chết máy.
    let mut stalls = 0;
    for step in 1..=60 {
        let seconds = 4.0 / f64::from(step);
        let mut car = manual(DriverAids::NONE);
        in_gear(&mut car, &flat(), 1);
        release_clutch(&mut car, &flat(), 0.0, seconds);
        if car.state().engine == EngineState::Stalled {
            stalls += 1;
            run(&mut car, &flat(), 1.0);
            let s = car.state();
            assert!(s.speed.abs() < 0.02, "nhả côn trong {seconds:.2} s: {s:?}");
        }
    }
    assert!(stalls > 30, "{stalls}");
}

#[test]
fn slow_release_without_gas_creeps_away() {
    let mut car = manual(DriverAids::NONE);
    in_gear(&mut car, &flat(), 1);
    // Côn đi qua vùng bám trong khoảng 2.8 s.
    let (low, jerk) = release_clutch(&mut car, &flat(), 0.0, 7.0);
    run(&mut car, &flat(), 3.0);
    println!("Nhả côn thật chậm không ga: vòng tua thấp nhất {low:.0}, giật {jerk:.1} m/s²");
    assert_eq!(car.state().engine, EngineState::Running);
    assert!(jerk < 3.0);
    // Số 1 ở vòng tua không tải: 850 vòng/phút chia tỉ số 14.4.
    assert_between("Rà côn số 1, km/h", ms_to_kmh(car.state().speed), 6.5, 8.0);
}

#[test]
fn stalls_when_braked_to_a_stop_in_gear_or_started_in_third() {
    let mut car = manual(DriverAids::NONE);
    in_gear(&mut car, &flat(), 1);
    release_clutch(&mut car, &flat(), 0.3, 1.5);
    car.set_controls(feet(0.0, 0.7, 0.0));
    run(&mut car, &flat(), 3.0);
    assert_eq!(car.state().engine, EngineState::Stalled);

    let mut car = manual(DriverAids::NONE);
    in_gear(&mut car, &flat(), 3);
    release_clutch(&mut car, &flat(), 0.1, 1.0);
    assert_eq!(car.state().engine, EngineState::Stalled);
}

#[test]
fn gears_need_the_clutch() {
    let mut car = manual(DriverAids::NONE);
    for (pedal, ok) in [(0.0, false), (0.6, false), (1.0, true)] {
        car.set_controls(feet(0.0, 1.0, pedal));
        assert_eq!(car.shift_to(1), ok, "côn {pedal}");
        assert_eq!(car.state().refusal, (!ok).then_some(Refusal::Clutch));
    }
    assert_eq!((car.state().gear, car.state().selector), (1, Selector::D));
    car.set_controls(feet(0.0, 1.0, 0.0));
    assert!(!car.shift(1));
    assert!(car.shift_to(0), "ra mo thì không cần côn");
    assert!(!car.shift_to(7) && !car.shift_to(-2));
    assert!(!car.select(Selector::P), "số sàn không có P");
}

/// Game phát tiếng nghiến theo bộ đếm này: một lần gạt là một lần, dù bàn phím xin lại số ở mọi khung hình.
#[test]
fn gears_grind_once_per_wrong_attempt() {
    let push = |car: &mut VehicleSim, gear: i32, clutch: f64, seconds: f64| {
        for _ in 0..(seconds / TICK) as usize {
            car.set_controls(feet(0.0, 0.0, clutch));
            car.shift_to(gear);
            car.advance(TICK, &flat());
        }
        car.state().grinds
    };
    let mut car = manual(DriverAids::NONE);
    assert_eq!(push(&mut car, 1, 0.0, 0.5), 1, "máy nổ, chưa đạp côn");
    run(&mut car, &flat(), 0.5);
    assert_eq!(push(&mut car, 1, 0.0, 0.1), 2, "gạt lần nữa");
    run(&mut car, &flat(), 0.5);
    assert_eq!(push(&mut car, 1, 1.0, 0.1), 2, "đạp côn thì êm");
    assert_eq!(push(&mut car, 0, 0.0, 0.1), 2, "ra mo thì êm");

    let mut off = VehicleSim::with_aids(manual_spec(), DriverAids::NONE);
    assert_eq!(push(&mut off, 1, 0.0, 0.5), 0, "máy tắt, xe đứng yên");

    let mut fast = at_speed_in_gear(100.0, 5);
    let before = fast.state().grinds;
    assert_eq!(push(&mut fast, 4, 1.0, 0.1), before, "về số vừa tốc độ");
    assert_eq!(push(&mut fast, 1, 1.0, 0.1), before + 1, "lệch tốc quá mức");
    assert_eq!(fast.state().gear, 1);
    run(&mut fast, &flat(), 0.5);
    assert_eq!(
        push(&mut fast, -1, 1.0, 0.1),
        before + 2,
        "số lùi khi đang tiến"
    );

    let mut helped = manual(DriverAids {
        auto_clutch: true,
        ..DriverAids::NONE
    });
    assert_eq!(push(&mut helped, 1, 0.0, 0.5), 0, "côn tự động");
}

#[test]
fn reverse_is_blocked_while_rolling_forward() {
    let mut car = at_speed_in_gear(30.0, 2);
    assert!(!car.shift_to(-1));
    assert_eq!(car.state().refusal, Some(Refusal::Moving));
    car.set_controls(feet(0.0, 1.0, 1.0));
    run(&mut car, &flat(), 3.0);
    assert!(car.shift_to(-1));
    release_clutch(&mut car, &flat(), 0.25, 1.5);
    assert!(car.state().speed < -1.0, "{:?}", car.state());
}

// --- Số sàn: dốc

/// Đứng trên dốc lên 10%, số 1, đạp côn, rồi nhả phanh. Trả xe sau `seconds` giây.
fn on_the_slope(aids: DriverAids, seconds: f64) -> VehicleSim {
    let mut car = manual(aids);
    in_gear(&mut car, &uphill(), 1);
    car.set_controls(feet(0.0, 0.0, 1.0));
    run(&mut car, &uphill(), seconds);
    car
}

fn uphill() -> TestWorld {
    hill(|_, z| Some(-0.1 * z))
}

const HILL_START: DriverAids = DriverAids {
    hill_start: true,
    ..DriverAids::NONE
};

#[test]
fn rolls_back_on_a_slope_unless_assisted() {
    let free = on_the_slope(DriverAids::NONE, 2.0);
    let held = on_the_slope(HILL_START, 2.0);
    println!(
        "Dốc 10%, nhả phanh 2 s: không hỗ trợ tụt {:.2} m, có hỗ trợ {:.3} m",
        free.state().pose.position.z,
        held.state().pose.position.z
    );
    assert!(free.state().speed < -1.0 && free.state().pose.position.z > 1.0);
    assert!(held.state().hill_hold && held.state().pose.position.z < 0.01);

    // Giữ có hạn: quá giờ mà chưa đề-pa thì vẫn tụt, không thay được phanh.
    let late = on_the_slope(HILL_START, 6.0);
    assert!(!late.state().hill_hold && late.state().speed < -1.0);
}

#[test]
fn hill_start_with_and_without_help() {
    // Có hỗ trợ: nhả phanh rồi mới vào ga, nhả côn.
    let mut car = on_the_slope(HILL_START, 0.3);
    let mut back = 0.0_f64;
    for i in 0..(3.0 / TICK) as usize {
        let t = i as f64 * TICK;
        car.set_controls(feet(0.45, 0.0, (0.75 - 0.3 * t).max(0.0)));
        car.advance(TICK, &uphill());
        back = back.max(car.state().pose.position.z);
    }
    println!(
        "Đề-pa dốc 10% có hỗ trợ: tụt nhiều nhất {:.1} cm",
        back * 100.0
    );
    assert!(back < 0.05 && car.state().speed > 2.0, "{:?}", car.state());

    // Không hỗ trợ: kéo phanh tay, chờ côn bám rồi mới nhả.
    let mut car = manual(DriverAids::NONE);
    in_gear(&mut car, &uphill(), 1);
    let mut back = 0.0_f64;
    for i in 0..(3.5 / TICK) as usize {
        let t = i as f64 * TICK;
        car.set_controls(Controls {
            handbrake: if t < 1.0 { 1.0 } else { 0.0 },
            ..feet(0.45, 0.0, (0.75 - 0.3 * t).max(0.0))
        });
        car.advance(TICK, &uphill());
        back = back.max(car.state().pose.position.z);
    }
    println!(
        "Đề-pa dốc 10% bằng phanh tay: tụt nhiều nhất {:.1} cm",
        back * 100.0
    );
    assert!(back < 0.05 && car.state().speed > 2.0, "{:?}", car.state());
}

// --- Số sàn: phanh động cơ, quá vòng tua, vào sai số

#[test]
fn lower_gears_brake_harder() {
    let slowdown = |gear| {
        let mut car = at_speed_in_gear(60.0, gear);
        car.set_controls(feet(0.0, 0.0, 0.0));
        run(&mut car, &flat(), 0.7);
        let before = car.state().speed;
        run(&mut car, &flat(), 2.0);
        (before - car.state().speed) / 2.0
    };
    let found = [0, 5, 3, 2].map(slowdown);
    println!(
        "Giảm tốc khi nhả ga ở 60 km/h, m/s²: mo {:.2}, số 5 {:.2}, số 3 {:.2}, số 2 {:.2}",
        found[0], found[1], found[2], found[3]
    );
    assert!(found.windows(2).all(|w| w[1] > w[0] + 0.03));
    assert!(found[3] < 2.0);
}

#[test]
fn rev_limiter_holds_the_engine() {
    let mut car = manual(DriverAids::NONE);
    car.set_controls(pedals(1.0, 0.0));
    let mut top = 0.0_f64;
    for _ in 0..(3.0 / TICK) as usize {
        car.advance(TICK, &flat());
        top = top.max(car.state().engine_rpm);
    }
    println!("Đạp lút ga ở mo: {top:.0} vòng/phút");
    assert!((6350.0..6560.0).contains(&top));
}

#[test]
fn first_gear_at_100_over_revs_and_skids() {
    let mut car = at_speed_in_gear(100.0, 1);
    car.set_controls(feet(0.0, 0.0, 0.0));
    let before = car.state().speed;
    let (mut top, mut slip) = (0.0_f64, 0.0_f64);
    for _ in 0..(1.5 / TICK) as usize {
        car.advance(TICK, &flat());
        top = top.max(car.state().engine_rpm);
        slip = slip.max(car.state().wheel_slip[0]);
    }
    let lost = ms_to_kmh(before - car.state().speed);
    println!(
        "Vào số 1 ở 100 km/h: vòng tua vọt {top:.0}, bánh trước trượt {slip:.1} m/s, mất {lost:.0} km/h trong 1.5 s"
    );
    assert!(top > 7500.0 && slip > 2.0 && lost > 15.0);

    // Côn tự động thì từ chối thao tác này.
    car = at_speed_in_gear(100.0, 5);
    car.set_aids(DriverAids {
        auto_clutch: true,
        ..DriverAids::NONE
    });
    assert!(!car.shift_to(1));
    assert_eq!(car.state().refusal, Some(Refusal::OverRev));
    assert!(car.shift_to(4));
}

#[test]
fn good_driver_reaches_100_about_as_fast_as_the_automatic() {
    // Hãng ghi S60 T4 số sàn và số tự động cùng 7.2 s, nên hai bản của xe này cũng phải gần nhau.
    let t = drive_to(&mut manual(DriverAids::NONE), 100.0, 6000.0);
    assert_between("Số sàn 0-100 km/h, s", t, 6.5, 9.0);
}

// --- Trạng thái máy

#[test]
fn ignition_goes_through_every_state() {
    let mut car = VehicleSim::with_aids(manual_spec(), DriverAids::NONE);
    let state = |car: &VehicleSim| car.state().engine;
    assert_eq!(
        (state(&car), car.state().engine_rpm),
        (EngineState::Off, 0.0)
    );
    car.set_controls(feet(1.0, 1.0, 1.0));
    assert!(car.shift_to(1));
    run(&mut car, &flat(), 1.0);
    assert_eq!(
        car.state().engine_rpm,
        0.0,
        "máy tắt thì ga không có tác dụng"
    );

    // Đang gài số mà không đạp côn: chỉ bật điện.
    car.set_controls(feet(0.0, 1.0, 0.0));
    assert!(car.press_start());
    assert_eq!(state(&car), EngineState::On);
    car.set_controls(feet(0.0, 1.0, 1.0));
    assert!(car.press_start());
    assert_eq!(state(&car), EngineState::Cranking);
    let t = run_until(&mut car, &flat(), 2.0, |c| {
        c.state().engine == EngineState::Running
    });
    assert_between("Đề máy, s", t, 0.5, 1.0);
    run(&mut car, &flat(), 2.0);
    assert_between("Vòng tua không tải", car.state().engine_rpm, 800.0, 900.0);
    assert!(car.press_start());
    assert_eq!(state(&car), EngineState::Off);
    run(&mut car, &flat(), 2.0);
    assert!(car.state().engine_rpm < 1.0);
}

#[test]
fn runs_dry_then_restarts_after_refuelling() {
    let mut car = cruising(60.0);
    car.set_aids(DriverAids::NONE);
    car.set_fuel(0.0);
    run(&mut car, &flat(), 0.1);
    assert_eq!(car.state().engine, EngineState::Stalled);
    assert!(!car.press_start());
    assert_eq!(car.state().refusal, Some(Refusal::Neutral));
    car.set_controls(pedals(0.0, 1.0));
    run(&mut car, &flat(), 5.0);
    assert_eq!(car.state().speed, 0.0);
    assert!(car.select(Selector::P) && car.press_start());
    run(&mut car, &flat(), 3.0);
    assert_eq!(
        car.state().engine,
        EngineState::Stalled,
        "hết xăng thì đề không nổ"
    );
    car.set_fuel(20.0);
    assert!(car.press_start());
    run(&mut car, &flat(), 1.5);
    assert_eq!(car.state().engine, EngineState::Running);
    assert!(car.select(Selector::D));
    car.set_controls(pedals(0.5, 0.0));
    run(&mut car, &flat(), 3.0);
    assert!(car.state().speed > 3.0);
}

#[test]
fn rolling_downhill_can_bump_start() {
    let mut car = manual(DriverAids::NONE);
    let down = hill(|_, z| Some(0.1 * z));
    in_gear(&mut car, &down, 1);
    release_clutch(&mut car, &down, 0.0, 0.05);
    car.set_controls(feet(0.0, 1.0, 1.0));
    run(&mut car, &down, 1.0);
    car.press_start();
    car.press_start();
    assert_ne!(car.state().engine, EngineState::Running);
    car.press_start();
    assert!(car.shift_to(2));
    car.set_controls(feet(0.0, 0.0, 1.0));
    run(&mut car, &down, 5.0);
    println!(
        "Trước khi nhả côn: {:?} {:.1} m/s",
        car.state().engine,
        car.state().speed
    );
    release_clutch(&mut car, &down, 0.0, 0.4);
    assert_eq!(car.state().engine, EngineState::Running);
}

// --- Hỗ trợ

#[test]
fn anti_stall_saves_a_dumped_clutch() {
    let mut car = manual(DriverAids {
        anti_stall: true,
        ..DriverAids::NONE
    });
    in_gear(&mut car, &flat(), 1);
    let (low, _) = release_clutch(&mut car, &flat(), 0.0, 0.05);
    println!("Chống chết máy: nhả côn đột ngột, vòng tua thấp nhất {low:.0}");
    run(&mut car, &flat(), 3.0);
    assert_eq!(car.state().engine, EngineState::Running);
    assert!(car.state().speed > 1.0);
    car.set_controls(pedals(0.0, 1.0));
    run(&mut car, &flat(), 3.0);
    let s = car.state();
    assert_eq!((s.engine, s.speed), (EngineState::Running, 0.0));
}

#[test]
fn auto_clutch_never_stalls() {
    let mut car = manual(DriverAids {
        auto_clutch: true,
        ..DriverAids::NONE
    });
    car.set_controls(pedals(0.0, 1.0));
    assert!(car.shift_to(1));
    run(&mut car, &flat(), 1.0);
    assert_eq!(car.state().speed, 0.0);
    car.set_controls(pedals(0.5, 0.0));
    for gear in 2..=4 {
        run(&mut car, &flat(), 2.5);
        assert!(car.shift(1));
        assert_eq!(car.state().gear, gear);
    }
    run(&mut car, &flat(), 2.0);
    assert!(ms_to_kmh(car.state().speed) > 50.0, "{:?}", car.state());
    car.set_controls(pedals(0.0, 0.8));
    run(&mut car, &flat(), 6.0);
    let s = car.state();
    assert_eq!((s.engine, s.speed, s.gear), (EngineState::Running, 0.0, 4));
}

#[test]
fn auto_start_restarts_a_stalled_engine() {
    let mut car = manual(DriverAids {
        auto_start: true,
        ..DriverAids::NONE
    });
    in_gear(&mut car, &flat(), 1);
    release_clutch(&mut car, &flat(), 0.0, 0.05);
    run(&mut car, &flat(), 2.0);
    assert_eq!(
        car.state().engine,
        EngineState::Stalled,
        "còn gài số, chưa đạp côn thì chờ"
    );
    car.set_controls(feet(0.0, 0.0, 1.0));
    run(&mut car, &flat(), 1.5);
    assert_eq!(car.state().engine, EngineState::Running);
    // Tự tắt máy thì máy không tự nổ lại.
    assert!(car.press_start());
    run(&mut car, &flat(), 3.0);
    assert_eq!(car.state().engine, EngineState::Off);
}

#[test]
fn simple_gearbox_drives_like_an_automatic() {
    let all = DriverAids {
        auto_clutch: true,
        auto_start: true,
        anti_stall: true,
        hill_start: true,
        simple_gearbox: true,
    };
    let mut car = manual(all);
    car.set_controls(pedals(0.0, 1.0));
    assert!(car.select(Selector::D));
    car.set_controls(pedals(1.0, 0.0));
    let t = run_until(&mut car, &flat(), 20.0, |c| {
        c.state().speed >= kmh_to_ms(100.0)
    });
    assert_between("Số sàn, hỗ trợ đủ, 0-100 km/h, s", t, 6.5, 10.0);
    for throttle in [0.15, 0.3, 0.6] {
        car.set_controls(pedals(0.0, 1.0));
        run(&mut car, &flat(), 6.0);
        assert_eq!(
            (car.state().gear, car.state().engine),
            (1, EngineState::Running)
        );
        car.set_controls(pedals(throttle, 0.0));
        let (mut downs, mut gear) = (0, 1);
        for _ in 0..(25.0 / TICK) as usize {
            car.advance(TICK, &flat());
            downs += usize::from(car.state().gear < gear);
            gear = car.state().gear;
        }
        assert_eq!(downs, 0, "ga {throttle}: tăng tốc đều mà lại xuống số");
        assert!(gear >= 4, "ga {throttle}: {:?}", car.state());
    }
}

// --- Hộp số tự động

/// Các lần lên số khi giữ ga cố định: (số cũ, vòng tua lúc đổi).
fn upshifts(selector: Selector, throttle: f64, seconds: f64) -> Vec<(i32, f64)> {
    let mut car = ready(selector);
    car.set_controls(pedals(throttle, 0.0));
    let (mut found, mut last) = (vec![], car.state().clone());
    for _ in 0..(seconds / TICK) as usize {
        car.advance(TICK, &flat());
        if car.state().gear > last.gear {
            found.push((last.gear, last.engine_rpm));
        }
        last = car.state().clone();
    }
    found
}

#[test]
fn automatic_shifts_in_the_right_band() {
    let light = upshifts(Selector::D, 0.15, 25.0);
    let full = upshifts(Selector::D, 1.0, 12.0);
    let sport = upshifts(Selector::S, 0.15, 25.0);
    println!("Lên số, ga 15%: {light:.0?}\nga 100%: {full:.0?}\nS, ga 15%: {sport:.0?}");
    // Dữ liệu xe: 1800 vòng/phút khi nhả ga, 6000 khi hết ga, tính ở trục vào hộp số; máy quay nhanh hơn chút vì biến mô trượt.
    assert!(light.len() >= 4 && light.iter().all(|(_, rpm)| (1750.0..2400.0).contains(rpm)));
    assert!(full.len() >= 3 && full.iter().all(|(_, rpm)| (5800.0..6500.0).contains(rpm)));
    assert!(sport.iter().all(|(_, rpm)| (3000.0..3900.0).contains(rpm)));
}

#[test]
fn shifting_takes_time_and_drops_the_revs_smoothly() {
    let mut car = ready(Selector::D);
    car.set_controls(pedals(0.5, 0.0));
    run_until(&mut car, &flat(), 10.0, |c| c.state().gear == 3);
    let start = car.state().engine_rpm;
    let mut biggest = 0.0_f64;
    let mut time = 0.0;
    let mut last = start;
    while time < 0.6 {
        car.advance(TICK, &flat());
        time += TICK;
        biggest = biggest.max((car.state().engine_rpm - last).abs());
        last = car.state().engine_rpm;
    }
    println!(
        "Lên số 3: {start:.0} xuống {last:.0} vòng/phút, mỗi nhịp đổi nhiều nhất {biggest:.0}"
    );
    assert!(start - last > 500.0 && biggest < 250.0);
}

#[test]
fn kickdown_drops_several_gears() {
    let mut car = cruising(80.0);
    for _ in 0..(15.0 / TICK) as usize {
        let error = kmh_to_ms(80.0) - car.state().speed;
        car.set_controls(pedals((0.3 * error + 0.12).clamp(0.0, 1.0), 0.0));
        car.advance(TICK, &flat());
    }
    let (gear, rpm) = (car.state().gear, car.state().engine_rpm);
    car.set_controls(pedals(1.0, 0.0));
    run(&mut car, &flat(), 0.8);
    let s = car.state();
    println!(
        "Đạp lút ga ở 80 km/h: số {gear} ({rpm:.0} vòng/phút) xuống {} ({:.0})",
        s.gear, s.engine_rpm
    );
    assert!(s.gear <= gear - 3 && s.engine_rpm > 3500.0);
}

#[test]
fn creeps_at_walking_speed() {
    // Số lùi dài hơn số 1 (4.0 so với 5.25) nên bò nhanh hơn một chút.
    for (selector, what) in [
        (Selector::D, "Tự bò ở D, km/h"),
        (Selector::R, "Tự bò ở R, km/h"),
    ] {
        let mut car = ready(selector);
        car.set_controls(Controls::default());
        run(&mut car, &flat(), 15.0);
        assert_between(what, ms_to_kmh(car.state().speed).abs(), 5.0, 8.0);
        // Gài số thì máy chạy chậm hơn ở N, và không được ì tới mức chết máy.
        assert!((700.0..800.0).contains(&car.state().engine_rpm));
    }
}

#[test]
fn dangerous_selections_are_refused_while_moving() {
    let mut car = cruising(40.0);
    car.set_controls(pedals(0.0, 1.0));
    for to in [Selector::R, Selector::P] {
        assert!(!car.select(to));
        assert_eq!(car.state().refusal, Some(Refusal::Moving));
        assert_eq!(car.state().selector, Selector::D);
    }
    assert!(!car.press_start(), "đang chạy thì không tắt máy được");
}

#[test]
fn manual_mode_of_the_automatic_holds_gears() {
    let mut car = cruising(60.0);
    car.set_controls(pedals(0.2, 0.0));
    run(&mut car, &flat(), 2.0);
    let gear = car.state().gear;
    assert!(car.shift(-1));
    assert_eq!(
        (car.state().selector, car.state().gear),
        (Selector::M, gear - 1)
    );
    run(&mut car, &flat(), 3.0);
    assert_eq!(car.state().gear, gear - 1, "giữ số người lái chọn");
    while car.shift(-1) {}
    assert_eq!(
        car.state().refusal,
        Some(Refusal::OverRev),
        "{:?}",
        car.state()
    );
    assert!(car.state().gear >= 2);
    car.set_controls(pedals(0.0, 1.0));
    run(&mut car, &flat(), 4.0);
    assert_eq!((car.state().gear, car.state().speed), (1, 0.0));
    assert!(car.select(Selector::D));
    assert!(car.select(Selector::N) && !car.shift(1));
}

#[test]
fn engine_brakes_harder_in_a_low_gear_of_the_automatic() {
    let slowdown = |low: bool| {
        let mut car = cruising(60.0);
        car.set_controls(Controls::default());
        run(&mut car, &flat(), 1.0);
        if low {
            while car.state().gear > 2 {
                assert!(car.shift(-1), "{:?}", car.state());
                run(&mut car, &flat(), 0.3);
            }
        }
        run(&mut car, &flat(), 0.5);
        let before = car.state().speed;
        run(&mut car, &flat(), 2.0);
        (before - car.state().speed) / 2.0
    };
    let (drive, second) = (slowdown(false), slowdown(true));
    println!("Nhả ga ở 60 km/h: D {drive:.2} m/s², số 2 {second:.2} m/s²");
    assert!(second > drive + 0.2);
}

// --- Ổn định

#[test]
fn manual_car_is_frame_rate_independent_and_survives_random_input() {
    let play = |delta: f64| {
        let mut car = manual(DriverAids::NONE);
        let mut seed = 11_u32;
        let mut random = || {
            seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            f64::from(seed >> 16) / 65536.0
        };
        for _ in 0..400 {
            car.set_controls(Controls {
                steer: random() * 0.4 - 0.2,
                ..feet(
                    random(),
                    (random() - 0.6).max(0.0),
                    (random() * 3.0 - 1.0).clamp(0.0, 1.0),
                )
            });
            car.shift_to((random() * 8.0) as i32 - 1);
            if random() < 0.2 || car.state().engine == EngineState::Stalled {
                car.press_start();
            }
            for _ in 0..(0.2 / delta).round() as usize {
                car.advance(delta, &flat());
            }
            let s = car.state();
            assert!(s.speed.abs() < 90.0 && s.engine_rpm < 16000.0, "{s:?}");
            assert!(s.wheel_speed.iter().all(|w| w.abs() < 500.0), "{s:?}");
        }
        car.state().clone()
    };
    let base = play(1.0 / 60.0);
    for fps in [30.0, 120.0] {
        assert_eq!(play(1.0 / fps).pose, base.pose, "{fps} FPS");
    }
}
