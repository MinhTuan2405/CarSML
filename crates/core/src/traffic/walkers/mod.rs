//! Người đi bộ: tác nhân tất định theo seed, chạy cùng nhịp với xe, sau khi mọi xe đã dời chỗ.
//!
//! Điều giữ cho người và xe không chạm nhau:
//! - Người chỉ ở trên các ô trống của vỉa hè (`ways.rs`), hoặc trên một chỗ qua đường sau khi đã được bước xuống (`cross.rs`).
//! - Chỉ bước xuống khi mọi xe sắp tới chỗ ấy còn phanh êm kịp. Từ lúc bước, mỗi làn chưa qua khỏi có một `Slot` chắn ngang ở chỗ qua đường, nên xe
//!   nào cũng dừng trước nó như dừng sau một xe đứng; người chưa đi hết thì chưa xe nào vào lại.
//! - Hai người không bao giờ chồng lên nhau: ai cũng thử bước rồi mới bước, theo thứ tự id.
//!
//! File: `stray.rs` người băng ngang của tình huống, `ways.rs` vỉa hè và chỗ qua đường, `step.rs` chọn ô kế và bước, `cross.rs` qua đường, `spawn.rs` người vào ra và đường đi của họ.

mod cross;
mod spawn;
mod step;
pub(super) mod stray;
pub mod ways;

use super::map::Map;
use super::sim::{Event, TICK, Traffic};
use super::spawn::Random;
use crate::road::Network;
use crate::road::curve::flat_distance;
use crate::road::data::Zone;
use crate::signals::Light;
use crate::traffic::Body;
use crate::vehicle::Vec3;
use serde::{Deserialize, Serialize};
use std::sync::Arc;
use ways::{Cell, Post, RADIUS, WayKind, Ways};

/// Trộn vào seed để dãy ngẫu nhiên của người khác dãy của xe.
const PEOPLE: u64 = 0x6e67_7573;
/// Bị xe người chơi chạm thì đứng lại chừng này giây rồi lùi về mép đường [ước].
const AFTER_TOUCH: f64 = 1.5;
/// Thân xe người chơi cách người dưới mức này (m) là đã chạm: va chạm của game chặn xe trước khi hai hình lún vào nhau.
const TOUCH: f64 = 0.12;
/// Tách ra chừng này rồi chạm lại thì mới là lần khác, m.
const APART_AGAIN: f64 = 0.4;
/// Tầm của danh sách người quanh mỗi người, m; hỏi xa hơn thì tìm cả danh sách.
const NEAR_BY: f64 = 8.0;

/// Một kiểu người: model và hai tốc độ đi mà clip của model được làm cho.
#[derive(Clone, Debug, PartialEq)]
pub struct WalkerKind {
    pub model: String,
    pub height: f64,
    /// Đi thường và đi nhanh, m/s.
    pub slow: f64,
    pub fast: f64,
}

