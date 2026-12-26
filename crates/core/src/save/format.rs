//! Khuôn file lưu: JSON gồm `kind`, `version`, `checksum` và phần `trip`. Mã kiểm là SHA-256 tính trên đúng phần chữ của `trip` đã
//! ghi, nên không phụ thuộc cách in số của thư viện JSON ở các bản sau.

use super::{SaveError, Trip};
use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

const KIND: &str = "carsml-trip";
/// Phiên bản định dạng đang ghi.
pub const VERSION: u32 = 2;

type Migration = fn(&mut Value) -> Result<(), String>;

/// `MIGRATIONS[n]` đổi nội dung phiên bản n thành n + 1.
const MIGRATIONS: [Migration; VERSION as usize] = [from_0, from_1];

#[derive(Deserialize)]
struct Header {
    kind: String,
    version: u32,
}

#[derive(Serialize, Deserialize)]
struct File<'a> {
    kind: String,
    version: u32,
    checksum: String,
    #[serde(borrow)]
    trip: &'a RawValue,
}

pub fn encode(trip: &Trip) -> Result<String, SaveError> {
    let bad = |e: serde_json::Error| SaveError::Damaged(e.to_string());
    // Không xuống dòng: riêng dòng xe đã có hàng chục nghìn số.
    let body = serde_json::to_string(trip).map_err(bad)?;
    let raw = RawValue::from_string(body).map_err(bad)?;
    let text = seal(VERSION, &raw).map_err(bad)?;
    // JSON không ghi được NaN hay vô cực: đọc thử lại để một trạng thái như vậy không bao giờ thay file đang tốt.
    decode(&text)?;
    Ok(text)
}

fn seal(version: u32, trip: &RawValue) -> serde_json::Result<String> {
    let file = File {
        kind: KIND.into(),
        version,
        checksum: checksum(version, trip.get()),
        trip,
    };
    Ok(serde_json::to_string_pretty(&file)? + "\n")
}

fn checksum(version: u32, trip: &str) -> String {
    let hash = Sha256::new()
        .chain_update(format!("{KIND} {version}\n"))
        .chain_update(trip)
        .finalize();
    hash.iter().map(|b| format!("{b:02x}")).collect()
}

pub fn decode(text: &str) -> Result<Trip, SaveError> {
    let bad = |e: serde_json::Error| SaveError::Damaged(e.to_string());
    let header: Header = serde_json::from_str(text).map_err(bad)?;
    if header.kind != KIND {
        return Err(SaveError::Damaged(format!("loại file '{}'", header.kind)));
    }
    // Xét trước mã kiểm: bản mới hơn có thể đổi cả cách tính mã.
    if header.version > VERSION {
        return Err(SaveError::Newer(header.version));
    }
    let file: File = serde_json::from_str(text).map_err(bad)?;
    if file.checksum != checksum(file.version, file.trip.get()) {
        return Err(SaveError::Damaged("sai mã kiểm".into()));
    }
    if file.version == VERSION {
        return serde_json::from_str(file.trip.get()).map_err(bad);
    }
    let mut value = serde_json::from_str(file.trip.get()).map_err(bad)?;
    for step in &MIGRATIONS[file.version as usize..] {
        step(&mut value).map_err(SaveError::Damaged)?;
    }
    serde_json::from_value(value).map_err(bad)
}

/// Phiên bản 0 là bản giả định, chưa bản phát hành nào ghi: quãng đường tính bằng km và chưa có tên tuyến. Nó giữ cho khung chuyển
/// đổi luôn được test chạy qua.
fn from_0(trip: &mut Value) -> Result<(), String> {
    let map = trip.as_object_mut().ok_or("trip không phải đối tượng")?;
    let km = map
        .remove("km")
        .and_then(|v| v.as_f64())
        .ok_or("thiếu km")?;
    let road = map.get("road").cloned().ok_or("thiếu road")?;
    map.insert("distance_m".into(), json!(km * 1000.0));
    map.insert("route".into(), road);
    Ok(())
}

