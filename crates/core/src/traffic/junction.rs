//! Cấp quyền vào nút giao. Mỗi nhịp, xe đầu hàng của từng làn xin vào; người chờ lâu nhất được xét trước, rồi tới id nhỏ hơn.

use super::bike::TURNING;
use super::body::Body;
use super::follow::travel_time;
use super::map::{EASE, Junction, Map, Meeting, PathId, PathKind, own_room};
use super::sim::{Car, Slot, TICK, Traffic, Who, Why};
use crate::road::curve::{direction, right_of, wrap};
use crate::signals::Light;
use serde::{Deserialize, Serialize};

/// Xe còn cách vạch quá mức này (m) thì chưa ai phải tính tới nó.
const FAR: f64 = 130.0;
/// Riêng người chơi thì tính từ lúc còn cách nút chừng này giây `[ước]`: xe xin quyền từ xa rồi chậm lại để rẽ trái mất 8-10 giây mới qua hết nút.
const LOOK_OUT: f64 = 14.0;
/// Phanh êm hơn mức này (m/s²) mà kịp dừng trước vạch thì đèn vàng là phải dừng.
const SOFT: f64 = 2.0;
/// Giây hở tối thiểu giữa lúc xe trước ra khỏi chỗ chạm nhau và lúc xe sau tới đó.
const AFTER: f64 = 0.6;
/// Người chơi phải phanh gấp hơn mức này (m/s²) mới dừng kịp trước đèn đỏ thì coi như sẽ vượt.
const CANNOT_STOP: f64 = 5.0;
/// Có quyền, đã qua vạch mà đứng quá chừng này giây vì một xe chưa có quyền hay vì chỗ hẹp thì trả quyền.
const HOPELESS: f64 = 3.0;
/// Thân xe máy thò khỏi dải làn của nó quá chừng này, m, thì bảng chỗ chạm nhau (`Meeting`), vốn tính theo dải ấy, không còn đúng.
const ASTRAY: f64 = 0.15;
/// Khe hở khi tính lại chỗ chạm nhau với xe ấy, m.
const ASTRAY_ROOM: f64 = 0.4;
/// Đứng ở vạch lúc đèn xanh quá chừng này giây mà chưa vào được nút thì được chừa chỗ ở làn ra `[ước]`: hai phần ba pha xanh ngắn nhất (18 giây), để
/// chỗ ấy có sẵn ngay ở lượt xanh sau.
const SHUT_OUT: f64 = 12.0;

/// Nửa bề ngang mà ô tô cần ở làn ra, m `[ước]`: thân xe con cộng khe hở hai bên.
const CAR_SIDE: f64 = 1.2;