impl WalkerKind {
    /// Đọc phần `pedestrians` của data/people/models.json.
    pub fn read(text: &str) -> Result<Vec<Self>, String> {
        let table: serde_json::Value = serde_json::from_str(text).map_err(|e| e.to_string())?;
        let people = table["pedestrians"].as_object();
        let people = people.ok_or("thiếu \"pedestrians\"")?;
        let read = |(model, about): (&String, &serde_json::Value)| {
            let number = |v: &serde_json::Value, what: &str| {
                let n = v.as_f64().filter(|n| *n > 0.0);
                n.ok_or(format!("{model}: thiếu {what}"))
            };
            Ok(Self {
                model: model.clone(),
                height: number(&about["height"], "height")?,
                slow: number(&about["clips"]["di_cham"]["speed"], "tốc độ di_cham")?,
                fast: number(&about["clips"]["di_nhanh"]["speed"], "tốc độ di_nhanh")?,
            })
        };
        people.iter().map(read).collect()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Doing {
    /// Đi trên vỉa hè.
    Walk,
    /// Đứng trên vỉa hè chờ qua đường.
    Wait,
    /// Đang qua đường.
    Cross,
    /// Đứng ở dải phân cách chờ qua nốt.
    Refuge,
    /// Vừa bị xe người chơi chạm: đứng lại, rồi lùi về mép đường.
    Struck,
}

/// Lượt qua đường đang đi.
#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
struct Go {
    crossing: usize,
    /// Đã được bước qua hết quãng lòng đường này; không có là đang đứng ở dải phân cách.
    until: Option<usize>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Walker {
    /// Không đổi suốt đời, không dùng lại.
    pub id: u32,
    /// Số thứ tự trong `Traffic::walker_kinds`.
    pub kind: usize,
    pub at: Vec3,
    pub heading: f64,
    pub v: f64,
    pub doing: Doing,
    /// Đứng một chỗ đã bao lâu, giây.
    pub still: f64,
    /// Đi nhanh hay chậm hơn tốc độ của model bao nhiêu lần.
    pace: f64,
    /// Thích đi gần đường (0) hay gần nhà (1).
    habit: f64,
    way: usize,
    cell: Cell,
    next: Option<Cell>,
    dir: i32,
    /// Các chỗ sẽ qua đường: (chỗ, đi từ bờ nào).
    legs: Vec<(usize, usize)>,
    /// Dải và ô cuối cùng sẽ tới.
    goal: (usize, Cell),
    go: Option<Go>,
    waited: f64,
    /// Chờ lâu nên xin xe nhường ở chỗ qua đường này.
    asks: bool,
    /// Bị người khác chặn đã bao lâu.
    blocked: f64,
    /// Lần cuối còn tiến được một quãng: ở đâu, lúc nào. Nhích qua nhích lại một chỗ không phải là tiến.
    mark: (Vec3, f64),
    /// Đang lùi ra chỗ rộng cho tốp đi ngược qua: hàng sẽ đứng, và muộn nhất tới lúc nào.
    back: Option<(usize, f64)>,
    hurry: bool,
    touching: bool,
    #[serde(with = "crate::traffic::snapshot::endless")]
    struck_until: f64,
    /// Khu mà người này được tính vào số lượng.
    zone: Option<Zone>,
    done: bool,
    /// Chỉ có khi đang đóng vai trong một tình huống.
    stray: Option<stray::Stray>,
}

/// Đi được chừng này (m) mới tính là đã tiến [ước].
const PROGRESS: f64 = 0.8;

impl Walker {
    /// Đang ở trên lòng đường hay trên chỗ qua đường.
    /// Đứng ở vạch, đèn cho đi, đang chờ xe nhường.
    pub fn asks(&self) -> bool {
        self.asks
    }

    pub fn is_crossing(&self) -> bool {
        self.go.is_some()
    }

    /// Chiều muốn đi trên dải, kể cả lúc đang lùi ra.
    fn party(&self) -> i32 {
        if self.back.is_some() {
            -self.dir
        } else {
            self.dir
        }
    }

    fn velocity(&self) -> Vec3 {
        crate::road::curve::direction(self.heading) * self.v
    }
}

/// Mọi thứ về người đi bộ trong `Traffic`.
#[derive(Default)]
pub struct People {
    kinds: Vec<WalkerKind>,
    ways: Arc<Ways>,
    list: Vec<Walker>,
    /// Số người muốn giữ: theo từng khu, hoặc bất kỳ đâu.
    targets: Vec<(Option<Zone>, usize)>,
    /// Các chỗ có thể có người bước ra: (khu, dải, hàng).
    doors: Vec<(Zone, usize, usize)>,
    random: Option<Random>,
    next_id: u32,
    next_spawn: f64,
    events: Vec<Event>,
    /// Đầu nhịp tính một lần: quanh người thứ i trong `list`, dưới `NEAR_BY` mét có những người nào (theo thứ tự trong `list`).
    near: Vec<Vec<usize>>,
}

impl People {
    fn look_around(&mut self) {
        let list = &self.list;
        let mut order: Vec<usize> = (0..list.len()).collect();
        order.sort_by(|&a, &b| list[a].at.x.total_cmp(&list[b].at.x));
        self.near.clear();
        self.near.resize(list.len(), Vec::new());
        for (n, &i) in order.iter().enumerate() {
            for &k in &order[n + 1..] {
                if list[k].at.x - list[i].at.x > NEAR_BY {
                    break;
                }
                if flat_distance(list[i].at, list[k].at) < NEAR_BY {
                    self.near[i].push(k);
                    self.near[k].push(i);
                }
            }
        }
        self.near.iter_mut().for_each(|n| n.sort_unstable());
    }

    fn random(&mut self) -> &mut Random {
        self.random.get_or_insert_with(|| Random::new(PEOPLE))
    }
}

/// Phần của người đi bộ trong `TrafficSnapshot`.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PeopleSnapshot {
    /// Số dải, số chỗ qua đường và số kiểu người lúc chụp: chỗ của từng người ghi bằng số thứ tự trong đó.
    ways: [usize; 3],
    list: Vec<Walker>,
    targets: Vec<(Option<Zone>, usize)>,
    random: Option<Random>,
    next_id: u32,
    next_spawn: f64,
}

impl People {
    fn sizes(&self) -> [usize; 3] {
        let ways = &self.ways;
        [ways.ways.len(), ways.crossings.len(), self.kinds.len()]
    }

    pub(super) fn snapshot(&self) -> PeopleSnapshot {
        PeopleSnapshot {
            ways: self.sizes(),
            list: self.list.clone(),
            targets: self.targets.clone(),
            random: self.random.clone(),
            next_id: self.next_id,
            next_spawn: self.next_spawn,
        }
    }

    pub(super) fn fits(&self, s: &PeopleSnapshot) -> bool {
        let ways = &self.ways.ways;
        let on = |way: usize, cell: Cell| {
            way < ways.len() && cell.0 < ways[way].rows.len() && cell.1 < ways[way].bins
        };
        let crossings = self.ways.crossings.len();
        s.ways == self.sizes()
            && s.list.windows(2).all(|w| w[0].id < w[1].id)
            && s.list.iter().all(|w| {
                on(w.way, w.cell)
                    && w.next.is_none_or(|n| on(w.way, n))
                    && on(w.goal.0, w.goal.1)
                    && w.kind < self.kinds.len()
                    && w.legs.iter().all(|l| l.0 < crossings && l.1 < 2)
                    && w.go.is_none_or(|g| g.crossing < crossings)
            })
    }

    pub(super) fn restore(&mut self, s: &PeopleSnapshot) {
        self.list.clone_from(&s.list);
        self.targets.clone_from(&s.targets);
        self.random.clone_from(&s.random);
        (self.next_id, self.next_spawn) = (s.next_id, s.next_spawn);
        self.events.clear();
    }
}

impl Traffic {
    /// Mở vỉa hè cho người đi bộ. `posts` là mọi vật trên vỉa hè: cây, cột, xe đỗ, bàn ghế.
    pub fn open_sidewalks(&mut self, kinds: Vec<WalkerKind>, posts: &[Post]) {
        let ways = Arc::new(Ways::new(&self.net, &self.map, posts));
        self.share_sidewalks(kinds, ways);
    }

    /// Như trên, dùng lại vỉa hè đã tính cho cùng mạng.
    pub fn share_sidewalks(&mut self, kinds: Vec<WalkerKind>, ways: Arc<Ways>) {
        self.people = People {
            doors: spawn::doors(&self.net, &ways),
            kinds,
            ways,
            next_id: 1,
            ..People::default()
        };
    }

    pub fn sidewalks(&self) -> &Arc<Ways> {
        &self.people.ways
    }

    pub fn walker_kinds(&self) -> &[WalkerKind] {
        &self.people.kinds
    }

    /// Số người muốn giữ, ở bất kỳ vỉa hè nào.
    pub fn set_people(&mut self, count: usize) {
        self.people.targets = vec![(None, count)];
    }

    /// Số người muốn giữ ở từng khu, như file mạng đường khai.
    pub fn set_people_of_the_road(&mut self) {
        let wanted = self.net.people.iter().map(|&(z, n)| (Some(z), n));
        self.people.targets = wanted.collect();
    }

    pub fn walkers(&self) -> &[Walker] {
        &self.people.list
    }

    pub fn walker(&self, id: u32) -> Option<&Walker> {
        let list = &self.people.list;
        list.binary_search_by_key(&id, |w| w.id)
            .ok()
            .map(|i| &list[i])
    }

    pub(super) fn clear_people(&mut self, seed: u64, time: f64) {
        let people = &mut self.people;
        people.list.clear();
        people.events.clear();
        people.random = Some(Random::new(seed ^ PEOPLE));
        people.next_id = 1;
        people.next_spawn = time;
    }

    /// Một nhịp của mọi người, sau khi xe đã dời đi.
    pub(super) fn walk(&mut self) {
        if self.people.list.is_empty() && self.people.targets.is_empty() {
            return;
        }
        let mut people = std::mem::take(&mut self.people);
        let ways = people.ways.clone();
        people.look_around();
        for i in 0..people.list.len() {
            let mut w = people.list[i].clone();
            self.feel_player(&ways, &mut w, &mut people.events);
            if w.struck_until > self.time {
                w.v = 0.0;
            } else if w.stray.is_some() {
                self.stray_on(&ways, &people, &mut w);
            } else {
                self.walk_one(&ways, &people, &mut w);
                if w.done {
                    self.arrive(&ways, &mut people, &mut w);
                }
            }
            let moving = matches!(w.doing, Doing::Walk | Doing::Cross);
            if !moving || flat_distance(w.at, w.mark.0) > PROGRESS {
                w.mark = (w.at, self.time);
            }
            w.still = if w.v < 0.05 { w.still + TICK } else { 0.0 };
            people.list[i] = w;
        }
        people.list.retain(|w| !w.done);
        self.spawn_people(&ways, &mut people);
        self.events.append(&mut people.events);
        self.people = people;
    }

    /// Xe người chơi vừa chạm vào người này thì ghi sự kiện, người đứng lại rồi quay về bờ gần hơn.
    fn feel_player(&self, ways: &Ways, w: &mut Walker, events: &mut Vec<Event>) {
        // Đã chạm thì phải tách hẳn ra mới tính là lần khác, không thì xe rung vài milimét cũng ghi thêm sự kiện.
        let reach = RADIUS + if w.touching { APART_AGAIN } else { TOUCH };
        let touching = self
            .player
            .is_some_and(|p| (p.body.at.y - w.at.y).abs() < 2.0 && p.body.distance(w.at) < reach);
        if touching
            && !w.touching
            && let Some(player) = self.player
        {
            let crossing = w.go.map(|g| &ways.crossings[g.crossing]);
            let was = self.player_was.unwrap_or(player.velocity);
            events.push(Event::Struck {
                walker: w.id,
                at: w.at,
                speed: player.velocity.length().max(was.length()),
                on_crosswalk: crossing.is_some_and(|c| c.zebra.is_some()),
                light: crossing.and_then(|c| self.light_at(c)),
            });
            w.struck_until = self.time + AFTER_TOUCH;
            w.doing = Doing::Struck;
            w.next = None;
            self.turn_to_nearer_side(ways, w);
        }
        w.touching = touching;
    }

    /// Đèn mà xe chạy ra vạch này đang thấy: xanh nếu có hướng nào xanh. Không có đèn thì không trả gì.
    pub(super) fn light_at(&self, crossing: &ways::Crossing) -> Option<Light> {
        let mut seen = crossing.guards.iter().map(|&g| self.lights[g].0);
        let first = seen.next()?;
        Some(seen.fold(first, |a, b| match (a, b) {
            (Light::Green, _) | (_, Light::Green) => Light::Green,
            (Light::Yellow, _) | (_, Light::Yellow) => Light::Yellow,
            _ => Light::Red,
        }))
    }
}

/// Đọc data/people/sidewalk_<mạng>.json: các vật trên vỉa hè (game/dev/traffic_sidewalk.gd ghi từ cảnh).
pub fn read_posts(text: &str) -> Result<Vec<Post>, String> {
    #[derive(serde::Deserialize)]
    struct File {
        posts: Vec<[f64; 6]>,
    }
    let file: File = serde_json::from_str(text).map_err(|e| e.to_string())?;
    let post = |[x, z, degrees, half_length, half_width, round]: [f64; 6]| Post {
        body: Body {
            at: Vec3::new(x, 0.0, z),
            heading: degrees.to_radians(),
            half_length,
            half_width,
        },
        round,
    };
    Ok(file.posts.into_iter().map(post).collect())
}

/// Mạng `net` khai số người ở khu không có vỉa hè nào: trả tên các khu đó.
pub fn zones_without_sidewalks(net: &Network, map: &Map) -> Vec<&'static str> {
    let ways = Ways::new(net, map, &[]);
    let doors = spawn::doors(net, &ways);
    let empty = |z: &Zone| !doors.iter().any(|d| d.0 == *z);
    let wanted = net.people.iter().filter(|(_, n)| *n > 0).map(|p| p.0);
    wanted.filter(empty).map(Zone::name).collect()
}

/// Những người ở gần một chỗ.
fn around(people: &People, me: u32, at: Vec3, reach: f64) -> impl Iterator<Item = &Walker> {
    let mine = people.list.binary_search_by_key(&me, |w| w.id).ok();
    // Trong một nhịp mỗi người dời chưa tới 0,2 m, nên danh sách đầu nhịp còn đủ khi chỗ hỏi ở gần mình.
    let known = mine.filter(|&i| flat_distance(people.list[i].at, at) + reach + 0.5 < NEAR_BY);
    let known = known.and_then(|i| people.near.get(i));
    let some = known.into_iter().flatten().map(|&k| &people.list[k]);
    let all = if known.is_none() {
        &people.list[..]
    } else {
        &[]
    };
    some.chain(all).filter(move |o| {
        (o.at.x - at.x).abs() < reach
            && (o.at.z - at.z).abs() < reach
            && o.id != me
            && flat_distance(o.at, at) < reach
    })
}

fn is_road(ways: &Ways, way: usize) -> bool {
    matches!(ways.ways[way].kind, WayKind::Crossing(_))
}
