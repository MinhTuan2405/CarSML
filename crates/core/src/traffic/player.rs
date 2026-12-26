//! Xe người chơi nhìn từ các xe khác: một vật cản có vị trí, hướng và vận tốc, nằm chắn trên những làn nào.

use super::body::Body;
use super::map::beside_path;
use super::sim::{Slot, Traffic, Who};
use crate::road::curve::{direction, flat_distance, right_of};
use crate::vehicle::Vec3;
use serde::{Deserialize, Serialize};

/// Xe tính trước người chơi sẽ lấn sang bên bao xa trong chừng này giây.
const LOOK_AHEAD: f64 = 0.9;
/// Người chơi lệch khỏi tim làn quá mức này (m) thì không còn ở trên làn đó.
const REACH: f64 = 8.0;
/// Lệch ngang chậm hơn mức này (m/s) là đang chỉnh lái, chưa phải sang làn.
const DRIFT: f64 = 0.4;

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Player {
    /// Tâm hình chữ nhật thân xe trên mặt bằng.
    pub body: Body,
    pub velocity: Vec3,
}

impl Traffic {
    /// Ghi chỗ người chơi vào mọi làn và đường rẽ mà xe đó đang chắn hay sắp chắn.
    pub(super) fn place_player(&mut self) {
        let Some(player) = self.player else { return };
        let body = player.body;
        for (path, slots) in self.map.paths.iter().zip(&mut self.slots) {
            let near = |p: &Vec3| flat_distance(*p, body.at) < path.length() / 2.0 + 60.0;
            if !near(&path.curve.point(path.length() / 2.0)) {
                continue;
            }
            let Some((u, x)) = beside_path(path, body.at, REACH) else {
                continue;
            };
            let heading = path.curve.heading(u);
            let (deep, wide) = body.extents(heading);
            let side = player.velocity.dot(right_of(heading));
            let drift = if side.abs() > DRIFT {
                side * LOOK_AHEAD
            } else {
                0.0
            };
            let across = (x - wide + drift.min(0.0), x + wide + drift.max(0.0));
            let slot = Slot {
                u,
                half: deep,
                lo: across.0,
                hi: across.1,
                wide: across,
                soon: across,
                v: player.velocity.dot(direction(heading)),
                slowing: 0.0,
                who: Who::Player,
            };
            if slot.lo < 2.2 && slot.hi > -2.2 && u > -deep && u < path.length() + deep {
                let at = slots.partition_point(|s| s.u < u);
                slots.insert(at, slot);
            }
        }
    }
}
