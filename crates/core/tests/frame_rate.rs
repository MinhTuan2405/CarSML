//! Bảo vệ: V01-05 "kết quả giống nhau ở 30 và 120 FPS"; mục 18.
//! Cùng một kịch bản lái, chia khung hình khác nhau, phải ra cùng kết quả.

mod common;

use carsml_core::vehicle::{
    Controls, MAX_TICKS_PER_CALL, Selector, TICK, VehicleSim, VehicleState,
};
use common::*;

/// Sai khác cho phép giữa hai FPS: 1 micromet và 1 micro radian.
const TOLERANCE: f64 = 1e-6;

/// Tăng tốc, chuyển làn, cà lan can, phanh gấp, lùi, đánh lái, dừng. Mốc thời gian tính bằng giây.
fn driver(second: usize) -> (Controls, Option<Selector>) {
    let c = |throttle, brake, steer, handbrake| Controls {
        throttle,
        brake,
        steer,
        handbrake,
        clutch: 0.0,
    };
    match second {
        0 => (c(0.0, 1.0, 0.0, 0.0), Some(Selector::D)),
        1..8 => (c(1.0, 0.0, 0.0, 0.0), None),
        8 => (c(0.4, 0.0, -0.05, 0.0), None),
        9 => (c(0.4, 0.0, 0.05, 0.0), None),
        10..13 => (c(0.6, 0.0, 0.04, 0.0), None),
        13..18 => (c(0.0, 1.0, -0.1, 0.0), None),
        18 => (c(0.0, 1.0, 0.0, 0.0), Some(Selector::R)),
        19..23 => (c(0.4, 0.0, 0.5, 0.0), None),
        23 => (c(0.0, 0.0, -1.0, 1.0), None),
        24..27 => (c(0.0, 1.0, 0.0, 0.0), None),
        27 => (c(0.0, 1.0, 0.0, 0.0), Some(Selector::D)),
        _ => (c(0.7, 0.0, 0.6, 0.0), None),
    }
}

const SECONDS: usize = 35;

fn drive(frame: impl Fn(usize) -> f64) -> (VehicleState, f64) {
    let mut world = flat();
    world.walls.push(Wall {
        min: (6.0, -5000.0),
        max: (6.2, 100.0),
    });
    let mut car = VehicleSim::new(spec());
    let mut touched = f64::MAX;
    let mut n = 0;
    for second in 0..SECONDS {
        let (controls, selector) = driver(second);
        car.set_controls(controls);
        if let Some(s) = selector {
            assert!(car.select(s), "giây {second}: {:?}", car.state());
        }
        // Chia trọn một giây thành các khung hình; khung cuối cắt đúng mốc.
        let mut left = 1.0;
        while left > 1e-12 {
            let dt = frame(n).min(left);
            car.advance(dt, &world);
            left -= dt;
            n += 1;
        }
        touched = touched.min(6.0 - car.state().pose.position.x);
    }
    (car.state().clone(), touched)
}

#[test]
fn same_result_at_any_frame_rate() {
    let (base, clearance) = drive(|_| 1.0 / 30.0);
    assert!(clearance < 1.2, "kịch bản phải có lúc cà lan can");
    assert!(base.distance > 300.0);
    let jitter = |n: usize| 0.004 + 0.03 * ((n * 7919) % 101) as f64 / 101.0;
    for (name, state) in [
        ("60 FPS", drive(|_| 1.0 / 60.0).0),
        ("120 FPS", drive(|_| 1.0 / 120.0).0),
        ("144 FPS", drive(|_| 1.0 / 144.0).0),
        ("FPS thất thường", drive(jitter).0),
    ] {
        let position = (state.pose.position - base.pose.position).length();
        let yaw = (state.pose.yaw - base.pose.yaw).abs();
        let speed = (state.speed - base.speed).abs();
        println!("30 FPS và {name}: lệch {position:e} m, {yaw:e} rad, {speed:e} m/s");
        assert!(position < TOLERANCE && yaw < TOLERANCE && speed < TOLERANCE);
        assert_eq!(state, base, "mọi trường phải khớp vì chuỗi tick giống nhau");
    }
}

#[test]
fn render_pose_moves_smoothly_between_ticks() {
    let mut car = cruising(100.0);
    let mut last = car.render_pose().position.z;
    let mut steps = vec![];
    for _ in 0..240 {
        car.advance(1.0 / 240.0, &flat());
        let z = car.render_pose().position.z;
        steps.push(last - z);
        last = z;
    }
    // Khoảng 27.8 m/s / 240 mỗi khung, không khung nào đứng yên hay nhảy cả nhịp.
    assert!(steps.iter().all(|s| (0.10..0.14).contains(s)), "{steps:?}");
}

#[test]
fn a_very_long_frame_is_cut_short() {
    let mut car = cruising(50.0);
    let start = car.state().distance;
    car.advance(10.0, &flat());
    let moved = car.state().distance - start;
    let most = f64::from(MAX_TICKS_PER_CALL) * TICK * car.state().speed.max(15.0);
    assert!(moved > 0.0 && moved < 1.1 * most, "{moved}");
}
