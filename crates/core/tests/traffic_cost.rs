//! Đo một nhịp của lõi giao thông tốn bao lâu khi mạng lớn và nhiều xe (V04-04). Đo bằng tay, không phải bài kiểm: kết quả tùy máy nên không có
//! ngưỡng nào.
//!
//!   cargo test --locked -p carsml-core --test traffic_cost -- --ignored --nocapture
//!   COST="200 1000 3000" SIZE=8 SECONDS=30 RANGE=700 cargo test ...

mod traffic_common;

use carsml_core::traffic::{TICK, Traffic};
use std::fmt::Write;
use std::time::Instant;
use traffic_common::*;

/// Lưới `n` x `n` ngã tư có đèn, cách nhau 220 m, mọi phố hai làn mỗi chiều; rìa lưới có các phố cụt 120 m để xe vào ra.
fn grid(n: usize) -> String {
    const STEP: f64 = 220.0;
    const STUB: f64 = 120.0;
    let mut nodes = String::new();
    let mut segments = String::new();
    let mut arms = vec![[const { String::new() }; 4]; n * n];
    let street = |segments: &mut String, id: &str, from: &str, to: &str| {
        write!(
            segments,
            r#"{{"id":"{id}","name":"Phố thử","from":"{from}","to":"{to}","section":"dai_lo","zone":"trung_tam"}},"#
        )
        .unwrap();
    };
    let name = |x: usize, y: usize| format!("n{x}_{y}");
    for y in 0..n {
        for x in 0..n {
            // Bên: 0 tây, 1 đông, 2 bắc, 3 nam.
            for (side, inside) in [(0, x > 0), (1, x + 1 < n), (2, y > 0), (3, y + 1 < n)] {
                let (dx, dy) = [(-1.0, 0.0), (1.0, 0.0), (0.0, -1.0), (0.0, 1.0)][side];
                if !inside {
                    let id = format!("{}_c{side}", name(x, y));
                    write!(
                        nodes,
                        r#"{{"id":"{id}","at":[{},{}]}},"#,
                        x as f64 * STEP + dx * STUB,
                        y as f64 * STEP + dy * STUB
                    )
                    .unwrap();
                    street(&mut segments, &format!("s{id}"), &name(x, y), &id);
                    arms[y * n + x][side] = format!("s{id}");
                } else if side % 2 == 1 {
                    let (ox, oy) = if side == 1 { (x + 1, y) } else { (x, y + 1) };
                    let id = format!("s{}_{}", name(x, y), name(ox, oy));
                    street(&mut segments, &id, &name(x, y), &name(ox, oy));
                    arms[oy * n + ox][side - 1] = id.clone();
                    arms[y * n + x][side] = id;
                }
            }
        }
    }
    for y in 0..n {
        for x in 0..n {
            let a = &arms[y * n + x];
            write!(
                nodes,
                r#"{{"id":"{}","at":[{},{}],"junction":{{"corner_radius":8,"crosswalks":true,"signals":{{"offset":{},"yellow":3,"all_red":2,"phases":[{{"green":25,"arms":["{}","{}"]}},{{"green":25,"arms":["{}","{}"]}}]}}}}}},"#,
                name(x, y),
                x as f64 * STEP,
                y as f64 * STEP,
                (x * 7 + y * 13) % 60,
                a[0],
                a[1],
                a[2],
                a[3]
            )
            .unwrap();
        }
    }
    let list = |text: &str| text.trim_end_matches(',').to_string();
    format!(
        r#"{{"format":"carsml-roads","version":1,"name":"Lưới thử","field_level":-0.35,"sections":{{"dai_lo":{{"class":"street","speed_kmh":50,"median":{{"kind":"kerb","half_width":1.0}},"right":{{"lanes":2,"lane_width":3.5,"inner":0.3,"strip":0.5,"border":"town","sidewalk":4.0}},"verge":false}}}},"nodes":[{}],"segments":[{}],"routes":[]}}"#,
        list(&nodes),
        list(&segments)
    )
}

#[test]
#[ignore = "đo bằng tay, xem đầu file"]
fn cost_of_a_tick() {
    let text = |name: &str, usual: &str| std::env::var(name).unwrap_or(usual.into());
    let size: usize = text("SIZE", "8").parse().unwrap();
    let seconds: f64 = text("SECONDS", "30").parse().unwrap();
    let net = parse(&grid(size));
    let lanes: f64 = net
        .segments
        .iter()
        .map(|s| s.length() * (s.lanes(1) + s.lanes(-1)) as f64)
        .sum();
    let began = Instant::now();
    let map = shared_map(&net);
    println!(
        "lưới {size} x {size}, {:.0} km làn, {} đường, tính mạng {:.1} s",
        lanes / 1000.0,
        map.paths.len(),
        began.elapsed().as_secs_f64()
    );
    for count in text("COST", "200 1000 3000").split_whitespace() {
        let count: usize = count.parse().unwrap();
        // Bốn phần mười là ô tô, còn lại là xe máy, như trong phố của tuyến đang chơi.
        let cars = count * 4 / 10;
        let mut t = Traffic::with_map(net.clone(), map.clone(), spec(), 1);
        t.set_target(cars);
        t.set_bikes(count - cars);
        t.populate(None);
        let placed = t.cars().len();
        let warm = (10.0 / TICK) as usize;
        let ticks = (seconds / TICK) as usize;
        let mut each = Vec::with_capacity(ticks);
        for i in 1..=warm + ticks {
            let time = i as f64 * TICK;
            // Người chơi đi dọc một phố giữa lưới, 36 km/h.
            let along = (time * 10.0) % ((size - 1) as f64 * 220.0);
            let me = player(
                carsml_core::vehicle::Vec3::new(along, 0.0, (size / 2) as f64 * 220.0 + 3.0),
                std::f64::consts::FRAC_PI_2,
                10.0,
            );
            let began = Instant::now();
            t.step(time, Some(me));
            if i > warm {
                each.push(began.elapsed().as_secs_f64() * 1000.0);
            }
        }
        each.sort_by(f64::total_cmp);
        println!(
            "{count} xe (xếp được {placed}, lúc cuối {}): mỗi nhịp trung bình {:.2} ms, giữa {:.2}, 99% dưới {:.2}, dài nhất {:.2}",
            t.cars().len(),
            each.iter().sum::<f64>() / each.len() as f64,
            each[each.len() / 2],
            each[each.len() * 99 / 100],
            each[each.len() - 1]
        );
    }
}