/// Bản 0.3 chưa lưu dòng xe: mở lại thì xe được rải lại quanh người chơi, như bản đó vẫn làm.
fn from_1(trip: &mut Value) -> Result<(), String> {
    let map = trip.as_object_mut().ok_or("trip không phải đối tượng")?;
    map.insert("traffic".into(), Value::Null);
    Ok(())
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;
    use crate::lights::{CarLights, Side};
    use crate::vehicle::{VehicleSim, VehicleSpec};

    pub fn trip(distance_m: f64) -> Trip {
        let spec =
            VehicleSpec::from_toml(include_str!("../../../../data/vehicles/sedan_d.toml")).unwrap();
        let mut lights = CarLights::new();
        lights.press_turn(Side::Left);
        Trip {
            game_version: "0.3.0".into(),
            saved_at: 1_800_000_000,
            road: "cao_toc_mau".into(),
            route: "Cao tốc mẫu".into(),
            route_id: "cao_toc_mau".into(),
            station: Some(812.5),
            segments: vec!["pho_dong".into(), "-pho_vong".into()],
            vehicle: "sedan_d".into(),
            seconds: 12.5,
            distance_m,
            signal_seconds: Some(431.25),
            density: "dong".into(),
            car: VehicleSim::new(spec).snapshot(),
            lights,
            traffic: None,
        }
    }

    pub fn sealed(version: u32, trip: &Value) -> String {
        seal(version, &serde_json::value::to_raw_value(trip).unwrap()).unwrap()
    }

    #[test]
    fn round_trip_is_exact() {
        let before = trip(0.1 + 0.2);
        let after = decode(&encode(&before).unwrap()).unwrap();
        assert_eq!(after.distance_m.to_bits(), before.distance_m.to_bits());
        assert_eq!(after.car, before.car);
        assert_eq!(after.route, before.route);
        assert_eq!(after.route_id, before.route_id);
        assert_eq!(after.station, before.station);
        assert_eq!(after.signal_seconds, before.signal_seconds);
        assert_eq!(after.segments, before.segments);
        assert_eq!(after.density, "dong");
        assert_eq!(after.lights.turn(), Some(Side::Left));
    }

    #[test]
    fn version_0_is_migrated() {
        let mut old = serde_json::to_value(trip(0.0)).unwrap();
        let map = old.as_object_mut().unwrap();
        map.remove("distance_m");
        map.remove("route");
        map.insert("km".into(), json!(1.25));
        let new = decode(&sealed(0, &old)).unwrap();
        assert_eq!(
            (new.distance_m, new.route.as_str()),
            (1250.0, "cao_toc_mau")
        );
        old.as_object_mut().unwrap().remove("km");
        assert!(matches!(
            decode(&sealed(0, &old)),
            Err(SaveError::Damaged(_))
        ));
    }

    #[test]
    fn newer_version_is_refused_and_unknown_fields_are_not() {
        let text = r#"{"kind": "carsml-trip", "version": 3, "la": 1}"#;
        assert!(matches!(decode(text), Err(SaveError::Newer(3))));
        let mut value = serde_json::to_value(trip(3.0)).unwrap();
        value["phat_nguoi"] = json!([1, 2]);
        assert_eq!(decode(&sealed(VERSION, &value)).unwrap().distance_m, 3.0);
    }

    #[test]
    fn file_without_route_id_and_station_is_still_read() {
        let mut old = serde_json::to_value(trip(3.0)).unwrap();
        let map = old.as_object_mut().unwrap();
        map.remove("route_id");
        map.remove("station");
        map.remove("signal_seconds");
        map.remove("segments");
        map.remove("density");
        map.remove("traffic");
        let new = decode(&sealed(1, &old)).unwrap();
        assert!(new.traffic.is_none());
        assert_eq!((new.route_id.as_str(), new.station), ("", None));
        assert_eq!((new.signal_seconds, new.density.as_str()), (None, ""));
    }

    #[test]
    fn any_change_is_noticed() {
        let text = encode(&trip(1234.5)).unwrap();
        for changed in [
            text.replace("1234.5", "1234.6"),
            text.replace("\"version\": 2", "\"version\": 1"),
            text.replace(KIND, "khac"),
            text[..text.len() / 2].to_owned(),
            String::new(),
            "null".into(),
            "không phải json".into(),
        ] {
            assert!(matches!(decode(&changed), Err(SaveError::Damaged(_))));
        }
    }

    #[test]
    fn state_that_json_cannot_hold_is_not_written() {
        assert!(encode(&trip(f64::NAN)).is_err());
    }
}
