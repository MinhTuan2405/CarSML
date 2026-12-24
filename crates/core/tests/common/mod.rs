//! Thế giới hình học đơn giản thay cho Jolt, và vài hàm lái dùng chung.
#![allow(dead_code)]

use carsml_core::units::kmh_to_ms;
use carsml_core::vehicle::{
    BodyBox, Contact, Controls, Ground, Selector, TICK, Vec3, VehicleSim, VehicleSpec, World,
};

/// Khối chữ nhật đứng, cạnh song song trục X và Z.
#[derive(Clone, Copy)]
pub struct Wall {
    pub min: (f64, f64),
    pub max: (f64, f64),
}

pub struct TestWorld {
    /// Độ cao mặt đường tại (x, z).
    pub ground: fn(f64, f64) -> Option<f64>,
    /// Độ bám so với nhựa khô.
    pub grip: f64,
    pub walls: Vec<Wall>,
}

/// Độ bám của nhựa ướt so với nhựa khô. Sổ tay lốp thường ghi hệ số bám cực đại khoảng 0.7-0.8 khi ướt, 1.0-1.1 khi khô.
pub const WET: f64 = 0.7;

pub fn flat() -> TestWorld {
    TestWorld {
        ground: |_, _| Some(0.0),
        grip: 1.0,
        walls: vec![],
    }
}

/// Dốc đều theo hướng đầu xe (-Z): dương là lên dốc.
pub fn hill(ground: fn(f64, f64) -> Option<f64>) -> TestWorld {
    TestWorld { ground, ..flat() }
}

impl TestWorld {
    /// Pháp tuyến từ chênh cao quanh điểm đó; ngay mép bậc hoặc mép vực thì coi như phẳng.
    fn normal(&self, x: f64, z: f64) -> Vec3 {
        const D: f64 = 0.005;
        let slope = |a: Option<f64>, b: Option<f64>| match (a, b) {
            (Some(a), Some(b)) if (b - a).abs() < 2.0 * D => (b - a) / (2.0 * D),
            _ => 0.0,
        };
        let g = self.ground;
        Vec3::new(
            -slope(g(x - D, z), g(x + D, z)),
            1.0,
            -slope(g(x, z - D), g(x, z + D)),
        )
        .normalized()
    }
}

impl World for TestWorld {
    fn ground(&self, x: f64, z: f64, top: f64, bottom: f64) -> Option<Ground> {
        let height = (self.ground)(x, z).filter(|h| (bottom..=top).contains(h))?;
        Some(Ground {
            height,
            normal: self.normal(x, z),
            grip: self.grip,
        })
    }

    fn contacts(&self, body: &BodyBox, out: &mut Vec<Contact>) {
        let (c, h) = (body.center, body.half_extents);
        let (right, back) = (body.axes[0], body.axes[2]);
        let car: Vec<Vec3> = [(1.0, 1.0), (1.0, -1.0), (-1.0, -1.0), (-1.0, 1.0)]
            .iter()
            .map(|(a, b)| c + right * (a * h.x) + back * (b * h.z))
            .collect();
        // Góc thân xe thấp hơn mặt đường: gầm, mũi hoặc nóc chạm đất.
        for p in &car {
            for up in [body.axes[1] * h.y, body.axes[1] * -h.y] {
                let point = *p + up;
                if let Some(ground) = (self.ground)(point.x, point.z) {
                    let normal = self.normal(point.x, point.z);
                    let depth = (ground - point.y) * normal.y;
                    if depth > 0.0 && depth < 1.0 {
                        out.push(Contact {
                            point,
                            normal,
                            depth,
                        });
                    }
                }
            }
        }
        for w in &self.walls {
            let (x0, z0, x1, z1) = (w.min.0, w.min.1, w.max.0, w.max.1);
            let wall = [(x0, z0), (x0, z1), (x1, z1), (x1, z0)].map(|(x, z)| Vec3::new(x, c.y, z));
            let middle = (wall[0] + wall[2]) * 0.5;
            // Trục tách: hai trục của tường, hai trục của xe.
            let axes = [
                Vec3::new(1.0, 0.0, 0.0),
                Vec3::new(0.0, 0.0, 1.0),
                right,
                back,
            ];
            let mut best: Option<(f64, Vec3)> = None;
            let mut apart = false;
            for a in axes {
                let n = if a.dot(c - middle) < 0.0 { a * -1.0 } else { a };
                let lowest = car.iter().map(|p| p.dot(n)).fold(f64::MAX, f64::min);
                let highest = wall.iter().map(|p| p.dot(n)).fold(f64::MIN, f64::max);
                let depth = highest - lowest;
                apart |= depth <= 0.0;
                if best.is_none_or(|(d, _)| depth < d) {
                    best = Some((depth, n));
                }
            }
            if apart {
                continue;
            }
            let (_, normal) = best.unwrap();
            let face = wall.iter().map(|p| p.dot(normal)).fold(f64::MIN, f64::max);
            let near = car.iter().map(|p| p.dot(normal)).fold(f64::MAX, f64::min);
            let mut add = |point: Vec3, depth: f64| {
                if depth > 0.0 {
                    out.push(Contact {
                        point,
                        normal,
                        depth,
                    });
                }
            };
            // Đỉnh của bên này lún qua mặt của bên kia, tính cả khi đã vượt hẳn một bức tường mỏng.
            let side = Vec3::new(normal.z, 0.0, -normal.x);
            let within = |p: Vec3, shape: &[Vec3]| {
                let t = shape.iter().map(|q| q.dot(side));
                let (low, high) = (
                    t.clone().fold(f64::MAX, f64::min),
                    t.fold(f64::MIN, f64::max),
                );
                (low..=high).contains(&p.dot(side))
            };
            for p in &car {
                if within(*p, &wall) {
                    add(*p, face - p.dot(normal));
                }
            }
            for p in wall {
                if within(p, &car) {
                    add(p, p.dot(normal) - near);
                }
            }
        }
    }
}

