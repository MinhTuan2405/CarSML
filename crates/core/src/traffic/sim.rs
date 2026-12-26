//! Trạng thái của các xe và một nhịp mô phỏng: quyết định trước, rồi mọi xe cùng dời đi.

use super::bike::Ride;
use super::body::Body;
use super::detail::{Detail, Hold, Zones};
use super::flow::{Flow, Passage};
use super::follow::{self, Style};
use super::junction::Grant;
use super::lanes::{Change, Wish};
use super::map::{self, Map, Meeting, PathId, PathKind, Trail};
use super::player::Player;
use super::scenario::{Act, Scene};
use super::sight::{Houses, Sight};
use super::spawn::Random;
use super::spec::Spec;
use super::walkers::People;
use crate::road::curve::{right_of, wrap};
use crate::road::data::Class;
use crate::road::{Network, Turn};
use crate::signals::Light;
use crate::vehicle::Vec3;
use serde::{Deserialize, Serialize};
use std::sync::Arc;

/// Độ dài một nhịp, giây mô phỏng.
pub const TICK: f64 = 0.05;
/// Hở ngang dưới mức này (m) thì coi như còn chắn đường nhau.
pub(super) const SIDE_ROOM: f64 = 0.25;
/// Xe đứng yên quá chừng này giây mà không phải vì đèn đỏ thì ghi sự kiện.
const STUCK_AFTER: f64 = 60.0;
/// Từ lúc bị chặn mà nhích được chừng này, m, thì đếm lại từ đầu.
const CREEP: f64 = 2.0;
/// Nhanh hơn mức này, m/s, là đã đi hẳn, không còn nhích trong hàng [ước].
const UNDER_WAY: f64 = 3.0;
/// Trộn vào seed để dãy ngẫu nhiên của xe máy khác dãy của ô tô.
const BIKES: u64 = 0x6d6f_746f;
/// Bị đâm thì đứng lại chừng này giây rồi mới đi tiếp.
const AFTER_HIT: f64 = 6.0;
/// Thân xe người chơi cách dưới mức này (m) là đã chạm: va chạm của game chặn xe trước khi hai hình lún vào nhau.
const TOUCH: f64 = 0.12;
/// Người chơi đổi vận tốc hơn mức này trong một nhịp, m/s, thì đã đâm vào vật gì đó `[ước]`: phanh hết sức chỉ đổi 0,5, và 2,0 khi game tụt còn 5 khung
/// hình mỗi giây.
const JOLT: f64 = 2.0;
/// Khoảng chừa lại sau người chơi đang đứng giữa đường, đủ để lách sang làn bên.
const STANDOFF: f64 = 10.0;

/// Ai đang chiếm chỗ.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(super) enum Who {
    /// Số thứ tự trong `Traffic::cars`.
    Car(usize),
    Player,
    /// Người đang qua đường, chắn ngang cả làn ở chỗ qua đường (`walkers/cross.rs`): `asks` là còn đứng trên vỉa hè xin nhường, `soon` là số nhịp
    /// nữa thì họ tới làn này.
    Walker {
        asks: bool,
        soon: u32,
    },
}

/// Một chỗ bị chiếm trên một đường: dọc từ `u - half` tới `u + half`, ngang từ `lo` tới `hi` so với tim đường.
#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub(super) struct Slot {
    pub u: f64,
    pub half: f64,
    pub lo: f64,
    pub hi: f64,
    /// Như `lo`, `hi` nhưng đúng phần thân xe sẽ quét, kể cả lúc nằm chéo; xe máy lách theo số này.
    pub wide: (f64, f64),
    /// Như `wide`, kể cả phần mũi xe sắp văng ra ở khúc cong trong vài giây tới.
    pub soon: (f64, f64),
    pub v: f64,
    /// Đang phanh bao nhiêu, m/s².
    pub slowing: f64,
    pub who: Who,
}

