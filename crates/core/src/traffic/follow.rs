//! Bám xe trước (IDM bản sửa), và các tốc độ an toàn để dừng được. Hàm thuần, đơn vị SI.

use serde::{Deserialize, Serialize};

/// Cách một người lái bám xe trước.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Style {
    pub accel: f64,
    pub brake: f64,
    pub hard_brake: f64,
    pub headway: f64,
    /// Khoảng cách khi đứng sau xe trước.
    pub gap: f64,
}

/// Xe trước có thể phanh mạnh tới mức này, m/s².
const LEADER_BRAKE: f64 = 7.5;

/// Gia tốc khi đường trống, tốc độ mong muốn `want`.
pub fn free(s: &Style, v: f64, want: f64) -> f64 {
    if want < 0.05 {
        return -s.brake;
    }
    if v <= want {
        s.accel * (1.0 - (v / want).powi(4))
    } else {
        let slow = -s.brake * (1.0 - (want / v).powf(s.accel * 4.0 / s.brake));
        // Vượt mức một chút cũng phải về đúng mức trong khoảng một giây.
        slow.min(want - v).max(-s.brake)
    }
}

/// Gia tốc khi có xe trước cách `gap` mét, chạy `leader` m/s (âm là đang lao lại) và đang phanh `slowing` m/s².
pub fn follow(s: &Style, v: f64, want: f64, gap: f64, leader: f64, slowing: f64) -> f64 {
    let free = free(s, v, want);
    if gap <= 0.05 {
        return -s.hard_brake;
    }
    let closing = v * (v - leader) / (2.0 * (s.accel * s.brake).sqrt());
    let wanted_gap = s.gap + (v * s.headway + closing).max(0.0);
    let z = wanted_gap / gap;
    let a = if v <= want {
        if z >= 1.0 {
            s.accel * (1.0 - z * z)
        } else if free > 1e-6 {
            free * (1.0 - z.powf(2.0 * s.accel / free))
        } else {
            0.0
        }
    } else if z >= 1.0 {
        free + s.accel * (1.0 - z * z)
    } else {
        free
    };
    // Xe vừa chen vào thì khoảng cách bỗng hẹp mà chưa nguy hiểm: chỉ phanh hơn mức đủ để về cùng tốc độ một chút.
    let closing = (v - leader).max(0.0);
    let enough = if slowing > 0.0 && leader * closing <= 2.0 * gap * slowing {
        -v * v * slowing / (leader * leader + 2.0 * gap * slowing)
    } else {
        -slowing - closing * closing / (2.0 * gap)
    };
    let a = if a < enough {
        enough + s.brake * ((a - enough) / s.brake).tanh()
    } else {
        a
    };
    a.max(-s.hard_brake)
}

/// Tốc độ cao nhất ở nhịp sau mà vẫn dừng được sau `room` mét bằng lực phanh `brake`.
pub fn stoppable(room: f64, brake: f64, dt: f64) -> f64 {
    if room <= 0.0 {
        return 0.0;
    }
    let lag = brake * dt;
    (lag * lag + 2.0 * brake * room).sqrt() - lag
}

/// Tốc độ cao nhất ở nhịp sau mà xe trước có phanh chết cũng không đâm.
pub fn safe(s: &Style, gap: f64, leader: f64, dt: f64) -> f64 {
    // Chừa một ít để không chạm, dù người này đứng sát tới đâu.
    let room = gap - 0.5 * s.gap
        + if leader >= 0.0 {
            leader * leader / (2.0 * LEADER_BRAKE)
        } else {
            leader
        };
    stoppable(room, 0.9 * s.hard_brake, dt)
}

