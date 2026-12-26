//! Bộ kiểm người đi bộ: nhìn chỗ đứng của từng người và của xe từ bên ngoài, tự tra lòng đường, vạch, đèn từ mạng đường.

use super::STUCK;
use carsml_core::road::curve::flat_distance;
use carsml_core::road::{LEFT, Network, RIGHT, Turn};
use carsml_core::signals::Light;
use carsml_core::traffic::walkers::ways::{Post, RADIUS, SHOULDERS, Ways};
use carsml_core::traffic::walkers::{Doing, Walker};
use carsml_core::traffic::{Player, TICK, Traffic, WalkerKind};
use carsml_core::vehicle::Vec3;
use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

pub fn kinds() -> Vec<WalkerKind> {
    let path = format!(
        "{}/../../data/people/models.json",
        env!("CARGO_MANIFEST_DIR")
    );
    WalkerKind::read(&std::fs::read_to_string(path).unwrap()).unwrap()
}

/// Các vật trên vỉa hè của mạng này, nếu có file; mạng thử không có cảnh phố nên vỉa hè trống.
pub fn posts(road: &str) -> Vec<Post> {
    let path = format!(
        "{}/../../data/people/sidewalk_{road}.json",
        env!("CARGO_MANIFEST_DIR")
    );
    let mut posts = std::fs::read_to_string(path).map_or(Vec::new(), |t| {
        carsml_core::traffic::walkers::read_posts(&t).unwrap()
    });
    posts.extend(super::scenes::book(road).iter().flat_map(|b| b.posts()));
    posts
}

/// Vỉa hè của một mạng, tính một lần cho cả file test: mất vài giây.
pub fn shared_ways(road: &str, t: &Traffic) -> Arc<Ways> {
    static KNOWN: Mutex<BTreeMap<String, Arc<Ways>>> = Mutex::new(BTreeMap::new());
    let mut known = KNOWN.lock().unwrap_or_else(|e| e.into_inner());
    let build = || Arc::new(Ways::new(&t.net, &t.map, &posts(road)));
    known.entry(road.into()).or_insert_with(build).clone()
}

/// Mở vỉa hè cho mạng đang chạy, với các vật `posts` trên đó, và giữ `count` người.
pub fn invite(t: &mut Traffic, posts: &[Post], count: usize) {
    static BARE: Mutex<BTreeMap<String, Arc<Ways>>> = Mutex::new(BTreeMap::new());
    let build = || Arc::new(Ways::new(&t.net, &t.map, posts));
    let ways = if posts.is_empty() {
        let mut known = BARE.lock().unwrap_or_else(|e| e.into_inner());
        known
            .entry(t.net.name.clone())
            .or_insert_with(build)
            .clone()
    } else {
        build()
    };
    t.share_sidewalks(kinds(), ways);
    t.set_people(count);
}

/// Tâm người vào gần vật cản hơn mức này (m) là đã đi xuyên nó: nghiêng vai mà lách thì thân người vẫn dày chừng 0,3 m `[ước]`.
const THIN: f64 = 0.13;

#[derive(Clone, Copy, PartialEq, Debug)]
enum Ground {
    Off,
    /// Trên lòng đường: đoạn, lý trình, lệch ngang.
    Road(usize, f64, f64),
    Junction,
}

fn ground(net: &Network, p: Vec3) -> Ground {
    match net.locate(p, None) {
        None => Ground::Off,
        Some(place) if place.junction.is_some() => Ground::Junction,
        Some(place) => {
            let side = if place.x > 0.0 { RIGHT } else { LEFT };
            let at = net.segments[place.segment].side_at(place.s, side);
            if place.x.abs() < at.edge {
                Ground::Road(place.segment, place.s, place.x)
            } else {
                Ground::Off
            }
        }
    }
}

/// Đứng trên vạch đi bộ của đoạn này thì trả nút giao của vạch.
fn zebra(net: &Network, segment: usize, s: f64) -> Option<usize> {
    let seg = &net.segments[segment];
    (0..2).find_map(|end| {
        let (near, far) = seg.ends[end].crosswalk?;
        let d = if end == 0 { s } else { seg.length() - s };
        (d > near - 0.05 && d < far + 0.05).then_some([seg.from, seg.to][end])
    })
}

