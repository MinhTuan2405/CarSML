//! Kiểm tra cảm giác lái cơ bản của sedan cỡ D so với số của hãng và mức hợp lý cho xe cùng cỡ.
//! Xem số đo: `cargo test -p carsml-core --test driving -- --nocapture`.

mod common;

use carsml_core::units::{kmh_to_ms, ms_to_kmh};
use carsml_core::vehicle::{Controls, Selector, TICK, VehicleSim};
use common::*;

fn time_to(kmh: f64) -> f64 {
    let mut car = ready(Selector::D);
    car.set_controls(pedals(1.0, 0.0));
    run_until(&mut car, &flat(), 30.0, |c| {
        c.state().speed >= kmh_to_ms(kmh)
    })
}

/// Vận tốc ngang của trọng tâm, dương là sang trái.
fn sideways(car: &VehicleSim) -> f64 {
    let s = car.state();
    s.velocity.z * s.pose.yaw.sin() - s.velocity.x * s.pose.yaw.cos()
}

fn holding_speed(car: &VehicleSim, kmh: f64, steer: f64) -> Controls {
    let error = kmh_to_ms(kmh) - car.state().speed;
    Controls {
        steer,
        ..pedals((0.3 * error + 0.15).clamp(0.0, 1.0), 0.0)
    }
}

#[test]
fn accelerates_like_the_reference_car() {
    // Hãng ghi 0-100 trong 6.8 s. Xe ở đây chở thêm người và có độ trễ chân ga.
    assert_between("0-50 km/h, s", time_to(50.0), 2.4, 3.8);
    assert_between("0-100 km/h, s", time_to(100.0), 6.5, 7.1);
}

#[test]
fn brakes_from_100_in_a_realistic_distance() {
    // Hãng ghi 35 m. Ở đây gồm cả lúc phanh chưa ăn hết.
    let mut car = cruising(100.0);
    let start = car.state().distance;
    car.set_controls(pedals(0.0, 1.0));
    run_until(&mut car, &flat(), 10.0, |c| c.state().speed <= 0.0);
    assert_between(
        "Phanh 100-0 km/h, m",
        car.state().distance - start,
        33.0,
        37.0,
    );

    // Thân xe còn nhún lại sau khi dừng, nhưng xe không trôi; hết nhún thì đứng im tuyệt đối. Đo ở tầm trọng tâm: gốc `pose` nằm
    // sát đường nên tự quét gần 2 cm khi thân xe hết chúi, dù bánh không nhúc nhích.
    let middle = |car: &VehicleSim| {
        let pose = car.state().pose;
        pose.position + pose.axes()[1] * car.spec().body.com_height
    };
    let stopped = middle(&car);
    run(&mut car, &flat(), 4.0);
    let still = car.state().pose;
    let drift = middle(&car) - stopped;
    assert!(drift.x.hypot(drift.z) < 0.002, "{drift:?}");
    assert!(drift.y.abs() < 0.02, "{drift:?}");
    run(&mut car, &flat(), 5.0);
    assert_eq!(car.state().pose, still, "đã dừng thì không được trôi");
}

#[test]
fn abs_keeps_wheels_turning_and_steerable() {
    let turned = |abs: bool| {
        let mut spec = spec();
        spec.brakes.abs = abs;
        let mut car = VehicleSim::new(spec);
        car.set_controls(pedals(0.0, 1.0));
        assert!(car.select(Selector::D));
        car.set_controls(pedals(1.0, 0.0));
        run_until(&mut car, &flat(), 30.0, |c| {
            c.state().speed >= kmh_to_ms(80.0)
        });
        car.set_controls(Controls {
            steer: -0.3,
            ..pedals(0.0, 1.0)
        });
        run(&mut car, &flat(), 1.0);
        (-car.state().pose.position.x, car.state().wheel_speed[0])
    };
    let (with_abs, rolling) = turned(true);
    let (without, locked) = turned(false);
    assert!(rolling > 5.0);
    assert_eq!(locked, 0.0);
    println!("Né sang trái khi phanh gấp: có ABS {with_abs:.2} m, không ABS {without:.2} m");
    assert!(with_abs > 2.5 * without.abs());
}

