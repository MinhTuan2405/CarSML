//! `CarSmlTrip`: lưu và nạp lại chuyến đang chạy, nhìn từ GDScript. Định dạng và cách ghi an toàn nằm ở `carsml_core::save`.

use crate::car_lights::CarLights;
use crate::car_sim::{CarSim, data_dir, read_vehicle};
use carsml_core::road::Network;
use carsml_core::save::{Loaded, SaveError, Trip, TripStore};
use carsml_core::vehicle::VehicleSim;
use godot::prelude::*;
use std::time::{SystemTime, UNIX_EPOCH};

/// Xe chậm hơn mức này coi như đang đứng, m/s.
const STANDING: f64 = 0.1;

/// Cách dùng: `open` một lần, `look` để biết có chuyến nào đang lưu, rồi `save`, `restore`, `forget`. Các hàm trả nội dung lỗi để
/// ghi log, rỗng là được.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct CarSmlTrip {
    store: Option<TripStore>,
    found: Option<Trip>,
}

#[godot_api]
impl CarSmlTrip {
    /// `folder` là đường dẫn thật, không phải `user://`. Chưa có thì lần lưu đầu tiên tạo ra.
    #[func]
    fn open(&mut self, folder: GString) {
        self.store = Some(TripStore::new(folder.to_string()));
        self.found = None;
    }

    /// Đọc chuyến đang lưu; bản chính hỏng thì lấy bản dự phòng. `road` là file đường và `route_id` là mã tuyến mà cảnh chơi đang
    /// mở: chuyến ở chỗ khác, hay dùng xe không còn trong `data/`, coi như không dùng được. Trả `problems` (lý do các file bị bỏ), và khi có chuyến thì thêm
    /// `route`, `station` (lý trình lúc lưu, âm là không biết), `vehicle`, `distance_m`, `seconds`, `saved_at` (giây Unix), `moving` (lúc lưu xe đang chạy).
    #[func]
    fn look(&mut self, road: GString, route_id: GString) -> VarDictionary {
        let (road, route_id) = (road.to_string(), route_id.to_string());
        self.find(|trip| usable(trip, &road, &route_id))
    }

