//! Cấp quyền vào nút giao. Mỗi nhịp, xe đầu hàng của từng làn xin vào; người chờ lâu nhất được xét trước, rồi tới id nhỏ hơn.

use super::bike::TURNING;
use super::follow::travel_time;
use super::map::{Junction, Map, Meeting, PathId};
use super::sim::{Car, Slot, TICK, Traffic, Who, Why};
use crate::road::curve::{direction, right_of, wrap};
use crate::signals::Light;

/// Xe còn cách vạch quá mức này (m) thì chưa ai phải tính tới nó.
const FAR: f64 = 130.0;
/// Phanh êm hơn mức này (m/s²) mà kịp dừng trước vạch thì đèn vàng là phải dừng.
const SOFT: f64 = 2.0;
/// Giây hở tối thiểu giữa lúc xe trước ra khỏi chỗ chạm nhau và lúc xe sau tới đó.
const AFTER: f64 = 0.6;
/// Người chơi phải phanh gấp hơn mức này (m/s²) mới dừng kịp trước đèn đỏ thì coi như sẽ vượt.
const CANNOT_STOP: f64 = 5.0;

/// Quyền đi qua một nút theo một đường rẽ. Quyền cấp sau (`order` lớn hơn) nhường quyền cấp trước.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Grant {
    pub junction: usize,
    pub link: PathId,
    pub order: u64,
    pub since: f64,
    /// Đã chờ bao lâu mới được quyền; bị thu quyền lúc chưa đi thì tính tiếp từ đó.
    waited: f64,
}

impl Grant {
    /// Tâm xe ở đâu so với đầu đường rẽ; âm là còn trên làn vào, vô cực là đã ra khỏi vùng nút.
    pub fn position(&self, map: &Map, car: &Car) -> f64 {
        let link = &map.paths[self.link];
        if car.path == link.previous[0] {
            car.u - map.paths[car.path].length()
        } else if car.path == self.link {
            car.u
        } else if car.path == link.next[0] {
            link.length() + car.u
        } else {
            f64::INFINITY
        }
    }
}

/// Người chơi lệch ngang quá mức này (m) thì đang ở làn khác, không phải đi cạnh.
const BESIDE: f64 = 5.0;

/// Xe đang tới nút mà chưa có quyền.
struct Comer {
    car: usize,
    link: PathId,
    /// Từ mũi xe tới vạch.
    distance: f64,
    /// Vị trí tâm xe so với đầu đường rẽ.
    position: f64,
    /// Không còn ai chưa có quyền đứng trước nó.
    first: bool,
}

/// Người chơi quanh nút: các đường rẽ có thể đi, vị trí so với đầu đường rẽ, tốc độ.
struct Visitor {
    links: Vec<(PathId, f64)>,
    v: f64,
    inside: bool,
}

impl Traffic {
    pub(super) fn grant_junctions(&mut self) {
        let map = self.map.clone();
        let mut granted: Vec<Vec<(Grant, usize)>> = vec![Vec::new(); map.junctions.len()];
        for i in 0..self.cars.len() {
            if let Some(grant) = self.cars[i].grant
                && !self.keeps_grant(&map, i)
            {
                // Có quyền mà không đi vì phía trước không thông thì xếp hàng lại từ đầu.
                if self.lights[grant.link].0 == Light::Green {
                    self.cars[i].waited = 0.0;
                    self.cars[i].grant = None;
                } else {
                    self.take_back(i);
                }
            }
        }
        self.keep_grants_in_line(&map);
        if self.bikes > 0 {
            self.untangle();
        }
        for (i, car) in self.cars.iter().enumerate() {
            if let Some(grant) = car.grant {
                granted[grant.junction].push((grant, i));
            }
        }
        for (j, junction) in map.junctions.iter().enumerate() {
            let comers = self.comers(&map, junction);
            if !comers.is_empty() {
                self.consider(&map, j, comers, &mut granted[j]);
            }
        }
        let names = |list: &Vec<(Grant, usize)>| list.iter().map(|g| g.1).collect();
        self.holders = granted.iter().map(names).collect();
    }

    /// Thu quyền của xe chưa qua vạch, giữ nguyên thời gian nó đã chờ.
    fn take_back(&mut self, i: usize) {
        if let Some(grant) = self.cars[i].grant.take() {
            self.cars[i].waited = grant.waited;
        }
    }