/// Quyền đi qua một nút theo một đường rẽ. Quyền cấp sau (`order` lớn hơn) nhường quyền cấp trước.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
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
#[derive(Clone, Copy)]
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
                    self.cars[i].hold.wake();
                } else {
                    self.take_back(i);
                }
            }
        }
        self.keep_grants_in_line(&map);
        self.let_the_player_through(&map);
        self.go_another_way_round_the_player(&map);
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
    pub(super) fn take_back(&mut self, i: usize) {
        if let Some(grant) = self.cars[i].grant.take() {
            self.cars[i].waited = grant.waited;
            // Xe ở vùng xa đang giữ tốc độ cũ: mất quyền thì phải nghĩ lại ngay, kẻo lăn qua vạch.
            self.cars[i].hold.wake();
        }
    }

    /// Trong nút, xe máy vượt lên trước mặt một xe được cấp quyền sớm hơn nó, rồi dừng nhường xe hướng khác có lượt ở giữa; xe ấy lại
    /// nhường xe đang kẹt sau xe máy: ba bên đứng mãi. Khi tất cả đã đứng yên thì đưa xe máy lên trước các xe ấy.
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
                let first = match in_way(k) {
                    None => k,
                    Some(c) if c != i && in_way(c).is_none() => c,
                    Some(_) => continue,
                };
                // Chỉ đưa một xe lên trước, các xe còn lại giữ thứ tự với nhau. Đổi chỗ hai xe thì xe bị đẩy xuống có thể đang nằm trên đường của một xe có
                // lượt ở giữa, mà xe ấy không còn phải chờ nó nữa.
                let mut moved: Vec<usize> =
                    holders.iter().copied().filter(|c| between(c)).collect();
                moved.sort_by_key(|&c| self.cars[c].grant.map(|g| g.order));
                let orders: Vec<u64> = moved
                    .iter()
                    .filter_map(|&c| Some(self.cars[c].grant?.order))
                    .collect();
                moved.sort_by_key(|&c| c != first);
                for (car, order) in moved.into_iter().zip(orders) {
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
        if !(theirs.0 - 0.3..=theirs.1).contains(&position) {
            return false;
        }
        // Vùng cắt tính cho mọi chỗ lệch ngang của xe máy. Hai dòng rẽ trái ngược chiều đứng trong vùng ấy mà thân không vướng nhau thì vẫn đi được.
        let standing = self.body(&self.cars[c]).grown(ASTRAY_ROOM);
        let mut ahead = self.bodies_ahead(x, f64::INFINITY).into_iter();
        ahead.any(|(_, body)| body.overlaps(&standing))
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
                // Làn này cũng là làn ra của nút trước: xe chưa rút hết đuôi khỏi nút ấy còn giữ quyền của nó, không phải quyền ở đây.
                let granted_here = self.cars[i]
                    .grant
                    .is_some_and(|g| map.paths[g.link].previous[0] == lane);
                if granted_here
                    && (waiting.iter().any(must_wait)
                        || (self.can_still_stop(i, distance) && self.is_hooked(map, i)))
                {
                    self.take_back(i);
                    waiting.push(i);
                } else if !granted_here {
                    waiting.push(i);
                }
            }
        }
    }

    /// Xe được cấp quyền từ xa, rồi người chơi đang có quyền ưu tiên tăng tốc: còn dừng êm được thì trả quyền, nhường lại.
    fn let_the_player_through(&mut self, map: &Map) {
        if self.player.is_none() {
            return;
        }
        for junction in &map.junctions {
            let Some(visitor) = self.visitor(map, junction) else {
                continue;
            };
            for &lane in &junction.lanes {
                let line = map.paths[lane].stop.unwrap().1;
                for (car, distance) in self.queue(lane, line, FAR) {
                    let Some(grant) = self.cars[car].grant else {
                        continue;
                    };
                    let mut theirs = visitor.links.iter();
                    if distance < 0.0
                        || visitor.v < 0.5
                        || !theirs.any(|&(l, _)| junction.yields(grant.link, l))
                        || !self.can_still_stop(car, distance)
                    {
                        continue;
                    }
                    let c = Comer {
                        car,
                        link: grant.link,
                        position: self.cars[car].u - map.paths[lane].length(),
                        distance,
                        first: true,
                    };
                    if self.yields_to_player(junction, &c, &visitor) {
                        self.take_back(car);
                    }
                }
            }
        }
    }

    /// Xe máy chờ người chơi đứng yên bên cạnh để rẽ qua trước mũi họ mà chờ mãi: chưa vào hẳn nút thì bỏ rẽ, đi hướng khác.
    fn go_another_way_round_the_player(&mut self, map: &Map) {
        /// Chờ quá chừng này giây `[ước]`.
        const LONG: f64 = 15.0;
        if self.player.is_none() || self.bikes == 0 {
            return;
        }
        for i in 0..self.cars.len() {
            let car = &self.cars[i];
            let Some(grant) = car.grant else { continue };
            let here = car.path == map.paths[grant.link].previous[0];
            if !self.is_bike(i) || !here || car.why != Why::Player || car.still < LONG {
                continue;
            }
            let (kind, exit) = (car.kind, car.exit);
            for _ in 0..8 {
                self.choose_other_exit(i);
                if map.next(kind, self.cars[i].exit, self.cars[i].path) != Some(grant.link) {
                    self.take_back(i);
                    break;
                }
                self.cars[i].exit = exit;
            }
        }
    }

    /// Xe máy `i` đang chờ ở vạch, sắp đi thẳng, mà ô tô rẽ phải cùng làn đã được quyền tới sát, không còn dừng kịp trước nó: để ô tô qua đã.
    fn is_about_to_be_cut(&self, i: usize, granted: &[(Grant, usize)]) -> bool {
        let Some(b) = self.approach(i).filter(|_| self.is_bike(i)) else {
            return false;
        };
        let bearing = |link: PathId| self.map.paths[link].bearing;
        granted.iter().any(|&(g, k)| {
            // Ô tô đang đứng thì không có gì phải chờ: nó còn đang chờ chính xe máy này.
            if self.is_bike(k)
                || self.cars[k].v < 0.5
                || self.map.paths[g.link].previous[0] != self.map.paths[b.link].previous[0]
                || bearing(g.link) < TURNING
                || bearing(b.link) > bearing(g.link)
            {
                return false;
            }
            let to_the_right = |t: &Self| t.cars[i].ride.is_some_and(|r| r.x > 0.0);
            let position = g.position(&self.map, &self.cars[k]);
            // Từ mũi ô tô tới đuôi xe máy; đuôi ô tô còn chưa qua khỏi mũi xe máy.
            let gap = b.position - self.half(i) - position - self.half(k);
            let beside = position - self.half(k) < b.position + self.half(i);
            to_the_right(self) && beside && !self.can_still_stop(k, gap)
        })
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

    pub(super) fn can_still_stop(&self, i: usize, distance: f64) -> bool {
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
    pub(super) fn turns_across_player(&self, i: usize, link: PathId) -> bool {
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
        if car.blind {
            return true;
        }
        if distance < 0.0 {
            return !self.is_hopeless(i);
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

    /// Xe đã qua vạch nhưng còn trên làn vào, chưa nằm trên đường của ai, mà không đi được: phía trước là một xe chưa có quyền, hoặc phải nép
    /// vào mới lọt mà không còn chỗ. Giữ quyền thì các hướng khác chờ nó, trong khi thứ nó chờ lại chờ các hướng ấy: cả nút đứng mãi.
    fn is_hopeless(&self, i: usize) -> bool {
        let car = &self.cars[i];
        let Some(grant) = car.grant else { return false };
        if car.still.min(self.time - grant.since) < HOPELESS {
            return false;
        }
        let waits_in_vain = match car.why {
            Why::Merge => true,
            Why::Behind(id) => self
                .car(id)
                .is_some_and(|c| c.grant.is_none() && c.v < 0.05),
            _ => false,
        };
        let junction = &self.map.junctions[grant.junction];
        let position = grant.position(&self.map, car);
        let segment = |link: PathId| match self.map.paths[self.map.paths[link].previous[0]].kind {
            PathKind::Lane(lane) => Some(lane.segment),
            PathKind::Link(_) => None,
        };
        // Xe từ làn bên cùng đoạn thì thấy nhau trên làn rồi, không cần quyền để tránh nhau.
        let mut others = junction.links.iter();
        waits_in_vain
            && others.all(|&other| {
                segment(other) == segment(grant.link)
                    || [false, true].into_iter().all(|bike| {
                        match junction.meeting_of((grant.link, self.is_bike(i)), (other, bike)) {
                            Some(Meeting::Cross { mine, .. }) => position < mine.0 - 0.3,
                            _ => true,
                        }
                    })
            })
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
                    self.wait_at_green(c.car);
                }
            } else if self.bikes > 0
                && v < 1.0
                && c.distance < 12.0
                && self.lights[c.link].0 == Light::Green
            {
                // Xe máy len lên trước nên chưa tới lượt, nhưng vẫn là đã chờ.
                self.wait_at_green(c.car);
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
                || self.is_about_to_be_cut(c.car, granted)
                || held.iter().any(crosses)
                || visitor
                    .as_ref()
                    .is_some_and(|v| self.yields_to_player(junction, c, v))
                || (!urgent[n] && self.yields_to_comers(junction, c, &comers));
            let why = if self.closed[j] {
                Some(Why::Closed)
            } else if !blind && self.lights[c.link].0 != Light::Green {
                Some(Why::Light)
            } else if let Some(who) = self.no_room(map, c, granted, self.owed(map, c, &comers)) {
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
            car.hold.wake();
            car.wish = None;
            car.waited = 0.0;
            granted.push((grant, c.car));
        }
    }

    fn wait_at_green(&mut self, i: usize) {
        let now = self.time;
        let car = &mut self.cars[i];
        car.waited += TICK;
        car.held_up += TICK;
        car.held_since = car.held_since.min(now);
    }

    /// Xe ở hướng khác cùng muốn sang làn ấy đã lỡ cả một pha xanh vì bên kia hết chỗ: phải chừa cho nó chừng này mét. Không thì ở phố tắc, xe buýt
    /// đứng mãi, vì xe nhỏ của hướng kia lấp hết chỗ trống trước khi tới lượt đèn của nó.
    fn owed(&self, map: &Map, c: &Comer, comers: &[Comer]) -> f64 {
        let to = map.paths[c.link].next[0];
        let since = self.cars[c.car].held_since;
        let shut_out = comers.iter().filter(|o| {
            let car = &self.cars[o.car];
            // Xe cùng làn thì không: xe máy đứng trước mũi nó mà cũng chừa chỗ cho nó thì cả hai đứng mãi.
            map.paths[o.link].previous[0] != map.paths[c.link].previous[0]
                && o.distance < 12.0
                && car.v < 0.3
                && car.held_up > SHUT_OUT
                && car.held_since < since
                && map.paths[o.link].next[0] == to
        });
        let room = |o: &Comer| 2.0 * self.half(o.car) + self.cars[o.car].style.gap + 1.0;
        shut_out.map(room).fold(0.0, f64::max)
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
    fn no_room(&self, map: &Map, c: &Comer, granted: &[(Grant, usize)], owed: f64) -> Option<Why> {
        let to = map.paths[c.link].next[0];
        if self.is_bike(c.car) {
            return self.no_room_for_bike(map, c, to, granted, owed);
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
        let free = free - owed;
        let coming = self.coming(map, to, granted);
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
        owed: f64,
    ) -> Option<Why> {
        /// Bề ngang một hàng dọc xe máy, m `[ước]`: thân 0,75 m cộng khe hở.
        const FILE: f64 = 1.25;
        let length = |i: usize| 2.0 * self.half(i) + 0.8;
        let zebra = map.paths[to].zebra;
        let free = |s: &Slot| s.u - s.half + s.v.max(0.0).powi(2) / 6.0 - zebra;
        // Chỉ tính hàng dọc của chính nó: sang bên kia nút xe máy nối đuôi hàng ấy chứ không dạt sang hàng trống bên cạnh, nên cộng cả hàng trống thì
        // chúng vào rồi đứng chắn giữa nút.
        let (lo, hi) = map.paths[to].room(3.0);
        let side = |i: usize| self.cars[i].ride.map_or(0.0, |r| r.x);
        let x = side(c.car).clamp(lo.min(hi), hi);
        let last = self.slots[to]
            .iter()
            .filter(|s| s.lo < x + FILE / 2.0 && s.hi > x - FILE / 2.0)
            .filter(|s| self.in_the_way(map, c, s))
            .min_by(|a, b| (a.u - a.half).total_cmp(&(b.u - b.half)));
        let coming: f64 = granted
            .iter()
            .filter(|(g, i)| map.paths[g.link].next[0] == to && self.cars[*i].path != to)
            .filter(|(_, i)| !self.is_bike(*i) || (side(*i) - x).abs() < FILE / 2.0)
            .map(|(_, i)| length(*i))
            .sum();
        let mut full = last.filter(|s| free(s) - owed - coming < length(c.car));
        if owed > 0.0 && full.is_none() {
            // Hàng của nó còn trống không có nghĩa là chỗ của ô tô còn: phần chừa ra phải trống cả bề ngang.
            let tail = self.slots[to]
                .iter()
                .filter(|s| s.lo < CAR_SIDE && s.hi > -CAR_SIDE)
                .filter(|s| self.in_the_way(map, c, s))
                .min_by(|a, b| (a.u - a.half).total_cmp(&(b.u - b.half)));
            full = tail.filter(|s| free(s) - owed - self.coming(map, to, granted) < length(c.car));
        }
        full.map(|s| match s.who {
            Who::Car(k) => Why::Room(self.cars[k].id),
            Who::Player => Why::Player,
            Who::Walker { .. } => Why::Walker,
        })
    }

    /// Các xe đã được cấp quyền mà chưa tới làn `to` sẽ chiếm của nó bao nhiêu mét.
    fn coming(&self, map: &Map, to: PathId, granted: &[(Grant, usize)]) -> f64 {
        granted
            .iter()
            .filter(|(g, i)| map.paths[g.link].next[0] == to && self.cars[*i].path != to)
            .map(|(_, i)| {
                let room = 2.0 * self.half(*i) + 2.5;
                // Xe máy đi hai ba chiếc một hàng ngang.
                if self.is_bike(*i) { room / 3.0 } else { room }
            })
            .sum()
    }

    /// (giây tới lúc vào, giây tới lúc ra) khỏi khoảng `zone` khi đi ngay. Còn trên làn vào mà chạy nhanh hơn mức của đường rẽ thì tính cả quãng chậm lại:
    /// tính theo tốc độ đang chạy thì xe rẽ trái tưởng mình qua kịp trước mũi xe đi ngược chiều.
    fn times(&self, i: usize, link: PathId, position: f64, zone: (f64, f64)) -> (f64, f64) {
        let car = &self.cars[i];
        let turn = self.map.paths[link].speed_at(0.0).max(3.0);
        let slows = position < 0.0 && car.v > turn;
        let time = |to: f64| {
            let distance = to - position;
            if !slows {
                return travel_time(distance, car.v, car.style.accel, turn.max(car.v));
            }
            // Chạy đều, rồi chậm dần tới đầu đường rẽ, rồi đi đều qua nút.
            let braking = ((car.v * car.v - turn * turn) / (2.0 * EASE)).min(-position);
            let cruise = (-position - braking).min(distance.max(0.0));
            let slowing = braking.min((distance - cruise).max(0.0));
            let rest = (distance - cruise - slowing).max(0.0);
            cruise / car.v + 2.0 * slowing / (car.v + turn) + rest / turn
        };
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
                if position > mine.1 {
                    return None;
                }
                let there = g.position(&self.map, other);
                if there > theirs.1 {
                    return self.room_before_tail(i, k, there - theirs.1);
                }
                let enter = if self.is_astray(i) || self.is_astray(k) {
                    self.first_touch(i, k, mine.0)
                } else {
                    mine.0
                };
                Some(enter - 0.6 - position)
            })
            .min_by(f64::total_cmp)
    }

    /// Xe `k` vừa qua hết vùng cắt được `past` mét rồi dừng. Vùng cắt tính bằng đường đi mẫu ở từng nửa mét, còn thân thật có thể nằm chéo hơn: đuôi nó
    /// còn vướng đường của xe `i` thì vẫn phải dừng trước đuôi ấy.
    fn room_before_tail(&self, i: usize, k: usize, past: f64) -> Option<f64> {
        /// Quá chừng này mét, hay còn đang chạy trên chừng này m/s, thì không cần xét `[ước]`.
        const PAST: f64 = 2.0;
        const SLOW: f64 = 1.0;
        /// Chừa ít nhất chừng này mét `[ước]`.
        const ROOM: f64 = 0.15;
        if past > PAST || self.cars[k].v > SLOW {
            return None;
        }
        let standing = self.body(&self.cars[k]).grown(ROOM);
        let ours = self.bodies_ahead(i, f64::INFINITY);
        // Đã chạm vào khoảng chừa rồi thì dừng cũng không ích gì.
        let (here, first) = ours.first()?;
        if first.overlaps(&standing) {
            return None;
        }
        let touch = ours.iter().find(|(_, body)| body.overlaps(&standing))?;
        Some(touch.0 - 0.6 - here)
    }

    /// Xe máy ở trong nút mà thân còn thò ra ngoài dải làn của nó, vì chưa nép vào được.
    fn is_astray(&self, i: usize) -> bool {
        let car = &self.cars[i];
        let path = &self.map.paths[car.path];
        let (Some(ride), PathKind::Link(_)) = (&car.ride, path.kind) else {
            return false;
        };
        let (lo, hi) = own_room(path, car.u, [0.0; 2]);
        let w = self.half_width(i);
        ride.x - w < lo - ASTRAY || ride.x + w > hi + ASTRAY
    }

    /// Vị trí đầu tiên trên đường rẽ của xe `i`, không quá `before`, mà thân nó có thể chạm xe `k`: tính theo chỗ hai xe đang đứng thật.
    fn first_touch(&self, i: usize, k: usize, before: f64) -> f64 {
        let theirs = self.bodies_ahead(k, f64::INFINITY);
        let ours = self.bodies_ahead(i, before);
        let touch = ours.iter().find(|(_, body)| {
            let body = body.grown(ASTRAY_ROOM);
            theirs.iter().any(|(_, other)| body.overlaps(other))
        });
        touch.map_or(before, |t| t.0)
    }

    /// Trong nút, xe `k` đứng yên đã lâu chỉ vì chờ xe `i`, và xe `i` đi tiếp thì không chạm nó: cứ đi. Hai xe cùng chờ nhau mà xe nào cũng đi được
    /// thì xe máy đi trước, rồi tới xe được quyền sớm hơn. Xét bằng thân xe thật, vì các dải ngang dùng để giữ khoảng cách luôn rộng hơn thân.
    pub(super) fn goes_round(&self, i: usize, k: usize) -> bool {
        /// Nhìn tới trước chừng này mét, và hở ít nhất chừng này mét `[ước]`.
        const LOOK: f64 = 3.0;
        const CLEAR: f64 = 0.02;
        let clear = |i: usize, k: usize| {
            let (car, other) = (&self.cars[i], &self.cars[k]);
            let (Some(mine), Some(theirs)) = (car.grant, other.grant) else {
                return false;
            };
            let standing = self.body(other).grown(CLEAR);
            mine.junction == theirs.junction
                && other.why == Why::Behind(car.id)
                && other.still > super::bike::STOOD
                && !self
                    .bodies_ahead(i, mine.position(&self.map, car) + LOOK)
                    .iter()
                    .any(|(_, body)| body.overlaps(&standing))
        };
        let rank = |i: usize| (!self.is_bike(i), self.cars[i].grant.map(|g| g.order));
        clear(i, k) && (rank(i) < rank(k) || !clear(k, i))
    }

    /// Thân xe `i` ở từng nửa mét từ chỗ đang đứng tới hết đường rẽ, không quá `to`: (vị trí tâm xe, thân). Xe máy thì coi như giữ nguyên chỗ
    /// lệch ngang tới khi mép đường buộc nó vào.
    pub(super) fn bodies_ahead(&self, i: usize, to: f64) -> Vec<(f64, Body)> {
        self.bodies_beyond(i, to, 0.0)
    }

    /// Như trên, dò thêm `past` mét vào làn ra: xe dài đã hết đường rẽ mà mũi còn chếch.
    pub(super) fn bodies_beyond(&self, i: usize, to: f64, past: f64) -> Vec<(f64, Body)> {
        const STEP: f64 = 0.5;
        let car = &self.cars[i];
        let Some(grant) = car.grant else {
            return Vec::new();
        };
        let link = &self.map.paths[grant.link];
        let from = &self.map.paths[link.previous[0]];
        let start = grant.position(&self.map, car);
        if !start.is_finite() {
            return Vec::new();
        }
        let w = self.half_width(i);
        let mut trail = car.trail;
        let mut out = vec![(start, self.body(car))];
        let mut at = start + STEP;
        while at <= to.min(link.length() + past) {
            let (path, u) = if at < 0.0 {
                (from, from.length() + at)
            } else if at <= link.length() {
                (link, at)
            } else {
                (&self.map.paths[link.next[0]], at - link.length())
            };
            let x = car.ride.map_or(0.0, |ride| {
                let (lo, hi) = path.hard_room(u);
                ride.x.max(lo + w).min(hi - w)
            });
            trail.pull(path.curve.at(u, x));
            let body = Body {
                at: trail.at,
                heading: trail.heading,
                ..out[0].1
            };
            out.push((at, body));
            at += STEP;
        }
        out
    }

    fn visitor(&self, map: &Map, junction: &Junction) -> Option<Visitor> {
        let player = self.player?;
        let away = crate::road::curve::flat_distance(player.body.at, junction.at);
        // Xe rẽ trái cần tới mươi giây để tới nơi và qua hết nút: người chơi chạy nhanh thì phải tính từ xa hơn `FAR`.
        let far = FAR.max(LOOK_OUT * player.velocity.length());
        if away > junction.radius + far || (player.body.at.y - junction.at.y).abs() > 3.0 {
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
            let v = visitor.v.max(0.0);
            let arrives = travel_time(theirs.0 - position, v, 2.0, v.max(14.0));
            arrives < clear + margin
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::road::Network;
    use crate::traffic::map::Trail;
    use crate::traffic::spawn::Random;
    use crate::traffic::spec::Spec;
    use crate::traffic::{Event, Player};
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
            // Xe máy lên đầu. Ô tô vẫn trước xe hướng khác: dải sâu 97000 (`thu_chi_duong 90 130 0 97018`) đẩy nó xuống sau, trong khi nó đang nằm trên
            // đường của xe kia.
            assert_eq!(orders, if moving { [1, 2, 3] } else { [2, 3, 1] });
        }
    }

    /// Một xe đặt sẵn trên đường rẽ `link`, tâm cách đầu đường rẽ `position` mét (âm là còn trên làn vào).
    struct Placed {
        model: &'static str,
        link: PathId,
        position: f64,
        /// Lệch ngang, chỉ cho xe máy.
        x: f64,
        v: f64,
        /// Lượt vào nút; không có là chưa được cấp quyền.
        order: Option<u64>,
    }

    fn traffic_on(road: &str) -> Traffic {
        let net = Arc::new(Network::from_json(&read(road)).unwrap());
        let spec = Spec::from_toml(&read("traffic/vehicles.toml")).unwrap();
        Traffic::new(net, spec, 1)
    }

    /// Đường rẽ từ làn `from` (mã đoạn, làn) sang đoạn `to`.
    fn link_between(t: &Traffic, from: (&str, i32), to: &str) -> PathId {
        let is = |p: &crate::traffic::map::Path| match p.kind {
            PathKind::Link(l) => {
                let l = &t.net.links[l];
                let id = |s: usize| t.net.segments[s].id.as_str();
                (id(l.from.segment), l.from.lane) == from && id(l.to.segment) == to
            }
            PathKind::Lane(_) => false,
        };
        t.map
            .paths
            .iter()
            .position(is)
            .expect("không có đường rẽ này")
    }

    fn arrange(t: &mut Traffic, cars: &[Placed]) {
        let map = t.map.clone();
        for c in cars {
            let from = map.paths[c.link].previous[0];
            let PathKind::Lane(lane) = map.paths[from].kind else {
                unreachable!()
            };
            t.place(c.model, lane, 40.0, c.v).unwrap();
            let i = t.cars.len() - 1;
            let kind = t.cars[i].kind;
            let exit = (0..map.gates.len())
                .find(|&e| map.next(kind, e, from) == Some(c.link))
                .expect("đường rẽ này không dẫn tới đâu");
            let (path, u) = if c.position < 0.0 {
                (from, map.paths[from].length() + c.position)
            } else {
                (c.link, c.position)
            };
            let curve = &map.paths[path].curve;
            let wheelbase = t.spec.vehicles[kind].wheelbase;
            let trail = Trail::new(curve.at(u, c.x), curve.heading(u), wheelbase);
            let car = &mut t.cars[i];
            (car.path, car.u, car.exit, car.trail) = (path, u, exit, trail);
            if let Some(ride) = &mut car.ride {
                (ride.x, ride.target, ride.wish) = (c.x, c.x, c.x);
            }
            car.grant = c.order.map(|order| Grant {
                junction: map
                    .junctions
                    .iter()
                    .position(|j| j.links.contains(&c.link))
                    .unwrap(),
                link: c.link,
                order,
                since: 0.0,
                waited: 0.0,
            });
        }
        t.next_grant = 100;
        t.fill_slots();
    }

    fn put(model: &'static str, link: PathId, position: f64, x: f64, order: Option<u64>) -> Placed {
        Placed {
            model,
            link,
            position,
            x,
            v: 0.0,
            order,
        }
    }

    /// Chạy `seconds` giây; trả tên các xe còn quanh nút, và báo ngay khi có hai xe chồng nhau.
    fn run_until_clear(t: &mut Traffic, seconds: f64) -> Vec<String> {
        for tick in 1..=(seconds / TICK) as usize {
            t.step(tick as f64 * TICK, None);
            for (n, a) in t.cars.iter().enumerate() {
                for b in &t.cars[n + 1..] {
                    assert!(
                        !t.body(a).overlaps(&t.body(b)),
                        "giây {:.2}: xe {} chồng lên xe {}",
                        t.time,
                        a.id,
                        b.id
                    );
                }
            }
        }
        let left = t.cars.iter().filter(|c| c.still > 5.0);
        left.map(|c| format!("xe {} đứng {:.0} s vì {:?}", c.id, c.still, c.why))
            .collect()
    }

    /// Lỗi V04-09, seed 20016: xe buýt đã qua vạch, có quyền mà bị một xe máy cưỡi vạch ở làn bên chắn; xe máy ấy chưa có quyền, và chờ xe có quyền
    /// ở hướng khác, xe ấy lại chờ xe buýt.
    #[test]
    fn a_holder_blocked_before_the_junction_gives_its_turn_back() {
        let mut t = traffic_on("roads/thu_chi_duong.json");
        let outer = link_between(&t, ("pho_cut", -2), "pho_ngang");
        let inner = link_between(&t, ("pho_cut", -1), "pho_ngang");
        let across = link_between(&t, ("loi_ra_2", 1), "pho_cut");
        arrange(
            &mut t,
            &[
                put("citybus", outer, -7.4, 0.0, Some(1)),
                put("sedan", across, 9.0, 0.0, Some(2)),
                put("xe_ga", inner, -7.0, 1.63, None),
            ],
        );
        let stuck = run_until_clear(&mut t, 60.0);
        assert!(stuck.is_empty(), "{stuck:?}");
    }

    /// Lỗi V04-09, seed 20006: xe máy đã qua vạch, giữ lượt sớm nhất, mà phải nép vào mới lọt góc bó vỉa; chỗ để nép lại nằm sau các xe có lượt
    /// muộn hơn, chúng chờ xe hướng khác, xe ấy chờ chính xe máy này.
    #[test]
    fn a_holder_that_must_move_over_first_gives_its_turn_back() {
        let mut t = traffic_on("roads/thu_chi_duong.json");
        let left = link_between(&t, ("pho_cut", -2), "pho_ngang");
        let across = link_between(&t, ("loi_ra_2", 1), "pho_cut");
        let mut cars = vec![
            put("xe_so", left, -3.6, 1.51, Some(1)),
            put("sedan", across, 10.9, 0.0, Some(2)),
        ];
        let line = [
            (12.4, 0.4),
            (9.7, 0.1),
            (12.4, -1.01),
            (9.6, -1.01),
            (6.7, -1.0),
            (7.0, 0.4),
        ];
        for (n, (position, x)) in line.into_iter().enumerate() {
            cars.push(put("xe_ga", left, position, x, Some(3 + n as u64)));
        }
        arrange(&mut t, &cars);
        let stuck = run_until_clear(&mut t, 60.0);
        assert!(stuck.is_empty(), "{stuck:?}");
    }

    /// Lỗi V04-09, seed 20000: xe máy rẽ phải bị kẹt lại phía ngoài dải làn của nó trong nút; xe buýt rẽ trái vào cùng phố tính theo dải làn nên
    /// dừng quá gần, và hai thân xe chạm nhau.
    #[test]
    fn a_turning_bus_stops_clear_of_a_bike_outside_its_lane() {
        let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
        let right = link_between(&t, ("dai_lo_1", -2), "pho_2");
        let left = link_between(&t, ("dai_lo_tay", 1), "pho_2");
        arrange(
            &mut t,
            &[
                put("xe_ga", right, 6.9, -1.62, Some(1)),
                Placed {
                    v: 4.0,
                    ..put("citybus", left, 9.5, 0.0, Some(2))
                },
            ],
        );
        // Xe máy đang chờ xe trước nó: đứng yên một lúc rồi mới đi.
        t.cars[0].hit_until = 4.0;
        run_until_clear(&mut t, 12.0);
    }

    /// Lỗi V04-04: ở phố tắc, xe buýt chờ chỗ trống bên kia nút, xe nhỏ của hướng kia lấp hết chỗ trước khi tới lượt đèn của nó, và nó đứng ba chu kỳ.
    #[test]
    fn a_bus_shut_out_for_a_whole_green_gets_room_kept_for_it() {
        let net = Arc::new(Network::from_json(&read("roads/ha_noi_hai_phong_01.json")).unwrap());
        let spec = Spec::from_toml(&read("traffic/vehicles.toml")).unwrap();
        let mut t = Traffic::new(net, spec, 1);
        let map = t.map.clone();
        // Hai làn dẫn tới cùng một làn ra.
        let found = map.junctions.iter().enumerate().find_map(|(j, junction)| {
            let pairs = junction
                .links
                .iter()
                .flat_map(|&a| junction.links.iter().map(move |&b| (a, b)));
            let mut same = pairs.filter(|&(a, b)| {
                map.paths[a].next[0] == map.paths[b].next[0]
                    && map.paths[a].previous[0] != map.paths[b].previous[0]
            });
            same.next().map(|(a, b)| (j, a, b))
        });
        let (_, a, b) = found.unwrap();
        for (model, link) in [("citybus", a), ("sedan", b)] {
            let from = map.paths[link].previous[0];
            let PathKind::Lane(lane) = map.paths[from].kind else {
                unreachable!()
            };
            t.place(model, lane, 40.0, 0.0).unwrap();
        }
        let comer = |car, link| Comer {
            car,
            link,
            distance: 1.0,
            position: -8.0,
            first: true,
        };
        let comers = [comer(0, a), comer(1, b)];
        assert_eq!(
            t.owed(&map, &comers[1], &comers),
            0.0,
            "vừa tới thì chưa chừa"
        );
        (t.cars[0].held_up, t.cars[0].held_since) = (SHUT_OUT + 1.0, 50.0);
        let bus = 2.0 * t.half(0);
        assert!(t.owed(&map, &comers[1], &comers) > bus);
        assert_eq!(
            t.owed(&map, &comers[0], &comers),
            0.0,
            "không chừa cho chính nó"
        );
        let beside = comer(1, a);
        assert_eq!(
            t.owed(&map, &beside, &comers),
            0.0,
            "xe cùng làn thì đi trước nó"
        );
        // Cả hai cùng bị chặn thì xe tới trước được trước, không chờ vòng tròn. Lỗi mức Ùn tắc seed 11: đại lộ xanh 28 giây, phố ngang 18 giây, nên so
        // bằng số giây đèn xanh đã lỡ thì xe đại lộ tới sau vẫn được coi là chờ lâu hơn, và phố ngang đứng 303 giây.
        (t.cars[1].held_up, t.cars[1].held_since) = (SHUT_OUT + 15.0, 80.0);
        assert!(t.owed(&map, &comers[1], &comers) > bus);
        assert_eq!(t.owed(&map, &comers[0], &comers), 0.0);
    }

    /// Xe máy đi thẳng ở đại lộ, sắp vào nút, cách tim làn `x`; một xe máy khác đứng ở làn ra, cách tim làn `tail_x`, đuôi chừng `u` mét sau vạch đi bộ.
    /// Trả giao thông, xe đang xin và id xe đứng ở làn ra.
    fn bike_and_tail(x: f64, tail_x: f64, u: f64) -> (Traffic, Comer, u32) {
        let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
        let map = t.map.clone();
        let segment = |id: &str| t.net.segment_index(id).unwrap();
        let (from, to) = (segment("dai_lo_2"), segment("dai_lo_1"));
        let lane_of = |path: PathId| match map.paths[path].kind {
            PathKind::Lane(lane) => lane,
            PathKind::Link(_) => unreachable!(),
        };
        // Làn sát lề, nơi xe máy đi thẳng và xe phố ngang rẽ phải cùng ra.
        let mut links = map.junctions.iter().flat_map(|j| &j.links).copied();
        let link = links.find(|&l| {
            let (a, b) = (map.paths[l].previous[0], map.paths[l].next[0]);
            lane_of(a).segment == from && lane_of(b).segment == to && lane_of(b).lane == -2
        });
        let link = link.unwrap();
        let (before, after) = (map.paths[link].previous[0], map.paths[link].next[0]);
        let at = |path: PathId, u: f64| (lane_of(path), map.paths[path].station(u));
        let (lane, s) = at(before, map.paths[before].length() - 10.0);
        let mine = t.place("xe_ga", lane, s, 0.0).unwrap();
        t.shift_bike(mine, x);
        let (lane, s) = at(after, map.paths[after].zebra + u);
        let tail = t.place("xe_so", lane, s, 0.0).unwrap();
        t.shift_bike(tail, tail_x);
        t.fill_slots();
        let comer = Comer {
            car: 0,
            link,
            distance: 1.0,
            position: -10.0,
            first: true,
        };
        (t, comer, tail)
    }

    /// Lỗi V04-04, mức Ùn tắc seed 10: làn ra kín xe máy ở hàng bên phải, hàng bên trái trống. Xe máy của hướng chính cứ vào nút rồi đứng ở hàng phải, chỗ
    /// chừa cho ô tô phố ngang không bao giờ trống, và làn phố ngang đứng 883 giây.
    #[test]
    fn a_bike_leaves_the_kept_room_open_across_the_whole_lane() {
        let (t, comer, tail) = bike_and_tail(-0.6, 0.7, 10.0);
        let room = |owed: f64| t.no_room(&t.map, &comer, &[], owed);
        assert_eq!(room(0.0), None, "không nợ ai thì vào được");
        assert_eq!(room(8.0), Some(Why::Room(tail)), "còn nợ một ô tô");
        assert_eq!(room(4.0), None, "đủ cho cả hai");
    }

    /// Lỗi V04-04, mức Ùn tắc seed 15: hàng xe máy bên phải ở làn ra đã đầy, hàng bên trái trống. Xe máy ở hàng bên phải vẫn được vào, đứng nối đuôi
    /// giữa nút suốt pha xanh của phố ngang, và ô tô phố ngang rẽ trái đứng 282 giây dù làn nó ra còn trống.
    #[test]
    fn a_bike_waits_when_its_own_file_beyond_the_junction_is_full() {
        let (t, comer, tail) = bike_and_tail(1.7, 1.7, 2.0);
        assert_eq!(
            t.no_room(&t.map, &comer, &[], 0.0),
            Some(Why::Room(tail)),
            "hàng của nó đầy"
        );
        let (t, comer, _) = bike_and_tail(-0.6, 1.7, 2.0);
        assert_eq!(
            t.no_room(&t.map, &comer, &[], 0.0),
            None,
            "hàng của nó trống"
        );
    }

    /// Lỗi V04-04, dải sâu 83000 (`130 210 250 83005`, `130 210 0 83020`): xe tải nhỏ rẽ trái và xe máy rẽ phải từ cùng một làn, đứng ngang hông nhau ở
    /// đầu nút. Xe tải chờ xe máy được đi trước, xe máy lại tụt lại vì xe tải ngang bên: cả nút đứng mãi.
    #[test]
    fn a_van_and_a_bike_parting_side_by_side_do_not_wait_for_each_other() {
        // Vài chỗ đứng quanh thế khóa ở seed 83005: mũi xe này ngang giữa xe kia.
        for (van, bike) in [(2.5, 2.0), (3.0, 2.5), (3.5, 2.0), (4.0, 2.5)] {
            let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
            let left = link_between(&t, ("ngang_1_nam", -1), "pho_1");
            let right = link_between(&t, ("ngang_1_nam", -1), "pho_2");
            arrange(
                &mut t,
                &[
                    put("postvan", left, van, 0.0, Some(5)),
                    put("xe_so", right, bike, 1.7, Some(1)),
                ],
            );
            let still = run_until_clear(&mut t, 15.0);
            assert!(still.is_empty(), "{van} {bike}: {still:?}");
        }
    }

    /// Lỗi V04-04, dải sâu 83000 (`vang 83005`): xe máy sát lề, đã qua vạch, rẽ trái ngay trước mũi người chơi đang chạy tới bên trái nó.
    #[test]
    fn a_bike_past_the_line_lets_the_player_by_before_turning_across() {
        let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
        let left = link_between(&t, ("pho_1", 1), "ngang_1_bac");
        let mut bike = put("xe_ga", left, -2.4, 1.7, Some(1));
        bike.v = 2.7;
        arrange(&mut t, &[bike]);
        let lane = &t.map.paths[t.map.paths[left].previous[0]].curve;
        let end = lane.length();
        let (at, heading) = (lane.point(end - 9.0), lane.heading(end - 9.0));
        let mut turned = false;
        for tick in 1..=240 {
            let time = f64::from(tick) * TICK;
            let player = Player {
                body: Body {
                    at: at + direction(heading) * (6.0 * time),
                    heading,
                    half_length: 2.48,
                    half_width: 0.94,
                },
                velocity: direction(heading) * 6.0,
            };
            t.step(time, Some(player));
            let hit = t.events().iter().any(|e| matches!(e, Event::Hit { .. }));
            assert!(!hit, "chạm người chơi ở giây {time:.2}");
            turned |= t.cars.first().is_none_or(|c| c.path == left && c.u > 15.0);
        }
        assert!(turned, "người chơi qua rồi thì phải rẽ tiếp");
    }

    /// Lỗi V04-04, dải sâu 83000 (`un_tac 83003`): xe buýt đứng ở cuối làn nhập, xe máy ở làn bên đứng yên ngay sau đuôi nó để chừa chỗ, còn xe buýt chờ
    /// xe máy ấy đi khỏi. Một xe con cũng đang dừng nhường. Đứng 240 giây, cả đại lộ sau đó kẹt theo.
    #[test]
    fn a_bus_merges_ahead_of_bikes_that_stand_back_for_it() {
        let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
        let segment = t.net.segment_index("dai_lo_3").unwrap();
        let map = t.map.clone();
        for (model, lane, u, x) in [
            ("citybus", 2, 160.0, 0.0),
            ("hatchback", 1, 151.3, 0.0),
            ("xe_ga", 1, 153.8, 1.65),
            ("xe_so", 1, 153.3, 2.74),
            ("xe_so", 1, 153.3, 3.82),
        ] {
            let lane = crate::road::LaneId { segment, lane };
            let path = map.lane(lane).unwrap();
            let id = t.place(model, lane, map.paths[path].station(u), 0.0);
            t.shift_bike(id.unwrap(), x);
        }
        // Xe buýt đã đứng chờ một lúc, nên mọi xe quanh nó cũng đã dừng.
        t.cars[0].hit_until = 6.0;
        t.fill_slots();
        let still = run_until_clear(&mut t, 40.0);
        assert!(still.is_empty(), "{still:?}");
    }

    /// Lỗi V04-04, dải sâu 97000 (`ha_noi_hai_phong_01 130 210 250 97022`): xe buýt rẽ trái dừng cho người qua đường, vừa qua hết vùng cắt theo bảng mà
    /// đuôi còn chắn chỗ xe máy đi thẳng sát mép ngoài; xe máy chạy vào đuôi nó.
    #[test]
    fn a_bike_stops_for_a_tail_left_in_its_way() {
        let mut waited = 0;
        for past in [0.02, 0.3, 0.6] {
            let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
            let left = link_between(&t, ("dai_lo_tay", 1), "pho_2");
            let straight = link_between(&t, ("dai_lo_1", -1), "dai_lo_tay");
            let map = t.map.clone();
            let junction = map.junctions.iter().find(|j| j.links.contains(&left));
            let meeting = junction
                .unwrap()
                .meeting_of((straight, true), (left, false));
            let Some(Meeting::Cross { theirs, .. }) = meeting else {
                unreachable!()
            };
            arrange(
                &mut t,
                &[
                    put("citybus", left, theirs.1 + past, 0.0, Some(1)),
                    put("xe_ga", straight, 3.0, 1.57, Some(2)),
                ],
            );
            // Thân xe buýt nằm như khi nó đã lái qua đường rẽ này.
            let (lane, link) = (
                &map.paths[map.paths[left].previous[0]].curve,
                &map.paths[left].curve,
            );
            let wheelbase = t.spec.vehicles[t.cars[0].kind].wheelbase;
            let start = lane.length() - 15.0;
            let mut trail = Trail::new(lane.point(start), lane.heading(start), wheelbase);
            for step in 0..=((15.0 + theirs.1 + past) / 0.1) as usize {
                let u = f64::from(step as u32) * 0.1 - 15.0;
                trail.pull(if u < 0.0 {
                    lane.point(lane.length() + u)
                } else {
                    link.point(u)
                });
            }
            t.cars[0].trail = trail;
            t.cars[0].hit_until = 8.0;
            t.fill_slots();
            for tick in 1..=160 {
                t.step(f64::from(tick) * TICK, None);
                let clear = t.cars.len() < 2 || !t.body(&t.cars[0]).overlaps(&t.body(&t.cars[1]));
                assert!(
                    clear,
                    "quá {past} m, giây {:.2}: xe máy chạm đuôi xe buýt",
                    t.time
                );
            }
            waited += usize::from(t.cars.iter().any(|c| c.why == Why::Yield));
        }
        assert!(waited > 0, "không ca nào có đuôi xe chắn đường");
    }

    /// Lỗi V04-04, dải sâu 97000 (`binh_thuong 97006`): xe bán tải chạy 47 km/h tới chỗ rẽ trái, ước thời gian qua nút theo tốc độ ấy, trong khi nó phải
    /// chậm lại còn 20 km/h; người chơi đi ngược chiều tới đúng lúc nó nằm ngang đường.
    #[test]
    fn a_car_slowing_for_its_left_turn_does_not_cut_across_the_player() {
        for (from, speeding) in [(120.0, false), (136.0, false), (142.0, true), (148.0, true)] {
            let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
            let left = link_between(&t, ("duong_ngoai", 1), "duong_len");
            let mut car = put(
                "sedan",
                left,
                if speeding { -90.0 } else { -75.0 },
                0.0,
                None,
            );
            car.v = if speeding { 14.0 } else { 13.5 };
            arrange(&mut t, &[car]);
            let oncoming = t.map.junctions.iter().find(|j| j.links.contains(&left));
            let oncoming = oncoming.unwrap().links.iter().copied().find(|&l| {
                let p = &t.map.paths[l];
                p.bearing.abs() < TURNING && !t.map.paths[left].previous.contains(&p.previous[0])
            });
            let map = t.map.clone();
            let link = &map.paths[oncoming.unwrap()];
            let (lane, next) = (
                &map.paths[link.previous[0]].curve,
                &map.paths[link.next[0]].curve,
            );
            // Đi đều 57 km/h, hoặc từ 36 km/h tăng dần lên mức ấy.
            let gains = |time: f64| if speeding { 10.0 + 1.8 * time } else { 15.8 }.min(15.8);
            let mut u = -from;
            for tick in 1..=300 {
                let time = f64::from(tick) * TICK;
                let v = gains(time);
                u += v * TICK;
                let (curve, at) = if u < 0.0 {
                    (lane, lane.length() + u)
                } else if u < link.length() {
                    (&link.curve, u)
                } else {
                    (next, u - link.length())
                };
                let heading = curve.heading(at);
                let player = Player {
                    body: Body {
                        at: curve.point(at),
                        heading,
                        half_length: 2.48,
                        half_width: 0.94,
                    },
                    velocity: direction(heading) * v,
                };
                t.step(time, Some(player));
                let hit = t.events().iter().any(|e| matches!(e, Event::Hit { .. }));
                assert!(
                    !hit,
                    "người chơi cách nút {from} m: bị chắn ở giây {time:.2}"
                );
            }
        }
    }

    /// Lỗi V04-04, dải sâu 97000 (`dong 97002`, `97004`, `97006`, `binh_thuong 97006`): xe vào đoạn đại lộ ngắn ở làn sai so với chỗ phải rẽ, bị cuốn vòng
    /// quanh khối phố, rồi lỡ lại đúng chỗ ấy ở mỗi vòng, tới 25 phút.
    #[test]
    fn a_driver_who_misses_the_turn_picks_another_way() {
        for (model, link, wanted) in [
            ("xe_so", (("dai_lo_2", 2), "ngang_3_nam"), "n3_bac"),
            ("minivan", (("dai_lo_2", -1), "ngang_2_nam"), "n2_bac"),
        ] {
            let mut loops = 0;
            for seed in 0..10 {
                let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
                t.random = Random::new(seed);
                let link = link_between(&t, link.0, link.1);
                arrange(&mut t, &[put(model, link, -16.0, 0.0, None)]);
                let gate = |g: &crate::traffic::map::Gate| t.net.nodes[g.node].id == wanted;
                t.cars[0].exit = t.map.gates.iter().position(gate).unwrap();
                for tick in 1..=1800 {
                    t.step(f64::from(tick) * TICK, None);
                    if t.cars
                        .first()
                        .is_none_or(|c| c.path != t.map.paths[link].previous[0])
                    {
                        break;
                    }
                }
                loops += usize::from(t.cars.first().is_some_and(|c| c.path == link));
            }
            // Vẫn có người vòng lại, nhưng hiếm như lúc chọn đích ban đầu.
            assert!(loops < 3, "{model}: {loops}/10 xe vẫn vòng quanh khối phố");
        }
    }

    /// Lỗi V04-04 (`ha_noi_hai_phong_01 130 210 0 61024`): xe máy đứng ở vạch sát mép phải, được đi thẳng đúng lúc một ô tô rẽ phải, đã có quyền từ
    /// xa, tới ngang bên và không còn dừng kịp.
    #[test]
    fn a_bike_at_the_line_lets_a_turning_car_beside_it_finish() {
        for (model, back, v, goes) in [
            ("suv", -10.4, 9.2, false),
            ("suv", -8.0, 8.0, false),
            ("suv", -45.0, 9.0, true),
            // Lỗi `un_tac 119001`: xe buýt đã qua vạch đứng yên sát bên, hai xe chờ nhau 240 giây.
            ("citybus", -2.7, 0.0, true),
        ] {
            let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
            let right = link_between(&t, ("duong_ngoai_dong", -1), "duong_len");
            let straight = link_between(&t, ("duong_ngoai_dong", -1), "duong_ngoai");
            let mut suv = put(model, right, back, 0.0, Some(1));
            suv.v = v;
            arrange(&mut t, &[suv, put("xe_ga", straight, -1.7, 2.85, None)]);
            t.grant_junctions();
            let granted = t.cars[1].grant.is_some();
            assert_eq!(granted, goes, "ô tô còn cách {back} m");
            let still = run_until_clear(&mut t, 12.0);
            assert!(still.is_empty(), "{back}: {still:?}");
        }
    }

    /// Lỗi V04-09, `130 210 0 171002`: xe máy được quyền đi thẳng từ làn trong khi còn cách vạch 60 m, rồi sang hẳn làn ngoài mà vẫn giữ quyền ấy. Bảng chỗ
    /// chạm nhau coi hai làn là đi song song, nên nó đi thẳng qua sườn xe máy rẽ phải của làn ngoài.
    #[test]
    fn a_bike_that_moved_into_the_next_lane_asks_for_its_turn_again() {
        let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
        let straight = link_between(&t, ("dai_lo_2", 1), "dai_lo_3");
        let right = link_between(&t, ("dai_lo_2", 2), "ngang_3_nam");
        let inner = t.map.paths[straight].previous[0];
        let outer = t.map.paths[right].previous[0];
        let mut moving = put("xe_ga", straight, -56.0, 1.7, Some(1));
        moving.v = 5.0;
        arrange(&mut t, &[moving]);
        t.time = 60.0;
        let ride = t.cars[0].ride.as_mut().unwrap();
        (ride.target, ride.wish, ride.leaving) = (3.8, 3.8, Some((1, 0.0)));
        for _ in 0..80 {
            t.step(t.time + TICK, None);
            let car = &t.cars[0];
            let Some(grant) = car.grant else { continue };
            let from = t.map.paths[grant.link].previous[0];
            let x = car.ride.unwrap().x;
            assert!(
                car.path != inner || from != inner || x < 2.1,
                "giây {:.2}: thân ở làn ngoài (x={x:.2}) mà giữ quyền của làn trong",
                t.time
            );
        }
        assert_eq!(t.cars[0].path, outer, "xe này phải sang tới làn ngoài");
    }

    /// Lỗi V04-04, dải sâu 119000 (`dong 119006`): xe máy đi sát bên phải người chơi đang đứng ở vạch, rồi rẽ trái ngay trước mũi, quẹt vào góc xe.
    /// Người chơi chạy đi thì nó rẽ tiếp; người chơi đứng mãi thì nó đi hướng khác.
    #[test]
    fn a_bike_does_not_clip_a_standing_player_when_turning_left() {
        for leaves in [true, false] {
            let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
            let left = link_between(&t, ("pho_2", -1), "ngang_1_nam");
            let mut bike = put("xe_ga", left, -9.0, 1.57, Some(1));
            bike.v = 3.3;
            arrange(&mut t, &[bike]);
            let map = t.map.clone();
            let lane = &map.paths[map.paths[left].previous[0]].curve;
            let heading = lane.heading(lane.length());
            for tick in 1..=1200 {
                let time = f64::from(tick) * TICK;
                let gone = if leaves { (time - 6.0).max(0.0) } else { 0.0 };
                let player = Player {
                    body: Body {
                        at: lane.at(lane.length() - 0.3, 0.0) + direction(heading) * (6.0 * gone),
                        heading,
                        half_length: 2.48,
                        half_width: 0.94,
                    },
                    velocity: direction(heading) * if gone > 0.0 { 6.0 } else { 0.0 },
                };
                t.step(time, Some(player));
                let hit = t.events().iter().any(|e| matches!(e, Event::Hit { .. }));
                assert!(!hit, "chạm người chơi ở giây {time:.2}, chạy đi: {leaves}");
            }
            // Ra tới đầu cụt mà người chơi còn nhìn thấy thì đứng đợi ở đó, không phải kẹt.
            let waits = |c: &Car| c.still > 5.0 && c.why != Why::Seen;
            let left_behind = t.cars.iter().any(waits);
            assert!(!left_behind, "vẫn đứng cạnh người chơi, chạy đi: {leaves}");
        }
    }

    /// Lỗi V04-09, `un_tac 131005`: làn ra của nút này là làn vào của nút sau. Xe vừa sang làn ấy, đuôi còn trong nút, mà phía trước có xe đang chờ ở nút
    /// sau, thì bị thu quyền như thể đang xếp hàng: nút cũ mở ra khi đuôi nó chưa rút, và thời gian đã chờ ở nút cũ theo nó sang nút sau.
    #[test]
    fn a_vehicle_leaving_a_junction_keeps_its_grant_until_its_tail_is_out() {
        for model in ["sedan", "citybus", "xe_so"] {
            let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
            let map = t.map.clone();
            let links = map.junctions.iter().flat_map(|j| &j.links);
            let mut leading = links.filter(|&&l| {
                let out = map.paths[l].next[0];
                map.junctions.iter().any(|j| j.lanes.contains(&out))
                    && map.paths[out].length() > 60.0
            });
            let link = *leading.next().unwrap();
            let out = map.paths[link].next[0];
            arrange(
                &mut t,
                &[put(
                    model,
                    link,
                    map.paths[link].length() - 0.1,
                    0.0,
                    Some(1),
                )],
            );
            t.cars[0].v = 2.0;
            (t.cars[0].held_up, t.cars[0].held_since) = (20.0, 0.0);
            let PathKind::Lane(lane) = map.paths[out].kind else {
                unreachable!()
            };
            // Xe trước trên cùng làn, chưa có quyền ở nút sau.
            t.place(model, lane, map.paths[out].station(45.0), 0.0)
                .unwrap();
            t.cars[1].limit = 0.0;
            let clear = t.half(0) + 1.0;
            let mut out_at = None;
            for tick in 1..=400 {
                t.step(f64::from(tick) * TICK, None);
                let car = &t.cars[0];
                if car.path == out && car.u > clear {
                    out_at = Some(tick);
                    break;
                }
                assert!(
                    car.grant.is_some(),
                    "{model}: mất quyền khi đuôi còn trong nút, u={:.1}",
                    car.u
                );
            }
            assert!(out_at.is_some(), "{model}: không ra khỏi nút");
            assert_eq!((t.cars[0].grant, t.cars[0].held_up), (None, 0.0), "{model}");
        }
    }

    /// Lỗi V04-04, `thua 131009`: đèn vừa xanh, người chơi nhích quá vạch 3 m rồi dừng vì xe buýt còn đang rẽ phải; mũi xe buýt thò sang làn họ mà
    /// nó vẫn đi. Đứng đúng vạch thì xe buýt rẽ được, không phải chờ.
    #[test]
    fn a_turning_bus_does_not_hit_a_player_standing_past_the_line() {
        for (past, passes) in [(3.0, false), (2.24, false), (0.0, true)] {
            let mut t = traffic_on("roads/ha_noi_hai_phong_01.json");
            let right = link_between(&t, ("dai_lo_1", -2), "pho_2");
            let mut bus = put("citybus", right, 9.8, 0.0, Some(1));
            bus.v = 0.4;
            arrange(&mut t, &[bus]);
            let map = t.map.clone();
            let segment = t.net.segment_index("pho_2").unwrap();
            let lane = map.lane(crate::road::LaneId { segment, lane: 1 }).unwrap();
            let (curve, line) = (&map.paths[lane].curve, map.paths[lane].stop.unwrap().1);
            let u = line + past - 2.48;
            let player = |back: f64| Player {
                body: Body {
                    at: curve.point(u - back),
                    heading: curve.heading(u - back),
                    half_length: 2.48,
                    half_width: 0.94,
                },
                velocity: crate::vehicle::Vec3::ZERO,
            };
            let gone = |t: &Traffic| t.cars.iter().all(|c| c.path != right);
            for tick in 1..=600 {
                let time = f64::from(tick) * TICK;
                // Người chơi lùi về vạch sau 15 giây.
                t.step(time, Some(player(if time > 15.0 { past } else { 0.0 })));
                let hit = t.events().iter().any(|e| matches!(e, Event::Hit { .. }));
                assert!(!hit, "quá vạch {past} m: tông người chơi ở giây {time:.2}");
                if tick == 299 {
                    assert_eq!(gone(&t), passes, "quá vạch {past} m, sau 15 giây");
                }
            }
            assert!(
                gone(&t),
                "quá vạch {past} m: người chơi lùi rồi mà vẫn đứng"
            );
        }
    }
}
