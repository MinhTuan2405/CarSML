//! Hình dạng của file `data/roads/*.json`. Ý nghĩa từng khóa ghi ở `data/roads/README.md`.
//! Khóa lạ là lỗi, để gõ nhầm tên thì biết ngay chứ không bị bỏ qua lặng lẽ.

use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

pub const FORMAT: &str = "carsml-roads";
pub const VERSION: u32 = 1;

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct File {
    pub format: String,
    pub version: u32,
    #[serde(default, rename = "ghi_chu")]
    _note: serde_json::Value,
    pub name: String,
    /// Độ cao mặt đất quanh đường, m.
    #[serde(default = "default_field_level")]
    pub field_level: f64,
    /// Độ bám so với nhựa khô.
    #[serde(default = "one")]
    pub grip: f64,
    pub sections: BTreeMap<String, Section>,
    pub nodes: Vec<Node>,
    pub segments: Vec<Segment>,
    #[serde(default)]
    pub parkings: Vec<Parking>,
    #[serde(default)]
    pub routes: Vec<Route>,
    /// Xe do máy lái trên cả mạng; không ghi là mạng này không tự có xe.
    pub traffic: Option<Traffic>,
    /// Vật của sân tập: ô đỗ, vạch, cọc tiêu, xe đỗ, hàng rào.
    pub yard: Option<super::yard::YardData>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Traffic {
    /// Số ô tô giữ trên mạng.
    pub cars: usize,
    /// Số xe máy giữ trên mạng; không ghi là không có.
    #[serde(default)]
    pub bikes: usize,
    /// Số người đi bộ giữ ở từng khu (`zone` của đoạn); khu không ghi thì không có ai.
    #[serde(default)]
    pub people: BTreeMap<Zone, usize>,
}

fn default_field_level() -> f64 {
    -1.5
}

fn one() -> f64 {
    1.0
}

fn yes() -> bool {
    true
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Class {
    Street,
    Ramp,
    Expressway,
}

impl Class {
    pub fn name(self) -> &'static str {
        match self {
            Self::Street => "street",
            Self::Ramp => "ramp",
            Self::Expressway => "expressway",
        }
    }
}

#[derive(Clone, Copy, Debug, Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Surface {
    #[default]
    Asphalt,
    Concrete,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Border {
    /// Hộ lan tôn sóng.
    Guardrail,
    /// Bó vỉa, có thể kèm vỉa hè.
    Kerb,
    /// Bó vỉa và vỉa hè do cảnh khu phố dựng; lõi chỉ chừa chỗ.
    Town,
    None,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum MedianKind {
    /// Dải phân cách bê tông có hai hàng hộ lan.
    Barrier,
    /// Dải phân cách bó vỉa thấp.
    Kerb,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Median {
    pub half_width: f64,
    pub kind: MedianKind,
}

/// Một bên đường, tính từ tim ra mép.
#[derive(Clone, Copy, Debug, Deserialize, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct Side {
    /// 0 là bên không có xe chạy (đường một chiều).
    pub lanes: usize,
    #[serde(default)]
    pub lane_width: f64,
    /// Dải an toàn giữa tim đường (hoặc dải phân cách) và làn trong cùng.
    #[serde(default)]
    pub inner: f64,
    /// Lề hoặc làn dừng khẩn cấp.
    #[serde(default)]
    pub shoulder: f64,
    /// Từ mép lề tới bó vỉa hoặc hộ lan.
    #[serde(default)]
    pub strip: f64,
    pub border: Border,
    #[serde(default)]
    pub sidewalk: f64,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum CenterLine {
    None,
    YellowDashed,
    YellowSolid,
    YellowDouble,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum LaneLine {
    None,
    Dashed,
    Solid,
}

/// Vạch kẻ; không ghi thì theo loại đường.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Markings {
    pub center: Option<CenterLine>,
    pub lanes: Option<LaneLine>,
    /// Vạch mép phần xe chạy.
    pub edge: Option<LaneLine>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Section {
    pub class: Class,
    #[serde(default)]
    pub surface: Surface,
    pub speed_kmh: f64,
    pub min_kmh: Option<f64>,
    pub median: Option<Median>,
    pub right: Side,
    /// Không ghi thì giống bên phải.
    pub left: Option<Side>,
    #[serde(default)]
    pub markings: Markings,
    /// Tắt khi cảnh hai bên tự có nền (khu phố), không cần mái taluy.
    #[serde(default = "yes")]
    pub verge: bool,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Node {
    pub id: String,
    /// `[x, z]`, m. Bỏ trống được khi nút là đầu một đoạn vẽ bằng `alignment`.
    pub at: Option<[f64; 2]>,
    #[serde(default)]
    pub y: f64,
    pub junction: Option<Junction>,
    /// Đường dẫn nhập vào hoặc tách ra ở nút này: `{"id đoạn": làn nó nối vào}`.
    #[serde(default)]
    pub ramps: BTreeMap<String, i32>,
    /// Chỉ cho đầu cụt: xe do máy lái vào và ra khỏi mạng ở đây.
    pub traffic: Option<NodeTraffic>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct NodeTraffic {
    /// Lượng xe so với các đầu khác; 0 là không xe nào vào hay ra ở đây.
    pub flow: f64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Junction {
    /// Bán kính bó vỉa ở góc.
    #[serde(default = "default_corner")]
    pub corner_radius: f64,
    #[serde(default)]
    pub crosswalks: bool,
    /// Ghi tay thì thay toàn bộ liên kết làn tự sinh của nút.
    pub links: Option<Vec<LaneLinkData>>,
    /// Có thì nút này có đèn tín hiệu.
    pub signals: Option<Signals>,
    /// Nút không đèn: các đoạn thuộc đường ưu tiên. Không ghi thì nhường xe đến từ bên phải.
    #[serde(default)]
    pub priority: Vec<String>,
}

/// Chu kỳ đèn của một nút, giây.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Signals {
    #[serde(default)]
    pub offset: f64,
    pub yellow: f64,
    pub all_red: f64,
    pub phases: Vec<SignalPhase>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SignalPhase {
    pub green: f64,
    /// Các đoạn được đi vào nút.
    pub arms: Vec<String>,
    /// Chỉ các hướng này; không ghi là mọi hướng, trừ hướng mà nhánh đó đã có pha riêng.
    #[serde(default)]
    pub turns: Vec<String>,
}

fn default_corner() -> f64 {
    8.0
}

impl Default for Junction {
    fn default() -> Self {
        Self {
            corner_radius: default_corner(),
            crosswalks: false,
            links: None,
            signals: None,
            priority: Vec::new(),
        }
    }
}

/// `["đoạn", làn]`: làn dương cùng chiều từ `from` tới `to` của đoạn, âm là ngược lại, 1 là làn trong cùng.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct LaneLinkData {
    pub from: (String, i32),
    pub to: (String, i32),
}

/// Đỉnh của đường gãy khúc, được vuốt tròn bằng bán kính `radius`.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Bend {
    pub at: [f64; 2],
    pub radius: f64,
    /// Chiều dài đường cong chuyển tiếp ở mỗi đầu.
    #[serde(default)]
    pub spiral: f64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Alignment {
    pub origin: Origin,
    /// Bán kính ở đầu đoạn; dương là cong phải, 0 là thẳng.
    #[serde(default)]
    pub initial_radius: f64,
    /// `[dài, bán kính ở cuối]`, độ cong đổi đều trong từng phần.
    pub parts: Vec<[f64; 2]>,
}

/// Neo: ở lý trình `s`, đường nằm tại `at` và hướng `heading_deg` (0 là hướng -Z, dương quay phải).
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Origin {
    pub s: f64,
    pub at: [f64; 2],
    #[serde(default)]
    pub heading_deg: f64,
}

/// Phần cuối của đường dẫn, chạy song song với cao tốc trước khi nhập (hoặc ngay sau khi tách).
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Lead {
    pub length: f64,
    pub radius: f64,
    #[serde(default)]
    pub spiral: f64,
}

impl Default for Lead {
    fn default() -> Self {
        Self {
            length: 50.0,
            radius: 400.0,
            spiral: 0.0,
        }
    }
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum SlotSide {
    Right,
    Left,
    Median,
}

/// Một biển trên cột. Trường nào cần thì tùy biển, xem data/signs/README.md.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SignData {
    pub code: String,
    pub value: Option<f64>,
    #[serde(default)]
    pub text: Vec<String>,
    /// Từng hướng của biển chỉ hướng.
    #[serde(default)]
    pub groups: Vec<SignGroup>,
    /// Số hiệu đường, thí dụ `CT.01`.
    #[serde(default)]
    pub number: String,
    pub km: Option<f64>,
    pub extra: Option<ExtraSign>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SignGroup {
    pub arrow: String,
    pub lines: Vec<String>,
}

/// Biển phụ, treo ngay dưới biển chính.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ExtraSign {
    pub code: String,
    #[serde(default)]
    pub text: String,
}

/// Chỗ dành cho biển, đèn, camera. Ở đây chỉ giữ chỗ; vật do phần khác dựng.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Slot {
    pub id: String,
    pub kind: String,
    pub s: f64,
    pub side: SlotSide,
    /// Cách bó vỉa hoặc hộ lan bao nhiêu mét về phía ngoài đường.
    #[serde(default = "default_slot_offset")]
    pub offset: f64,
    /// 1: quay về xe chạy `from` → `to`; -1: ngược lại. Không ghi thì theo bên đường.
    pub direction: Option<i32>,
    /// Các biển trên cột này, từ trên xuống.
    #[serde(default)]
    pub signs: Vec<SignData>,
    /// Cỡ biển và kiểu đặt khác với mặc định của loại đường và của biển.
    pub size: Option<String>,
    pub mount: Option<String>,
}

fn default_slot_offset() -> f64 {
    0.8
}

/// Cảnh hai bên một đoạn đường.
#[derive(Clone, Copy, Debug, Default, Deserialize, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Zone {
    /// Phố trung tâm, nhiều cửa hàng.
    TrungTam,
    /// Khu dân cư.
    DanCu,
    /// Ven đô: nhà thấp, thưa.
    VenDo,
    /// Ngoại thành: nhà lẻ, ruộng, chuối, tre.
    NgoaiThanh,
    /// Đồng trống hai bên cao tốc.
    #[default]
    DongTrong,
}

impl Zone {
    pub fn name(self) -> &'static str {
        match self {
            Self::TrungTam => "trung_tam",
            Self::DanCu => "dan_cu",
            Self::VenDo => "ven_do",
            Self::NgoaiThanh => "ngoai_thanh",
            Self::DongTrong => "dong_trong",
        }
    }
}

/// Khoảng đường đi trên cầu: có dầm, trụ, mố, không có mái taluy.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Bridge {
    /// Lý trình hai mố cầu.
    pub s: [f64; 2],
    /// Lý trình các hàng trụ.
    #[serde(default)]
    pub piers: Vec<f64>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Segment {
    pub id: String,
    #[serde(default)]
    pub name: String,
    pub from: String,
    pub to: String,
    pub section: String,
    /// Cảnh hai bên.
    #[serde(default)]
    pub zone: Zone,
    #[serde(default)]
    pub bridges: Vec<Bridge>,
    #[serde(default)]
    pub points: Vec<Bend>,
    pub alignment: Option<Alignment>,
    /// `[lý trình, cao độ]` hoặc `[lý trình, cao độ, độ dốc %]`; hai đầu lấy cao độ của nút.
    #[serde(default)]
    pub profile: Vec<Vec<f64>>,
    pub speed_kmh: Option<f64>,
    /// `[lý trình, km/h]`: từ lý trình đó trở đi đổi giới hạn tốc độ.
    #[serde(default)]
    pub speeds: Vec<[f64; 2]>,
    /// Chiều dài vuốt khi mặt cắt đổi ở nút.
    pub taper: Option<f64>,
    pub lead: Option<Lead>,
    #[serde(default)]
    pub slots: Vec<Slot>,
}

/// Bãi đỗ một hàng, nằm sát mép ngoài của đoạn đường.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Parking {
    pub id: String,
    #[serde(default)]
    pub name: String,
    pub segment: String,
    #[serde(default = "right")]
    pub side: SlotSide,
    /// Lý trình đầu và cuối bãi.
    pub s: [f64; 2],
    /// Lý trình đầu và cuối cổng, nằm trong bãi.
    pub gate: [f64; 2],
    #[serde(default = "default_depth")]
    pub depth: f64,
    #[serde(default = "default_stall")]
    pub stall: [f64; 2],
}

fn right() -> SlotSide {
    SlotSide::Right
}

fn default_depth() -> f64 {
    12.0
}

fn default_stall() -> [f64; 2] {
    [2.5, 5.2]
}

/// Một chỗ trên tuyến đi: số là lý trình dọc tuyến, `["đoạn", s]` là lý trình trong đoạn.
#[derive(Clone, Debug, Deserialize)]
#[serde(untagged)]
pub enum At {
    Along(f64),
    On(String, f64),
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Route {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub destination: String,
    #[serde(default)]
    pub start_name: String,
    pub difficulty: Option<Difficulty>,
    #[serde(default)]
    pub status: String,
    /// Dãy đoạn; dấu trừ ở đầu tên là đi ngược chiều `from` → `to`.
    pub segments: Vec<String>,
    /// Bỏ trống khi có `start_stall`.
    pub start: Option<At>,
    /// `["bãi đỗ", số ô]`, đếm từ 0: xe đứng sẵn trong ô đỗ.
    pub start_stall: Option<(String, usize)>,
    #[serde(default = "first_lane")]
    pub start_lane: usize,
    pub finish: At,
    /// Ra khỏi khoảng này thì trò chơi đưa xe về điểm đầu.
    pub limits: Option<(At, At)>,
    #[serde(default)]
    pub first_km: i32,
    #[serde(default)]
    pub gantries: Vec<Gantry>,
    #[serde(default)]
    pub boards: Vec<Board>,
    #[serde(default)]
    pub traffic: Vec<TrafficCar>,
    /// Tuyến khác trong file mà xe giao thông chạy dọc theo; bỏ trống là chính tuyến này.
    pub traffic_route: Option<String>,
    /// Đường của xe giao thông hay của bài thử: không hiện ở màn hình chọn tuyến.
    #[serde(default)]
    pub internal: bool,
    pub about: Option<About>,
}

/// Hồ sơ của một tuyến (mục 14 của đề bài). Chiều dài lấy từ hình học.
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct About {
    pub end_name: String,
    /// Thời gian ước tính, phút.
    pub minutes: f64,
    pub road_types: Vec<String>,
    pub directions: Vec<String>,
    pub weather: Vec<String>,
    pub traffic_note: String,
    pub map_version: String,
    pub data_source: String,
    pub validation_status: String,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Difficulty {
    Easy,
    Medium,
    Hard,
}

fn first_lane() -> usize {
    1
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Gantry {
    pub at: At,
    pub text: String,
    #[serde(default)]
    pub arrow: bool,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Board {
    pub at: At,
    pub text: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct TrafficCar {
    pub model: String,
    pub lane: i32,
    /// Cách điểm đầu, m.
    pub ahead: f64,
    pub kmh: f64,
}
