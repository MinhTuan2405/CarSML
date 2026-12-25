//! Bảo vệ: V02-01 "test mục 18 phần treo và lốp đạt"; mục 18.
//! Hệ thống treo và lốp: bộ test mục 18 phần chưa có ở driving.rs, collision.rs, frame_rate.rs.
//! Xem số đo: `cargo test -p carsml-core --test suspension -- --nocapture`.

mod common;

use carsml_core::units::{kmh_to_ms, ms_to_kmh};
use carsml_core::vehicle::{Controls, Selector, TICK, Vec3, VehicleSim, VehicleState};
use common::*;

const GRAVITY: f64 = 9.81;

/// Tải cầu trước, cầu sau, bên trái, bên phải, N.
fn axle_loads(s: &VehicleState) -> [f64; 4] {
    let l = s.wheel_load;
    [l[0] + l[1], l[2] + l[3], l[0] + l[2], l[1] + l[3]]
}

/// Góc giữa hướng đầu xe và hướng chạy, độ.
fn drift(car: &VehicleSim) -> f64 {
    let s = car.state();
    let side = s.velocity.z * s.pose.yaw.sin() - s.velocity.x * s.pose.yaw.cos();
    side.atan2(s.speed).to_degrees()
}

fn keep_speed(car: &VehicleSim, kmh: f64, steer: f64) -> Controls {
    let error = kmh_to_ms(kmh) - car.state().speed;
    Controls {
        steer,
        ..pedals((0.3 * error + 0.15).clamp(0.0, 1.0), 0.0)
    }
}

fn assert_sane(car: &VehicleSim) {
    let s = car.state();
    let p = s.pose.position;
    assert!(
        [p.x, p.y, p.z, s.speed, s.yaw_rate, s.pitch, s.roll]
            .iter()
            .chain(&s.wheel_load)
            .chain(&s.wheel_travel)
            .chain(&s.wheel_speed)
            .all(|v| v.is_finite()),
        "{s:?}"
    );
    // Quá 12 lần trọng lượng xe trên một bánh là nổ số chứ không phải cú xóc.
    assert!(s.wheel_load.iter().all(|l| *l < 220_000.0), "{s:?}");
}

#[test]
fn stands_still_without_shaking() {
    let mut car = ready(Selector::N);
    run(&mut car, &flat(), 3.0);
    let before = car.state().clone();
    let weight = car.spec().body.mass * GRAVITY;
    for _ in 0..(60.0 / TICK) as usize {
        car.advance(TICK, &flat());
        assert_eq!(car.state().pose, before.pose, "đứng yên mà thân xe rung");
    }
    let [front, rear, left, right] = axle_loads(car.state());
    println!("Tải đứng yên: trước {front:.0} N, sau {rear:.0} N");
    assert!(((front + rear) / weight - 1.0).abs() < 0.005);
    assert!((front / weight - car.spec().body.front_weight_share).abs() < 0.005);
    assert!((left - right).abs() < 1.0);
}

#[test]
fn hard_braking_dives_and_loads_the_front_axle() {
    let mut car = cruising(100.0);
    let rest = car.spec().body.front_weight_share * car.spec().body.mass * GRAVITY;
    car.set_controls(pedals(0.0, 1.0));
    run(&mut car, &flat(), 1.2);
    let before = car.state().speed;
    run(&mut car, &flat(), 0.1);
    let s = car.state().clone();
    let slowing = (before - s.speed) / 0.1;
    let [front, _, _, _] = axle_loads(&s);
    // Chuyển tải theo sách: m·a·h/L.
    let b = &car.spec().body;
    let expected = rest + b.mass * slowing * b.com_height / b.wheelbase;
    println!(
        "Phanh gấp: chậm lại {slowing:.1} m/s², cầu trước {rest:.0} -> {front:.0} N (tính tay {expected:.0})"
    );
    assert!((front / expected - 1.0).abs() < 0.05);
    // Sedan êm thường chúi khoảng 1-2 độ khi phanh 1 g.
    assert_between("Chúi khi phanh gấp, độ", -s.pitch.to_degrees(), 0.7, 2.5);
    assert!(s.wheel_travel[0] > 0.015 && s.wheel_travel[2] < -0.015);
    assert!(s.abs_active);

    // Tăng tốc thì ngược lại: mũi ngóc, cầu trước nhẹ đi.
    let mut car = ready(Selector::D);
    car.set_controls(pedals(1.0, 0.0));
    run(&mut car, &flat(), 2.0);
    assert!(car.state().pitch > 0.003 && axle_loads(car.state())[0] < rest);
}