    /// Trong nút, xe máy vượt lên trước mặt một xe được cấp quyền sớm hơn nó, rồi dừng nhường xe hướng khác có lượt ở giữa; xe ấy lại
    /// nhường xe đang kẹt sau xe máy: ba bên đứng mãi. Khi tất cả đã đứng yên thì đổi lượt hai xe cùng hướng cho nhau.
    fn untangle(&mut self) {
        let still = |t: &Self, i: usize| t.cars[i].v < 0.05;
        // `self.holders` là của nhịp trước, xe trong đó có thể đã rời đường.
        let mut by_junction: Vec<Vec<usize>> = vec![Vec::new(); self.map.junctions.len()];
        for (i, car) in self.cars.iter().enumerate() {
            if let Some(grant) = car.grant {
                by_junction[grant.junction].push(i);
            }
        }
        for holders in by_junction {
            for &i in &holders {
                // Xe đứng đầu hàng mà xe này đang xếp sau, qua bao nhiêu xe cũng được.
                let mut k = i;
                for _ in 0..holders.len() {
                    let Why::Behind(id) = self.cars[k].why else {
                        break;
                    };
                    let Some(&next) = holders.iter().find(|&&k| self.cars[k].id == id) else {
                        break;
                    };
                    k = next;
                }
                if k == i {
                    continue;
                }
                let (Some(a), Some(b)) = (self.cars[i].grant, self.cars[k].grant) else {
                    continue;
                };
                let between = |&c: &usize| {
                    let order = self.cars[c].grant.map_or(0, |g| g.order);
                    (a.order..=b.order).contains(&order)
                };
                if a.order > b.order
                    || self.cars[k].why != Why::Yield
                    || !holders
                        .iter()
                        .filter(|c| between(c))
                        .all(|&c| still(self, c))
                {
                    continue;
                }
                // Xe được đưa lên trước không được có ai đang đứng sẵn trên phần đường nó sẽ quét qua. Nếu có thì chính xe ấy đi trước.
                let in_way = |x: usize| {
                    let mut others = holders.iter().filter(|c| between(c)).copied();
                    others.find(|&c| c != x && self.stands_in_way(x, c))
                };
                let (first, order) = match in_way(k) {
                    None => (k, b.order),
                    Some(c) if c != i && in_way(c).is_none() => {
                        (c, self.cars[c].grant.map_or(b.order, |g| g.order))
                    }
                    Some(_) => continue,
                };
                for (car, order) in [(i, order), (first, a.order)] {
                    if let Some(grant) = &mut self.cars[car].grant {
                        grant.order = order;
                    }
                }
            }
        }
    }

    /// Xe `c` đang ở trên phần đường mà xe `x` sẽ quét qua trong nút.
    fn stands_in_way(&self, x: usize, c: usize) -> bool {
        let (Some(a), Some(b)) = (self.cars[x].grant, self.cars[c].grant) else {
            return false;
        };
        let junction = &self.map.junctions[a.junction];
        let (one, other) = ((a.link, self.is_bike(x)), (b.link, self.is_bike(c)));
        let Some(Meeting::Cross { theirs, .. }) = junction.meeting_of(one, other) else {
            return false;
        };
        let position = b.position(&self.map, &self.cars[c]);
        // Xe đang nhường thì dừng trước chỗ cắt 0,6 m (`room_before_earlier`): như thế là chưa nằm trên đường của ai.
        (theirs.0 - 0.3..=theirs.1).contains(&position)
    }