/// Có hướng xe nào đang đèn xanh mà chạy cắt vạch này: xe từ nhánh này vào nút, và xe đi thẳng qua nút vào nhánh này.
fn green_across(net: &Network, segment: usize, node: usize, time: f64) -> bool {
    let Some(plan) = &net.nodes[node].signals else {
        return false;
    };
    net.links.iter().filter(|l| l.node == node).any(|l| {
        let cuts =
            l.from.segment == segment || (l.to.segment == segment && l.turn == Turn::Straight);
        cuts && plan.state((l.from.segment, l.turn), time).light == Light::Green
    })
}

/// Ô vuông rộng hơn nửa vật dài nhất.
fn square(p: Vec3) -> (i32, i32) {
    ((p.x / 8.0).floor() as i32, (p.z / 8.0).floor() as i32)
}

struct Seen {
    at: Vec3,
    ground: Ground,
    doing: Doing,
    rest: (Vec3, f64),
}

#[derive(Default)]
pub struct Crowd {
    seen: BTreeMap<u32, Seen>,
    /// Các vật trên vỉa hè, xếp theo ô vuông.
    posts: BTreeMap<(i32, i32), Vec<Post>>,
    pub problems: Vec<String>,
    pub count: usize,
    /// Lượt bước xuống đường: ở vạch có đèn, ở vạch không đèn, giữa đoạn.
    pub crossings: [usize; 3],
    pub most: usize,
    pub longest_rest: (f64, String),
    /// Người và xe do máy lái gần nhau nhất, m, tính từ mép người.
    pub closest: f64,
    pub walked: f64,
    looks: u64,
    pub everyone: std::collections::BTreeSet<u32>,
}

impl Crowd {
    pub fn new() -> Self {
        Self {
            closest: f64::INFINITY,
            ..Self::default()
        }
    }

    /// Kiểm thêm việc đi xuyên các vật này.
    pub fn watch(&mut self, posts: &[Post]) {
        // Ghi vào cả các ô kề bên, để lúc kiểm chỉ tra một ô.
        for post in posts {
            let (x, z) = square(post.body.at);
            for near in (x - 1..=x + 1).flat_map(|x| (z - 1..=z + 1).map(move |z| (x, z))) {
                self.posts.entry(near).or_default().push(*post);
            }
        }
    }

    pub fn blame(&mut self, what: String) {
        self.count += 1;
        if self.problems.len() < 30 {
            self.problems.push(what);
        }
    }

    /// Gọi sau mỗi nhịp.
    pub fn look(&mut self, t: &Traffic, player: Option<Player>) {
        let time = t.time() + TICK;
        let list = t.walkers();
        self.most = self.most.max(list.len());
        self.looks += 1;
        self.apart(t, time);
        self.vehicles(t, player, time);
        let mut now = BTreeMap::new();
        for w in list {
            self.everyone.insert(w.id);
            now.insert(w.id, self.follow(t, w, time));
        }
        self.seen = now;
    }

    fn apart(&mut self, t: &Traffic, time: f64) {
        let mut order: Vec<&Walker> = t.walkers().iter().collect();
        order.sort_by(|a, b| a.at.x.total_cmp(&b.at.x));
        for (i, a) in order.iter().enumerate() {
            for b in &order[i + 1..] {
                if b.at.x - a.at.x > SHOULDERS {
                    break;
                }
                if (b.at.y - a.at.y).abs() < 2.0 && flat_distance(a.at, b.at) < SHOULDERS {
                    self.blame(format!("{time:.2}s: {} chồng lên {}", who(t, a), who(t, b)));
                }
            }
        }
    }

    fn vehicles(&mut self, t: &Traffic, player: Option<Player>, time: f64) {
        let mut order: Vec<&Walker> = t.walkers().iter().collect();
        order.sort_by(|a, b| a.at.x.total_cmp(&b.at.x));
        let cars = t.cars().iter().map(|c| (Some(c.id), t.body(c)));
        let still = player
            .filter(|p| p.velocity.length() < 0.1)
            .map(|p| (None, p.body));
        for (id, body) in cars.chain(still) {
            let from = order.partition_point(|w| w.at.x < body.at.x - 8.0);
            for w in order[from..]
                .iter()
                .take_while(|w| w.at.x < body.at.x + 8.0)
            {
                if (w.at.y - body.at.y).abs() > 2.0 {
                    continue;
                }
                let gap = body.distance(w.at) - RADIUS;
                self.closest = self.closest.min(gap);
                if gap < 0.0 {
                    let car = id.map_or("người chơi đứng yên".into(), |id| {
                        super::place(t, t.car(id).unwrap())
                    });
                    self.blame(format!("{time:.2}s: {} chạm xe {id:?} {car}", who(t, w)));
                }
            }
        }
    }

