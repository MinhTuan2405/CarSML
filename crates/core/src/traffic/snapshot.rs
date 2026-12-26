//! Ảnh chụp cả dòng xe và người đi bộ: nạp lại vào một `Traffic` mở cùng mạng, cùng loại xe thì chạy tiếp trùng khít từng bit. Dùng khi lưu chuyến
//! giữa một tình huống (mục 41 "tái hiện chính xác bằng seed và snapshot trạng thái").
//!
//! Mạng đường, bảng loại xe, vỉa hè không nằm ở đây. `print` là dấu của chúng: khác đi thì không nạp, vì chỗ của xe ghi bằng số thứ tự đường.

use super::flow::Wanted;
use super::player::Player;
use super::scenario::SceneState;
use super::sim::{Car, Slot, Traffic, Who};
use super::spawn::Random;
use super::walkers::PeopleSnapshot;
use crate::signals::Light;
use crate::vehicle::Vec3;
use serde::{Deserialize, Serialize};

/// Mọi thứ thay đổi khi giao thông chạy.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TrafficSnapshot {
    print: u64,
    cars: Vec<Car>,
    time: f64,
    tick: u64,
    player: Option<Player>,
    player_was: Option<Vec3>,
    random: Random,
    next_id: u32,
    target: usize,
    next_spawn: f64,
    bike_target: usize,
    next_bike: f64,
    bike_random: Random,
    next_grant: u64,
    #[serde(with = "endless_lights")]
    lights: Vec<(Light, f64)>,
    closed: Vec<bool>,
    crossed: Vec<u32>,
    entered: u32,
    left: u32,
    wanted: Option<Wanted>,
    shares: Vec<f64>,
    watched: Vec<bool>,
    next_drop: f64,
    dirty: bool,
    /// Chỗ người qua đường đang chắn, ghi ở đầu nhịp vừa rồi: họ đã bước tiếp sau đó nên không tính lại được.
    crossing: Vec<(usize, Slot)>,
    people: PeopleSnapshot,
    scene: SceneState,
}

impl TrafficSnapshot {
    /// Đồng hồ đèn lúc chụp, giây.
    pub fn time(&self) -> f64 {
        self.time
    }
}

impl Traffic {
    pub fn snapshot(&self) -> TrafficSnapshot {
        // Liệt kê đủ trường, không dùng `..`: thêm trường mới vào Traffic mà quên lưu thì không biên dịch được.
        let Self {
            net: _,
            map: _,
            spec: _,
            cars,
            slots,
            time,
            tick,
            player,
            player_was,
            random,
            next_id,
            target,
            next_spawn,
            bike_target,
            bikes: _,
            next_bike,
            bike_random,
            next_grant,
            lights,
            helps: _,
            closed,
            holders: _,
            events: _,
            people,
            crossed,
            entered,
            left,
            zones: _,
            sight: _,
            houses: _,
            flow,
            passages: _,
            dirty,
            scene,
        } = self;
        let walkers = |(p, slots): (usize, &Vec<Slot>)| {
            let some = slots
                .iter()
                .filter(|s| matches!(s.who, Who::Walker { .. }))
                .map(move |s| (p, *s));
            some.collect::<Vec<_>>()
        };
        TrafficSnapshot {
            print: self.print(),
            cars: cars.clone(),
            time: *time,
            tick: *tick,
            player: *player,
            player_was: *player_was,
            random: random.clone(),
            next_id: *next_id,
            target: *target,
            next_spawn: *next_spawn,
            bike_target: *bike_target,
            next_bike: *next_bike,
            bike_random: bike_random.clone(),
            next_grant: *next_grant,
            lights: lights.clone(),
            closed: closed.clone(),
            crossed: crossed.clone(),
            entered: *entered,
            left: *left,
            wanted: flow.wanted.clone(),
            shares: flow.shares.clone(),
            watched: flow.watched.clone(),
            next_drop: flow.next_drop,
            dirty: *dirty,
            crossing: slots.iter().enumerate().flat_map(walkers).collect(),
            people: people.snapshot(),
            scene: scene.state.clone(),
        }
    }