    /// Xe trước chưa có quyền, vì vừa mất hoặc vừa chen vào, thì các xe sau nó cùng làn trả quyền lại. Nếu không, xe trước được cấp quyền
    /// sau xe đi sau, và xe ở hướng khác chờ xe sau trong khi xe trước lại chờ xe đó: ba bên đứng mãi. Hai xe không vướng đường nhau
    /// (xe máy đi cạnh ô tô) thì không phải theo thứ tự này.
    fn keep_grants_in_line(&mut self, map: &Map) {
        for &lane in map.junctions.iter().flat_map(|j| &j.lanes) {
            let line = map.paths[lane].stop.unwrap().1;
            let mut waiting: Vec<usize> = Vec::new();
            for (i, distance) in self.queue(lane, line, f64::INFINITY) {
                if distance < 0.0 {
                    continue;
                }
                let must_wait = |j: &usize| {
                    // Vì xe máy thì chỉ trả quyền khi còn dừng êm được; không kịp thì cứ đi, xe máy thấy quyền đó và chờ.
                    let both_cars = !self.is_bike(i) && !self.is_bike(*j);
                    (both_cars || self.can_still_stop(i, distance)) && self.waits_for(i, *j)
                };
                if self.cars[i].grant.is_some()
                    && (waiting.iter().any(must_wait)
                        || (self.can_still_stop(i, distance) && self.is_hooked(map, i)))
                {
                    self.take_back(i);
                }
                if self.cars[i].grant.is_none() {
                    waiting.push(i);
                }
            }
        }
    }

    /// Các xe trên làn vào nút, xe có mũi gần vạch nhất trước: (xe, từ mũi xe tới vạch).
    fn queue(&self, lane: PathId, line: f64, far: f64) -> Vec<(usize, f64)> {
        let mut out = Vec::new();
        for slot in self.slots[lane].iter().rev() {
            if line - slot.u - slot.half > far + 6.0 {
                break;
            }
            if let Who::Car(i) = slot.who
                && self.cars[i].path == lane
            {
                out.push((i, line - slot.u - slot.half));
            }
        }
        if self.bikes > 0 {
            out.sort_by(|a, b| a.1.total_cmp(&b.1));
        }
        out
    }

    /// Xe `i` phải để xe `j`, đang ở cùng làn vào và chưa có quyền, được cấp quyền trước.
    fn waits_for(&self, i: usize, j: usize) -> bool {
        if !self.is_bike(i) && !self.is_bike(j) {
            // `queue` đã xếp xe trước lên trước.
            return true;
        }
        self.conflict(i, j) && self.goes_first(j, i)
    }

    fn can_still_stop(&self, i: usize, distance: f64) -> bool {
        let car = &self.cars[i];
        car.v * car.v / (2.0 * car.style.brake) + 0.5 < distance
    }

    /// Xe `i` sắp rẽ phải mà còn xe máy đi tới hay đi ngang ở bên phải.
    fn is_hooked(&self, map: &Map, i: usize) -> bool {
        if self.bikes == 0 {
            return false;
        }
        let Some(a) = self.approach(i) else {
            return false;
        };
        if self.is_bike(i) && self.turns_across_player(i, a.link) {
            return true;
        }
        let lane = map.paths[a.link].previous[0];
        let around = map.paths[lane].next.iter().chain([&lane]);
        around.flat_map(|&p| &self.slots[p]).any(|s| match s.who {
            Who::Car(j) => self.hooked_by(i, j),
            Who::Player | Who::Walker { .. } => false,
        })
    }

    /// Người chơi đang chạy cùng chiều bên cạnh xe máy `i`, hay ở trước mà sắp bị nó đuổi kịp: rẽ về phía người chơi là cắt ngang đầu xe họ, nên đợi
    /// họ qua đã.
    fn turns_across_player(&self, i: usize, link: PathId) -> bool {
        let Some(player) = self.player else {
            return false;
        };
        let bearing = self.map.paths[link].bearing;
        let me = self.body(&self.cars[i]);
        let same_way = wrap(player.body.heading - me.heading).abs() < 0.5;
        let v = player.velocity.length();
        if bearing.abs() < TURNING || v < 0.5 || !same_way {
            return false;
        }
        let to = player.body.at - me.at;
        let (along, aside) = (to.dot(direction(me.heading)), to.dot(right_of(me.heading)));
        let long = me.half_length + player.body.half_length;
        aside * bearing > 0.0
            && aside.abs() < BESIDE
            && along > -long - 0.5 - 0.8 * v
            && along < long + 1.0 + 1.5 * self.cars[i].v
    }