#[test]
fn cornering_leans_on_the_outer_wheels_until_the_tires_let_go() {
    // Cua trái: thân xe nghiêng sang phải, bánh phải gánh nhiều hơn.
    let corner = |steer: f64| {
        let mut car = cruising(80.0);
        for _ in 0..(3.0 / TICK) as usize {
            car.set_controls(keep_speed(&car, 80.0, -steer));
            car.advance(TICK, &flat());
        }
        let s = car.state().clone();
        (s.speed * s.yaw_rate, s)
    };
    let (gentle, _) = corner(0.03);
    let (brisk, s) = corner(0.10);
    let [_, _, left, right] = axle_loads(&s);
    let lean = s.roll.to_degrees();
    let per_g = lean / (brisk / GRAVITY);
    println!("Cua {brisk:.1} m/s²: nghiêng {lean:.1} độ, tải trái {left:.0} N, phải {right:.0} N");
    assert!(brisk > 2.0 * gentle);
    assert!(right > 1.3 * left);
    // Sedan thường nghiêng 3-6 độ mỗi g.
    assert_between("Nghiêng thân xe, độ mỗi g", per_g, 3.0, 6.0);
    // Đánh lái gấp ba không cua gắt gấp ba: lốp đã tới giới hạn.
    let (limit, s) = corner(0.45);
    assert_between("Gia tốc ngang ở giới hạn, m/s²", limit, 7.0, 10.0);
    assert!(s.wheel_slip[1] > 2.0, "bánh trước phải trượt");
}

#[test]
fn brakes_from_50_and_longer_on_wet_road() {
    let distance = |world: &TestWorld, kmh| {
        let mut car = cruising_on(world, kmh);
        stop(&mut car, world)
    };
    let wet = TestWorld {
        grip: WET,
        ..flat()
    };
    let dry_50 = distance(&flat(), 50.0);
    let dry = distance(&flat(), 100.0);
    let wet_100 = distance(&wet, 100.0);
    // Từ quãng 100-0 suy ra khoảng 1/4, cộng quãng đi trong lúc phanh chưa ăn hết.
    assert_between("Phanh 50-0 km/h, m", dry_50, 9.0, 12.5);
    assert_between("Phanh 100-0 km/h đường ướt, m", wet_100, 47.0, 65.0);
    assert!(wet_100 > 1.25 * dry);
}

#[test]
fn wet_corner_slides_earlier() {
    // Giữ nguyên góc lái, tăng dần tốc độ tới khi xe trượt ra ngoài: bán kính rộng hơn 1.3 lần lúc chạy chậm.
    let limit = |grip: f64| {
        let world = TestWorld { grip, ..flat() };
        let radius = |kmh: f64| {
            let mut car = cruising_on(&world, kmh);
            for _ in 0..(4.0 / TICK) as usize {
                car.set_controls(keep_speed(&car, kmh, -0.15));
                car.advance(TICK, &world);
            }
            car.state().speed / car.state().yaw_rate
        };
        let slow = radius(20.0);
        (20..140)
            .step_by(2)
            .map(f64::from)
            .find(|kmh| radius(*kmh) > 1.3 * slow)
            .unwrap()
    };
    let (dry, wet) = (limit(1.0), limit(WET));
    println!("Cùng góc lái, trượt ra ngoài từ: khô {dry} km/h, ướt {wet} km/h");
    // Theo lý thuyết tốc độ giới hạn tỉ lệ với căn của độ bám: 0.84.
    assert!((0.75..0.93).contains(&(wet / dry)));
}