/// Tốc độ ở nhịp sau khi phải dừng hẳn sau `room` mét: phanh êm `brake`, chỉ mạnh hơn khi đã muộn.
pub fn stop_within(v: f64, room: f64, brake: f64, dt: f64) -> f64 {
    let gentle = stoppable(room, brake, dt);
    if v <= gentle || room <= 0.0 {
        return gentle;
    }
    let needed = (v * v / (2.0 * room)).max(brake);
    (v - 1.02 * needed * dt).max(0.0).max(gentle.min(v))
}

/// Số giây để đi hết `distance` mét khi tăng tốc đều tới `top`.
pub fn travel_time(distance: f64, v: f64, accel: f64, top: f64) -> f64 {
    if distance <= 0.0 {
        return 0.0;
    }
    let v = v.min(top);
    let speeding = (top * top - v * v) / (2.0 * accel);
    if distance <= speeding {
        ((v * v + 2.0 * accel * distance).sqrt() - v) / accel
    } else {
        (top - v) / accel + (distance - speeding) / top.max(0.1)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const STYLE: Style = Style {
        accel: 1.6,
        brake: 2.0,
        hard_brake: 7.5,
        headway: 1.3,
        gap: 2.0,
    };
    const DT: f64 = 0.05;

    #[test]
    fn settles_behind_a_slower_car_without_touching_it() {
        let (mut v, mut gap) = (25.0, 200.0);
        let mut hardest = 0.0_f64;
        for _ in 0..4000 {
            let a = follow(&STYLE, v, 25.0, gap, 12.0, 0.0);
            hardest = hardest.min(a);
            let next = (v + a * DT).min(safe(&STYLE, gap, 12.0, DT)).max(0.0);
            gap -= ((v + next) / 2.0 - 12.0) * DT;
            v = next;
            assert!(gap > 1.0);
        }
        assert!((v - 12.0).abs() < 0.05, "{v}");
        assert!((gap - (2.0 + 1.3 * 12.0)).abs() < 1.5, "{gap}");
        assert!(hardest > -3.0, "phanh {hardest}");
    }

    #[test]
    fn stops_exactly_where_asked_with_gentle_braking() {
        for start in [5.0, 13.9, 25.0] {
            let (mut v, mut room) = (start, start * start / 4.0 + 20.0);
            let mut hardest = 0.0_f64;
            for _ in 0..2000 {
                let next = stop_within(v, room, 2.0, DT).min(v);
                hardest = hardest.max((v - next) / DT);
                room -= (v + next) / 2.0 * DT;
                v = next;
            }
            assert!(room.abs() < 0.12 && v < 1e-3, "còn {room} m, {v} m/s");
            assert!(hardest < 2.2, "phanh {hardest}");
        }
    }

    #[test]
    fn a_car_that_stops_dead_ahead_is_never_hit() {
        for gap0 in [8.0, 15.0, 40.0] {
            let mut lead = 20.0_f64;
            let mut v = 20.0_f64.min(safe(&STYLE, gap0, 20.0, DT));
            let mut gap = gap0;
            for _ in 0..1000 {
                let next = (v + follow(&STYLE, v, 25.0, gap, lead, 0.0) * DT)
                    .min(safe(&STYLE, gap, lead, DT))
                    .max(v - STYLE.hard_brake * DT)
                    .max(0.0);
                let slower = (lead - 7.5 * DT).max(0.0);
                gap += ((lead + slower) / 2.0 - (v + next) / 2.0) * DT;
                (v, lead) = (next, slower);
                assert!(gap > 0.0, "đâm khi cách {gap0}");
            }
        }
    }

    #[test]
    fn travel_time_matches_a_simulation() {
        for (d, v, top) in [(50.0, 0.0, 14.0), (200.0, 5.0, 14.0), (30.0, 14.0, 14.0)] {
            let (mut x, mut speed, mut t) = (0.0, v, 0.0);
            while x < d {
                speed = f64::min(speed + 1.5 * 1e-3, top);
                x += speed * 1e-3;
                t += 1e-3;
            }
            assert!((travel_time(d, v, 1.5, top) - t).abs() < 0.02);
        }
    }
}