    /// Còn giữ được quyền không: đã qua vạch thì có; chưa qua mà đèn vàng thì chỉ khi không dừng êm kịp và sẽ qua vạch trước lúc đỏ.
    fn keeps_grant(&self, map: &Map, i: usize) -> bool {
        let car = &self.cars[i];
        let grant = car.grant.unwrap();
        let from = map.paths[grant.link].previous[0];
        if car.path != from {
            return true;
        }
        let distance = map.paths[from].stop.unwrap().1 - car.u - self.half(i);
        if distance < 0.0 || car.blind {
            return true;
        }
        let idle = car.still.min(self.time - grant.since);
        // Xe ngay trước đang chạy ra thì sắp tới lượt mình, chưa phải là để phí quyền.
        let leaving = matches!(car.why, Why::Behind(id) if self.car(id).is_some_and(|c| c.v > 0.5));
        if self.closed[grant.junction] || (idle > 2.0 && !leaving) {
            return false;
        }
        let (light, until) = self.lights[grant.link];
        match light {
            Light::Green => true,
            Light::Red => false,
            Light::Yellow => {
                let stops = car.v * car.v / (2.0 * SOFT) < distance;
                // Chỗ rẽ và xe trước đều làm xe chậm lại trên quãng còn lại.
                let line = distance + car.u + self.half(i);
                let w = self.half_width(i);
                let x = car.ride.map_or(0.0, |r| r.x);
                let front = self.ahead(i, from, car.u, (x - w, x + w), 30.0);
                let slowest = map.paths[from]
                    .speed_at(line)
                    .min(front.map_or(f64::MAX, |f| f.slot.v));
                let v = (car.v + slowest.min(car.v)) / 2.0;
                // Dư ba phần mười, để xe trước có chậm lại giữa chừng thì vẫn qua kịp.
                !stops && v * (until - self.time - 0.2) > 1.3 * distance
            }
        }
    }

    fn comers(&self, map: &Map, junction: &Junction) -> Vec<Comer> {
        let mut out = Vec::new();
        for &lane in &junction.lanes {
            let (length, line) = (map.paths[lane].length(), map.paths[lane].stop.unwrap().1);
            let queue = self.queue(lane, line, FAR);
            let player = self.slots[lane].iter().find(|s| s.who == Who::Player);
            for (n, &(i, distance)) in queue.iter().enumerate() {
                let car = &self.cars[i];
                if distance > FAR || car.grant.is_some() {
                    continue;
                }
                let Some(link) = map.next(car.kind, car.exit, lane) else {
                    continue;
                };
                // Người chơi đứng trước vạch, chắn đường mình, thì chưa tới lượt.
                let behind_player = player.is_some_and(|p| {
                    let (lo, hi) = if self.is_bike(i) {
                        self.band(i)
                    } else {
                        (-1.4, 1.4)
                    };
                    p.u > car.u && line - p.u - p.half >= -2.0 && p.lo <= hi && p.hi >= lo
                });
                let ungranted = |&(j, _): &(usize, f64)| self.cars[j].grant.is_none();
                let behind_other = || {
                    // Xe máy ngang mũi nhau, và xe máy được ô tô rẽ phải nhường, thì có thể đứng sau trong danh sách.
                    let others = if self.bikes > 0 {
                        &queue[..]
                    } else {
                        &queue[..n]
                    };
                    let mut others = others.iter().filter(|q| q.0 != i && ungranted(q));
                    others.any(|&(j, away)| {
                        let both_cars = !self.is_bike(i) && !self.is_bike(j);
                        if both_cars {
                            away < distance
                        } else {
                            self.waits_for(i, j)
                        }
                    })
                };
                let first = car.change.is_none()
                    && !behind_player
                    && !behind_other()
                    && !self.is_hooked(map, i);
                out.push(Comer {
                    car: i,
                    link,
                    distance,
                    position: car.u - length,
                    first,
                });
            }
        }
        out
    }

