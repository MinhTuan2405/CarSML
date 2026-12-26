//! `CarSmlTrip`: lưu và nạp lại chuyến đang chạy, nhìn từ GDScript. Định dạng và cách ghi an toàn nằm ở `carsml_core::save`.

use crate::car_lights::CarLights;
use crate::car_sim::{CarSim, data_dir, read_vehicle};
use crate::traffic::CarSmlTraffic;
use carsml_core::road::Network;
use carsml_core::save::{Loaded, SaveError, Trip, TripStore};
use carsml_core::traffic::Traffic;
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
    /// mở: chuyến ở chỗ khác, hay dùng xe không còn trong `data/`, coi như không dùng được. `road` rỗng: chưa mở cảnh nào, nhận chuyến ở mọi file đường còn có tuyến đó. Trả `problems` (lý do các file bị bỏ), và khi có chuyến thì thêm
    /// `road`, `route_id`, `segments` (các đoạn đang đi khi khác tuyến trong file), `route`, `station` (lý trình lúc lưu, âm là không biết), `vehicle`, `distance_m`, `seconds`, `signal_seconds`, `density` (mức mật độ giao thông, rỗng là file cũ), `saved_at` (giây Unix), `position` (xe đứng ở đâu), `moving` (lúc lưu xe đang chạy).
    #[func]
    fn look(&mut self, road: GString, route_id: GString) -> VarDictionary {
        self.found = None;
        let Some(store) = &mut self.store else {
            return VarDictionary::new();
        };
        let (road, route_id) = (road.to_string(), route_id.to_string());
        let (trip, problems) = match store.load(|trip| usable(trip, &road, &route_id)) {
            Loaded::Nothing => (None, vec![]),
            Loaded::Trip { trip, problems } => (Some(*trip), problems),
            Loaded::Broken(problems) => (None, problems),
        };
        let problems: PackedStringArray = problems.iter().map(GString::from).collect();
        let mut out = vdict! { "problems" => &problems };
        if let Some(t) = &trip {
            out.set("route", t.route.as_str());
            out.set("station", t.station.unwrap_or(-1.0));
            out.set("road", t.road.as_str());
            out.set("route_id", t.route_id.as_str());
            let segments: PackedStringArray = t.segments.iter().map(GString::from).collect();
            out.set("segments", &segments);
            out.set("vehicle", t.vehicle.as_str());
            out.set("distance_m", t.distance_m);
            out.set("seconds", t.seconds);
            out.set("signal_seconds", t.signal_seconds.unwrap_or(0.0));
            out.set("density", t.density.as_str());
            out.set("saved_at", t.saved_at as i64);
            let at = t.car.state().pose.position;
            out.set(
                "position",
                Vector3::new(at.x as f32, at.y as f32, at.z as f32),
            );
            out.set("moving", t.car.state().velocity.length() > STANDING);
        }
        self.found = trip;
        out
    }

    /// Lưu trạng thái của `car` và `lights`. `about` cần `road`, `route`, `route_id`, `station`, `segments`, `vehicle`, `seconds`, `distance_m`,
    /// `signal_seconds` (đồng hồ đèn tín hiệu), `density`; có `traffic` (`CarSmlTraffic`) thì lưu cả dòng xe. `wait`: ghi xong mới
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
            segments: about
                .get("segments")
                .and_then(|v| v.try_to::<PackedStringArray>().ok())
                .map_or_else(Vec::new, |list| {
                    list.as_slice().iter().map(ToString::to_string).collect()
                }),
            vehicle: text("vehicle"),
            seconds: number("seconds"),
            distance_m: number("distance_m"),
            signal_seconds: Some(number("signal_seconds")),
            density: text("density"),
            car,
            lights: lights.bind().lights.clone(),
            traffic: about
                .get("traffic")
                .and_then(|v| v.try_to::<Gd<CarSmlTraffic>>().ok())
                .and_then(|t| t.bind().traffic.as_ref().map(Traffic::snapshot)),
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

    /// Đưa dòng xe, người đi bộ, tình huống về đúng lúc lưu. Gọi sau khi `traffic` đã mở đúng mạng và đã `populate`. Lỗi (file cũ không có, dữ liệu giao thông
    /// đã đổi) thì `traffic` giữ nguyên các xe đang có.
    #[func]
    fn restore_traffic(&mut self, mut traffic: Gd<CarSmlTraffic>) -> GString {
        let Some(saved) = self.found.as_ref().and_then(|t| t.traffic.as_ref()) else {
            return "file lưu không có dòng xe".into();
        };
        match traffic.bind_mut().resume(saved) {
            Ok(()) => GString::new(),
            Err(e) => (&e).into(),
        }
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

fn answer(result: Result<(), SaveError>) -> GString {
    result.map_or_else(|e| GString::from(&e.to_string()), |()| GString::new())
}

fn usable(trip: &Trip, road: &str, route_id: &str) -> Result<(), String> {
    let any = road.is_empty();
    if !any && trip.road != road {
        return Err(format!("file đường '{}' không phải '{road}'", trip.road));
    }
    if !any && !trip.route_id.is_empty() && trip.route_id != route_id {
        return Err(format!("tuyến '{}' không phải '{route_id}'", trip.route_id));
    }
    let road = &trip.road;
    let Ok(text) = std::fs::read_to_string(data_dir().join(format!("roads/{road}.json"))) else {
        return Err(format!("không còn file đường '{road}'"));
    };
    if any {
        // Cảnh sắp mở theo chuyến này, nên file đường phải dựng được và còn tuyến đó.
        let net = Network::from_json(&text).map_err(|_| format!("file đường '{road}' có lỗi"))?;
        if !trip.route_id.is_empty() && net.routes.iter().all(|r| r.id != trip.route_id) {
            return Err(format!("không còn tuyến '{}'", trip.route_id));
        }
    }
    VehicleSim::new(read_vehicle(&trip.vehicle)?).restore(&trip.car)
}