    /// Đặt lại đúng lúc chụp. Lỗi (khác mạng đường, khác loại xe, ảnh chụp không hợp lệ) thì không đổi gì.
    pub fn restore(&mut self, s: &TrafficSnapshot) -> Result<(), String> {
        if s.print != self.print() {
            return Err("ảnh chụp của mạng đường hay bảng xe khác".into());
        }
        let paths = self.map.paths.len();
        let placed = |c: &Car| {
            c.path < paths
                && c.kind < self.spec.vehicles.len()
                && c.driver < self.spec.drivers.len()
                && c.exit < self.map.gates.len()
                && c.ride.is_some() == self.spec.vehicles[c.kind].bike.is_some()
        };
        let sizes = s.lights.len() == paths
            && s.crossed.len() == paths
            && s.closed.len() == self.closed.len()
            && s.watched.len() == self.flow.watched.len()
            && s.shares.len() == self.flow.shares.len()
            && s.crossing.iter().all(|c| c.0 < paths);
        let ordered = s.cars.windows(2).all(|w| w[0].id < w[1].id);
        if !s.scene.fits(self.scene.book.as_deref()) {
            return Err("ảnh chụp của bảng tình huống khác".into());
        }
        if !sizes || !ordered || !s.cars.iter().all(placed) || !self.people.fits(&s.people) {
            return Err("ảnh chụp không hợp lệ".into());
        }
        self.people.restore(&s.people);
        self.cars.clone_from(&s.cars);
        self.bikes = s.cars.iter().filter(|c| c.ride.is_some()).count();
        (self.time, self.tick) = (s.time, s.tick);
        (self.player, self.player_was) = (s.player, s.player_was);
        (self.random, self.bike_random) = (s.random.clone(), s.bike_random.clone());
        (self.next_id, self.next_grant) = (s.next_id, s.next_grant);
        (self.target, self.bike_target) = (s.target, s.bike_target);
        (self.next_spawn, self.next_bike) = (s.next_spawn, s.next_bike);
        self.lights.clone_from(&s.lights);
        self.closed.clone_from(&s.closed);
        self.crossed.clone_from(&s.crossed);
        (self.entered, self.left) = (s.entered, s.left);
        self.flow.wanted.clone_from(&s.wanted);
        self.flow.shares.clone_from(&s.shares);
        self.flow.watched.clone_from(&s.watched);
        self.flow.next_drop = s.next_drop;
        self.events.clear();
        self.fill_slots();
        for slots in &mut self.slots {
            slots.retain(|s| !matches!(s.who, Who::Walker { .. }));
        }
        for (path, slot) in &s.crossing {
            let slots = &mut self.slots[*path];
            slots.insert(slots.partition_point(|s| s.u < slot.u), *slot);
        }
        self.scene.state = s.scene.clone();
        self.dirty = s.dirty;
        Ok(())
    }

    /// Dấu của mạng đường và bảng loại xe (FNV-1a trên chiều dài từng đường và tên, cỡ từng loại xe).
    fn print(&self) -> u64 {
        let mut hash = 0xcbf2_9ce4_8422_2325_u64;
        let mut add = |bytes: &[u8]| {
            for b in bytes {
                hash = (hash ^ u64::from(*b)).wrapping_mul(0x0100_0000_01b3);
            }
        };
        for path in &self.map.paths {
            add(&path.length().to_bits().to_le_bytes());
        }
        for v in &self.spec.vehicles {
            add(v.model.as_bytes());
            add(&v.length.to_bits().to_le_bytes());
        }
        add(&(self.spec.drivers.len() as u64).to_le_bytes());
        hash
    }
}

/// JSON không có vô cực: ghi bằng chữ.
pub(in crate::traffic) mod endless {
    use serde::{Deserialize, Deserializer, Serialize, Serializer};

    #[derive(Serialize, Deserialize)]
    #[serde(untagged)]
    pub enum Number {
        Plain(f64),
        Endless(bool),
    }

    pub fn wrap(n: f64) -> Number {
        if n.is_infinite() {
            Number::Endless(n > 0.0)
        } else {
            Number::Plain(n)
        }
    }

    pub fn unwrap(n: &Number) -> f64 {
        match n {
            Number::Plain(n) => *n,
            Number::Endless(true) => f64::INFINITY,
            Number::Endless(false) => f64::NEG_INFINITY,
        }
    }

    #[allow(clippy::trivially_copy_pass_by_ref)]
    pub fn serialize<S: Serializer>(n: &f64, s: S) -> Result<S::Ok, S::Error> {
        wrap(*n).serialize(s)
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(d: D) -> Result<f64, D::Error> {
        Number::deserialize(d).map(|n| unwrap(&n))
    }
}

mod endless_lights {
    use super::endless::{Number, unwrap, wrap};
    use crate::signals::Light;
    use serde::{Deserialize, Deserializer, Serialize, Serializer};

    pub fn serialize<S: Serializer>(all: &[(Light, f64)], s: S) -> Result<S::Ok, S::Error> {
        let all: Vec<(Light, Number)> = all.iter().map(|&(l, t)| (l, wrap(t))).collect();
        all.serialize(s)
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(d: D) -> Result<Vec<(Light, f64)>, D::Error> {
        let all = Vec::<(Light, Number)>::deserialize(d)?;
        Ok(all.iter().map(|(l, t)| (*l, unwrap(t))).collect())
    }
}
