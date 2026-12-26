//! Đèn phanh và xi nhan của xe do máy lái: từ gia tốc, tốc độ và ý định rẽ mà lõi giao thông báo ra đèn nào đang sáng. Nhịp nháy là của
//! `carsml_core::lights`, cùng nhịp với xe người chơi.

use carsml_core::lights::{CarLights, Inputs, Side};
use std::collections::HashMap;

/// Chậm lại nhanh hơn mức này (m/s²) là đang đạp phanh; nhả ga thôi thì xe chậm khoảng 0,5. `[ước]`
pub const BRAKE_ON: f64 = 0.8;
/// Đang sáng thì phải chậm lại ít hơn mức này mới coi là đã nhả phanh. `[ước]`
pub const BRAKE_OFF: f64 = 0.3;
/// Nhả phanh rồi còn sáng thêm chừng này giây, để xe bám đuôi nhấp chân phanh không thành đèn nhấp nháy. `[ước]`
pub const BRAKE_HOLD: f64 = 0.6;
/// Chậm hơn mức này (m/s) là đang đứng: chân vẫn trên phanh.
const STANDING: f64 = 0.05;

pub const BRAKE: i32 = 1;
pub const LEFT: i32 = 2;
pub const RIGHT: i32 = 4;

/// Điều một xe đang làm ở nhịp này. `signal`: -1 trái, 1 phải.
#[derive(Clone, Copy, Debug)]
pub struct Doing {
    pub speed: f64,
    pub acceleration: f64,
    pub signal: i32,
    /// Đèn báo nguy: hai xi nhan cùng nháy.
    pub hazard: bool,
}

#[derive(Clone, Default)]
struct Lamps {
    lights: CarLights,
    braking: bool,
    /// Đã nhả phanh bao lâu.
    released: f64,
}

impl Lamps {
    fn advance(&mut self, dt: f64, doing: Doing) {
        let limit = if self.braking { BRAKE_OFF } else { BRAKE_ON };
        if doing.acceleration < -limit || doing.speed < STANDING {
            self.braking = true;
            self.released = 0.0;
        } else if self.braking {
            self.released += dt;
            self.braking = self.released < BRAKE_HOLD;
        }
        let side = match doing.signal {
            0 => None,
            s if s < 0 => Some(Side::Left),
            _ => Some(Side::Right),
        };
        let inputs = Inputs {
            brake: f64::from(u8::from(self.braking)),
            ..Inputs::default()
        };
        self.lights.advance(dt, inputs);
        // Gạt sau khi chạy nhịp, để lần sáng đầu cũng đủ dài.
        if let Some(press) = side.or(self.lights.turn())
            && side != self.lights.turn()
        {
            self.lights.press_turn(press);
        }
        if doing.hazard != self.lights.output().hazard {
            self.lights.toggle_hazard();
        }
    }

    fn lit(&self) -> i32 {
        let o = self.lights.output();
        i32::from(o.brake) * BRAKE + i32::from(o.turn_left) * LEFT + i32::from(o.turn_right) * RIGHT
    }
}

/// Đèn của cả dòng xe, theo id.
#[derive(Default)]
pub struct TrafficLamps {
    cars: HashMap<u32, Lamps>,
}

impl TrafficLamps {
    pub fn clear(&mut self) {
        self.cars.clear();
    }

    /// Chạy một nhịp `dt` giây; `dt` bằng 0 là chỉ nhận xe mới. Xe không còn trong `now` thì quên.
    pub fn advance(&mut self, dt: f64, now: impl Iterator<Item = (u32, Doing)>) {
        let mut old = std::mem::take(&mut self.cars);
        self.cars = now
            .map(|(id, doing)| {
                let mut lamps = old.remove(&id).unwrap_or_default();
                lamps.advance(dt, doing);
                (id, lamps)
            })
            .collect();
    }

