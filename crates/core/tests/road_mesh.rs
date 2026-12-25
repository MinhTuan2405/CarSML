//! Bảo vệ: V03-02 "sửa file dữ liệu là đổi được đường", V03-03; mục 16.
//! Lưới của đường: không khe hở, không chồng mặt, đúng độ cao; vạch nằm trên mặt đường; sửa dữ liệu là lưới đổi theo.

mod road_common;
use road_common::*;

use carsml_core::road::curve::flat_distance;
use carsml_core::road::mesh::{self, Material, Model};
use carsml_core::road::{LaneId, Network, NodeKind};
use carsml_core::vehicle::Vec3;
use std::collections::HashMap;

const CELL: f64 = 5.0;

/// Tam giác theo ô, để tìm nhanh mặt nào nằm trên một điểm.
struct Index<'a> {
    triangles: &'a [Vec3],
    cells: HashMap<(i64, i64), Vec<usize>>,
}

impl<'a> Index<'a> {
    fn new(triangles: &'a [Vec3]) -> Self {
        let mut cells: HashMap<_, Vec<usize>> = HashMap::new();
        for (i, t) in triangles.chunks(3).enumerate() {
            let span = |f: fn(&Vec3) -> f64| {
                let lo = t.iter().map(f).fold(f64::MAX, f64::min);
                let hi = t.iter().map(f).fold(f64::MIN, f64::max);
                (lo / CELL).floor() as i64..=(hi / CELL).floor() as i64
            };
            for x in span(|p| p.x) {
                for z in span(|p| p.z) {
                    cells.entry((x, z)).or_default().push(i);
                }
            }
        }
        Self { triangles, cells }
    }

    /// Các mặt cùng tầng với điểm này; cầu vượt và đường dưới nó cách nhau nhiều hơn.
    fn level(&self, p: Vec3) -> Vec<f64> {
        let mut out = self.heights(p);
        out.retain(|h| (h - p.y).abs() < 3.0);
        out
    }

    /// Độ cao của mọi mặt gần nằm ngang phía trên điểm (x, z).
    fn heights(&self, p: Vec3) -> Vec<f64> {
        let key = ((p.x / CELL).floor() as i64, (p.z / CELL).floor() as i64);
        let mut out = Vec::new();
        for &i in self.cells.get(&key).into_iter().flatten() {
            let t = &self.triangles[3 * i..3 * i + 3];
            let cross = |a: Vec3, b: Vec3| (b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x);
            let (a, b, c) = (cross(t[1], t[2]), cross(t[2], t[0]), cross(t[0], t[1]));
            let area = a + b + c;
            if area.abs() > 1e-9 && [a, b, c].iter().all(|v| v / area >= 0.0) {
                out.push((a * t[0].y + b * t[1].y + c * t[2].y) / area);
            }
        }
        out
    }
}

fn surface(model: &Model, materials: &[Material]) -> Vec<Vec3> {
    model
        .parts
        .iter()
        .filter(|((_, m), _)| materials.contains(m))
        .flat_map(|(_, s)| s.vertices.iter().copied())
        .collect()
}

const PAVED: [Material; 2] = [Material::Asphalt, Material::Slab];

/// Dãy số giả ngẫu nhiên lặp lại được, trong [0, 1).
fn noise(i: usize, k: f64) -> f64 {
    (i as f64 * k).fract()
}

/// Điểm rải trong phần xe chạy của mọi đoạn và mọi nút giao, kèm độ cao đúng. Bỏ điểm số 0 vì nó nằm đúng ở góc mặt
/// đường, nơi nhiều tam giác gặp nhau; các mối nối có test va chạm riêng bên dưới.
fn samples(net: &Network) -> Vec<(String, Vec3)> {
    let mut out = Vec::new();
    for (i, seg) in net.segments.iter().enumerate() {
        let (from, to) = seg.surface_range();
        for j in 1..4000 {
            let s = from + (to - from) * noise(j, 0.754_877_666);
            let (l, r) = (net.paved_edge(i, 1, s), net.paved_edge(i, 0, s));
            // Mép lưới là dây cung, thụt vào tối đa 5 mm so với cung tròn.
            let x = 0.01 - l + (l + r - 0.02) * noise(j, 0.569_840_291);
            out.push((format!("{} s={s:.2} x={x:.2}", seg.id), seg.curve.at(s, x)));
        }
    }
    for node in &net.nodes {
        let NodeKind::Junction(shape) = &node.kind else {
            continue;
        };
        for (k, t) in mesh::triangulate(&shape.outline).iter().enumerate() {
            for j in 1..60 {
                let (mut a, mut b) = (noise(j, 0.754_877_666), noise(j, 0.569_840_291));
                if a + b > 1.0 {
                    (a, b) = (1.0 - a, 1.0 - b);
                }
                let [p, q, r] = t.map(|i| shape.outline[i]);
                let at = p + (q - p) * a + (r - p) * b;
                out.push((format!("{} tam giác {k}", node.id), at));
            }
        }
    }
    out
}