#[test]
fn coasts_down_and_engine_braking_adds_drag() {
    let coast = |selector| {
        let mut car = cruising(100.0);
        car.set_controls(Controls::default());
        assert!(car.select(selector));
        let start = car.state().distance;
        run_until(&mut car, &flat(), 300.0, |c| {
            c.state().speed <= kmh_to_ms(50.0)
        });
        car.state().distance - start
    };
    let neutral = coast(Selector::N);
    let drive = coast(Selector::D);
    assert_between("Thả trôi 100-50 km/h ở N, m", neutral, 1100.0, 2000.0);
    assert_between("Thả trôi 100-50 km/h ở D, m", drive, 500.0, 1300.0);
    assert!(drive < 0.75 * neutral);
}

#[test]
fn coasting_in_neutral_comes_to_a_complete_stop() {
    let mut car = cruising(20.0);
    car.set_controls(Controls::default());
    car.select(Selector::N);
    run_until(&mut car, &flat(), 120.0, |c| c.state().speed == 0.0);
}

#[test]
fn turning_circle_matches_the_reference_car() {
    // Hãng ghi vòng quay giữa hai lề 11.4-11.8 m: đường kính vết bánh trước phía ngoài.
    for steer in [-1.0, 1.0] {
        let mut car = ready(Selector::D);
        car.set_controls(Controls {
            steer,
            ..Controls::default()
        });
        run(&mut car, &flat(), 5.0);
        let (mut low, mut high) = (f64::MAX, f64::MIN);
        for _ in 0..(40.0 / TICK) as usize {
            car.advance(TICK, &flat());
            let b = &car.spec().body;
            let pose = car.state().pose;
            let [right, _, back] = pose.axes();
            // Bánh ngoài nằm ngược phía đánh lái.
            let ahead = 0.5 * b.length - b.front_overhang;
            let wheel = pose.position + back * -ahead + right * (-steer * 0.5 * b.track_front);
            low = low.min(wheel.x);
            high = high.max(wheel.x);
        }
        assert_eq!(car.state().yaw_rate > 0.0, steer < 0.0);
        assert_between("Đường kính quay đầu, m", high - low, 11.2, 12.0);
    }
}

#[test]
fn follows_gentle_corner_but_slides_when_too_fast() {
    // Cùng góc lái, ứng với bán kính khoảng 24 m.
    let corner = |kmh: f64| {
        let mut car = cruising(kmh);
        for _ in 0..(3.0 / TICK) as usize {
            car.set_controls(holding_speed(&car, kmh, -0.2));
            car.advance(TICK, &flat());
        }
        let s = car.state();
        let radius = s.speed / s.yaw_rate;
        (radius, s.speed * s.yaw_rate, s.wheel_slip[0])
    };
    let (slow_radius, slow_accel, slow_slip) = corner(30.0);
    let (fast_radius, fast_accel, fast_slip) = corner(100.0);
    println!("30 km/h: R {slow_radius:.1} m, {slow_accel:.1} m/s², trượt {slow_slip:.2} m/s");
    println!("100 km/h: R {fast_radius:.1} m, {fast_accel:.1} m/s², trượt {fast_slip:.2} m/s");
    assert!((22.0..28.0).contains(&slow_radius));
    assert!(slow_slip < 0.5);
    assert!(fast_radius > 2.5 * slow_radius, "phải trượt ra ngoài cua");
    assert!(fast_slip > 2.0);
    assert!(
        (6.5..10.7).contains(&fast_accel),
        "gia tốc ngang không vượt giới hạn bám"
    );
}

#[test]
fn steering_returns_to_center() {
    let mut car = cruising(40.0);
    car.set_controls(Controls {
        steer: 0.4,
        ..pedals(0.2, 0.0)
    });
    run(&mut car, &flat(), 1.0);
    assert!(car.state().steering_wheel < -3.0, "phải là góc âm");
    assert!(car.state().yaw_rate < -0.1);
    car.set_controls(pedals(0.2, 0.0));
    run(&mut car, &flat(), 1.5);
    assert_eq!(car.state().steering_wheel, 0.0);
    assert!(car.state().yaw_rate.abs() < 0.01);
}