    /// Như `look` khi chưa mở cảnh nào: nhận chuyến ở mọi mạng đường còn đủ file và tuyến. Trả thêm `road`, `route_id` để mở đúng
    /// cảnh cho nó.
    #[func]
    fn look_anywhere(&mut self) -> VarDictionary {
        let mut out = self.find(|trip| {
            if !trip
                .road
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '_')
            {
                return Err(format!("mã đường không hợp lệ: '{}'", trip.road));
            }
            let path = data_dir().join(format!("roads/{}.json", trip.road));
            let text = std::fs::read_to_string(&path).map_err(|e| format!("{path:?}: {e}"))?;
            let net = Network::from_json(&text)
                .map_err(|problems| format!("{path:?} có {} lỗi", problems.len()))?;
            if !trip.route_id.is_empty() && !net.routes.iter().any(|r| r.id == trip.route_id) {
                return Err(format!("không còn tuyến '{}'", trip.route_id));
            }
            usable(trip, &trip.road, &trip.route_id)
        });
        if let Some(trip) = &self.found {
            out.set("road", trip.road.as_str());
            out.set("route_id", trip.route_id.as_str());
        }
        out
    }

    /// Lưu trạng thái của `car` và `lights`. `about` cần `road`, `route`, `route_id`, `station`, `vehicle`, `seconds`, `distance_m`. `wait`: ghi xong mới
    /// về, dùng khi sắp thoát; không thì ghi ở luồng khác và lỗi của lần ghi đó báo ở lần gọi sau.
    #[func]
    fn save(
        &mut self,
        car: Gd<CarSim>,
        lights: Gd<CarLights>,
        about: VarDictionary,
        wait: bool,
    ) -> GString {
        let Some(store) = &mut self.store else {
            return "chưa gọi open".into();
        };
        let Some(car) = car.bind().snapshot() else {
            return "chưa nạp xe".into();
        };
        let text = |key: &str| {
            about
                .get(key)
                .map_or(String::new(), |v| v.stringify().to_string())
        };
        let number = |key: &str| {
            about
                .get(key)
                .and_then(|v| v.try_to_relaxed::<f64>().ok())
                .unwrap_or(0.0)
        };
        let trip = Trip {
            game_version: carsml_core::VERSION.into(),
            saved_at: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map_or(0, |t| t.as_secs()),
            road: text("road"),
            route: text("route"),
            route_id: text("route_id"),
            station: about
                .get("station")
                .and_then(|v| v.try_to_relaxed::<f64>().ok()),
            vehicle: text("vehicle"),
            seconds: number("seconds"),
            distance_m: number("distance_m"),
            car,
            lights: lights.bind().lights.clone(),
        };
        answer(if wait {
            store.save(&trip)
        } else {
            store.save_in_background(&trip)
        })
    }

    /// Đưa xe và đèn về đúng lúc lưu, theo chuyến mà `look` vừa thấy. `car` phải đang nạp đúng xe `vehicle` của chuyến. Lỗi thì xe
    /// giữ nguyên.
    #[func]
    fn restore(&mut self, mut car: Gd<CarSim>, mut lights: Gd<CarLights>) -> GString {
        let Some(trip) = &self.found else {
            return "chưa có chuyến nào, gọi look trước".into();
        };
        if let Err(error) = car.bind_mut().restore(&trip.car) {
            return GString::from(&error);
        }
        lights.bind_mut().lights.restore(&trip.lights);
        GString::new()
    }

    /// Xóa chuyến đang lưu: đã tới đích, hoặc người chơi bắt đầu chuyến khác.
    #[func]
    fn forget(&mut self) -> GString {
        self.found = None;
        answer(
            self.store
                .as_mut()
                .map_or(Ok(()), |s| s.forget().map_err(SaveError::from)),
        )
    }

    /// `restore` không được: cất các file sang tên `trip.broken-*.json` để lần sau không vấp lại.
    #[func]
    fn reject(&mut self) {
        self.found = None;
        if let Some(store) = &mut self.store {
            store.reject();
        }
    }

    /// Chờ lần ghi nền xong.
    #[func]
    fn flush(&mut self) -> GString {
        answer(self.store.as_mut().map_or(Ok(()), TripStore::wait))
    }
}

impl CarSmlTrip {
    fn find(&mut self, usable: impl Fn(&Trip) -> Result<(), String>) -> VarDictionary {
        self.found = None;
        let Some(store) = &mut self.store else {
            return VarDictionary::new();
        };
        let (trip, problems) = match store.load(usable) {
            Loaded::Nothing => (None, vec![]),
            Loaded::Trip { trip, problems } => (Some(*trip), problems),
            Loaded::Broken(problems) => (None, problems),
        };
        let problems: PackedStringArray = problems.iter().map(GString::from).collect();
        let mut out = vdict! { "problems" => &problems };
        if let Some(t) = &trip {
            out.set("route", t.route.as_str());
            out.set("station", t.station.unwrap_or(-1.0));
            out.set("vehicle", t.vehicle.as_str());
            out.set("distance_m", t.distance_m);
            out.set("seconds", t.seconds);
            out.set("saved_at", t.saved_at as i64);
            out.set("moving", t.car.state().velocity.length() > STANDING);
        }
        self.found = trip;
        out
    }
}

fn answer(result: Result<(), SaveError>) -> GString {
    result.map_or_else(|e| GString::from(&e.to_string()), |()| GString::new())
}

fn usable(trip: &Trip, road: &str, route_id: &str) -> Result<(), String> {
    if trip.road != road {
        return Err(format!("file đường '{}' không phải '{road}'", trip.road));
    }
    if !trip.route_id.is_empty() && trip.route_id != route_id {
        return Err(format!("tuyến '{}' không phải '{route_id}'", trip.route_id));
    }
    if !data_dir().join(format!("roads/{road}.json")).is_file() {
        return Err(format!("không còn file đường '{road}'"));
    }
    VehicleSim::new(read_vehicle(&trip.vehicle)?).restore(&trip.car)
}
