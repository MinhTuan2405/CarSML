//! Đọc và kiểm `data/scenarios/<mạng>.json`. Định dạng giải thích ở data/scenarios/README.md.

use crate::road::curve::heading_of;
use crate::road::data::Border;
use crate::road::{LEFT, LaneId, Network, RIGHT};
use crate::traffic::body::Body;
use crate::traffic::spec::Spec;
use crate::traffic::walkers::ways::Post;
use serde::Deserialize;
use std::collections::BTreeMap;

/// Không tình huống nào được khai ít hơn chừng này giây từ dấu hiệu đầu tiên tới lúc phải phanh `[ước]`: người lái không chờ sẵn mất khoảng 1 tới 1,5 giây
/// để nhận ra và nhấc chân sang phanh. Số của dự án, không lấy từ văn bản nào.
pub const LEAST_REACTION: f64 = 1.5;
/// Hai tình huống cách nhau ít nhất chừng này giây lái, dù file khai ít hơn.
const LEAST_APART: f64 = 120.0;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct File {
    version: u32,
    #[serde(default, rename = "ghi_chu")]
    _note: String,
    rhythm: Rhythm,
    #[serde(default)]
    parked: Vec<ParkedEntry>,
    scenarios: Vec<ScenarioEntry>,
}

/// Bao lâu có một tình huống khi chơi bình thường, giây lái.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Rhythm {
    /// Từ lúc bắt đầu chuyến tới tình huống đầu tiên.
    pub first: f64,
    /// Từ lúc một tình huống xong tới lúc tình huống kế được xét.
    pub apart: f64,
    /// Cùng một tình huống thì phải cách nhau ít nhất chừng này, kể từ lúc nó xong.
    pub again: f64,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ParkedEntry {
    id: String,
    model: String,
    segment: String,
    side: SideName,
    s: f64,
    /// Từ bó vỉa tới sườn xe, m.
    from_kerb: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
enum SideName {
    Left,
    Right,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ScenarioEntry {
    id: String,
    name: String,
    cases: Vec<CaseEntry>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CaseEntry {
    id: String,
    places: Vec<PlaceEntry>,
    trigger: Trigger,
    roles: BTreeMap<String, Role>,
    reaction: f64,
    #[serde(default)]
    within: Option<f64>,
    /// Mỗi bước là `at`, `who` và các khóa của `Do`.
    steps: Vec<serde_json::Map<String, serde_json::Value>>,
    end: End,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PlaceEntry {
    segment: String,
    lane: i32,
    #[serde(default)]
    s: Option<[f64; 2]>,
    /// Lý trình chỗ người bước xuống, và xe đỗ che người đó.
    #[serde(default)]
    at: Option<f64>,
    #[serde(default)]
    cover: Option<String>,
}

/// Điều kiện để bắt đầu, ngoài chỗ và vai diễn.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Trigger {
    /// Tốc độ người chơi, km/h.
    pub speed_kmh: [f64; 2],
    /// Mỗi lần người chơi tới chỗ này thì có chừng này phần xảy ra.
    pub chance: f64,
    /// Chỉ sau chừng này giây kể từ lúc bắt đầu chuyến.
    #[serde(default)]
    pub after: f64,
    /// Chỉ khi người chơi vừa làm việc này.
    #[serde(default)]
    pub action: Option<Action>,
    /// Không có ô tô nào giữa người chơi và chỗ xảy ra.
    #[serde(default)]
    pub clear_ahead: bool,
    /// Chưa có: thời tiết là việc của v0.7. Khóa giữ chỗ trong định dạng, ghi gì khác `null` thì báo lỗi.
    #[serde(default)]
    weather: Option<serde_json::Value>,
}

/// Việc người chơi vừa làm.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Action {
    SignalLeft,
    SignalRight,
    ChangeLane,
    Brake,
}

/// Ai đóng vai này. Xe luôn lấy từ dòng xe đang chạy; người thì hiện ra sau xe đỗ khi người chơi còn xa.
#[derive(Clone, Copy, Debug, PartialEq, Deserialize)]
#[serde(tag = "take", rename_all = "snake_case", deny_unknown_fields)]
pub enum Role {
    /// Ô tô ngay trước người chơi, cùng làn, cách mũi xe `gap` mét.
    CarAhead { gap: [f64; 2] },
    /// Ô tô ở làn bên, đuôi cách mũi xe người chơi `gap` mét về phía trước.
    CarBeside { gap: [f64; 2] },
    /// Xe máy đang đi sát lề phía trước, bên phải đường đi của người chơi.
    BikeAtKerb { gap: [f64; 2] },
    /// Người đứng trên vỉa hè bên phải, khuất sau xe đỗ của chỗ này.
    Person {},
}

impl Role {
    pub fn is_person(&self) -> bool {
        matches!(self, Self::Person {})
    }
}

/// Một việc vai diễn làm.
#[derive(Clone, Copy, Debug, PartialEq, Deserialize)]
#[serde(tag = "do", rename_all = "snake_case", deny_unknown_fields)]
pub enum Do {
    /// Bật xi nhan về phía người chơi.
    Signal {},
    /// Bật đèn báo nguy: hai xi nhan cùng nháy.
    Hazard {},
    /// Phanh `rate` m/s² tới khi còn `share` phần tốc độ của người chơi lúc bắt đầu (0 là dừng hẳn), rồi giữ mức đó.
    Brake { rate: f64, share: f64 },
    /// Tạt vào làn người chơi, mất `seconds` giây.
    CutIn { seconds: f64 },
    /// Thôi vai diễn: chạy tiếp như xe thường.
    Go {},
    /// Bước xuống lòng đường, dừng cách bó vỉa `beyond` mét.
    Walk { beyond: f64, speed: f64 },
    /// Quay lại vỉa hè.
    Back { speed: f64 },
    /// Đi nốt sang bên kia đường.
    Cross { speed: f64 },
}

impl Do {
    fn is_for_people(self) -> bool {
        matches!(
            self,
            Self::Walk { .. } | Self::Back { .. } | Self::Cross { .. }
        )
    }
}

/// Khi nào thì xong, giây kể từ lúc bắt đầu.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct End {
    pub least: f64,
    pub most: f64,
    /// Chờ người chơi vượt qua vai diễn chừng này mét, nhưng không quá `most`.
    #[serde(default)]
    pub passed: Option<f64>,
}

#[derive(Clone, Debug)]
pub struct Step {
    pub at: f64,
    /// Số thứ tự trong `Case::roles`.
    pub who: usize,
    pub act: Do,
}

/// Một chỗ xảy ra, đã đổi sang số thứ tự của mạng.
#[derive(Clone, Copy, Debug)]
pub struct Place {
    pub lane: LaneId,
    /// Người chơi phải ở trong khoảng lý trình này thì mới xét.
    pub from: f64,
    pub to: f64,
    /// Lý trình chỗ người bước xuống.
    pub at: Option<f64>,
}

/// Một cách diễn ra của tình huống.
#[derive(Clone, Debug)]
pub struct Case {
    /// Mã đầy đủ: `phanh_gap/nguoi_buoc_xuong`.
    pub id: String,
    /// Mã và tên tình huống.
    pub scenario: String,
    pub name: String,
    pub places: Vec<Place>,
    pub trigger: Trigger,
    pub roles: Vec<Role>,
    /// Từ dấu hiệu đầu tiên tới lúc phải phanh: ít nhất chừng này giây, và nhiều nhất chừng này thì mới bắt đầu.
    pub reaction: f64,
    pub within: f64,
    pub steps: Vec<Step>,
    pub end: End,
}

/// Một xe đỗ trên vỉa hè: đứng yên cả chuyến, xe người chơi va vào được.
#[derive(Clone, Debug)]
pub struct Parked {
    pub id: String,
    /// Số thứ tự trong `Spec::vehicles`.
    pub kind: usize,
    pub body: Body,
}

/// Mọi tình huống và xe đỗ của một mạng đường.
#[derive(Clone, Debug)]
pub struct Book {
    pub rhythm: Rhythm,
    pub parked: Vec<Parked>,
    pub cases: Vec<Case>,
}

/// Người chơi còn cách chỗ người bước xuống trong khoảng này, m, thì chuẩn bị: xa hơn tầm người hiện ra được, gần đủ để sắp tới nơi.
const PREPARE: (f64, f64) = (170.0, 62.0);

impl Book {
    /// Lỗi trả về là mọi chỗ sai, mỗi dòng một chỗ.
    pub fn read(text: &str, net: &Network, spec: &Spec) -> Result<Self, String> {
        let file: File = serde_json::from_str(text).map_err(|e| e.to_string())?;
        let mut wrong: Vec<String> = Vec::new();
        if file.version != 1 {
            wrong.push(format!("version {} chưa đọc được", file.version));
        }
        let r = file.rhythm;
        if r.apart < LEAST_APART || r.again < r.apart || r.first < 0.0 {
            wrong.push(format!(
                "rhythm: apart phải từ {LEAST_APART} giây, again không ngắn hơn apart"
            ));
        }
        let mut parked: Vec<Parked> = Vec::new();
        for p in &file.parked {
            match park(p, net, spec) {
                Ok(_) if parked.iter().any(|q| q.id == p.id) => {
                    wrong.push(format!("parked {}: trùng mã", p.id));
                }
                Ok(p) => parked.push(p),
                Err(e) => wrong.push(format!("parked {}: {e}", p.id)),
            }
        }
        let mut cases: Vec<Case> = Vec::new();
        for s in &file.scenarios {
            for c in &s.cases {
                match case(s, c, net, &parked) {
                    Ok(c) if cases.iter().any(|q| q.id == c.id) => {
                        wrong.push(format!("{}: trùng mã", c.id));
                    }
                    Ok(c) => cases.push(c),
                    Err(e) => wrong.push(format!("{}/{}: {e}", s.id, c.id)),
                }
            }
        }
        if wrong.is_empty() {
            let rhythm = file.rhythm;
            Ok(Self {
                rhythm,
                parked,
                cases,
            })
        } else {
            Err(wrong.join("\n"))
        }
    }

    /// Các xe đỗ, để tính vỉa hè: người đi bộ đi vòng.
    pub fn posts(&self) -> Vec<Post> {
        let post = |p: &Parked| Post {
            body: p.body,
            round: 0.0,
        };
        self.parked.iter().map(post).collect()
    }

    /// Các cách diễn ra có mã này: mã tình huống thì là mọi cách của nó.
    pub fn find(&self, id: &str) -> Vec<usize> {
        let same = |c: &Case| c.id == id || c.scenario == id;
        (0..self.cases.len())
            .filter(|&i| same(&self.cases[i]))
            .collect()
    }
}

fn park(p: &ParkedEntry, net: &Network, spec: &Spec) -> Result<Parked, String> {
    let kind = spec
        .find(&p.model)
        .ok_or(format!("không có loại xe {}", p.model))?;
    let segment = net
        .segment_index(&p.segment)
        .ok_or(format!("không có đoạn {}", p.segment))?;
    let seg = &net.segments[segment];
    let (side, sign) = match p.side {
        SideName::Right => (RIGHT, 1.0),
        SideName::Left => (LEFT, -1.0),
    };
    let (half_length, half_width) = (
        spec.vehicles[kind].length / 2.0,
        spec.vehicles[kind].width / 2.0,
    );
    if p.s < half_length || p.s > seg.length() - half_length {
        return Err(format!("s = {} ở ngoài đoạn", p.s));
    }
    if seg.sides[side].own.border != Border::Town {
        return Err("bên này không có vỉa hè".into());
    }
    let at = seg.side_at(p.s, side);
    if p.from_kerb < 0.0 || at.edge + p.from_kerb + 2.0 * half_width > at.walk - 1.0 {
        return Err("xe phải nằm trọn trên vỉa hè và chừa ít nhất 1 m cho người đi".into());
    }
    let x = sign * (at.edge + p.from_kerb + half_width);
    let mut body = Body {
        at: seg.curve.at(p.s, x),
        heading: heading_of(crate::road::curve::direction(seg.curve.heading(p.s)) * sign),
        half_length,
        half_width,
    };
    body.at.y += crate::road::mesh::TOWN_KERB_HEIGHT;
    let id = p.id.clone();
    Ok(Parked { id, kind, body })
}

fn case(
    s: &ScenarioEntry,
    c: &CaseEntry,
    net: &Network,
    parked: &[Parked],
) -> Result<Case, String> {
    if c.trigger.weather.is_some() {
        return Err("weather: chưa có, thời tiết là việc của v0.7".into());
    }
    if c.reaction < LEAST_REACTION {
        return Err(format!("reaction phải từ {LEAST_REACTION} giây"));
    }
    let within = c.within.unwrap_or(f64::MAX);
    if within <= c.reaction {
        return Err("within phải lớn hơn reaction".into());
    }
    let [slow, fast] = c.trigger.speed_kmh;
    if slow >= fast || !(0.0..=1.0).contains(&c.trigger.chance) {
        return Err("speed_kmh hay chance sai".into());
    }
    let names: Vec<&String> = c.roles.keys().collect();
    let roles: Vec<Role> = c.roles.values().copied().collect();
    let count = |person: bool| roles.iter().filter(|r| r.is_person() == person).count();
    if roles.is_empty() || count(true) > 1 || count(false) > 1 {
        return Err("cần một vai xe, một vai người, hoặc mỗi thứ một".into());
    }
    let mut steps = Vec::new();
    for step in &c.steps {
        let mut step = step.clone();
        let at = step.remove("at").and_then(|v| v.as_f64());
        let at = at.filter(|t| *t >= 0.0).ok_or("steps: thiếu at")?;
        let name = step.remove("who").unwrap_or_default();
        let who = names.iter().position(|n| name.as_str() == Some(n));
        let who = who.ok_or(format!("không có vai {name}"))?;
        let act: Do = serde_json::from_value(step.into()).map_err(|e| format!("steps: {e}"))?;
        if roles[who].is_person() != act.is_for_people() {
            return Err(format!("vai {name} không làm được {act:?}"));
        }
        if steps.last().is_some_and(|b: &Step| b.at > at) {
            return Err("steps phải xếp theo at".into());
        }
        steps.push(Step { at, who, act });
    }
    let last = steps.last().ok_or("steps rỗng")?.at;
    if c.end.least < last || c.end.most < c.end.least {
        return Err("end: least phải sau bước cuối, most không nhỏ hơn least".into());
    }
    let person = count(true) == 1;
    let place = |p: &PlaceEntry| place(p, person, net, parked);
    let places = c.places.iter().map(place).collect::<Result<Vec<_>, _>>()?;
    if places.is_empty() {
        return Err("chưa khai chỗ nào".into());
    }
    Ok(Case {
        id: format!("{}/{}", s.id, c.id),
        scenario: s.id.clone(),
        name: s.name.clone(),
        places,
        trigger: c.trigger.clone(),
        roles,
        reaction: c.reaction,
        within,
        steps,
        end: c.end,
    })
}

fn place(p: &PlaceEntry, person: bool, net: &Network, parked: &[Parked]) -> Result<Place, String> {
    let segment = net
        .segment_index(&p.segment)
        .ok_or(format!("không có đoạn {}", p.segment))?;
    let lane = LaneId {
        segment,
        lane: p.lane,
    };
    if !net.lane_ids().any(|l| l == lane) {
        return Err(format!("{} không có làn {}", p.segment, p.lane));
    }
    let seg = &net.segments[segment];
    if !person {
        let [from, to] = p.s.ok_or(format!("{}: thiếu s", p.segment))?;
        if p.at.is_some() || p.cover.is_some() || from >= to || from < 0.0 || to > seg.length() {
            return Err(format!("{}: s sai, hay thừa at, cover", p.segment));
        }
        return Ok(Place {
            lane,
            from,
            to,
            at: None,
        });
    }
    let (Some(at), Some(cover), None) = (p.at, &p.cover, p.s) else {
        return Err(format!(
            "{}: vai người cần at và cover, không cần s",
            p.segment
        ));
    };
    let forward = p.lane > 0;
    if seg.lanes(1) != 1 || seg.lanes(-1) != 1 {
        return Err(format!("{}: người chỉ băng qua phố hai làn", p.segment));
    }
    // Người đi ngay sát đầu xe đỗ xa người chơi hơn, để xe che khuất tới lúc bước ra.
    let covers = parked.iter().find(|q| q.id == *cover);
    let covers = covers.ok_or(format!("không có xe đỗ {cover}"))?;
    let (s, x) = seg.curve.project(covers.body.at, 0.0, seg.length());
    let beyond = (at - s) * f64::from(p.lane.signum()) - covers.body.half_length;
    if (x > 0.0) != forward || !(0.4..=1.6).contains(&beyond) {
        return Err(format!(
            "{}: at phải cách đầu xa của xe đỗ {cover} từ 0,4 tới 1,6 m, đang là {beyond:.2}",
            p.segment
        ));
    }
    let (far, near) = PREPARE;
    let (from, to) = if forward {
        (at - far, at - near)
    } else {
        (at + near, at + far)
    };
    if to < 0.0 || from > seg.length() {
        return Err(format!(
            "{}: at quá gần đầu đoạn, không kịp chuẩn bị",
            p.segment
        ));
    }
    Ok(Place {
        lane,
        from: from.max(0.0),
        to: to.min(seg.length()),
        at: Some(at),
    })
}
