//! Phần tình huống bất ngờ và xe đỗ của `CarSmlTraffic`. Điều kiện, vai diễn, từng bước ở `carsml_core::traffic::scenario`.

use crate::car_sim::{data_dir, read_vehicle, to_godot};
use crate::traffic::CarSmlTraffic;
use carsml_core::traffic::Traffic;
use carsml_core::traffic::scenario::margin::usable_brake;
use carsml_core::traffic::scenario::{Actor, Book};
use carsml_core::traffic::walkers::ways::Post;
use godot::prelude::*;

/// Xe của người chơi: bản số sàn chỉ khác hộp số nên phanh như nhau.
const VEHICLE: &str = "sedan_d";

/// Đọc `data/scenarios/<mạng>.json` nếu có và đưa vào lõi; trả các xe đỗ, để vỉa hè chừa chỗ.
pub(crate) fn open(road: &str, traffic: &mut Traffic) -> Result<Vec<Post>, String> {
    let path = data_dir().join("scenarios").join(format!("{road}.json"));
    if road.is_empty() || !path.exists() {
        return Ok(Vec::new());
    }
    let text =
        std::fs::read_to_string(&path).map_err(|e| format!("không đọc được {path:?}: {e}"))?;
    let book =
        Book::read(&text, &traffic.net, &traffic.spec).map_err(|e| format!("{path:?}: {e}"))?;
    let posts = book.posts();
    traffic.open_scenarios(book.into(), usable_brake(&read_vehicle(VEHICLE)?));
    Ok(posts)
}

fn number(i: i64) -> usize {
    usize::try_from(i).unwrap_or(usize::MAX)
}

#[godot_api(secondary)]
impl CarSmlTraffic {
    /// Mọi cách diễn ra của mạng đang mở: `id` (mã đầy đủ `tình huống/cách`), `scenario`, `name`, `places` (số chỗ). Mạng không có file thì rỗng.
    #[func]
    fn scenarios(&self) -> Array<VarDictionary> {
        let book = self.traffic.as_ref().and_then(|t| t.scenario_book());
        let cases = book.iter().flat_map(|b| &b.cases);
        cases
            .map(|c| vdict! { "id" => c.id.as_str(), "scenario" => c.scenario.as_str(), "name" => c.name.as_str(), "places" => c.places.len() as i64 })
            .collect()
    }

    /// Bật tắt tình huống tự xảy ra. Cái đang diễn vẫn đi tới hết.
    #[func]
    fn set_scenarios(&mut self, on: bool) {
        if let Some(t) = &mut self.traffic {
            t.set_scenarios(on);
        }
    }

    /// Tình huống có đang được tự xảy ra không.
    #[func]
    fn scenarios_on(&self) -> bool {
        self.traffic
            .as_ref()
            .is_some_and(|t| t.scenario_book().is_some() && t.scenarios_on())
    }

    /// Xi nhan của người chơi: -1 trái, 1 phải.
    #[func]
    fn set_player_signal(&mut self, signal: i32) {
        if let Some(t) = &mut self.traffic {
            t.set_player_signal(signal);
        }
    }

    /// Người chơi nên bắt đầu ở đâu để gặp tình huống `id` (mã tình huống hay mã đầy đủ): `case`, `place`, `at` (tim làn), `speed` (m/s). `pick` chọn một trong
    /// mọi cách và mọi chỗ của mã ấy, quay vòng. Rỗng là không có mã đó.
    #[func]
    fn scenario_start(&self, id: GString, pick: i64) -> VarDictionary {
        let found = || {
            let t = self.traffic.as_ref()?;
            let book = t.scenario_book()?;
            let cases = book.find(&id.to_string());
            let each = |c: usize| (0..book.cases[c].places.len()).map(move |p| (c, p));
            let all: Vec<(usize, usize)> = cases.into_iter().flat_map(each).collect();
            let (case, place) = *all.get(pick.rem_euclid(all.len().max(1) as i64) as usize)?;
            let (path, u, speed) = t.scenario_start(case, place)?;
            let curve = &t.map.paths[path].curve;
            let basis = Basis::from_axis_angle(Vector3::UP, -curve.heading(u) as f32);
            let at = Transform3D::new(basis, to_godot(curve.point(u)));
            Some(
                vdict! { "case" => case as i64, "place" => place as i64, "at" => at, "speed" => speed },
            )
        };
        found().unwrap_or_default()
    }

    /// Thay cho `populate`: rải xe và dựng sẵn vai của tình huống quanh người chơi đang ở `scenario_start`. False là không dựng được.
    #[func]
    fn rehearse(&mut self, case: i64, place: i64) -> bool {
        let player = self.player;
        let Some((t, player)) = self.with_sidewalks().zip(player) else {
            return false;
        };
        let done = t.rehearse(number(case), number(place), player);
        self.remember();
        self.advance_lamps(0.0);
        done
    }

    /// Tình huống đang diễn hay đang chờ: `id`, `place`, `playing` (đã bắt đầu), `cars`, `people` (id các vai). Rỗng là không có.
    #[func]
    fn scenario(&self) -> VarDictionary {
        let Some(t) = &self.traffic else {
            return VarDictionary::new();
        };
        let Some((run, book)) = t.scenario().zip(t.scenario_book()) else {
            return VarDictionary::new();
        };
        let (mut cars, mut people) = (PackedInt32Array::new(), PackedInt32Array::new());
        for actor in run.actors.iter().flatten() {
            match actor {
                Actor::Car(id) => cars.push(*id as i32),
                Actor::Person(id) => people.push(*id as i32),
            }
        }
        vdict! {
            "id" => book.cases[run.case].id.as_str(), "place" => run.place as i64, "playing" => run.began.is_some(),
            "cars" => &cars, "people" => &people,
        }
    }

    /// Các xe đỗ trên vỉa hè: `id`, `kind` (số thứ tự trong `kinds`), `at`.
    #[func]
    fn parked(&self) -> Array<VarDictionary> {
        let book = self.traffic.as_ref().and_then(|t| t.scenario_book());
        let parked = book.iter().flat_map(|b| &b.parked);
        parked
            .map(|p| {
                let basis = Basis::from_axis_angle(Vector3::UP, -p.body.heading as f32);
                let at = Transform3D::new(basis, to_godot(p.body.at));
                vdict! { "id" => p.id.as_str(), "kind" => p.kind as i64, "at" => at }
            })
            .collect()
    }

    /// Dấu của mọi chỗ xe và người lúc này; hai lượt giống nhau thì bằng nhau. Cho bài thử.
    #[func]
    fn print_of_everything(&self) -> i64 {
        let Some(t) = &self.traffic else { return 0 };
        let cars = t.cars().iter().map(|c| t.body(c).at);
        let all = cars.chain(t.walkers().iter().map(|w| w.at));
        let mix = |h: u64, p: carsml_core::vehicle::Vec3| {
            (h ^ p.x.to_bits() ^ p.z.to_bits().rotate_left(21)).wrapping_mul(0x0100_0000_01b3)
        };
        all.fold(7, mix) as i64
    }
}
