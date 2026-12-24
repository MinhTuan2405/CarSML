//! Bảng diễn biến theo thời gian khi tăng tốc, phanh, bò, chạy hết tốc độ: để biết một số đo lệch từ đâu. Không chấm đạt hay hỏng.
//! `cargo test -p carsml-core --test trace -- --ignored --nocapture --test-threads=1`

mod common;

use carsml_core::units::{kmh_to_ms, ms_to_kmh};
use carsml_core::vehicle::{Controls, Selector, TICK, VehicleSim};
use common::*;

/// Độ trượt dọc của bánh, phần trăm: dương là quay nhanh hơn đường, âm là đang bị phanh ghì.
fn slip(car: &VehicleSim, wheel: usize) -> f64 {
    let s = car.state();
    let rim = s.wheel_speed[wheel] * car.spec().tire.radius;
    100.0 * (rim - s.speed) / s.speed.abs().max(1.0)
}

fn row(car: &VehicleSim, t: f64, acceleration: f64) {
    let s = car.state();
    let load = s.wheel_load;
    println!(
        "{t:6.2} {:7.1} {acceleration:7.2} {:4} {:6.0} {:6.0} {:7.0} {:7.1} {:7.1} {:7.0} {:7.0} {:>4} {:>4}",
        ms_to_kmh(s.speed),
        s.gear,
        s.engine_rpm,
        s.input_rpm,
        s.engine_torque,
        slip(car, 0),
        slip(car, 2),
        load[0] + load[1],
        load[2] + load[3],
        if s.traction_control_active { "TCS" } else { "" },
        if s.abs_active { "ABS" } else { "" },
    );
}

/// Chạy tới khi xong, in một dòng mỗi `every` nhịp. Gia tốc là trung bình trong khoảng đó.
fn trace(car: &mut VehicleSim, every: usize, limit: f64, done: impl Fn(&VehicleSim) -> bool) {
    println!(
        "  giây    km/h    m/s²   số    máy   trục mô-men  trượt trước, sau %  tải trước, sau"
    );
    let world = flat();
    let mut last = car.state().speed;
    for i in 1..=(limit / TICK) as usize {
        car.advance(TICK, &world);
        let finished = done(car);
        if i % every == 0 || finished {
            let steps = if i % every == 0 { every } else { i % every };
            let speed = car.state().speed;
            row(car, i as f64 * TICK, (speed - last) / (steps as f64 * TICK));
            last = speed;
        }
        if finished {
            break;
        }
    }
}

#[test]
#[ignore = "chỉ in bảng"]
fn full_throttle() {
    let mut car = ready(Selector::D);
    car.set_controls(pedals(1.0, 0.0));
    trace(&mut car, 6, 30.0, |c| c.state().speed >= kmh_to_ms(100.0));
}

#[test]
#[ignore = "chỉ in bảng"]
fn full_braking() {
    for grip in [1.0, WET] {
        println!("Độ bám {grip}");
        let mut car = cruising(100.0);
        // Trong 0,3 giây đầu in từng nhịp để thấy phanh ăn dần.
        car.set_controls(pedals(0.0, 1.0));
        trace(&mut car, 1, 0.3, |_| false);
        if grip == 1.0 {
            trace(&mut car, 3, 10.0, |c| c.state().speed <= 0.0);
        }
    }
}

#[test]
#[ignore = "chỉ in bảng"]
fn creeping() {
    for selector in [Selector::D, Selector::R] {
        let mut car = ready(selector);
        car.set_controls(Controls::default());
        trace(&mut car, 60, 15.0, |_| false);
    }
}

#[test]
#[ignore = "chỉ in bảng"]
fn to_top_speed() {
    let mut car = ready(Selector::D);
    car.set_controls(pedals(1.0, 0.0));
    trace(&mut car, 300, 90.0, |_| false);
}