    fn consider(
        &mut self,
        map: &Map,
        j: usize,
        comers: Vec<Comer>,
        granted: &mut Vec<(Grant, usize)>,
    ) {
        let junction = &map.junctions[j];
        if self.bikes > 0 {
            // Còn phải nhường xe máy bên cạnh thì chưa tới lượt xét, nhưng đèn đỏ vẫn là lý do đang đứng.
            for c in comers.iter().filter(|c| !c.first) {
                if self.lights[c.link].0 != Light::Green {
                    self.cars[c.car].why = Why::Light;
                }
            }
        }
        let patience = |t: &Self, c: &Comer| t.spec.drivers[t.cars[c.car].driver].patience;
        let mut order: Vec<usize> = Vec::new();
        for (n, c) in comers.iter().enumerate() {
            let v = self.cars[c.car].v;
            // Xin sớm vừa đủ để không phải phanh khi đường trống.
            let horizon = v * v / (2.0 * 1.6) + 1.5 * v + 6.0;
            if c.first && c.distance < horizon {
                order.push(n);
                let green = self.lights[c.link].0 == Light::Green;
                if v < 1.0 && c.distance < 12.0 && green {
                    self.cars[c.car].waited += TICK;
                    self.cars[c.car].held_up += TICK;
                }
            } else if self.bikes > 0
                && v < 1.0
                && c.distance < 12.0
                && self.lights[c.link].0 == Light::Green
            {
                // Xe máy len lên trước nên chưa tới lượt, nhưng vẫn là đã chờ.
                self.cars[c.car].waited += TICK;
                self.cars[c.car].held_up += TICK;
            }
        }
        let urgent: Vec<bool> = comers
            .iter()
            .map(|c| self.cars[c.car].waited > patience(self, c))
            .collect();
        order.sort_by(|&a, &b| {
            let (x, y) = (&self.cars[comers[a].car], &self.cars[comers[b].car]);
            urgent[b]
                .cmp(&urgent[a])
                .then(y.waited.total_cmp(&x.waited))
                .then(x.id.cmp(&y.id))
        });
        let visitor = self.visitor(map, junction);
        let mut held: Vec<PathId> = Vec::new();
        for n in order {
            let c = &comers[n];
            let car = &self.cars[c.car];
            let blind = car.blind;
            let taken = self.is_taken(map, junction, c, granted);
            let me = (c.link, self.is_bike(c.car));
            let crosses = |&h: &PathId| {
                matches!(
                    junction.meeting_of(me, (h, false)),
                    Some(Meeting::Cross { .. })
                )
            };
            let must_yield = taken
                || held.iter().any(crosses)
                || visitor
                    .as_ref()
                    .is_some_and(|v| self.yields_to_player(junction, c, v))
                || (!urgent[n] && self.yields_to_comers(junction, c, &comers));
            let why = if self.closed[j] {
                Some(Why::Closed)
            } else if !blind && self.lights[c.link].0 != Light::Green {
                Some(Why::Light)
            } else if let Some(who) = self.no_room(map, c, granted) {
                Some(who)
            } else if self.waits_for_walker(map, c) {
                Some(Why::Walker)
            } else if must_yield {
                // Chờ lâu nhất mà đường còn bận: giữ chỗ, không ai được cấp quyền mới cắt ngang nữa.
                if urgent[n] && taken {
                    held.push(c.link);
                }
                Some(Why::Yield)
            } else {
                None
            };
            let car = &mut self.cars[c.car];
            if let Some(why) = why {
                car.why = why;
                continue;
            }
            let grant = Grant {
                junction: j,
                link: c.link,
                order: self.next_grant,
                since: self.time,
                waited: car.waited,
            };
            self.next_grant += 1;
            car.grant = Some(grant);
            car.wish = None;
            car.waited = 0.0;
            granted.push((grant, c.car));
        }
    }

    /// Có người đang qua vạch ngay trước mặt, trên chính nhánh mình đang đứng.
    fn waits_for_walker(&self, map: &Map, c: &Comer) -> bool {
        let from = map.paths[c.link].previous[0];
        let car = &self.cars[c.car];
        self.slots[from].iter().any(|s| {
            let gap = s.u - s.half - car.u - self.half(c.car);
            matches!(s.who, Who::Walker { .. }) && self.heeds(c.car, s.who, gap)
        })
    }

    /// Chỗ `slot` ở làn ra có chắn xe này không: người còn lâu mới tới làn đó thì không.
    fn in_the_way(&self, map: &Map, c: &Comer, slot: &Slot) -> bool {
        let gap = slot.u - slot.half + map.paths[c.link].length() - c.position - self.half(c.car);
        self.heeds(c.car, slot.who, gap)
    }

