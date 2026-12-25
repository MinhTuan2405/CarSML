//! Mạng đường: đọc và kiểm `data/roads/*.json`, dựng hình học, đồ thị làn, định vị, tìm đường và sinh lưới.
//!
//! Định dạng file ghi ở `data/roads/README.md`. Dùng: `Network::from_json(văn bản)`, rồi `locate`, `next_lanes`,
//! `shortest`, `route`, `mesh::build`.

mod build;
mod check;
pub mod curve;
pub mod data;
pub mod guidance;
mod lanes;
mod lines;
pub mod markings;
pub mod mesh;
mod network;
mod place;
mod route;
mod shape;
mod signs;
pub mod yard;

pub use build::Problem;
pub use check::{smallest_radius, steepest_grade};
pub use data::SignData;
pub use lanes::{LaneId, Link, Neighbour, Turn, cross};
pub use network::{
    Arm, CornerFrame, Gore, JunctionShape, Network, Node, NodeKind, Parking, Segment, Spot,
    StopLine,
};
pub use place::Place;
pub use route::{Route, RouteInfo, RouteSide, RouteTable, Sign, Step, Stretch};
pub use shape::{LEFT, RIGHT, SideAt};
pub use signs::SignalHead;