/// Vì sao xe không chạy được nhanh như muốn.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Why {
    Free,
    /// Sau xe có id này.
    Behind(u32),
    Player,
    /// Có người qua đường.
    Walker,
    /// Vừa bị người chơi đâm.
    Hit,
    Light,
    /// Nhường ở nút giao.
    Yield,
    /// Bên kia nút giao chưa còn chỗ, vì xe có id này.
    Room(u32),
    /// Nút giao bị đóng.
    Closed,
    /// Cuối làn, chờ chỗ để nhập sang làn bên.
    Merge,
    /// Cuối mạng, chờ tới lúc người chơi không nhìn thấy mới đi khỏi.
    Seen,
    /// Đang đóng vai trong một tình huống (`scenario/`).
    Scripted,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Event {
    /// Đứng yên quá lâu mà gốc không phải đèn đỏ.
    Stuck { id: u32, why: Why, seconds: f64 },
    /// Người chơi chạm vào xe này; `speed` là tốc độ tương đối.
    Hit { id: u32, speed: f64 },
    /// Xe máy này đã ở trong điểm mù của người chơi hơn một giây. `side`: -1 bên trái, 1 bên phải. Chỉ ghi lại, không ai làm gì theo.
    BlindSpot { id: u32, side: i32 },
    /// Xe người chơi chạm vào người đi bộ này ở `at`, lúc xe chạy `speed` m/s. `on_crosswalk`: người đang qua đường trên vạch. `light`: đèn mà xe chạy
    /// ra vạch ấy đang thấy, không có là chỗ không đèn. Chỉ ghi lại, không kết luận lỗi của ai (mục 27).
    Struck {
        walker: u32,
        at: Vec3,
        speed: f64,
        on_crosswalk: bool,
        light: Option<Light>,
    },
    /// Tình huống bắt đầu hay vừa xong: số thứ tự trong `Book::cases` và `Case::places`.
    Scenario {
        case: usize,
        place: usize,
        ended: bool,
    },
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Car {
    /// Không đổi suốt đời xe, không dùng lại.
    pub id: u32,
    /// Số thứ tự trong `Spec::vehicles` và `Spec::drivers`.
    pub kind: usize,
    pub driver: usize,
    pub path: PathId,
    /// Vị trí tâm xe dọc `path`.
    pub u: f64,
    pub v: f64,
    pub a: f64,
    /// Đầu cụt muốn tới.
    pub exit: usize,
    /// Xi nhan: -1 trái, 1 phải.
    pub signal: i32,
    pub why: Why,
    /// Đã đứng yên bao lâu.
    pub still: f64,
    /// Vượt đèn đỏ. Chỉ để thử bộ kiểm và cho tình huống có chủ đích.
    pub blind: bool,
    /// Không chạy nhanh hơn mức này, m/s; mặc định là không giới hạn.
    #[serde(with = "super::snapshot::endless")]
    pub limit: f64,
    pub(super) style: Style,
    pub(super) trail: Trail,
    pub(super) change: Option<Change>,
    pub(super) wish: Option<Wish>,
    /// Chưa đổi làn lần nữa trước lúc này.
    pub(super) settled_at: f64,
    pub(super) grant: Option<Grant>,
    /// Đã chờ ở vạch bao lâu trong lúc đèn cho đi.
    pub(super) waited: f64,
    /// Đã đứng trước vạch lúc đèn xanh bao lâu, tính cho tới khi vào hẳn nút.
    pub(super) held_up: f64,
    /// `held_up` bắt đầu tính từ lúc nào, giây; chưa phải đứng thì là vô cực. So ai chờ lâu hơn thì so số này: đường lớn xanh lâu hơn phố ngang, nên
    /// cùng chờ như nhau mà `held_up` của xe đường lớn lại nhiều hơn.
    #[serde(with = "super::snapshot::endless")]
    pub(super) held_since: f64,
    #[serde(with = "super::snapshot::endless")]
    pub(super) hit_until: f64,
    touching: bool,
    /// Thân xe ở nhịp trước.
    was: Option<Body>,
    /// Đã đứng bao lâu mà gốc không phải đèn đỏ.
    pub(super) blocked: f64,
    /// Đã nhích được bao xa từ lúc bị chặn, m.
    crept: f64,
    /// Đã đứng tất cả bao lâu vì người qua đường, tính cho tới khi chạy hẳn đi: nhích lên một chỗ trong hàng thì chưa tính là đi.
    pub(super) kept: f64,
    /// Chỉ xe máy mới có: chỗ đứng ngang trong làn.
    pub ride: Option<Ride>,
    /// Thân xe đang quay bao nhiêu trên mỗi mét, rad/m, dương là sang phải: cho góc lái và độ nghiêng lúc vẽ.
    pub bend: f64,
    /// Đang được tính kỹ tới đâu.
    pub detail: Detail,
    pub(super) hold: Hold,
    /// Lần chọn tốc độ gần nhất lo cho chừng này giây.
    pub(super) dt: f64,
    /// Đang đóng vai trong một tình huống.
    pub(super) act: Option<Act>,
}

pub struct Traffic {
    pub net: Arc<Network>,
    pub map: Arc<Map>,
    pub spec: Spec,
    pub(super) cars: Vec<Car>,
    pub(super) slots: Vec<Vec<Slot>>,
    pub(super) time: f64,
    pub(super) tick: u64,
    pub(super) player: Option<Player>,
    /// Vận tốc người chơi ở nhịp trước: tới lúc thấy chạm thì cú va đã hãm xe họ lại rồi.
    pub(super) player_was: Option<Vec3>,
    pub(super) random: Random,
    pub(super) next_id: u32,
    pub(super) target: usize,
    pub(super) next_spawn: f64,
    /// Riêng cho xe máy: số muốn giữ, số đang có, lúc thả xe kế, và dãy ngẫu nhiên, để thêm bớt xe máy không đổi chuyến của ô tô.
    pub(super) bike_target: usize,
    pub(super) bikes: usize,
    pub(super) next_bike: f64,
    pub(super) bike_random: Random,
    pub(super) next_grant: u64,
    /// Đèn của từng đường rẽ: màu, và giờ nó đổi.
    pub(super) lights: Vec<(Light, f64)>,
    /// Xe `i` nhường cho xe `helps[i]` nhập làn.
    pub(super) helps: Vec<Option<usize>>,
    pub(super) closed: Vec<bool>,
    /// Các xe đang giữ quyền ở từng nút.
    pub(super) holders: Vec<Vec<usize>>,
    pub(super) events: Vec<Event>,
    pub(super) people: People,
    /// Số xe đã đi vào từng đường rẽ.
    pub(super) crossed: Vec<u32>,
    /// Số xe đã vào mạng và đã rời mạng ở đầu cụt, từ lúc `clear`.
    pub entered: u32,
    pub left: u32,
    pub(super) zones: Zones,
    pub(super) sight: Sight,
    pub(super) houses: Houses,
    pub(super) flow: Flow,
    /// Nhật ký xe hiện ra và biến mất; không có thì không ghi.
    pub(super) passages: Option<Vec<Passage>>,
    /// `slots` không còn khớp với các xe.
    pub(super) dirty: bool,
    pub(super) scene: Scene,
}

/// Thứ gần nhất chắn phía trước.
#[derive(Clone, Copy, Debug)]
pub(super) struct Ahead {
    pub gap: f64,
    pub slot: Slot,
}

impl Traffic {
    pub fn new(net: Arc<Network>, spec: Spec, seed: u64) -> Self {
        let map = Arc::new(Map::new(&net, &spec));
        Self::with_map(net, map, spec, seed)
    }

    /// Dùng lại `map` đã tính cho cùng mạng và cùng thông số.
    pub fn with_map(net: Arc<Network>, map: Arc<Map>, spec: Spec, seed: u64) -> Self {
        let paths = map.paths.len();
        let (houses, flow) = (Houses::new(&net), Flow::new(&net, &map, &spec));
        Self {
            closed: vec![false; map.junctions.len()],
            holders: vec![Vec::new(); map.junctions.len()],
            net,
            map,
            spec,
            cars: Vec::new(),
            slots: vec![Vec::new(); paths],
            time: 0.0,
            tick: 0,
            player: None,
            player_was: None,
            random: Random::new(seed),
            next_id: 1,
            target: 0,
            next_spawn: 0.0,
            bike_target: 0,
            bikes: 0,
            next_bike: 0.0,
            bike_random: Random::new(seed ^ BIKES),
            next_grant: 0,
            lights: vec![(Light::Green, f64::NEG_INFINITY); paths],
            helps: Vec::new(),
            events: Vec::new(),
            people: People::default(),
            crossed: vec![0; paths],
            entered: 0,
            left: 0,
            zones: Zones::default(),
            sight: Sight::default(),
            houses,
            flow,
            passages: None,
            dirty: true,
            scene: Scene::default(),
        }
    }

    /// Bỏ hết xe và bắt đầu lại từ `seed`, đồng hồ đèn ở giây `time`.
    pub fn clear(&mut self, seed: u64, time: f64) {
        self.cars.clear();
        self.slots.iter_mut().for_each(Vec::clear);
        self.random = Random::new(seed);
        self.bike_random = Random::new(seed ^ BIKES);
        self.bikes = 0;
        self.next_bike = time;
        self.set_clock(time);
        self.tick = 0;
        self.next_spawn = time;
        self.next_grant = 0;
        // Id và lịch đổi xe cũng về đầu: chạy lại cùng seed phải trùng với một giao thông vừa mở.
        self.next_id = 1;
        self.flow.watched.fill(false);
        self.flow.next_drop = time;
        self.events.clear();
        self.crossed.fill(0);
        self.player = None;
        self.player_was = None;
        (self.entered, self.left) = (0, 0);
        self.dirty = true;
        self.clear_people(seed, time);
        self.reset_scenes(seed, time);
    }

    /// Đặt đồng hồ đèn; đèn được tính lại từ giây này.
    fn set_clock(&mut self, time: f64) {
        self.time = time;
        self.lights.fill((Light::Green, f64::NEG_INFINITY));
    }

    /// Số ô tô muốn giữ trên mạng, không chia theo khu. Mức mật độ của người chơi thì đặt bằng `set_density`.
    pub fn set_target(&mut self, cars: usize) {
        self.flow.wanted = None;
        self.target = cars;
    }

    /// Số xe máy muốn giữ trên mạng.
    pub fn set_bikes(&mut self, bikes: usize) {
        self.flow.wanted = None;
        self.bike_target = bikes;
    }

    pub fn cars(&self) -> &[Car] {
        &self.cars
    }

    pub fn time(&self) -> f64 {
        self.time
    }

    pub fn car(&self, id: u32) -> Option<&Car> {
        self.index_of(id).map(|i| &self.cars[i])
    }

    /// Để bài thử và tình huống có chủ đích chỉnh một xe.
    pub fn car_mut(&mut self, id: u32) -> Option<&mut Car> {
        self.dirty = true;
        self.index_of(id).map(|i| &mut self.cars[i])
    }

    pub(super) fn index_of(&self, id: u32) -> Option<usize> {
        // Id chỉ tăng và xe mới luôn vào cuối danh sách.
        self.cars.binary_search_by_key(&id, |c| c.id).ok()
    }

    pub fn body(&self, car: &Car) -> Body {
        let kind = &self.spec.vehicles[car.kind];
        Body {
            at: car.trail.at,
            heading: car.trail.heading,
            half_length: kind.length / 2.0,
            half_width: kind.width / 2.0,
        }
    }

    /// Độ dốc dọc dưới xe, m/m, dương là đang lên.
    pub fn grade(&self, car: &Car) -> f64 {
        self.map.paths[car.path].curve.grade(car.u)
    }

    pub fn events(&mut self) -> Vec<Event> {
        std::mem::take(&mut self.events)
    }

    /// Số xe đã đi qua từng đường rẽ, theo số thứ tự trong `Map::paths`.
    pub fn crossed(&self) -> &[u32] {
        &self.crossed
    }

    /// Đóng nút giao: không cấp quyền vào nữa.
    pub fn close(&mut self, node: &str, closed: bool) {
        for (j, junction) in self.map.junctions.iter().enumerate() {
            if self.net.nodes[junction.node].id == node {
                self.closed[j] = closed;
            }
        }
    }

    /// Chạy một nhịp. `time` là đồng hồ đèn ở đầu nhịp.
    pub fn step(&mut self, time: f64, player: Option<Player>) {
        // Đồng hồ bị đặt lại chỗ khác (mở chuyến đã lưu) thì đèn phải tính lại.
        if (time - self.time).abs() > 1.0 {
            self.set_clock(time);
        }
        self.time = time;
        self.player_was = self.player.map(|p| p.velocity);
        self.player = player;
        if std::mem::take(&mut self.dirty) {
            self.fill_slots();
        } else {
            // Từ cuối nhịp trước tới giờ chỉ có người chơi dời đi.
            self.replace_player();
        }
        self.direct();
        if self.dirty {
            self.fill_slots();
        }
        self.update_details();
        self.watch_gates();
        self.update_lights();
        self.grant_junctions();
        self.choose_lanes();
        self.choose_sides();
        self.find_helpers();
        for i in 0..self.cars.len() {
            self.cars[i].was = player.map(|_| self.body(&self.cars[i]));
        }
        let due: Vec<bool> = (0..self.cars.len()).map(|i| self.plan(i)).collect();
        let think = |(i, due): (usize, bool)| due.then(|| self.next_speed(i));
        let speeds: Vec<Option<(f64, Why)>> = due.into_iter().enumerate().map(think).collect();
        for (i, chosen) in speeds.into_iter().enumerate() {
            if let Some((_, why)) = chosen {
                self.cars[i].why = why;
            }
            let v = self.pace(i, chosen.map(|c| c.0));
            self.advance(i, v);
            self.rebase(i);
        }
        self.remove_arrived();
        self.watch();
        // Danh sách chỗ phải xếp lại: các xe vừa dời đi, và số thứ tự đổi khi có xe rời mạng.
        self.fill_slots();
        let last = self.next_id;
        self.spawn();
        self.dirty = self.next_id != last;
        self.walk();
        self.tick += 1;
    }

    pub(super) fn half(&self, i: usize) -> f64 {
        self.spec.vehicles[self.cars[i].kind].length / 2.0
    }

    pub(super) fn half_width(&self, i: usize) -> f64 {
        self.spec.vehicles[self.cars[i].kind].width / 2.0
    }

    /// Xếp lại danh sách chỗ bị chiếm của mọi đường.
    pub(super) fn fill_slots(&mut self) {
        self.slots.iter_mut().for_each(Vec::clear);
        for i in 0..self.cars.len() {
            self.add_slots(i);
        }
        for slots in &mut self.slots {
            slots.sort_by(|a, b| a.u.total_cmp(&b.u));
        }
        self.place_player();
        self.place_walkers();
        self.place_strays();
    }

    fn replace_player(&mut self) {
        for slots in &mut self.slots {
            slots.retain(|s| s.who != Who::Player);
        }
        self.place_player();
    }

    pub(super) fn add_slots(&mut self, i: usize) {
        if self.is_bike(i) {
            for (path, slot) in self.bike_slots(i) {
                self.slots[path].push(slot);
            }
            return;
        }
        let (half, half_width) = (self.half(i), self.half_width(i));
        let car = &self.cars[i];
        // Ở khúc cong, hai đầu xe thò ra ngoài so với tim đường.
        let path = &self.map.paths[car.path];
        let turn = wrap(car.trail.heading - path.curve.heading(car.u));
        let deep = half_width * turn.cos().abs()
            + half * turn.sin().abs()
            + path.curve.curvature(car.u).abs() * half * half / 2.0;
        let soon = self.swing_soon(i);
        let slot = Slot {
            u: car.u,
            half,
            lo: -half_width,
            hi: half_width,
            wide: (-deep, deep),
            soon: (-deep - soon.max(0.0), deep - soon.min(0.0)),
            v: car.v,
            slowing: (-car.a).max(0.0),
            who: Who::Car(i),
        };
        if let Some(change) = &car.change {
            // Làn sắp sang: chiếm trọn bề ngang ngay từ đầu. Làn đang rời: chỉ chiếm phần thân xe còn nằm trên đó.
            let from = &self.map.paths[change.from];
            let u = from.at_station(self.map.paths[car.path].station(car.u));
            let x = change.offset() - change.width;
            let turn = wrap(car.trail.heading - from.curve.heading(u));
            let wide = half_width * turn.cos().abs() + half * turn.sin().abs();
            // Dải thân xe còn quét từ giờ tới lúc sang xong, nhìn từ làn cũ và từ làn mới.
            let swept = |x: f64, end: f64| (x.min(end) - wide, x.max(end) + wide);
            let (old, new) = (swept(x, -change.width), swept(change.offset(), 0.0));
            self.slots[change.from].push(Slot {
                u,
                lo: x - wide,
                hi: x + wide,
                wide: old,
                soon: old,
                ..slot
            });
            self.slots[car.path].push(Slot {
                lo: slot.lo.min(-1.6),
                hi: slot.hi.max(1.6),
                wide: new,
                soon: new,
                ..slot
            });
        } else {
            self.slots[car.path].push(slot);
        }
    }

    fn update_lights(&mut self) {
        for junction in &self.map.junctions {
            if junction.plan.is_none() {
                continue;
            }
            for &link in &junction.links {
                if self.time >= self.lights[link].1 {
                    let (light, left) = junction.light(&self.net, &self.map, link, self.time);
                    self.lights[link] = (light, self.time + left - 1e-6);
                }
            }
        }
    }

    /// Đường kế tiếp của xe sau khi đi hết `path`.
    pub(super) fn next_path(&self, i: usize, path: PathId) -> Option<PathId> {
        let car = &self.cars[i];
        match car.grant {
            Some(g) if self.map.paths[g.link].previous[0] == path => Some(g.link),
            _ => self.map.next(car.kind, car.exit, path),
        }
    }

    /// Tốc độ xe `i` muốn chạy: theo biển, khúc cua, loại xe và người lái, kể cả chỗ phải chậm lại ở phía trước.
    pub(super) fn cruise(&self, i: usize) -> f64 {
        let car = &self.cars[i];
        let driver = &self.spec.drivers[car.driver];
        let mut best = self.map.paths[car.path].speed_at(car.u);
        let mut path = car.path;
        let mut distance = self.map.paths[path].length() - car.u;
        // Lần chọn này lo cho cả quãng `dt`: ở vùng xa thì phải hợp với chỗ sẽ tới, kẻo vào khúc cua mới bắt đầu chậm.
        let lead = if car.dt > TICK { car.v * car.dt } else { 0.0 };
        if lead > 0.0 {
            best = best.min(self.map.paths[path].speed_at(car.u + lead));
        }
        let reach = map::preview(car.v);
        while distance < reach {
            let Some(next) = self.next_path(i, path) else {
                break;
            };
            let there = self.map.paths[next].speed_at((lead - distance).max(0.0));
            best = best.min(map::before(there, distance - lead));
            distance += self.map.paths[next].length();
            path = next;
        }
        let top = car.limit.min(self.spec.vehicles[car.kind].top_kmh / 3.6);
        (best * driver.speed).min(top)
    }

    pub(super) fn slot_is_bike(&self, slot: &Slot) -> bool {
        matches!(slot.who, Who::Car(k) if self.is_bike(k))
    }

    /// Thứ gần nhất chắn phía trước xe `i`, trừ xe máy (xem `bikes_ahead`), nếu nó ở `path`, tâm ở `u`, chiếm ngang từ `lo` tới `hi`. Dò theo đường nó sẽ đi.
    pub(super) fn ahead(
        &self,
        i: usize,
        path: PathId,
        u: f64,
        span: (f64, f64),
        reach: f64,
    ) -> Option<Ahead> {
        self.ahead_where(i, path, u, span, reach, &|_, _| true)
    }

    /// Như `ahead`, chỉ tính những chỗ mà `counts(đường, chỗ)` cho qua.
    fn ahead_where(
        &self,
        i: usize,
        path: PathId,
        u: f64,
        (lo, hi): (f64, f64),
        reach: f64,
        counts: &dyn Fn(PathId, &Slot) -> bool,
    ) -> Option<Ahead> {
        let half = self.half(i);
        let half_width = self.half_width(i);
        let mut best: Option<Ahead> = None;
        let take = |best: &mut Option<Ahead>, slot: &Slot, distance: f64| {
            let gap = distance - slot.half - half;
            if best.is_none_or(|b| gap < b.gap) {
                *best = Some(Ahead { gap, slot: *slot });
            }
        };
        // Khoảng từ tâm xe tới đầu đường đang dò.
        let mut base = -u;
        let (mut path, mut lo, mut hi) = (path, lo, hi);
        loop {
            for slot in &self.slots[path] {
                let distance = base + slot.u;
                if distance <= 0.0
                    || slot.who == Who::Car(i)
                    || !self.heeds(i, slot.who, distance - slot.half - half)
                    || self.slot_is_bike(slot)
                    || !counts(path, slot)
                {
                    continue;
                }
                // Ở khúc cong, đầu xe dài văng ra phía ngoài: tính ở chỗ của vật kia, là chỗ mình sẽ đi ngang qua.
                let swing = self.swing(i, path, slot.u);
                if slot.lo - SIDE_ROOM < hi - swing.min(0.0)
                    && slot.hi + SIDE_ROOM > lo - swing.max(0.0)
                {
                    take(&mut best, slot, distance);
                    if matches!(slot.who, Who::Car(_)) {
                        break;
                    }
                }
            }
            // Xe tách ra hướng khác từ cùng làn còn chắn tới khi đuôi nó đi khỏi.
            if let PathKind::Link(_) = self.map.paths[path].kind {
                let junction = &self.map.junctions[self.junction_of(path)];
                for other in self.map.siblings(path) {
                    let Some(Meeting::Split { until }) = junction.meeting(path, other) else {
                        continue;
                    };
                    for slot in &self.slots[other] {
                        let distance = base + slot.u;
                        if distance > 0.0
                            && slot.u <= until
                            && slot.who != Who::Player
                            && !self.slot_is_bike(slot)
                        {
                            take(&mut best, slot, distance);
                            break;
                        }
                    }
                }
            }
            base += self.map.paths[path].length();
            if best.is_some_and(|b| b.gap < base) || base > reach {
                break;
            }
            let Some(next) = self.next_path(i, path) else {
                break;
            };
            path = next;
            (lo, hi) = (-half_width, half_width);
        }
        best
    }

    /// Đầu xe `i` văng khỏi tim làn bao nhiêu mét khi qua chỗ `u`: dương là sang trái, lúc cua phải. Trục sau bị kéo theo nên thân xe
    /// quay chậm hơn làn.
    pub(super) fn swing(&self, i: usize, path: PathId, u: f64) -> f64 {
        let path = &self.map.paths[path];
        if matches!(path.kind, PathKind::Link(_)) {
            return 0.0;
        }
        let half = self.half(i);
        let wheelbase = self.spec.vehicles[self.cars[i].kind].wheelbase;
        // Đầu đã ra đoạn thẳng thì thân vẫn còn chéo, nên lấy chỗ cong nhất dọc cả thân xe.
        let along = (0..=4).map(|k| path.curve.curvature(u - half * 0.5 * f64::from(k)));
        let most = along.fold(0.0, |a: f64, b| if b.abs() > a.abs() { b } else { a });
        most * half * (half + wheelbase) / 2.0
    }

    /// Như `swing`, cho khúc cong mà xe `i` tới trong vài giây nữa, lớn dần khi tới gần: xe máy đi ngang hông kịp tụt lại hay dạt ra trước khi
    /// mũi xe dài văng sang.
    pub(super) fn swing_soon(&self, i: usize) -> f64 {
        /// Nhìn trước chừng này giây `[ước]`: đủ để tụt lại một thân xe buýt mà chỉ phanh êm.
        const SOON: f64 = 3.0;
        const STEPS: i32 = 6;
        let car = &self.cars[i];
        let (length, half) = (self.map.paths[car.path].length(), self.half(i));
        let mut most: f64 = 0.0;
        for k in 0..=STEPS {
            let part = f64::from(k) / f64::from(STEPS);
            let u = car.u + half + part * SOON * car.v;
            if u > length {
                break;
            }
            // Tới nửa quãng thì coi như đã ở đó.
            let swing = self.swing(i, car.path, u) * (2.0 * (1.0 - part)).min(1.0);
            if swing.abs() > most.abs() {
                most = swing;
            }
        }
        most
    }

    pub(super) fn junction_of(&self, link: PathId) -> usize {
        let from = self.map.paths[link].previous[0];
        self.map.paths[from].stop.map_or(0, |s| s.0)
    }

    pub(super) fn reach(&self, v: f64) -> f64 {
        60.0 + 5.0 * v
    }

    /// Tốc độ ở nhịp sau, và điều gì đang giữ xe lại.
    fn next_speed(&self, i: usize) -> (f64, Why) {
        if self.is_bike(i) {
            return self.bike_speed(i);
        }
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        let (half, half_width) = (self.half(i), self.half_width(i));
        let (v, dt) = (car.v, car.dt);
        let want = self.cruise(i);
        let mut style = car.style;
        let mut best = v + follow::free(&car.eager(style), v, want) * dt;
        if dt > TICK && v > want {
            // `want` đã là mức ở cuối quãng này, nên phải về tới đó chứ không chỉ bắt đầu chậm.
            best = best.min(want.max(v - style.brake * dt));
        }
        let mut why = Why::Free;
        let mut limit = |speed: f64, reason: Why| {
            if speed < best {
                best = speed;
                why = reason;
            }
        };
        let reason = |who: Who| match who {
            Who::Car(k) => Why::Behind(self.cars[k].id),
            Who::Player => Why::Player,
            Who::Walker { .. } => Why::Walker,
        };
        if car.hit_until > self.time {
            limit(0.0, Why::Hit);
        }
        if let Some(speed) = self.acted_speed(i) {
            limit(speed, Why::Scripted);
        }
        if let Some(room) = self.someone_before(i) {
            limit(follow::stop_within(v, room, style.brake, dt), Why::Walker);
        }
        let x = car.change.map_or(0.0, |c| c.offset());
        let lateral = if car.change.is_some() {
            (-half_width, half_width)
        } else {
            (x - half_width, x + half_width)
        };
        let mut fronts = [None, None, None];
        fronts[0] = self.ahead(i, car.path, car.u, lateral, self.reach(v));
        // Xe trước đang sang làn khác: nhìn cả xe trước nó, kẻo tới lúc nó đi khỏi mới thấy.
        let leaves = |path: PathId, slot: &Slot| match slot.who {
            Who::Car(k) => self.cars[k].change.is_some_and(|c| c.from == path),
            Who::Player | Who::Walker { .. } => false,
        };
        if fronts[0].is_some_and(|f| leaves(car.path, &f.slot)) {
            let stays = |path: PathId, slot: &Slot| !leaves(path, slot);
            fronts[2] = self.ahead_where(i, car.path, car.u, lateral, self.reach(v), &stays);
        }
        if let Some(change) = &car.change {
            let from = &self.map.paths[change.from];
            let u = from.at_station(path.station(car.u));
            let turn = wrap(car.trail.heading - from.curve.heading(u));
            let wide = half_width * turn.cos().abs() + half * turn.sin().abs();
            let x = x - change.width;
            let front = self.slots[change.from]
                .iter()
                .filter(|s| s.u > u && s.who != Who::Car(i))
                .filter(|s| self.heeds(i, s.who, s.u - s.half - u - half))
                .filter(|s| s.lo - SIDE_ROOM < x + wide && s.hi + SIDE_ROOM > x - wide)
                .map(|s| Ahead {
                    gap: s.u - s.half - u - half,
                    slot: *s,
                })
                .min_by(|a, b| a.gap.total_cmp(&b.gap));
            fronts[1] = front.filter(|f| !self.passes(i, change, u, v, f, 0.25));
            // Chậm lại một chút là lách được thì chỉ chậm lại, không coi như có tường trước mặt.
            let slow = change.sharpest();
            if let Some(f) = fronts[1]
                && v > slow
                && self.passes(i, change, u, slow, &f, 0.25)
            {
                limit((v - style.brake * dt).max(slow), reason(f.slot.who));
                fronts[1] = None;
            }
        }
        for front in fronts.into_iter().flatten() {
            style.gap = car.style.gap;
            let standing = front.slot.who == Who::Player || self.is_broken_down(front.slot.who);
            if standing && self.should_stand_off(car, front.slot.who) {
                style.gap = STANDOFF.max(half * 2.4);
            }
            let a = follow::follow(
                &style,
                v,
                want.max(0.1),
                front.gap,
                front.slot.v,
                front.slot.slowing,
            );
            style.gap = car.style.gap;
            let safe = follow::safe(&style, front.gap, front.slot.v, dt);
            limit((v + a * dt).min(safe), reason(front.slot.who));
        }
        for (gap, speed, slowing, k, touches) in self.bikes_ahead(i) {
            let reason = Why::Behind(self.cars[k].id);
            if gap < 0.1 && !touches {
                // Xe máy đang được nhường còn ở ngang bên: chậm lại cho nó qua trước.
                limit((v - style.brake * dt).max(0.0), reason);
                continue;
            }
            let a = follow::follow(&style, v, want.max(0.1), gap, speed, slowing);
            let safe = follow::safe(&style, gap, speed, dt);
            limit((v + a * dt).min(safe), reason);
        }
        if let Some(helped) = self.helps[i] {
            limit(self.speed_to_help(i, helped, want), Why::Free);
        }
        if let Some((junction, line)) = path.stop
            && car.grant.is_none_or(|g| g.junction != junction)
        {
            let room = line - 0.45 * car.style.gap - car.u - half;
            let reason = match car.why {
                w @ (Why::Yield | Why::Room(_) | Why::Closed | Why::Walker) => w,
                _ => Why::Light,
            };
            limit(follow::stop_within(v, room, style.brake, dt), reason);
        }
        if path.is_dead_end() && car.change.is_none() {
            let end = path.beside.iter().flatten().map(|b| b.to);
            let end = end.fold(0.0, f64::max).max(half + 1.0);
            let room = end - self.change_distance(i) - 1.0 - car.u;
            limit(follow::stop_within(v, room, style.brake, dt), Why::Merge);
            if let Some(speed) = self.speed_to_merge(i, want) {
                limit(speed, Why::Merge);
            }
        }
        if let Some(room) = self.room_before_earlier(i) {
            limit(
                follow::stop_within(v, room, style.brake * 1.25, dt),
                Why::Yield,
            );
        }
        if let Some(room) = self.room_before_standing_player(i) {
            limit(follow::stop_within(v, room, style.brake, dt), Why::Player);
        }
        if let Some(room) = self.room_before_the_end(i) {
            limit(follow::stop_within(v, room, style.brake, dt), Why::Seen);
        }
        let v_next = best.max(v - style.hard_brake * dt).max(0.0);
        // Dưới mức này là đã đứng; đang đứng thì chỉ đi khi thật sự có chỗ.
        if (v_next < 0.1 && v_next <= v) || (v == 0.0 && v_next < 0.1 * dt) {
            (0.0, why)
        } else {
            (v_next, why)
        }
    }

    /// Người chơi, hay xe hỏng, đứng chắn làn mà có làn bên: dừng xa hơn, để còn chỗ đánh lái lách qua. Người chơi chỉ đang chờ đèn hay chờ xe
    /// trước thì đứng nối đuôi như thường.
    fn should_stand_off(&self, car: &Car, who: Who) -> bool {
        let path = &self.map.paths[car.path];
        let room = |b: &map::Beside| car.u > b.from && car.u < b.to - 25.0;
        if !path.beside.iter().flatten().any(room) {
            return false;
        }
        let Some(player) = self.slots[car.path].iter().find(|s| s.who == who) else {
            return false;
        };
        let front = player.u + player.half;
        let queued = self.slots[car.path]
            .iter()
            .any(|s| s.u > player.u && s.u - s.half - front < 12.0 && s.v < 3.0);
        let at_line = path.stop.is_some_and(|(_, line)| {
            let red = path.next.iter().any(|&l| self.lights[l].0 != Light::Green);
            red && line - front < 40.0
        });
        !queued && !at_line
    }

    fn advance(&mut self, i: usize, v: f64) {
        let map = self.map.clone();
        let half = self.half(i);
        let mut grant = self.cars[i].grant;
        let step = (self.cars[i].v + v) / 2.0 * TICK;
        let along = if self.is_bike(i) {
            self.ride_on(i, v, step)
        } else {
            step
        };
        let car = &mut self.cars[i];
        car.a = (v - car.v) / TICK;
        car.v = v;
        car.u += along;
        if let Some(change) = &mut car.change
            && change.go(step)
        {
            car.change = None;
            car.signal = 0;
            car.settled_at = self.time + 5.0;
        }
        while self.cars[i].u > map.paths[self.cars[i].path].length() {
            let path = self.cars[i].path;
            if grant.is_none()
                && map
                    .next(self.cars[i].kind, self.cars[i].exit, path)
                    .is_none()
            {
                // Lỡ chỗ rẽ: đi theo làn, chọn đích khác.
                self.choose_other_exit(i);
            }
            let car = &mut self.cars[i];
            let link = grant
                .map(|g| g.link)
                .filter(|&l| map.paths[l].previous[0] == path);
            let next = link.or_else(|| map.next(car.kind, car.exit, path));
            let Some(next) = next else { break };
            car.u -= map.paths[path].length();
            car.path = next;
            if matches!(map.paths[next].kind, PathKind::Link(_)) {
                self.crossed[next] += 1;
            }
        }
        let car = &mut self.cars[i];
        if let Some(g) = grant
            && g.position(&map, car) > map.paths[g.link].length() + half + 1.0
        {
            grant = None;
            (car.held_up, car.held_since) = (0.0, f64::INFINITY);
        }
        car.grant = grant;
        if step > 0.0 {
            let path = &map.paths[car.path];
            let x = car.change.map_or(0.0, |c| c.offset());
            let x = car.ride.map_or(x, |r| r.x);
            let level = path.curve.point(car.u);
            let was = car.trail.heading;
            car.trail
                .pull(level + right_of(path.curve.heading(car.u)) * x);
            // Làm mượt trên khoảng một mét, để ghi đông lúc vẽ không rung.
            let bend = wrap(car.trail.heading - was) / step.max(1e-3);
            car.bend += (bend - car.bend) * step.min(1.0);
        }
        let aside = car.ride.is_some_and(|r| r.leaving.is_some());
        if car.change.is_none() && car.wish.is_none() && !aside {
            car.signal = turn_signal(&map, car);
        }
        if v < 0.05 {
            car.still += TICK;
        } else if v > 0.4 {
            car.still = 0.0;
            car.blocked = 0.0;
        }
        if v > UNDER_WAY {
            car.kept = 0.0;
        }
        // Hàng dài nhích từng chút dưới mức trên vẫn là đang đi.
        car.crept = if car.blocked > 0.0 {
            car.crept + step
        } else {
            0.0
        };
        if car.crept > CREEP {
            car.blocked = 0.0;
        }
    }

    /// Gốc của việc đứng chờ: lần theo xe trước tới xe đầu hàng.
    pub fn root(&self, car: &Car) -> Why {
        let mut why = car.why;
        for _ in 0..self.cars.len() {
            let (Why::Behind(id) | Why::Room(id)) = why else {
                return why;
            };
            match self.car(id) {
                Some(front) if front.why != Why::Free => why = front.why,
                _ => return Why::Free,
            }
        }
        why
    }

    /// Thân xe người chơi ở những chỗ đáng lẽ đã đi qua trong nhịp này nếu không bị cái gì chặn đứng: vật lý của game nhanh gấp ba nhịp ở đây, nên ở 60 km/h
    /// chạm rồi bật ra gọn giữa hai nhịp, và không nhịp nào thấy hai thân xe sát nhau. Không khựng thì rỗng.
    fn before_the_jolt(&self) -> Vec<Body> {
        /// Dò cách nhau ngắn hơn nhiều so với bề dài thân xe nào.
        const LOOKS: usize = 4;
        let (Some(player), Some(was)) = (self.player, self.player_was) else {
            return Vec::new();
        };
        if (player.velocity - was).length() < JOLT {
            return Vec::new();
        }
        let ahead = |k: usize| Body {
            at: player.body.at + was * (TICK * k as f64 / LOOKS as f64),
            ..player.body
        };
        (1..=LOOKS).map(ahead).collect()
    }

    fn watch(&mut self) {
        let jolted = self.before_the_jolt();
        for i in 0..self.cars.len() {
            let car = &self.cars[i];
            if car.v < 0.05 {
                let why = self.root(car);
                if why == Why::Walker {
                    self.cars[i].kept += TICK;
                }
                let car = &self.cars[i];
                // Xe đầu hàng đang chạy thì cả hàng sắp đi, chưa phải bị chặn.
                let playing = car.act.is_some() && why == Why::Scripted;
                if !playing && !matches!(why, Why::Light | Why::Free | Why::Seen) {
                    let (id, before) = (car.id, car.blocked);
                    let seconds = before + TICK;
                    self.cars[i].blocked = seconds;
                    if before <= STUCK_AFTER && seconds > STUCK_AFTER {
                        self.events.push(Event::Stuck { id, why, seconds });
                    }
                }
            }
            let Some(player) = self.player else { continue };
            if let Some(side) = self.watch_blind_spot(i) {
                let id = self.cars[i].id;
                self.events.push(Event::BlindSpot { id, side });
            }
            let car = &self.cars[i];
            // Cảnh vẽ xe đi từ chỗ cũ tới chỗ mới trong nhịp này, nên lúc này thân va chạm còn ở chỗ cũ. Xe máy đi 0,5 m mỗi nhịp mà chỉ dài
            // 1,9 m: chỉ xét chỗ mới thì húc trúng đuôi nó cũng không biết.
            let touching = std::iter::once(self.body(car)).chain(car.was).any(|b| {
                let b = b.grown(TOUCH);
                b.overlaps(&player.body) || jolted.iter().any(|p| b.overlaps(p))
            });
            if touching && !car.touching {
                let own = crate::road::curve::direction(car.trail.heading) * car.v;
                let was = self.player_was.unwrap_or(player.velocity);
                let speed = (player.velocity - own).length().max((was - own).length());
                self.events.push(Event::Hit { id: car.id, speed });
                self.cars[i].hit_until = self.time + AFTER_HIT;
            }
            self.cars[i].touching = touching;
        }
    }

    pub(super) fn new_car(
        &mut self,
        kind: usize,
        driver: usize,
        path: PathId,
        u: f64,
        v: f64,
        exit: usize,
    ) -> Car {
        let (k, d) = (&self.spec.vehicles[kind], &self.spec.drivers[driver]);
        let curve = &self.map.paths[path].curve;
        let id = self.next_id;
        self.next_id += 1;
        Car {
            id,
            kind,
            driver,
            path,
            u,
            v,
            a: 0.0,
            exit,
            signal: 0,
            why: Why::Free,
            still: 0.0,
            blind: false,
            limit: f64::INFINITY,
            style: Style {
                accel: k.accel * d.accel,
                brake: k.brake,
                hard_brake: k.hard_brake,
                headway: k.headway * d.headway,
                gap: d.gap * k.bike.as_ref().map_or(1.0, |b| b.stand),
            },
            trail: Trail::new(curve.point(u), curve.heading(u), k.wheelbase),
            change: None,
            wish: None,
            settled_at: 0.0,
            grant: None,
            waited: 0.0,
            held_up: 0.0,
            held_since: f64::INFINITY,
            hit_until: f64::NEG_INFINITY,
            touching: false,
            was: None,
            blocked: 0.0,
            crept: 0.0,
            kept: 0.0,
            ride: None,
            bend: 0.0,
            detail: Detail::Near,
            hold: Hold::default(),
            dt: TICK,
            act: None,
        }
    }
}

/// Xi nhan cho chỗ rẽ, nhập, tách sắp tới.
fn turn_signal(map: &Map, car: &Car) -> i32 {
    let side = |turn: Turn| match turn {
        Turn::Left | Turn::UTurn => -1,
        Turn::Right => 1,
        _ => 0,
    };
    let path = &map.paths[car.path];
    if matches!(path.kind, PathKind::Link(_)) {
        return side(path.turn);
    }
    let left = path.length() - car.u;
    let Some(next) = map.next(car.kind, car.exit, car.path) else {
        return 0;
    };
    match (path.class, map.paths[next].class) {
        _ if left < 45.0 && path.stop.is_some() => side(map.paths[next].turn),
        (Class::Ramp, Class::Expressway) if left < 80.0 => -1,
        (Class::Expressway, Class::Ramp) if left < 150.0 => 1,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::road::curve::direction;

    fn read(path: &str) -> String {
        let root = env!("CARGO_MANIFEST_DIR");
        std::fs::read_to_string(format!("{root}/../../data/{path}")).unwrap()
    }

    /// Xe trước mất quyền vào nút thì xe sau cùng làn không được giữ quyền cấp sớm hơn; ngược lại ba hướng có thể chờ nhau thành vòng.
    #[test]
    fn a_car_does_not_keep_an_older_grant_than_the_one_ahead() {
        let net = Arc::new(Network::from_json(&read("roads/thu_chi_duong.json")).unwrap());
        let spec = Spec::from_toml(&read("traffic/vehicles.toml")).unwrap();
        let mut t = Traffic::new(net, spec, 1);
        t.set_target(120);
        t.populate(None);
        let mut tried = 0;
        for tick in 1..=6000 {
            t.step(f64::from(tick) * TICK, None);
            t.fill_slots();
            let map = t.map.clone();
            for &lane in map.junctions.iter().flat_map(|j| &j.lanes) {
                let line = map.paths[lane].stop.unwrap().1;
                let holders = t.slots[lane].iter().rev().filter_map(|s| match s.who {
                    Who::Car(i) if t.cars[i].path == lane && s.u + s.half < line => {
                        // Quyền của nút trước, chưa rút hết đuôi khỏi đó, không so với quyền ở nút này.
                        let here = |g: &Grant| map.paths[g.link].previous[0] == lane;
                        t.cars[i].grant.filter(here).map(|g| (i, g))
                    }
                    _ => None,
                });
                let holders: Vec<_> = holders.collect();
                let [(front, had), (behind, _), ..] = holders[..] else {
                    continue;
                };
                tried += 1;
                t.cars[front].grant = None;
                t.grant_junctions();
                let order = |i: usize| t.cars[i].grant.map_or(u64::MAX, |g| g.order);
                assert!(order(front) <= order(behind), "nhịp {tick}, làn {lane}");
                t.cars[front].grant.get_or_insert(had);
            }
        }
        assert!(tried > 20, "chỉ thử được {tried} lần");
    }

    /// Kéo xe buýt dọc một làn cong: góc trước phía ngoài không văng quá phần `swing` đã tính.
    #[test]
    fn a_long_vehicle_swings_out_no_more_than_expected() {
        let net = Arc::new(Network::from_json(&read("roads/thu_nut_giao.json")).unwrap());
        let spec = Spec::from_toml(&read("traffic/vehicles.toml")).unwrap();
        let mut t = Traffic::new(net, spec, 1);
        t.set_target(40);
        t.populate(None);
        // Seed này không xếp xe buýt nào, nên đổi một xe thành xe buýt; phép thử chỉ cần kích thước của nó.
        let bus = 0;
        t.cars[bus].kind = t.spec.find("citybus").unwrap();
        let (half, w) = (t.half(bus), t.half_width(bus));
        let wheelbase = t.spec.vehicles[t.cars[bus].kind].wheelbase;
        let (mut most, mut seen) = (0.0_f64, 0);
        for (p, path) in t.map.paths.iter().enumerate() {
            let curve = &path.curve;
            if matches!(path.kind, PathKind::Link(_)) || path.length() < 60.0 {
                continue;
            }
            let mut trail = Trail::new(curve.point(half), curve.heading(half), wheelbase);
            let mut u = half;
            while u < path.length() - half {
                trail.pull(curve.point(u));
                let nose = trail.at + direction(trail.heading) * half;
                let (station, _) = curve.project(nose, u, path.length());
                let swing = t.swing(bus, p, station);
                let corner = nose - right_of(trail.heading) * (w * swing.signum());
                let out = (corner - curve.point(station)).dot(right_of(curve.heading(station)));
                let beyond = -out * swing.signum() - w;
                assert!(
                    beyond < swing.abs() + 0.12,
                    "làn {p} u={u:.0}: văng {beyond:.2} m, tính {swing:.2}"
                );
                most = most.max(beyond);
                seen += 1;
                u += 0.5;
            }
        }
        assert!(
            seen > 1000 && most > 0.3,
            "{seen} chỗ, văng nhiều nhất {most:.2} m"
        );
    }
}