    /// Bên kia nút còn đủ chỗ cho cả thân xe không, tính cả các xe đã được cấp quyền mà chưa tới đó. Có vạch đi bộ ở đó thì đuôi xe phải qua khỏi
    /// vạch.
    fn no_room(&self, map: &Map, c: &Comer, granted: &[(Grant, usize)]) -> Option<Why> {
        let to = map.paths[c.link].next[0];
        if self.is_bike(c.car) {
            return self.no_room_for_bike(map, c, to, granted);
        }
        // Xe máy nép bên lề không chiếm chỗ của ô tô.
        let w = self.half_width(c.car) + super::sim::SIDE_ROOM;
        let last = self.slots[to]
            .iter()
            .filter(|s| !self.slot_is_bike(s) || (s.lo < w && s.hi > -w))
            .filter(|s| self.in_the_way(map, c, s))
            .min_by(|a, b| (a.u - a.half).total_cmp(&(b.u - b.half)))?;
        let free = last.u - last.half + last.v.max(0.0).powi(2) / 6.0 - map.paths[to].zebra;
        if free > 80.0 {
            return None;
        }
        let coming: f64 = granted
            .iter()
            .filter(|(g, i)| map.paths[g.link].next[0] == to && self.cars[*i].path != to)
            .map(|(_, i)| {
                let room = 2.0 * self.half(*i) + 2.5;
                // Xe máy đi hai ba chiếc một hàng ngang.
                if self.is_bike(*i) { room / 3.0 } else { room }
            })
            .sum();
        let car = &self.cars[c.car];
        (free - coming < 2.0 * self.half(c.car) + car.style.gap + 0.5).then_some(match last.who {
            Who::Car(k) => Why::Room(self.cars[k].id),
            Who::Player => Why::Player,
            Who::Walker { .. } => Why::Walker,
        })
    }

    /// Như `no_room` cho xe máy: chỉ cần một trong các hàng dọc của làn ra còn đủ chỗ cho nó và các xe sắp tới.
    fn no_room_for_bike(
        &self,
        map: &Map,
        c: &Comer,
        to: PathId,
        granted: &[(Grant, usize)],
    ) -> Option<Why> {
        const FILE: f64 = 1.0;
        let length = 2.0 * self.half(c.car) + 0.8;
        let (lo, hi) = map.paths[to].room(3.0);
        let files = ((hi - lo) / FILE).floor().max(1.0) as usize;
        let mut last = None;
        let mut places = 0.0;
        for n in 0..files {
            let right = hi - FILE * n as f64;
            let first = self.slots[to]
                .iter()
                .filter(|s| s.lo < right - 0.1 && s.hi > right - FILE + 0.1)
                .filter(|s| self.in_the_way(map, c, s))
                .min_by(|a, b| (a.u - a.half).total_cmp(&(b.u - b.half)));
            let zebra = map.paths[to].zebra;
            let free = first.map_or(80.0, |s| {
                s.u - s.half + s.v.max(0.0).powi(2) / 6.0 - zebra
            });
            places += (free / length).clamp(0.0, 12.0).floor();
            last = last.or(first);
        }
        let coming: f64 = granted
            .iter()
            .filter(|(g, i)| map.paths[g.link].next[0] == to && self.cars[*i].path != to)
            .map(|(_, i)| if self.is_bike(*i) { 1.0 } else { 6.0 })
            .sum();
        let last = last?;
        (places < coming + 1.0).then_some(match last.who {
            Who::Car(k) => Why::Room(self.cars[k].id),
            Who::Player => Why::Player,
            Who::Walker { .. } => Why::Walker,
        })
    }

    /// (giây tới lúc vào, giây tới lúc ra) khỏi khoảng `zone` khi đi ngay.
    fn times(&self, i: usize, link: PathId, position: f64, zone: (f64, f64)) -> (f64, f64) {
        let car = &self.cars[i];
        let top = self.map.paths[link].speed_at(0.0).max(car.v).max(3.0);
        let time = |to: f64| travel_time(to - position, car.v, car.style.accel, top);
        (time(zone.0), time(zone.1))
    }

    fn yields_to_comers(&self, junction: &Junction, c: &Comer, comers: &[Comer]) -> bool {
        let margin = self.spec.drivers[self.cars[c.car].driver].margin;
        comers.iter().any(|o| {
            if !junction.yields(c.link, o.link)
                || self.lights[o.link].0 != Light::Green
                // Đứng yên mà chưa tới lượt thì xe trước nó mới là xe phải nhường.
                || (!o.first && self.cars[o.car].v < 0.3)
                || matches!(self.cars[o.car].why, Why::Room(_) | Why::Player | Why::Hit)
            {
                return false;
            }
            let bikes = (self.is_bike(c.car), self.is_bike(o.car));
            let Some(Meeting::Cross { mine, theirs }) =
                junction.meeting_of((c.link, bikes.0), (o.link, bikes.1))
            else {
                return false;
            };
            let clear = self.times(c.car, c.link, c.position, mine).1;
            let arrives = self.times(o.car, o.link, o.position, theirs).0;
            arrives < clear + margin
        })
    }