#[test]
fn goes_straight_with_hands_off() {
    let mut car = cruising(100.0);
    for _ in 0..(10.0 / TICK) as usize {
        car.set_controls(keep_speed(&car, 100.0, 0.0));
        car.advance(TICK, &flat());
    }
    let off = car.state().pose.position.x.abs();
    println!("Thả lái 10 s ở 100 km/h: lệch {:.6} m", off);
    assert!(off < 0.01);

    // Mặt đường nghiêng 1.5% để thoát nước: xe trôi về phía thấp nhưng chậm, tài xế dư sức sửa.
    let crown = hill(|x, _| Some(-0.015 * x));
    let mut car = cruising_on(&crown, 100.0);
    let from = car.state().pose.position;
    let yaw = car.state().pose.yaw;
    for _ in 0..(10.0 / TICK) as usize {
        car.set_controls(keep_speed(&car, 100.0, 0.0));
        car.advance(TICK, &crown);
    }
    let turned = (car.state().pose.yaw - yaw).to_degrees();
    let aside = car.state().pose.position.x - from.x;
    println!(
        "Thả lái 10 s trên mặt đường nghiêng 1.5%: trôi {aside:.1} m, đầu xe xoay {turned:.2} độ"
    );
    assert!(turned.abs() < 6.0);
}

#[test]
fn changes_lane_at_120_without_spinning() {
    // Sang trái một làn 3.75 m: đánh lái trái rồi trả ngược, giữ nguyên ga.
    let mut car = cruising(120.0);
    let from = car.state().pose.position.x;
    let mut last = car.state().velocity.x;
    let mut worst = 0.0_f64;
    let mut hardest = 0.0_f64;
    for i in 0..(6.0 / TICK) as usize {
        let t = i as f64 * TICK;
        let steer = match t {
            t if t < 0.6 => -0.075,
            t if t < 1.2 => 0.075,
            _ => 0.0,
        };
        car.set_controls(keep_speed(&car, 120.0, steer));
        car.advance(TICK, &flat());
        assert_sane(&car);
        worst = worst.max(drift(&car).abs());
        // Gia tốc ngang thật của trọng tâm.
        let v = car.state().velocity;
        hardest = hardest.max((v.x - last).abs() / TICK);
        last = v.x;
    }
    let s = car.state();
    let moved = from - s.pose.position.x;
    println!(
        "Đổi làn ở 120 km/h: sang ngang {moved:.1} m, gia tốc ngang nhất {hardest:.1} m/s², đầu xe lệch hướng chạy nhất {worst:.1} độ"
    );
    assert!(moved > 2.5, "kịch bản phải thật sự đổi làn");
    assert!(hardest > 3.0);
    assert!(worst < 5.0);
    assert!(
        s.yaw_rate.abs() < 0.01 && s.roll.abs() < 0.005,
        "phải hết lắc"
    );
}

#[test]
fn violent_steering_at_120_does_not_roll_the_car() {
    let mut car = cruising(120.0);
    let mut lean = 0.0_f64;
    for i in 0..(5.0 / TICK) as usize {
        let steer = if (i / 30) % 2 == 0 { 1.0 } else { -1.0 };
        car.set_controls(Controls {
            steer,
            ..pedals(0.3, 0.0)
        });
        car.advance(TICK, &flat());
        assert_sane(&car);
        lean = lean.max(car.state().roll.abs());
    }
    println!(
        "Bẻ lái hết cỡ qua lại ở 120 km/h: nghiêng nhất {:.1} độ",
        lean.to_degrees()
    );
    // Bề rộng vết bánh / (2 × cao trọng tâm) = 1.5, lớn hơn độ bám ngang 1.09: xe trượt trước khi lật.
    assert!(lean.to_degrees() < 12.0);
}

#[test]
fn top_speed_is_near_the_reference_car() {
    let mut car = ready(Selector::D);
    car.set_controls(pedals(1.0, 0.0));
    run(&mut car, &flat(), 150.0);
    let s = car.state();
    println!(
        "Ở tốc độ tối đa: số {}, {:.0} vòng/phút",
        s.gear, s.engine_rpm
    );
    // Hãng ghi 230 km/h.
    assert_between("Tốc độ tối đa, km/h", ms_to_kmh(s.speed), 225.0, 235.0);
    assert!(s.engine_rpm < 6300.0, "không phải do cắt nhiên liệu");
    // Giới hạn điện tử giữ êm: ga không giật qua lại.
    let (mut low, mut high) = (f64::MAX, f64::MIN);
    for _ in 0..(10.0 / TICK) as usize {
        car.advance(TICK, &flat());
        low = low.min(car.state().speed);
        high = high.max(car.state().speed);
    }
    assert!(high - low < 0.01, "{low} {high}");

    // Bỏ giới hạn thì cản gió và cản lăn chặn ở mức cao hơn.
    let mut free = spec();
    free.engine.speed_limit_kmh = 1000.0;
    let mut car = VehicleSim::new(free);
    car.set_controls(pedals(0.0, 1.0));
    assert!(car.select(Selector::D));
    car.set_controls(pedals(1.0, 0.0));
    run(&mut car, &flat(), 150.0);
    let speed = ms_to_kmh(car.state().speed);
    println!("Không có giới hạn điện tử: {speed:.1} km/h");
    assert!(speed > 230.0);
}

