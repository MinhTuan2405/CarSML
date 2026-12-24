//! Mô phỏng một chiếc xe: thông số, lốp, truyền động, chuyển động và va chạm.
//!
//! Hệ trục giống Godot: X phải, Y lên, xe hướng về -Z, góc dương quay ngược chiều kim đồng hồ nhìn từ trên.
//! Thứ tự bánh luôn là trước trái, trước phải, sau trái, sau phải.

mod driveline;
mod sim;
mod spec;
mod tire;
mod world;

pub use driveline::Selector;
pub use sim::{Controls, MAX_TICKS_PER_CALL, Pose, TICK, VehicleSim, VehicleState};
pub use spec::{SpecError, VehicleSpec};
pub use world::{BodyBox, Contact, Vec3, World};