#[test]
fn reverses_and_steers_backwards() {
    let mut car = ready(Selector::R);
    assert_eq!(car.state().gear, -1);
    car.set_controls(pedals(0.3, 0.0));
    run(&mut car, &flat(), 3.0);
    let s = car.state();
    assert!(s.speed < -2.0 && s.pose.position.z > 3.0, "{s:?}");
    assert!(s.wheel_speed.iter().all(|w| *w < 0.0));
    assert!(s.pose.position.x.abs() < 1e-6);
    assert!(!car.select(Selector::D), "đang lùi nhanh thì không vào D");

    // Lùi và đánh lái trái: đuôi xe sang trái, đầu xe quay sang phải.
    car.set_controls(Controls {
        steer: -1.0,
        ..pedals(0.1, 0.0)
    });
    run(&mut car, &flat(), 2.0);
    assert!(car.state().yaw_rate < -0.1);
    assert!(car.state().pose.position.x < -0.2);

    car.set_controls(pedals(0.0, 1.0));
    run(&mut car, &flat(), 2.0);
    assert_eq!(car.state().speed, 0.0);
    assert!(car.select(Selector::D));
}

#[test]
fn stays_straight_and_stable_at_high_speed() {
    for kmh in [130.0, 180.0] {
        let mut car = cruising(kmh);
        for _ in 0..(20.0 / TICK) as usize {
            car.set_controls(holding_speed(&car, kmh, 0.0));
            car.advance(TICK, &flat());
        }
        assert!(
            car.state().pose.position.x.abs() < 1e-3,
            "tự lệch khỏi đường"
        );

        // Giật nhẹ vô lăng rồi trả: xe phải tự hết lắc, không văng đuôi.
        for i in 0..(5.0 / TICK) as usize {
            let steer = if i < 18 { 0.06 } else { 0.0 };
            car.set_controls(holding_speed(&car, kmh, steer));
            car.advance(TICK, &flat());
            assert!(sideways(&car).abs() < 0.12 * car.state().speed);
        }
        let s = car.state();
        println!("{kmh} km/h sau khi giật lái: {:.5} rad/s", s.yaw_rate);
        assert!(s.yaw_rate.abs() < 1e-3 && sideways(&car).abs() < 0.02);
    }
}

#[test]
fn creeps_from_standstill_and_brake_holds_it() {
    let mut car = ready(Selector::D);
    assert_eq!(car.state().speed, 0.0, "đạp phanh ở D thì đứng yên");
    car.set_controls(Controls::default());
    run(&mut car, &flat(), 15.0);
    assert_between("Tốc độ bò, km/h", ms_to_kmh(car.state().speed), 5.0, 8.0);
}

#[test]
fn shifts_up_when_cruising_and_kicks_down() {
    let mut car = cruising(100.0);
    for _ in 0..(20.0 / TICK) as usize {
        car.set_controls(holding_speed(&car, 100.0, 0.0));
        car.advance(TICK, &flat());
    }
    assert!(car.state().gear >= 7, "{:?}", car.state());
    assert_between(
        "Vòng tua ở 100 km/h",
        car.state().engine_rpm,
        1400.0,
        2200.0,
    );

    car.set_controls(pedals(1.0, 0.0));
    run(&mut car, &flat(), 1.0);
    assert!(car.state().gear <= 4, "{:?}", car.state());
    assert!(car.state().engine_rpm > 3500.0);

    car.set_controls(pedals(0.0, 1.0));
    run(&mut car, &flat(), 5.0);
    assert_eq!((car.state().gear, car.state().speed), (1, 0.0));
}

#[test]
fn does_not_hunt_between_gears() {
    let mut car = cruising(20.0);
    for throttle in [0.1, 0.3, 0.6, 1.0] {
        car.set_controls(pedals(throttle, 0.0));
        run(&mut car, &flat(), 5.0);
        let (mut shifts, mut gear) = (0, car.state().gear);
        for _ in 0..(20.0 / TICK) as usize {
            car.advance(TICK, &flat());
            shifts += usize::from(car.state().gear < gear);
            gear = car.state().gear;
        }
        assert_eq!(shifts, 0, "tăng tốc đều ở ga {throttle} mà lại xuống số");
    }
}

