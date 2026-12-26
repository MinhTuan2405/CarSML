//! Phần người đi bộ của `CarSmlTraffic`: vỉa hè, số người, chỗ của từng người. Quyết định và chuyển động ở `carsml_core::traffic::walkers`.

use crate::car_sim::{data_dir, from_godot, to_godot};
use crate::traffic::CarSmlTraffic;
use carsml_core::road::Network;
use carsml_core::road::curve::{flat_distance, wrap};
use carsml_core::traffic::map::Map;
use carsml_core::traffic::walkers::read_posts;
use carsml_core::traffic::walkers::ways::{Post, Ways};
use carsml_core::traffic::{Doing, Traffic, WalkerKind};
use carsml_core::vehicle::Vec3;
use godot::prelude::*;
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;

/// Vỉa hè của mạng mở gần nhất. Dựng mất hơn nửa giây nên chơi lại cùng tuyến thì dùng lại.
static LAST: Mutex<Option<(String, Arc<Ways>)>> = Mutex::new(None);

/// Người đi bộ nhìn từ cầu nối.
#[derive(Default)]
pub(crate) struct People {
    /// Vỉa hè đang được dựng ở luồng phụ.
    coming: Option<JoinHandle<Result<Arc<Ways>, String>>>,
    kinds: Vec<WalkerKind>,
    /// Số người muốn giữ; -1 là theo file mạng đường.
    wanted: i64,
    /// Chỗ mọi người ở nhịp trước, xếp theo id.
    before: Vec<(u32, Vec3, f64)>,
}

impl People {
    /// Đọc bảng người và bắt đầu dựng vỉa hè cho mạng `road`. Mạng không khai người thì thôi.
    /// `parked` là các xe đỗ trên vỉa hè của file tình huống: thêm vào vật cản của cảnh.
    pub(crate) fn open(road: &str, traffic: &Traffic, parked: Vec<Post>) -> Result<Self, String> {
        let folder = data_dir().join("people");
        let read = |name: &str| {
            let path = folder.join(name);
            std::fs::read_to_string(&path).map_err(|e| format!("không đọc được {path:?}: {e}"))
        };
        let nobody = Self {
            coming: None,
            kinds: Vec::new(),
            wanted: -1,
            before: Vec::new(),
        };
        if traffic.net.people.is_empty() {
            return Ok(nobody);
        }
        let kinds = WalkerKind::read(&read("models.json")?)?;
        let known = LAST.lock().ok().and_then(|last| {
            let (id, ways) = last.as_ref()?;
            (id == road && !road.is_empty()).then(|| ways.clone())
        });
        let (net, map, road) = (traffic.net.clone(), traffic.map.clone(), road.to_string());
        // Mạng thử không có cảnh phố nên không có file vật cản: vỉa hè trống.
        let name = format!("sidewalk_{road}.json");
        let posts = if folder.join(&name).exists() {
            Some(read(&name)?)
        } else {
            None
        };
        let build = move || match known {
            Some(ways) => Ok(ways),
            None => build(&net, &map, road, posts.as_deref(), parked),
        };
        let mut people = nobody;
        people.coming = Some(std::thread::spawn(build));
        people.kinds = kinds;
        Ok(people)
    }

    /// Chờ vỉa hè dựng xong rồi đưa vào lõi.
    fn settle(&mut self, traffic: &mut Traffic) {
        let Some(coming) = self.coming.take() else {
            return;
        };
        match coming.join() {
            Ok(Ok(ways)) => {
                traffic.share_sidewalks(self.kinds.clone(), ways);
                self.aim(traffic);
            }
            Ok(Err(e)) => godot_error!("Không dựng được vỉa hè: {e}"),
            Err(_) => godot_error!("Không dựng được vỉa hè"),
        }
    }

    fn aim(&self, traffic: &mut Traffic) {
        match usize::try_from(self.wanted) {
            Ok(n) => traffic.set_people(n),
            Err(_) => traffic.set_people_of_the_road(),
        }
    }

    pub(crate) fn remember(&mut self, traffic: &Traffic) {
        self.before.clear();
        let all = traffic.walkers().iter();
        self.before.extend(all.map(|w| (w.id, w.at, w.heading)));
    }

    /// Chỗ người này ở giữa nhịp trước và nhịp này.
    fn blended(&self, w: &carsml_core::traffic::Walker, blend: f64) -> Transform3D {
        let (mut at, mut heading) = (w.at, w.heading);
        if let Ok(i) = self.before.binary_search_by_key(&w.id, |b| b.0) {
            let (_, was, turned) = self.before[i];
            at = was + (at - was) * blend;
            heading = turned + wrap(heading - turned) * blend;
        }
        let basis = Basis::from_axis_angle(Vector3::UP, -heading as f32);
        Transform3D::new(basis, to_godot(at))
    }
}

/// Không để luồng phụ còn chạy khi thư viện bị gỡ lúc thoát game.
impl Drop for People {
    fn drop(&mut self) {
        if let Some(coming) = self.coming.take() {
            let _ = coming.join();
        }
    }
}

fn build(
    net: &Network,
    map: &Map,
    road: String,
    posts: Option<&str>,
    parked: Vec<Post>,
) -> Result<Arc<Ways>, String> {
    let mut posts = posts.map_or(Ok(Vec::new()), read_posts)?;
    posts.extend(parked);
    let ways = Arc::new(Ways::new(net, map, &posts));
    if let Ok(mut last) = LAST.lock() {
        *last = Some((road, ways.clone()));
    }
    Ok(ways)
}

