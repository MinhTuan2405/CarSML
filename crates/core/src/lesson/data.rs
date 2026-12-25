//! Định dạng một bài tập.

use serde::Deserialize;

const FORMAT: &str = "carsml-lesson";
const VERSION: u32 = 1;

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Lesson {
    format: String,
    version: u32,
    pub id: String,
    /// Thứ tự trong danh sách.
    pub order: u32,
    pub title: String,
    pub description: String,
    pub objective: String,
    /// File mạng đường và tuyến mà bài diễn ra.
    pub road: String,
    pub route: String,
    pub vehicle: Vehicle,
    pub spawn: Place,
    /// Chỗ xe về khi tập lại; không ghi là `spawn`.
    pub restart: Option<Place>,
    pub initial: Initial,
    /// Ô cần tô khung để người tập thấy đích.
    pub target: Option<String>,
    /// Các chặng phải qua đúng thứ tự.
    #[serde(default)]
    pub course: Vec<Leg>,
    /// Đạt khi mọi điều này cùng đúng.
    pub success: Vec<Goal>,
    /// Trượt khi một điều này xảy ra.
    pub failure: Vec<Limit>,
    pub steps: Vec<Step>,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Gearbox {
    Auto,
    Manual,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Vehicle {
    pub gearbox: Gearbox,
    #[serde(default)]
    pub aids: Aids,
}

/// Hỗ trợ người lái dùng trong bài, bất kể cài đặt của người chơi.
#[derive(Clone, Copy, Debug, Default, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields, default)]
pub struct Aids {
    pub auto_clutch: bool,
    pub auto_start: bool,
    pub anti_stall: bool,
    pub hill_start: bool,
    pub simple_gearbox: bool,
}

#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Initial {
    pub engine: Engine,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Engine {
    Off,
    Running,
}

/// Giữa thân xe ở `at` (x, z), đầu xe theo `heading_deg`: 0 là -Z, dương là quay phải.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Place {
    pub at: [f64; 2],
    #[serde(default)]
    pub heading_deg: f64,
}

/// Một chặng: đi qua cổng theo chiều của nó, đầu xe hướng tới; hoặc dừng hẳn trong một ô.
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum Leg {
    Gate(String),
    Stop { area: String, seconds: f64 },
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum InGear {
    Reverse,
    Neutral,
    Forward,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case", deny_unknown_fields)]
pub enum Goal {
    /// Bốn góc thân xe nằm trong ô, đầu xe lệch hướng ô không quá `angle_deg`.
    InStall {
        stall: String,
        angle_deg: f64,
    },
    /// Đứng yên liền chừng này giây.
    Still {
        seconds: f64,
    },
    /// Ở P, kéo phanh tay, hoặc phanh đỗ đang giữ.
    Parked {},
    EngineRunning {},
    /// Đang gài số.
    Gear {
        is: InGear,
    },
    /// Đã xong `legs` chặng đầu của `course`; không ghi là xong hết.
    Course {
        legs: Option<usize>,
    },
    /// Giữa thân xe cách `at` không quá `radius`.
    Near {
        at: [f64; 2],
        radius: f64,
    },
}

#[derive(Clone, Debug, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case", deny_unknown_fields)]
pub enum Limit {
    TouchCone {},
    /// Thân xe đè lên một trong các vạch.
    TouchLine {
        lines: Vec<String>,
    },
    /// Chạm xe đang đỗ.
    Hit {},
    /// Trôi ngược quá chừng này khi không ở số lùi.
    Rollback {
        cm: f64,
    },
    /// Chết máy quá `most` lần.
    Stalls {
        most: u32,
    },
    Time {
        seconds: f64,
    },
    /// Đổi giữa tiến và lùi quá `most` lần.
    DirectionChanges {
        most: u32,
    },
    /// Giữa thân xe ra khỏi khung [x nhỏ, z nhỏ, x lớn, z lớn].
    Outside {
        area: [f64; 4],
    },
    /// Đã đỗ (đứng yên `seconds` giây, `Parked`) ở quanh ô mà chưa nằm gọn trong ô hoặc còn chéo.
    ParkedBadly {
        stall: String,
        angle_deg: f64,
        seconds: f64,
    },
    /// Chặng sau của `course` tới trước chặng đang phải làm.
    WrongOrder {},
}

/// Một bước hướng dẫn: hiện `text` cho tới khi mọi điều trong `until` đúng. `{hành động}` trong câu được game thay bằng tên phím.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Step {
    pub text: String,
    #[serde(default)]
    pub until: Vec<Goal>,
}

impl Lesson {
    pub fn from_json(text: &str) -> Result<Self, String> {
        let lesson: Self = serde_json::from_str(text).map_err(|e| e.to_string())?;
        if lesson.format != FORMAT || lesson.version != VERSION {
            return Err(format!("cần format \"{FORMAT}\" version {VERSION}"));
        }
        if lesson.success.is_empty() || lesson.steps.is_empty() {
            return Err("bài cần ít nhất một điều kiện đạt và một bước hướng dẫn".into());
        }
        Ok(lesson)
    }

    pub fn restart(&self) -> Place {
        self.restart.unwrap_or(self.spawn)
    }
}
