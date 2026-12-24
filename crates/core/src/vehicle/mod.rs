//! Mô phỏng một chiếc xe: thông số, lốp, truyền động, chuyển động và va chạm.
//!
//! Hệ trục giống Godot: X phải, Y lên, xe hướng về -Z, góc dương quay ngược chiều kim đồng hồ nhìn từ trên.
//! Thứ tự bánh luôn là trước trái, trước phải, sau trái, sau phải.

mod body;
mod driveline;
mod engine;
mod manual;
mod sim;
mod spec;
mod suspension;
mod tire;
mod world;

pub use body::Rotation;
pub use driveline::{DriverAids, Refusal, Selector};
pub use engine::EngineState;
pub use sim::{
    Controls, MAX_TICKS_PER_CALL, Pose, TICK, VehicleSim, VehicleSnapshot, VehicleState,
};
pub use spec::{Gearbox, SpecError, VehicleSpec};
pub use world::{BodyBox, Contact, Ground, Vec3, World};