/// Các dốc để thử, phần trăm và mặt đường của nó.
type Slope = (f64, fn(f64, f64) -> Option<f64>);
const CLIMBS: [Slope; 6] = [
    (20.0, |_, z| Some(-0.20 * z)),
    (30.0, |_, z| Some(-0.30 * z)),
    (35.0, |_, z| Some(-0.35 * z)),
    (40.0, |_, z| Some(-0.40 * z)),
    (50.0, |_, z| Some(-0.50 * z)),
    (60.0, |_, z| Some(-0.60 * z)),
];

#[test]
fn climbs_steep_hills_until_the_front_tires_slip() {
    let mut steepest = 0.0;
    for (percent, ground) in CLIMBS {
        let world = hill(ground);
        let mut car = VehicleSim::new(spec());
        car.set_controls(pedals(0.0, 1.0));
        assert!(car.select(Selector::D));
        run(&mut car, &world, 1.0);
        car.set_controls(pedals(1.0, 0.0));
        run(&mut car, &world, 6.0);
        assert_sane(&car);
        if car.state().speed > 3.0 {
            steepest = percent;
        }
    }
    // Dẫn động cầu trước: lên dốc thì tải dồn ra sau, bánh trước mất bám trước khi máy hết sức.
    // Tính tay với hệ số bám dọc 1.17: khoảng 48-55%.
    assert_between("Dốc lớn nhất đề-pa lên được, %", steepest, 30.0, 50.0);

    let world = hill(|_, z| Some(-0.06 * z));
    let mut car = cruising_on(&world, 60.0);
    run(&mut car, &world, 60.0);
    // Mất thêm m·g·6% khoảng 1090 N so với đường bằng.
    assert_between(
        "Tốc độ tối đa lên dốc 6%, km/h",
        ms_to_kmh(car.state().speed),
        170.0,
        220.0,
    );
}

#[test]
fn brakes_on_slopes() {
    let distance = |ground: fn(f64, f64) -> Option<f64>| {
        let world = hill(ground);
        let mut car = cruising_on(&world, 60.0);
        let distance = stop(&mut car, &world);
        // Dừng rồi vẫn giữ phanh thì đứng yên trên dốc.
        run(&mut car, &world, 3.0);
        let at = car.state().pose.position;
        run(&mut car, &world, 10.0);
        assert!((car.state().pose.position - at).length() < 0.002);
        distance
    };
    let level = distance(|_, _| Some(0.0));
    let down = distance(|_, z| Some(0.10 * z));
    let up = distance(|_, z| Some(-0.10 * z));
    println!(
        "Phanh 60-0 km/h: đường bằng {level:.1} m, xuống dốc 10% {down:.1} m, lên dốc 10% {up:.1} m"
    );
    // Dốc 10% cho thêm hoặc bớt gần 1 m/s² trên khoảng 10.5 m/s².
    assert!((1.05..1.25).contains(&(down / level)));
    assert!((0.82..0.96).contains(&(up / level)));
}

