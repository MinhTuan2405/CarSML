//! Bài tập lái: đọc bài từ `data/lessons/*.json`, theo dõi xe từng nhịp và kết luận đạt hay trượt, vì điều gì, ở đâu.
//! Thuần dữ liệu và tất định: cùng chuỗi `Observation` thì cùng kết quả. Định dạng file ở `data/lessons/README.md`.
//!
//! Ngưỡng trong các bài là số `[ước]` để tập, không phải thang điểm sát hạch.

mod data;
mod geometry;
mod session;

pub use data::{Aids, Engine, Gearbox, Goal, InGear, Leg, Lesson, Limit, Place, Step};
pub use geometry::{Body, Part};
pub use session::{Fault, FaultKind, Observation, Session, Status};
