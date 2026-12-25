//! Bảo vệ: V01-05, V01-06; mục 18 "va chạm với vật thể".
//! Xe đụng lan can thì dừng, bật ra hoặc trượt dọc theo, không bao giờ xuyên qua.

mod common;

use carsml_core::units::{kmh_to_ms, ms_to_kmh};
use carsml_core::vehicle::{
    BodyBox, Contact, Controls, Ground, Selector, TICK, Vec3, VehicleSim, World,
};
use common::*;

/// Động năng của thân xe và của bốn bánh đang quay.
fn kinetic_energy(car: &VehicleSim) -> f64 {
    let (b, s) = (&car.spec().body, car.state());
    let v = s.velocity.x.hypot(s.velocity.z);
    let spin: f64 = s.wheel_speed.iter().map(|w| w * w).sum();
    0.5 * (b.mass * v * v
        + b.yaw_inertia * s.yaw_rate * s.yaw_rate
        + car.spec().tire.wheel_inertia * spin)
}

/// Bốn góc thân xe trên mặt phẳng ngang.
fn corners(car: &VehicleSim) -> [(f64, f64); 4] {
    let body = car.body_box();
    let (r, b) = (
        body.axes[0] * body.half_extents.x,
        body.axes[2] * body.half_extents.z,
    );
    [(1.0, 1.0), (1.0, -1.0), (-1.0, 1.0), (-1.0, -1.0)].map(|(i, j)| {
        let p = body.center + r * i + b * j;
        (p.x, p.z)
    })
}

/// Tường mỏng 20 cm ngang đường, cách mũi xe 5 m.
fn wall_ahead(car: &VehicleSim) -> (TestWorld, f64) {
    let nose = car.state().pose.position.z - 0.5 * car.spec().body.length;
    let face = nose - 5.0;
    let mut world = flat();
    world.walls.push(Wall {
        min: (-50.0, face - 0.2),
        max: (50.0, face),
    });
    (world, face)
}

#[test]
fn head_on_crash_stops_and_bounces_at_any_speed() {
    for kmh in [10.0, 50.0, 120.0, 200.0] {
        let mut car = cruising(kmh);
        let (world, face) = wall_ahead(&car);
        let (mut impact, mut bounce) = (0.0_f64, 0.0_f64);
        for _ in 0..(5.0 / TICK) as usize {
            // Vẫn giữ ga khi đụng để chắc rằng xe không ủi xuyên qua.
            car.advance(TICK, &world);
            impact = impact.max(car.state().speed);
            bounce = bounce.min(car.state().speed);
            let nearest = corners(&car)
                .map(|c| c.1)
                .into_iter()
                .fold(f64::MAX, f64::min);
            assert!(nearest > face - 0.005, "{kmh} km/h: lún {}", face - nearest);
        }
        println!(
            "Đụng ở {:.0} km/h: bật lại {:.1} km/h",
            ms_to_kmh(impact),
            -ms_to_kmh(bounce)
        );
        assert!(bounce < -0.05 * impact, "phải bật ra");
        assert!(bounce > -0.3 * impact, "không được bật như bóng");
    }
}

#[test]
fn glancing_hit_slides_along_the_rail() {
    // Ở N để động cơ không thêm năng lượng.
    let mut car = cruising(100.0);
    assert!(car.select(Selector::N));
    let mut world = flat();
    world.walls.push(Wall {
        min: (3.0, -5000.0),
        max: (3.15, 100.0),
    });
    let mut hits = 0;
    let mut energy = kinetic_energy(&car);
    let mut lowest = car.state().speed;
    for i in 0..(6.0 / TICK) as usize {
        car.set_controls(Controls {
            steer: if i < 60 { 0.04 } else { 0.0 },
            ..Controls::default()
        });
        car.advance(TICK, &world);
        let now = kinetic_energy(&car);
        assert!(now <= energy + 1.0, "va chạm không được sinh năng lượng");
        hits += usize::from(energy - now > 5000.0);
        energy = now;
        lowest = lowest.min(car.state().speed);
        for (x, _) in corners(&car) {
            assert!(x < 3.005, "xuyên lan can: {x}");
        }
    }
    let s = car.state();
    println!("Cà lan can ở 100 km/h: còn {:.0} km/h", ms_to_kmh(lowest));
    assert!(hits > 0, "kịch bản phải có va chạm");
    assert!(lowest > kmh_to_ms(50.0), "chỉ cà nhẹ thì không dừng hẳn");
    assert!(s.pose.yaw.abs() < 1.0, "không quay vòng: {}", s.pose.yaw);
}

#[test]
fn steering_into_the_rail_never_gets_through() {
    for steer in [0.1, 0.3, 1.0] {
        let mut car = cruising(80.0);
        let mut world = flat();
        world.walls.push(Wall {
            min: (4.0, -5000.0),
            max: (4.15, 5000.0),
        });
        for _ in 0..(10.0 / TICK) as usize {
            car.set_controls(Controls {
                steer,
                ..pedals(0.7, 0.0)
            });
            car.advance(TICK, &world);
            for (x, _) in corners(&car) {
                assert!(x < 4.01, "lái {steer}: xuyên lan can {x}");
            }
        }
    }
}

/// Hộ lan như Godot trả lời: ngoài mặt đứng còn báo cả mặt trên (cao 0.8 m) của khối hộ lan.
struct RailWithTop(TestWorld);

impl World for RailWithTop {
    fn ground(&self, x: f64, z: f64, top: f64, bottom: f64) -> Option<Ground> {
        self.0.ground(x, z, top, bottom)
    }

    fn contacts(&self, body: &BodyBox, out: &mut Vec<Contact>) {
        self.0.contacts(body, out);
        if let Some(side) = out.first().copied() {
            let bottom = body.center.y - body.half_extents.y;
            out.push(Contact {
                point: Vec3::new(side.point.x, 0.8, side.point.z),
                normal: Vec3::UP,
                depth: 0.8 - bottom,
            });
        }
    }
}

#[test]
fn never_climbs_on_top_of_the_rail() {
    let mut car = cruising(120.0);
    let mut world = RailWithTop(flat());
    world.0.walls.push(Wall {
        min: (4.0, -5000.0),
        max: (4.3, 5000.0),
    });
    for _ in 0..(6.0 / TICK) as usize {
        car.set_controls(Controls {
            steer: 0.1,
            ..pedals(0.6, 0.0)
        });
        car.advance(TICK, &world);
        let s = car.state();
        assert!(s.pose.position.y.abs() < 0.1, "{s:?}");
        assert!(corners(&car).iter().all(|(x, _)| *x < 4.02));
    }
}