#[test]
fn every_point_of_the_road_has_exactly_one_surface() {
    for id in ["cao_toc_mau", "thu_nut_giao", "ha_noi_hai_phong_01"] {
        let net = load(id);
        let model = mesh::build(&net);
        let paved = surface(&model, &PAVED);
        let index = Index::new(&paved);
        let mut wrong = Vec::new();
        for (name, p) in samples(&net) {
            let heights = index.level(p);
            if heights.len() != 1 || (heights[0] - p.y).abs() > 0.015 {
                wrong.push(format!(
                    "{name} ({:.2}, {:.2}, {:.3}): {heights:?}",
                    p.x, p.y, p.z
                ));
            }
        }
        assert!(
            wrong.is_empty(),
            "{id}: {} điểm sai\n{}",
            wrong.len(),
            wrong[..wrong.len().min(20)].join("\n")
        );
    }
}

/// Đúng trên các đường nối (giữa hai hàng đỉnh, mép nút giao, chỗ nhập) cũng phải có mặt va chạm, đúng độ cao.
#[test]
fn collision_has_no_gap_on_the_seams() {
    for id in ["thu_nut_giao", "ha_noi_hai_phong_01"] {
        collision_has_no_gap_on_the_seams_in(&load(id));
    }
}

fn collision_has_no_gap_on_the_seams_in(net: &Network) {
    let model = mesh::build(net);
    let index = Index::new(&model.ground);
    let mut wrong = Vec::new();
    let mut check = |name: String, p: Vec3| {
        // Nhích đi một phần nghìn mm: số thực không cho hỏi đúng trên cạnh, nhưng lớp thứ hai phải che chỗ đó.
        for (dx, dz) in [(1e-6, 0.0), (-1e-6, 0.0), (0.0, 1e-6), (0.0, -1e-6)] {
            let heights = index.level(p + Vec3::new(dx, 0.0, dz));
            let top = heights.iter().copied().fold(f64::MIN, f64::max);
            if (top - p.y).abs() > 0.02 {
                wrong.push(format!("{name}: {heights:?} thay vì {:.3}", p.y));
                return;
            }
        }
    };
    for (i, seg) in net.segments.iter().enumerate() {
        for end in [0, 1] {
            for d in [0.0, 1.0, 2.0] {
                let s = seg.from_end(end, seg.ends[end].cut + d);
                let node = &net.nodes[[seg.from, seg.to][end]];
                if d == 0.0 && matches!(node.kind, NodeKind::End) {
                    continue;
                }
                let (l, r) = (net.paved_edge(i, 1, s), net.paved_edge(i, 0, s));
                for j in 1..200 {
                    let x = -l + (l + r) * j as f64 / 200.0;
                    // Mặt dải phân cách có bó vỉa nằm trên mặt đường.
                    let p = seg.curve.at(s, x);
                    let on_median = node.arms.iter().any(|a| {
                        let seg = &net.segments[a.segment];
                        let (u, v) = seg.curve.project(p, 0.0, seg.length());
                        seg.median.is_some()
                            && v.abs() < seg.side_at(u, 0).median + 0.01
                            && flat_distance(seg.curve.at(u, v), p) < 0.01
                    });
                    if !on_median {
                        check(format!("{} đầu {end} +{d} x={x:.2}", seg.id), p);
                    }
                }
            }
        }
    }
    for g in &net.gores {
        let seg = &net.segments[g.main.segment];
        for j in 1..400 {
            // Mối nối dọc giữa mặt đường chính và phần nới ra.
            let s = seg.from_end(g.main.end, g.nose * j as f64 / 400.0);
            let sign = if g.side == 0 { 1.0 } else { -1.0 };
            check(
                format!("mép {} s={s:.1}", seg.id),
                seg.curve.at(s, sign * seg.side_at(s, g.side).edge),
            );
        }
    }
    assert!(
        wrong.is_empty(),
        "{} chỗ hở\n{}",
        wrong.len(),
        wrong[..wrong.len().min(20)].join("\n")
    );
}

#[test]
fn paint_lies_on_the_road() {
    for id in ["thu_nut_giao", "ha_noi_hai_phong_01"] {
        paint_lies_on_the_road_in(&load(id));
    }
}