    /// Các đèn đang sáng của một xe: tổng của `BRAKE`, `LEFT`, `RIGHT`.
    pub fn lit(&self, id: u32) -> i32 {
        self.cars.get(&id).map_or(0, Lamps::lit)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use carsml_core::lights::BLINK_HZ;

    const DT: f64 = 0.05;

    fn doing(speed: f64, acceleration: f64, signal: i32) -> Doing {
        Doing {
            speed,
            acceleration,
            signal,
            hazard: false,
        }
    }

    /// Số nhịp liền nhau mà `bits` sáng khi xe làm đúng một việc.
    fn run(l: &mut TrafficLamps, ticks: usize, d: Doing, bits: i32) -> usize {
        (0..ticks)
            .filter(|_| {
                l.advance(DT, std::iter::once((7, d)));
                l.lit(7) & bits != 0
            })
            .count()
    }

    #[test]
    fn brake_lamp_lights_at_once_and_goes_out_after_the_hold() {
        let mut l = TrafficLamps::default();
        assert_eq!(run(&mut l, 20, doing(15.0, 0.5, 0), BRAKE), 0);
        assert_eq!(run(&mut l, 1, doing(15.0, -2.0, 0), BRAKE), 1);
        let held = run(&mut l, 40, doing(14.0, 0.0, 0), BRAKE);
        assert!((held as f64 * DT - BRAKE_HOLD).abs() <= DT * 1.01, "{held}");
        assert_eq!(l.lit(7), 0);
    }

    #[test]
    fn a_broken_down_car_blinks_both_sides_together() {
        let mut l = TrafficLamps::default();
        let broken = Doing {
            hazard: true,
            ..doing(0.0, 0.0, 0)
        };
        let mut seen = [0; 2];
        for _ in 0..100 {
            l.advance(DT, std::iter::once((7, broken)));
            let both = l.lit(7) & (LEFT | RIGHT);
            assert!(both == 0 || both == LEFT | RIGHT);
            seen[usize::from(both != 0)] += 1;
        }
        assert!(seen[0] > 20 && seen[1] > 20, "{seen:?}");
        assert_eq!(run(&mut l, 100, doing(5.0, 0.0, 0), LEFT | RIGHT), 0);
    }

    #[test]
    fn lifting_off_the_throttle_is_not_braking() {
        let mut l = TrafficLamps::default();
        assert_eq!(run(&mut l, 100, doing(20.0, -0.6, 0), BRAKE), 0);
    }

    #[test]
    fn standing_keeps_the_brake_lamp_on_from_the_first_tick() {
        let mut l = TrafficLamps::default();
        l.advance(0.0, std::iter::once((7, doing(0.0, 0.0, 0))));
        assert_eq!(l.lit(7), BRAKE);
        assert_eq!(run(&mut l, 200, doing(0.0, 0.0, 0), BRAKE), 200);
    }

    #[test]
    fn dabbing_the_pedal_in_a_queue_does_not_flicker() {
        let mut l = TrafficLamps::default();
        run(&mut l, 1, doing(8.0, -1.0, 0), BRAKE);
        for _ in 0..30 {
            assert_eq!(run(&mut l, 5, doing(8.0, 0.2, 0), BRAKE), 5);
            assert_eq!(run(&mut l, 2, doing(8.0, -0.5, 0), BRAKE), 2);
        }
    }

    #[test]
    fn signals_blink_at_the_shared_rate_on_the_right_side() {
        for (signal, on, off) in [(-1, LEFT, RIGHT), (1, RIGHT, LEFT)] {
            let mut l = TrafficLamps::default();
            assert_eq!(run(&mut l, 1, doing(20.0, 0.0, signal), on), 1);
            let (mut starts, mut was) = (0, true);
            for _ in 0..1200 {
                l.advance(DT, std::iter::once((7, doing(20.0, 0.0, signal))));
                assert_eq!(l.lit(7) & off, 0);
                let lit = l.lit(7) & on != 0;
                starts += i32::from(lit && !was);
                was = lit;
            }
            assert!(
                (f64::from(starts) - 60.0 * BLINK_HZ).abs() <= 1.0,
                "{starts}"
            );
            assert_eq!(run(&mut l, 40, doing(20.0, 0.0, 0), on | off), 0);
        }
    }

    #[test]
    fn changing_sides_and_leaving_cars() {
        let mut l = TrafficLamps::default();
        run(&mut l, 5, doing(20.0, 0.0, -1), LEFT);
        assert_eq!(run(&mut l, 1, doing(20.0, 0.0, 1), RIGHT), 1);
        assert_eq!(l.lit(7) & LEFT, 0);
        l.advance(DT, std::iter::empty());
        assert_eq!((l.lit(7), l.cars.len()), (0, 0));
    }
}