    fn follow(&mut self, t: &Traffic, w: &Walker, time: f64) -> Seen {
        let net = &t.net;
        // Tra mặt đường tốn nhất bộ kiểm. Người đang đi dọc vỉa hè thì bốn nhịp tra một lần (chưa đầy 0,4 m), người qua đường thì nhịp nào cũng tra.
        let same = self.seen.get(&w.id).filter(|old| {
            let away = flat_distance(w.at, old.at);
            let skip = !(self.looks + u64::from(w.id)).is_multiple_of(4)
                && away < 0.15
                && !w.is_crossing();
            old.ground == Ground::Off && (skip || away < 1e-6)
        });
        let ground = same.map_or_else(|| ground(net, w.at), |old| old.ground);
        match ground {
            Ground::Junction => self.blame(format!("{time:.2}s: {} ở giữa nút giao", who(t, w))),
            Ground::Road(segment, s, _) => {
                let informal =
                    net.segments[segment].lanes(1) == 1 && net.segments[segment].lanes(-1) == 1;
                // Người của tình huống băng ngang ngoài chỗ qua là có chủ ý.
                let allowed = zebra(net, segment, s).is_some() || informal;
                if !w.is_stray() && !(w.is_crossing() && allowed) {
                    self.blame(format!(
                        "{time:.2}s: {} ở dưới lòng đường ngoài chỗ qua",
                        who(t, w)
                    ));
                }
            }
            Ground::Off => {}
        }
        let around = self.posts.get(&square(w.at)).map_or(&[][..], |p| p);
        // Tính khoảng cách tới hộp có hướng thì chậm; vật ở xa hẳn thì loại bằng hai phép trừ.
        let hits = |p: &Post| {
            let reach = p.body.half_length + p.body.half_width + p.round + THIN;
            (p.body.at.x - w.at.x).abs() < reach
                && (p.body.at.z - w.at.z).abs() < reach
                && p.distance(w.at) < THIN
        };
        if around.iter().any(hits) {
            self.blame(format!(
                "{time:.2}s: {} đi xuyên vật trên vỉa hè",
                who(t, w)
            ));
        }
        let Some(old) = self.seen.remove(&w.id) else {
            return Seen {
                at: w.at,
                ground,
                doing: w.doing,
                rest: (w.at, time),
            };
        };
        let kind = &t.walker_kinds()[w.kind];
        let moved = flat_distance(w.at, old.at);
        self.walked += moved;
        if moved > kind.fast * 1.1 * TICK + 0.01 {
            self.blame(format!(
                "{time:.2}s: {} nhảy {moved:.2} m trong một nhịp",
                who(t, w)
            ));
        }
        let left_refuge = old.doing == Doing::Refuge && w.doing == Doing::Cross;
        if let Ground::Road(segment, s, _) = ground
            && (old.ground == Ground::Off || left_refuge)
        {
            let node = zebra(net, segment, s);
            let place = match node {
                Some(n) if net.nodes[n].signals.is_some() => 0,
                Some(_) => 1,
                None => 2,
            };
            self.crossings[place] += 1;
            if node.is_some_and(|n| green_across(net, segment, n, t.time())) {
                self.blame(format!(
                    "{time:.2}s: {} bước xuống khi xe đang có đèn xanh",
                    who(t, w)
                ));
            }
        }
        let rest = if flat_distance(w.at, old.rest.0) > 0.5 {
            (w.at, time)
        } else {
            old.rest
        };
        let still = time - rest.1;
        if still > self.longest_rest.0 {
            self.longest_rest = (still, format!("{time:.0}s {}", who(t, w)));
        }
        if still > STUCK && still - TICK <= STUCK {
            self.blame(format!(
                "{time:.1}s: {} kẹt một chỗ {still:.0} s",
                who(t, w)
            ));
        }
        Seen {
            at: w.at,
            ground,
            doing: w.doing,
            rest,
        }
    }

    pub fn finish(self) {
        assert!(
            self.count == 0,
            "{} lỗi về người đi bộ, các lỗi đầu:\n{}",
            self.count,
            self.problems.join("\n")
        );
    }
}

pub fn who(t: &Traffic, w: &Walker) -> String {
    let place = t.net.locate(w.at, None).map_or("ngoài đường".into(), |p| {
        format!("{} s={:.1} x={:.1}", t.net.segments[p.segment].id, p.s, p.x)
    });
    format!(
        "người {} ({}, {:?}, v={:.2}) ở {place}",
        w.id,
        t.walker_kinds()[w.kind].model,
        w.doing,
        w.v
    )
}