    /// Có xe được cấp quyền trước mà còn chưa ra khỏi chỗ chạm nhau lúc mình tới.
    fn is_taken(
        &self,
        map: &Map,
        junction: &Junction,
        c: &Comer,
        granted: &[(Grant, usize)],
    ) -> bool {
        granted.iter().any(|&(g, i)| {
            let bikes = (self.is_bike(c.car), self.is_bike(i));
            let Some(Meeting::Cross { mine, theirs }) =
                junction.meeting_of((c.link, bikes.0), (g.link, bikes.1))
            else {
                return false;
            };
            let position = g.position(map, &self.cars[i]);
            if position > theirs.1 {
                return false;
            }
            let enter = self.times(c.car, c.link, c.position, mine).0;
            let clear = self.times(i, g.link, position, theirs).1;
            enter < clear + AFTER
        })
    }

    /// Còn đi được bao nhiêu mét trước khi chạm đường của một xe có quyền sớm hơn mà chưa đi khỏi.
    pub(super) fn room_before_earlier(&self, i: usize) -> Option<f64> {
        let car = &self.cars[i];
        let grant = car.grant?;
        let junction = &self.map.junctions[grant.junction];
        let position = grant.position(&self.map, car);
        self.holders[grant.junction]
            .iter()
            .filter_map(|&k| {
                let other = &self.cars[k];
                let g = other.grant?;
                if g.order >= grant.order {
                    return None;
                }
                let bikes = (self.is_bike(i), self.is_bike(k));
                let Some(Meeting::Cross { mine, theirs }) =
                    junction.meeting_of((grant.link, bikes.0), (g.link, bikes.1))
                else {
                    return None;
                };
                let waits = g.position(&self.map, other) <= theirs.1 && position <= mine.1;
                waits.then_some(mine.0 - 0.6 - position)
            })
            .min_by(f64::total_cmp)
    }

    fn visitor(&self, map: &Map, junction: &Junction) -> Option<Visitor> {
        let player = self.player?;
        let away = crate::road::curve::flat_distance(player.body.at, junction.at);
        if away > junction.radius + FAR || (player.body.at.y - junction.at.y).abs() > 3.0 {
            return None;
        }
        let find = |path: PathId| {
            let slot = self.slots[path].iter().find(|s| s.who == Who::Player)?;
            let u = slot.u.clamp(0.0, map.paths[path].length());
            let turn = wrap(player.body.heading - map.paths[path].curve.heading(u)).abs();
            (turn < 1.2).then_some((slot, turn))
        };
        // Đang ở trong nút: đường rẽ nằm sát và cùng hướng nhất.
        let inside = junction
            .links
            .iter()
            .filter_map(|&l| {
                let (slot, turn) = find(l)?;
                let x = (slot.lo + slot.hi) / 2.0;
                Some((x.abs() + 4.0 * turn, l, slot.u, slot.v))
            })
            .min_by(|a, b| a.0.total_cmp(&b.0));
        if let Some((_, link, u, v)) = inside {
            return Some(Visitor {
                links: vec![(link, u)],
                v,
                inside: true,
            });
        }
        // Đang tới nút: mọi hướng mà làn đó đi được và đèn cho đi, hoặc không còn dừng kịp.
        junction.lanes.iter().find_map(|&lane| {
            let (slot, _) = find(lane)?;
            if slot.lo > 1.0 || slot.hi < -1.0 {
                return None;
            }
            let distance = map.paths[lane].stop?.1 - slot.u - slot.half;
            let runs = slot.v * slot.v / (2.0 * CANNOT_STOP) > distance.max(0.0);
            let position = slot.u - map.paths[lane].length();
            let open = |&&l: &&PathId| self.lights[l].0 == Light::Green || runs;
            Some(Visitor {
                links: map.paths[lane]
                    .next
                    .iter()
                    .filter(open)
                    .map(|&l| (l, position))
                    .collect(),
                v: slot.v,
                inside: false,
            })
        })
    }