/// Số của từng việc trong `people()`.
fn number_of(doing: Doing) -> i32 {
    match doing {
        Doing::Walk => 0,
        Doing::Wait => 1,
        Doing::Cross => 2,
        Doing::Refuge => 3,
        Doing::Struck => 4,
    }
}

impl CarSmlTraffic {
    /// Lõi giao thông với vỉa hè đã sẵn sàng.
    pub(crate) fn with_sidewalks(&mut self) -> Option<&mut Traffic> {
        let traffic = self.traffic.as_mut()?;
        self.people.settle(traffic);
        Some(traffic)
    }
}

#[godot_api(secondary)]
impl CarSmlTraffic {
    /// Các mẫu người, đúng thứ tự `kinds` của `people`: tên model, `slow` và `fast` là tốc độ (m/s) của hai clip đi.
    #[func]
    fn walker_kinds(&self) -> Array<VarDictionary> {
        let all = self.people.kinds.iter();
        all.map(|k| vdict! { "model" => k.model.as_str(), "slow" => k.slow, "fast" => k.fast, "height" => k.height })
            .collect()
    }

    /// Số người mà file mạng đường muốn giữ, mọi khu cộng lại; 0 là không có.
    #[func]
    fn wanted_people(&self) -> i64 {
        let traffic = self.traffic.as_ref();
        traffic.map_or(0, |t| t.net.people.iter().map(|p| p.1 as i64).sum())
    }

    /// Số người muốn giữ trên mọi vỉa hè; -1 là theo từng khu như file mạng đường. Gọi trước `populate`.
    #[func]
    fn set_people(&mut self, count: i64) {
        self.people.wanted = count;
        let Some(traffic) = &mut self.traffic else {
            return;
        };
        if self.people.coming.is_none() {
            self.people.aim(traffic);
        }
    }

    /// Người cách `at` dưới `range` mét, vẽ ở giữa nhịp trước (`blend` 0) và nhịp này (1). Các mảng cùng thứ tự: `ids`, `kinds`, `at`, `speeds` (m/s),
    /// `doings` (0 đi trên vỉa hè, 1 chờ qua đường, 2 đang qua, 3 đứng ở dải phân cách, 4 vừa bị xe người chơi chạm);
    /// riêng `asks` là id những người đứng ở vạch đang chờ xe nhường.
    #[func]
    fn people(&self, at: Vector3, range: f64, blend: f64) -> VarDictionary {
        let mut ids = PackedInt32Array::new();
        let mut kinds = PackedInt32Array::new();
        let mut poses: Array<Transform3D> = Array::new();
        let mut speeds = PackedFloat32Array::new();
        let mut doings = PackedInt32Array::new();
        let mut asks = PackedInt32Array::new();
        let center = from_godot(at);
        for w in self.traffic.iter().flat_map(|t| t.walkers()) {
            if flat_distance(w.at, center) > range {
                continue;
            }
            ids.push(w.id as i32);
            kinds.push(w.kind as i32);
            poses.push(self.people.blended(w, blend));
            speeds.push(w.v as f32);
            doings.push(number_of(w.doing));
            if w.asks() {
                asks.push(w.id as i32);
            }
        }
        vdict! { "ids" => &ids, "kinds" => &kinds, "at" => &poses, "speeds" => &speeds, "doings" => &doings, "asks" => &asks }
    }

    /// Một người, cho bài thử và chụp ảnh: `model`, `at`, `speed`, `doing`, `crossing` (đang ở dưới đường), `still` (giây đã đứng). Rỗng là đã đi khỏi.
    #[func]
    fn walker(&self, id: i64) -> VarDictionary {
        let found = u32::try_from(id).ok();
        let found = found.and_then(|id| self.traffic.as_ref()?.walker(id));
        let Some(w) = found else {
            return VarDictionary::new();
        };
        vdict! {
            "model" => self.people.kinds[w.kind].model.as_str(),
            "at" => self.people.blended(w, 1.0),
            "speed" => w.v,
            "doing" => number_of(w.doing),
            "crossing" => w.is_crossing(),
            "still" => w.still,
        }
    }

    /// Đặt một người lên vỉa hè cạnh lý trình `s`; `side` 1 là bên phải theo chiều đoạn, -1 bên trái; cách bó vỉa `aside` mét. Trả id, -1 là không được.
    #[func]
    fn place_walker(
        &mut self,
        model: GString,
        segment: GString,
        side: i32,
        s: f64,
        aside: f64,
    ) -> i64 {
        let Some(t) = self.with_sidewalks() else {
            return -1;
        };
        let segment = t.net.segment_index(&segment.to_string());
        let id = segment.and_then(|i| t.place_walker(&model.to_string(), (i, side, s), aside));
        self.remember();
        id.map_or(-1, i64::from)
    }

    /// Cho người đã đặt đi tới vỉa hè cạnh chỗ khác, tự chọn chỗ qua đường. Trả false khi không có đường.
    #[func]
    fn send_walker(&mut self, id: i64, segment: GString, side: i32, s: f64) -> bool {
        let Some(t) = self.with_sidewalks() else {
            return false;
        };
        let (id, segment) = (
            u32::try_from(id).ok(),
            t.net.segment_index(&segment.to_string()),
        );
        id.zip(segment)
            .is_some_and(|(id, i)| t.send_walker(id, (i, side, s)))
    }
}