pub fn spec() -> VehicleSpec {
    VehicleSpec::from_toml(include_str!("../../../../data/vehicles/sedan_d.toml")).unwrap()
}

pub fn pedals(throttle: f64, brake: f64) -> Controls {
    Controls {
        throttle,
        brake,
        ..Controls::default()
    }
}

/// Xe nổ máy, đã vào số và đang giữ phanh.
pub fn ready(selector: Selector) -> VehicleSim {
    let mut car = VehicleSim::new(spec());
    car.set_controls(pedals(0.0, 1.0));
    assert!(car.select(selector));
    run(&mut car, &flat(), 1.0);
    car
}

pub fn run(car: &mut VehicleSim, world: &TestWorld, seconds: f64) {
    for _ in 0..(seconds / TICK).round() as usize {
        car.advance(TICK, world);
    }
}

/// Chạy tới khi điều kiện đúng, trả thời gian đã trôi. Quá `limit` giây thì hỏng test.
pub fn run_until(
    car: &mut VehicleSim,
    world: &TestWorld,
    limit: f64,
    done: impl Fn(&VehicleSim) -> bool,
) -> f64 {
    let mut t = 0.0;
    while !done(car) {
        assert!(t < limit, "chưa đạt sau {limit} s: {:?}", car.state());
        car.advance(TICK, world);
        t += TICK;
    }
    t
}

/// Xe đang chạy thẳng ở số D với tốc độ này, đạt được bằng ga thật.
pub fn cruising(kmh: f64) -> VehicleSim {
    let mut car = ready(Selector::D);
    car.set_controls(pedals(1.0, 0.0));
    run_until(&mut car, &flat(), 60.0, |c| {
        c.state().speed >= kmh_to_ms(kmh)
    });
    car
}

/// In số đo rồi kiểm nó nằm trong khoảng cho phép.
pub fn assert_between(what: &str, value: f64, low: f64, high: f64) {
    println!("{what}: {value:.2} (cho phép {low}-{high})");
    assert!(
        (low..=high).contains(&value),
        "{what} = {value}, cần {low}-{high}"
    );
}

/// Như `cruising` nhưng trên mặt đường này.
pub fn cruising_on(world: &TestWorld, kmh: f64) -> VehicleSim {
    let mut car = VehicleSim::new(spec());
    car.set_controls(pedals(0.0, 1.0));
    assert!(car.select(Selector::D));
    run(&mut car, world, 1.0);
    car.set_controls(pedals(1.0, 0.0));
    run_until(&mut car, world, 60.0, |c| c.state().speed >= kmh_to_ms(kmh));
    car
}

/// Đạp hết phanh tới khi dừng hẳn, trả quãng đường.
pub fn stop(car: &mut VehicleSim, world: &TestWorld) -> f64 {
    let start = car.state().distance;
    car.set_controls(pedals(0.0, 1.0));
    run_until(car, world, 30.0, |c| c.state().speed.abs() < 1e-3);
    car.state().distance - start
}