    fn yields_to_player(&self, junction: &Junction, c: &Comer, visitor: &Visitor) -> bool {
        // Đứng ngay trên đường mình sẽ đi.
        let bike = self.is_bike(c.car);
        let (lo, hi) = if bike { self.band(c.car) } else { (-1.3, 1.3) };
        let blocked = self.slots[c.link]
            .iter()
            .any(|s| s.who == Who::Player && s.lo < hi && s.hi > lo);
        if blocked {
            return true;
        }
        let margin = self.spec.drivers[self.cars[c.car].driver].margin;
        visitor.links.iter().any(|&(link, position)| {
            let Some(Meeting::Cross { mine, theirs }) =
                junction.meeting_of((c.link, bike), (link, false))
            else {
                return false;
            };
            if position > theirs.1 || (visitor.v < 0.5 && (visitor.inside || position < -8.0)) {
                return false;
            }
            if !visitor.inside && !junction.yields(c.link, link) && visitor.v < 0.5 {
                return false;
            }
            let clear = self.times(c.car, c.link, c.position, mine).1;
            let arrives = travel_time(theirs.0 - position, visitor.v.max(0.0), 2.0, 14.0);
            arrives < clear + margin
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::road::Network;
    use crate::traffic::map::PathKind;
    use crate::traffic::spec::Spec;
    use std::sync::Arc;

    fn read(path: &str) -> String {
        let root = env!("CARGO_MANIFEST_DIR");
        std::fs::read_to_string(format!("{root}/../../data/{path}")).unwrap()
    }

    /// Lỗi V04-02: trong nút, ô tô đứng sau xe máy có lượt muộn hơn, xe máy nhường xe hướng khác có lượt ở giữa, xe ấy lại nhường ô tô.
    /// Đứng yên cả thì xe máy phải được lượt của ô tô, còn một xe đang chạy thì chưa ai đổi lượt.
    #[test]
    fn three_vehicles_waiting_in_a_circle_change_turns() {
        let net = Arc::new(Network::from_json(&read("roads/thu_chi_duong.json")).unwrap());
        let spec = Spec::from_toml(&read("traffic/vehicles.toml")).unwrap();
        let mut t = Traffic::new(net, spec, 1);
        let map = t.map.clone();
        // Hai đường rẽ cắt nhau đủ xa đầu đường, để cả ba xe đứng trong nút mà chưa ai nằm trên đường của ai.
        let found = map.junctions.iter().enumerate().find_map(|(j, junction)| {
            let pairs = junction
                .links
                .iter()
                .flat_map(|&a| junction.links.iter().map(move |&b| (a, b)));
            let mut far = pairs.filter(|&(a, b)| {
                matches!(junction.meeting_of((a, false), (b, false)),
                    Some(Meeting::Cross { mine, theirs }) if mine.0 > 10.0 && theirs.0 > 4.0)
            });
            far.next().map(|(a, b)| (j, a, b))
        });
        let (junction, link, across) = found.unwrap();
        let lane = map.junctions[junction].lanes[0];
        let PathKind::Lane(lane) = map.paths[lane].kind else {
            unreachable!()
        };
        for model in ["sedan", "sedan", "xe_so"] {
            t.place(model, lane, 40.0, 0.0).unwrap();
        }
        let (car, other, bike) = (0, 1, 2);
        let bike_id = t.cars[bike].id;
        let places = [
            (car, link, 3.0, 1, Why::Behind(bike_id)),
            (other, across, 1.0, 2, Why::Yield),
            (bike, link, 7.0, 3, Why::Yield),
        ];
        for moving in [true, false] {
            for (i, path, u, order, why) in places {
                let c = &mut t.cars[i];
                (c.path, c.u, c.v, c.why) = (path, u, 0.0, why);
                c.grant = Some(Grant {
                    junction,
                    link: path,
                    order,
                    since: 0.0,
                    waited: 0.0,
                });
            }
            if moving {
                t.cars[other].v = 1.0;
            }
            t.fill_slots();
            t.grant_junctions();
            let orders = [car, other, bike].map(|i| t.cars[i].grant.unwrap().order);
            assert_eq!(orders, if moving { [1, 2, 3] } else { [3, 2, 1] });
        }
    }
}