fn paint_lies_on_the_road_in(net: &Network) {
    let model = mesh::build(net);
    let paved = surface(&model, &PAVED);
    let index = Index::new(&paved);
    let paint = surface(&model, &[Material::White, Material::Yellow]);
    assert!(paint.len() > 5000);
    let mut wrong = 0;
    for t in paint.chunks(3) {
        let p = (t[0] + t[1] + t[2]) * (1.0 / 3.0);
        let heights = index.level(p);
        let above = heights.first().map(|h| p.y - h);
        if above.is_none_or(|h| !(0.004..0.02).contains(&h)) {
            wrong += 1;
            if wrong < 10 {
                println!(
                    "vạch ở ({:.2}, {:.2}): cao hơn mặt đường {above:?}",
                    p.x, p.z
                );
            }
        }
    }
    assert_eq!(wrong, 0);
}

#[test]
fn triangles_face_up_and_normals_are_unit() {
    for id in ["thu_nut_giao", "ha_noi_hai_phong_01"] {
        triangles_face_up_and_normals_are_unit_in(&load(id));
    }
}

fn triangles_face_up_and_normals_are_unit_in(net: &Network) {
    let model = mesh::build(net);
    for ((chunk, material), soup) in &model.parts {
        assert_eq!(soup.vertices.len(), soup.normals.len());
        assert_eq!(soup.vertices.len() % 3, 0);
        for n in &soup.normals {
            assert!(
                (n.length() - 1.0).abs() < 1e-6,
                "{chunk} {material:?} {n:?}"
            );
        }
        if !matches!(
            material,
            Material::Rail | Material::RailShade | Material::Concrete | Material::Sidewalk
        ) {
            for t in soup.vertices.chunks(3) {
                let up = (t[2] - t[0]).cross(t[1] - t[0]).y;
                assert!(up > 0.0, "{chunk} {material:?} {t:?}");
            }
        }
    }
}

/// Mục 7 của V03-02: chỉ sửa chữ trong file dữ liệu, không sửa mã.
#[test]
fn a_new_radius_moves_the_road() {
    let before = load("thu_nut_giao");
    let after = parse(&change(
        &text("thu_nut_giao"),
        r#"{"at": [300, -200], "radius": 40}"#,
        r#"{"at": [300, -200], "radius": 75}"#,
    ));
    let i = before.segment_index("pho_vong").unwrap();
    let tightest = |net: &Network| {
        let c = &net.segments[i].curve;
        (20..200)
            .map(|s| c.curvature(s as f64).abs())
            .fold(0.0, f64::max)
    };
    assert!((1.0 / tightest(&before) - 40.0).abs() < 0.5);
    assert!((1.0 / tightest(&after) - 75.0).abs() < 0.5);
    // Góc vuốt rộng hơn thì đường cắt góc nhiều hơn: chỗ gần đỉnh cũ không còn mặt đường.
    let corner = Vec3::new(289.0, 0.0, -189.0);
    let road_at = |net: &Network| {
        let model = mesh::build(net);
        let paved = surface(&model, &PAVED);
        !Index::new(&paved).heights(corner).is_empty()
    };
    assert_eq!((road_at(&before), road_at(&after)), (true, false));
    assert!(after.segments[i].length() < before.segments[i].length() - 10.0);
    // Hai đầu vẫn nối vào nút cũ.
    assert_eq!(
        after.segments[i].curve.points[0].x,
        before.segments[i].curve.points[0].x
    );
}

#[test]
fn an_extra_lane_widens_the_road_and_the_lane_graph() {
    let before = load("thu_nut_giao");
    let after = parse(&change(
        &text("thu_nut_giao"),
        r#""right": {"lanes": 2, "lane_width": 3.5, "strip": 0.3"#,
        r#""right": {"lanes": 3, "lane_width": 3.5, "strip": 0.3"#,
    ));
    let lanes = |net: &Network| net.lane_ids().count();
    // Bốn đoạn phố, mỗi đoạn thêm một làn mỗi chiều.
    assert_eq!(lanes(&after), lanes(&before) + 8);
    let third = LaneId {
        segment: after.segment_index("pho_nam").unwrap(),
        lane: 3,
    };
    assert!(after.next_lanes(third).count() >= 1);
    let area = |net: &Network| {
        let model = mesh::build(net);
        surface(&model, &PAVED)
            .chunks(3)
            .map(|t| (t[2] - t[0]).cross(t[1] - t[0]).y / 2.0)
            .sum::<f64>()
    };
    let street: f64 = ["pho_nam", "pho_tay", "pho_dong", "pho_vong"]
        .iter()
        .map(|id| {
            let s = &after.segments[after.segment_index(id).unwrap()];
            let (a, b) = s.surface_range();
            b - a
        })
        .sum();
    let grown = area(&after) - area(&before);
    assert!(
        grown > 7.0 * street,
        "thêm {grown:.0} m² trên {street:.0} m phố"
    );
    every_junction_is_covered(&after);
}

