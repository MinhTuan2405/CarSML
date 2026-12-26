//! Ba vùng theo khoảng cách tới người chơi. Xe ở vùng nào cũng theo cùng luật chạy, cùng quyền vào nút và cùng danh sách chỗ bị chiếm; chỉ khác
//! bao lâu nó nghĩ lại một lần. Giữa hai lần nghĩ, xe giữ nguyên gia tốc đã chọn, và tốc độ an toàn (`follow::safe`) đã tính cho cả quãng ấy,
//! nên xe trước có phanh chết thì vẫn kịp dừng. Vị trí của mọi xe vẫn dời ở mọi nhịp: đổi vùng không làm xe nhảy chỗ hay đổi tốc độ.

use super::map::PathId;
use super::sim::{TICK, Traffic, Who};
use crate::road::curve::flat_distance;
use serde::{Deserialize, Serialize};

/// Xe này được tính kỹ tới đâu.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Detail {
    /// Nghĩ ở mọi nhịp.
    #[default]
    Near,
    /// Nghĩ 5 lần mỗi giây.
    Middle,
    /// Trạng thái nhẹ: vị trí, tốc độ và thứ tự trên làn; nghĩ 2 lần mỗi giây, xe máy hầu như giữ nguyên hàng.
    Far,
}

impl Detail {
    /// Bao nhiêu nhịp thì chọn lại tốc độ.
    fn ticks(self) -> u64 {
        match self {
            Self::Near => 1,
            Self::Middle => 4,
            Self::Far => 10,
        }
    }

    /// Xe máy bao nhiêu nhịp thì chọn lại chỗ đứng ngang.
    pub(super) fn side_ticks(self) -> u64 {
        match self {
            Self::Near => 4,
            Self::Middle => 8,
            Self::Far => 20,
        }
    }
}

/// Ranh giới ba vùng, m. Mặc định `[ước]`: vùng gần rộng hơn quãng mà lái xe phân biệt được nhịp giật 0,2 giây của xe khác; vùng xa nằm ngoài tầm
/// vẽ ô tô của mức đồ họa cao nhất, nên không phụ thuộc mức đồ họa đang chọn.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Zones {
    pub middle: f64,
    pub far: f64,
}

impl Default for Zones {
    fn default() -> Self {
        Self {
            middle: 250.0,
            far: 950.0,
        }
    }
}

/// Đi quá ranh giới chừng này, m, mới hạ xuống vùng thô hơn, để xe chạy ngang người chơi không đổi vùng liên tục.
const SLACK: f64 = 25.0;
/// Xét lại vùng mỗi chừng này nhịp.
const LOOK: u64 = 10;

/// Tốc độ đang giữ tới lần nghĩ sau.
#[derive(Clone, Copy, Debug, Default, Serialize, Deserialize)]
pub(super) struct Hold {
    to: f64,
    /// Mỗi nhịp thêm bao nhiêu m/s.
    step: f64,
    /// Còn mấy nhịp.
    left: u32,
}

impl Hold {
    /// Nghĩ lại ngay ở nhịp này.
    pub fn wake(&mut self) {
        self.left = 0;
    }
}

impl Traffic {
    pub fn set_zones(&mut self, zones: Zones) {
        self.zones = zones;
    }

    /// Xếp lại vùng của mọi xe. Không có người chơi thì mọi xe ở vùng gần.
    pub(super) fn update_details(&mut self) {
        if !self.tick.is_multiple_of(LOOK) {
            return;
        }
        let zones = self.zones;
        let eye = self.player.map(|p| p.body.at);
        for car in &mut self.cars {
            let new = eye.map_or(Detail::Near, |eye| {
                let away = flat_distance(eye, car.trail.at);
                let beyond = |line: f64, detail: Detail| {
                    away > line + if car.detail < detail { SLACK } else { 0.0 }
                };
                if beyond(zones.far, Detail::Far) {
                    Detail::Far
                } else if beyond(zones.middle, Detail::Middle) {
                    Detail::Middle
                } else {
                    Detail::Near
                }
            });
            if new < car.detail {
                // Vào vùng kỹ hơn thì nghĩ lại ngay ở nhịp này, từ đúng tốc độ đang có.
                car.hold.wake();
            }
            car.detail = new;
        }
    }

    /// Xe `i` có phải chọn lại tốc độ ở nhịp này không. Có thì ghi luôn quãng thời gian mà lần chọn này phải lo.
    pub(super) fn plan(&mut self, i: usize) -> bool {
        let tick = self.tick;
        let car = &self.cars[i];
        // Người bước xuống đường không đợi tới lần nghĩ sau của xe (V04-03).
        let walker = car.detail != Detail::Near && self.walker_ahead(i);
        if car.hold.left > 0 && !walker {
            return false;
        }
        let finest = if walker { 1 } else { self.finest(i) };
        let every = car.detail.ticks().min(finest);
        let car = &mut self.cars[i];
        // Chia đều các xe ra các nhịp.
        let ticks = every - (tick + u64::from(car.id)) % every;
        car.dt = ticks as f64 * TICK;
        true
    }

    /// Trong quãng phanh êm trước mũi xe có người qua đường mà xe phải nhường.
    fn walker_ahead(&self, i: usize) -> bool {
        if self.walkers().is_empty() {
            return false;
        }
        let car = &self.cars[i];
        let reach = car.v * car.v / (2.0 * car.style.brake) + 2.0 * car.v + 5.0;
        let on = |path: PathId, base: f64| {
            self.slots[path].iter().any(|s| {
                let gap = base + s.u - s.half - self.half(i);
                matches!(s.who, Who::Walker { .. }) && gap < reach && self.heeds(i, s.who, gap)
            })
        };
        let left = self.map.paths[car.path].length() - car.u;
        on(car.path, -car.u)
            || (left < reach + self.half(i)
                && self.next_path(i, car.path).is_some_and(|p| on(p, left)))
    }

    /// Chỗ cần chính xác thì xe ở vùng nào cũng nghĩ dày: trong nút, và quãng phanh cuối trước chỗ phải dừng hẳn (vạch, cuối làn). Nghĩ thưa ở đó
    /// thì xe trượt quá vạch vài cm.
    fn finest(&self, i: usize) -> u64 {
        let car = &self.cars[i];
        if car.detail == Detail::Near || car.v == 0.0 {
            return u64::MAX;
        }
        let path = &self.map.paths[car.path];
        let end = match path.stop {
            Some((_, line)) if car.grant.is_none() => line,
            None if path.exit.is_some() || path.is_dead_end() => path.length(),
            _ => f64::INFINITY,
        };
        let coarse = car.detail.ticks() as f64 * TICK;
        if end - car.u - self.half(i) < 2.0 * car.v * coarse + 1.0 {
            1
        } else if car.grant.is_some() {
            Detail::Middle.ticks()
        } else {
            u64::MAX
        }
    }

    /// Tốc độ của xe `i` ở cuối nhịp này. `chosen` là tốc độ vừa chọn cho cuối quãng `dt`, bỏ trống là đang giữ tiếp.
    pub(super) fn pace(&mut self, i: usize, chosen: Option<f64>) -> f64 {
        let car = &mut self.cars[i];
        if let Some(to) = chosen {
            let ticks = (car.dt / TICK).round();
            car.hold = Hold {
                to,
                step: (to - car.v) / ticks,
                left: ticks as u32,
            };
        }
        car.hold.left -= 1;
        if car.hold.left == 0 {
            car.hold.to
        } else {
            (car.v + car.hold.step).max(0.0)
        }
    }
}