#[test]
fn slope_pulls_the_car_and_brakes_hold_it() {
    // Dốc 10% xuống theo hướng đầu xe (-Z).
    let mut hill = flat();
    hill.ground = |_, z| Some(0.1 * z);
    let roll = |selector, controls, seconds| {
        let mut car = VehicleSim::new(spec());
        car.set_controls(pedals(0.0, 1.0));
        assert!(car.select(selector));
        run(&mut car, &hill, 1.0);
        car.set_controls(controls);
        run(&mut car, &hill, seconds);
        car
    };
    let free = roll(Selector::N, Controls::default(), 5.0);
    // g·(sin - cản lăn)·t
    assert_between("Trôi dốc 10% sau 5 s, m/s", free.state().speed, 4.0, 4.6);
    assert!((free.state().pose.position.y - 0.1 * free.state().pose.position.z).abs() < 0.02);

    let held = Controls {
        handbrake: 1.0,
        ..Controls::default()
    };
    for (selector, controls) in [
        (Selector::N, held),
        (Selector::N, pedals(0.0, 0.5)),
        (Selector::P, Controls::default()),
    ] {
        let car = roll(selector, controls, 30.0);
        assert_eq!(car.state().speed, 0.0, "{selector:?} {controls:?}");
        assert!(car.state().pose.position.z.abs() < 0.01);
    }

    let up = roll(Selector::R, pedals(0.5, 0.0), 4.0);
    assert!(up.state().speed < -2.0, "phải lùi lên dốc được");
}

#[test]
fn falls_when_the_ground_ends_and_lands_again() {
    // Mặt đường kết thúc ở z = -30, bên dưới 5 m có mặt khác.
    let mut world = flat();
    world.ground = |_, z| Some(if z > -30.0 { 0.0 } else { -5.0 });
    let mut car = ready(Selector::D);
    car.set_controls(pedals(0.6, 0.0));
    run_until(&mut car, &world, 10.0, |c| c.state().wheels_on_ground == 0);
    let t = run_until(&mut car, &world, 5.0, |c| c.state().wheels_on_ground == 4);
    // Rơi tự do 5 m mất 1.01 s. Tính tới khi cả bốn bánh chạm: đuôi xe rời mép sau cùng, chạm sau cùng.
    assert_between("Thời gian rơi 5 m, s", t, 0.8, 1.2);
    run(&mut car, &world, 4.0);
    assert!((car.state().pose.position.y + 5.0).abs() < 0.01);
}

#[test]
fn burns_a_plausible_amount_of_fuel_and_stops_when_empty() {
    let mut car = cruising(90.0);
    let hold = |car: &mut VehicleSim, seconds: f64| {
        for _ in 0..(seconds / TICK) as usize {
            car.set_controls(holding_speed(car, 90.0, 0.0));
            car.advance(TICK, &flat());
        }
    };
    hold(&mut car, 30.0);
    let (fuel, distance) = (car.state().fuel_used_l, car.state().distance);
    hold(&mut car, 60.0);
    let used = car.state().fuel_used_l - fuel;
    let per_100km = used / (car.state().distance - distance) * 100_000.0;
    assert_between("Tiêu hao ở 90 km/h, l/100 km", per_100km, 4.5, 7.5);

    car.set_fuel(0.0);
    car.set_controls(pedals(1.0, 0.0));
    let speed = car.state().speed;
    run(&mut car, &flat(), 5.0);
    assert!(car.state().speed < speed - 1.0);
    assert_eq!(car.state().fuel_l, 0.0);
}

#[test]
fn survives_random_and_invalid_input() {
    let mut car = ready(Selector::D);
    car.set_controls(Controls {
        throttle: f64::NAN,
        brake: -5.0,
        steer: 9.0,
        handbrake: f64::INFINITY,
        clutch: f64::NAN,
    });
    car.advance(f64::NAN, &flat());
    car.advance(-1.0, &flat());
    let mut seed = 7_u32;
    let mut random = || {
        seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
        f64::from(seed >> 16) / 65536.0
    };
    for _ in 0..3000 {
        car.set_controls(Controls {
            throttle: random() * 1.5 - 0.2,
            brake: (random() - 0.7).max(0.0),
            steer: random() * 2.0 - 1.0,
            handbrake: (random() - 0.8).max(0.0) * 5.0,
            clutch: 0.0,
        });
        car.select([Selector::P, Selector::R, Selector::N, Selector::D][(random() * 4.0) as usize]);
        run(&mut car, &flat(), 0.1);
        let s = car.state();
        assert!(s.speed.abs() < 90.0 && s.yaw_rate.abs() < 10.0, "{s:?}");
        assert!((0.0..=6700.0).contains(&s.engine_rpm), "{s:?}");
        assert!(s.wheel_speed.iter().all(|w| w.abs() < 400.0), "{s:?}");
    }
}