#[test]
fn drops_half_a_meter_and_settles() {
    let mut car = VehicleSim::new(spec());
    car.set_controls(pedals(0.0, 1.0));
    run(&mut car, &flat(), 0.5);
    // Mặt đường biến mất rồi hiện lại thấp hơn nửa mét.
    let low = hill(|_, _| Some(-0.5));
    let mut deepest = 0.0_f64;
    let mut heaviest = 0.0_f64;
    let mut highest = f64::MIN;
    for i in 0..(5.0 / TICK) as usize {
        car.advance(TICK, &low);
        assert_sane(&car);
        let s = car.state();
        deepest = deepest.min(s.pose.position.y + 0.5);
        heaviest = s.wheel_load.iter().fold(heaviest, |a, l| a.max(*l));
        if i > 60 {
            highest = highest.max(s.pose.position.y + 0.5);
        }
    }
    println!(
        "Rơi 0.5 m: lún nhất {:.0} mm, một bánh gánh nhất {:.0} N, sau 1 s nảy cao {:.0} mm",
        deepest * -1000.0,
        heaviest,
        highest * 1000.0
    );
    assert!(deepest > -0.17, "gầm không được chìm xuống đường");
    assert!(highest < 0.05);
    let s = car.state();
    assert!((s.pose.position.y + 0.5).abs() < 0.002 && s.speed == 0.0);
    assert_eq!(s.wheels_on_ground, 4);
}

#[test]
fn rolls_over_a_curb_and_a_dip_smoothly() {
    // Bậc cao 12 cm chỉ dưới bánh bên phải, rồi hố sâu 8 cm dài 1 m.
    let world = hill(|x, z| {
        Some(match z {
            z if x > 0.0 && (-60.0..-40.0).contains(&z) => 0.12,
            z if (-81.0..-80.0).contains(&z) => -0.08,
            _ => 0.0,
        })
    });
    for kmh in [10.0, 40.0, 80.0] {
        let mut car = ready(Selector::D);
        let mut roll = 0.0_f64;
        let mut jolt = 0.0_f64;
        while car.state().pose.position.z > -110.0 {
            car.set_controls(keep_speed(&car, kmh, 0.0));
            let before = car.state().velocity.y;
            car.advance(TICK, &world);
            assert_sane(&car);
            jolt = jolt.max((car.state().velocity.y - before).abs() / TICK);
            roll = roll.max(car.state().roll.abs());
        }
        println!(
            "Cán bậc 12 cm và hố 8 cm ở {kmh} km/h: lắc nhất {:.1} độ, xóc nhất {jolt:.0} m/s²",
            roll.to_degrees()
        );
        assert!(jolt < 80.0);
        assert!(roll.to_degrees() < 15.0);
        run(&mut car, &world, 3.0);
        assert!(car.state().pose.position.y.abs() < 0.03);
    }
}

#[test]
fn tumbles_off_a_ledge_without_blowing_up() {
    // Hai bánh phải lọt xuống taluy cao 3 m, dốc 42 độ: xe lăn xuống, nằm yên, không chìm và không nổ số.
    let world = hill(|x, _| Some((-0.9 * x).clamp(-3.0, 0.0)));
    let mut car = ready(Selector::D);
    car.set_controls(pedals(0.3, 0.0));
    for i in 0..(25.0 / TICK) as usize {
        if i == 180 {
            car.set_controls(pedals(0.0, 1.0));
        }
        car.advance(TICK, &world);
        assert_sane(&car);
        let v = car.state().velocity.length();
        assert!(v < 25.0, "{:?}", car.state());
    }
    let s = car.state();
    println!(
        "Lăn xuống taluy: dừng ở {:?}, trục đứng của xe lệch phương thẳng đứng {:.0} độ",
        s.pose.position,
        s.pose.axes()[1].y.acos().to_degrees()
    );
    assert!(s.velocity.length() < 0.3);
    let middle = car.body_box().center;
    let ground = (world.ground)(middle.x, middle.z).unwrap();
    // Tâm hộp thân xe cách mặt đất ít nhất nửa bề dày, nhiều nhất hơn nửa bề ngang (taluy còn nghiêng).
    assert!(
        (0.5..1.3).contains(&(middle.y - ground)),
        "{middle:?} {ground}"
    );
}

#[test]
fn starts_level_with_a_slope() {
    // Đặt xe trên dốc 10%: thân xe áp theo mặt đường ngay, không nảy.
    let world = hill(|_, z| Some(-0.1 * z));
    let mut car = VehicleSim::new(spec());
    car.reset(Vec3::new(0.0, 5.0, -50.0), 0.3);
    run(&mut car, &world, TICK);
    let start = car.state().pose.position;
    assert!((start.y - 5.0).abs() < 0.01);
    for _ in 0..300 {
        car.advance(TICK, &world);
        let p = car.state().pose.position;
        assert!((p - start).length() < 0.03, "{p:?} {start:?}");
    }
}