#[test]
fn moving_a_junction_moves_its_arms() {
    let before = load("thu_nut_giao");
    let after = parse(&change(
        &text("thu_nut_giao"),
        r#"{"id": "nga_tu", "at": [0, 0]"#,
        r#"{"id": "nga_tu", "at": [12, 9]"#,
    ));
    for id in ["pho_nam", "pho_tay"] {
        let i = after.segment_index(id).unwrap();
        let end = *after.segments[i].curve.points.last().unwrap();
        assert!(flat_distance(end, Vec3::new(12.0, 0.0, 9.0)) < 1e-6);
    }
    assert_eq!(after.links.len(), before.links.len());
    let link_center = |net: &Network| {
        let n = net.nodes.iter().position(|n| n.id == "nga_tu").unwrap();
        let curves: Vec<_> = net
            .links
            .iter()
            .filter(|l| l.node == n)
            .filter_map(|l| l.curve.as_ref())
            .collect();
        curves.iter().map(|c| c.points[0].x).sum::<f64>() / curves.len() as f64
    };
    assert!((link_center(&after) - link_center(&before) - 12.0).abs() < 3.0);
    every_junction_is_covered(&after);
}

/// Mọi điểm của mọi đường rẽ trong nút giao đều có mặt đường.
fn every_junction_is_covered(net: &Network) {
    let model = mesh::build(net);
    let paved = surface(&model, &PAVED);
    let index = Index::new(&paved);
    for link in &net.links {
        let Some(c) = &link.curve else { continue };
        for i in 0..=20 {
            let p = c.point(c.length() * i as f64 / 20.0);
            assert!(
                !index.heights(p).is_empty(),
                "nút {} hở",
                net.nodes[link.node].id
            );
        }
    }
}

/// Dầm và trụ cầu không lấn vào khoảng thông xe của đường bên dưới, và là vật chắn thật.
#[test]
fn bridges_leave_room_for_the_road_below() {
    let net = load("ha_noi_hai_phong_01");
    let model = mesh::build(&net);
    let below = &net.segments[net.segment_index("ct_2").unwrap()];
    let bridge = &net.segments[net.segment_index("cau_vuot").unwrap()];
    let middle = bridge.curve.point(300.0);
    let near = |p: &Vec3| flat_distance(*p, middle) < 45.0;
    let mut piers = 0;
    for t in model.walls.chunks(3).filter(|t| t.iter().all(near)) {
        for p in t {
            let (s, x) = below.curve.project(*p, 0.0, below.length());
            let over = p.y - below.curve.point(s).y;
            if over > 0.9 && over < 4.75 && x.abs() < 40.0 {
                assert!(
                    x.abs() > 13.0,
                    "vật chắn cao {over:.1} m ở lệch ngang {x:.1}"
                );
            }
            piers += usize::from(over < 0.0 && x.abs() > 13.0 && x.abs() < 20.0);
        }
    }
    assert_eq!(piers, 72, "chỉ có {piers} đỉnh ở chân trụ");
}

/// Chia va chạm theo ô không được làm mất, trùng hay đổi tam giác nào, và dựng hai lần thì từng ô giống hệt nhau.
#[test]
fn solid_cells_hold_every_triangle_once() {
    for id in ["cao_toc_mau", "thu_nut_giao", "ha_noi_hai_phong_01"] {
        let net = load(id);
        let model = mesh::build(&net);
        let cells = model.solid_cells();
        let key = |t: &[Vec3]| {
            t.iter()
                .map(|p| [p.x.to_bits(), p.y.to_bits(), p.z.to_bits()])
                .collect::<Vec<_>>()
        };
        let sorted = |all: Vec<&[Vec3]>| {
            let mut out: Vec<_> = all.into_iter().map(key).collect();
            out.sort();
            out
        };
        for (whole, parts) in [
            (
                &model.ground,
                cells.values().map(|c| &c.ground).collect::<Vec<_>>(),
            ),
            (&model.walls, cells.values().map(|c| &c.walls).collect()),
        ] {
            let split = parts.iter().flat_map(|p| p.chunks(3)).collect();
            assert_eq!(sorted(whole.chunks(3).collect()), sorted(split), "{id}");
        }
        let most = cells.values().map(|c| c.ground.len() / 3).max().unwrap();
        println!(
            "{id}: {} ô, nhiều nhất {most} tam giác mặt đường",
            cells.len()
        );
        assert!(cells.len() > 10 && most < 3000);
        let again = mesh::build(&net).solid_cells();
        assert!(cells.iter().zip(&again).all(|((k, a), (l, b))| k == l
            && key(&a.ground) == key(&b.ground)
            && key(&a.walls) == key(&b.walls)));
    }
}
