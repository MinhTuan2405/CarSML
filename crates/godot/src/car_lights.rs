//! `CarLights`: đèn, xi nhan, còi, gạt mưa của một xe, nhìn từ GDScript. Luật nằm ở `carsml_core::lights`.

use carsml_core::lights::{CarLights as Lights, Headlamps, Inputs, Side, WiperMode};
use godot::prelude::*;

/// Mỗi khung hình gọi `advance` rồi đọc `get_state`.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
pub(crate) struct CarLights {
    pub(crate) lights: Lights,
}

#[godot_api]
impl CarLights {
    /// Một lần bấm: "headlamps", "high", "turn_left", "turn_right", "hazard", "wiper", "wipe_once".
    /// Trả `false` khi không có công tắc tên đó.
    #[func]
    fn press(&mut self, control: GString) -> bool {
        let l = &mut self.lights;
        match control.to_string().as_str() {
            "headlamps" => l.cycle_headlamps(),
            "high" => l.toggle_high(),
            "turn_left" => l.press_turn(Side::Left),
            "turn_right" => l.press_turn(Side::Right),
            "hazard" => l.toggle_hazard(),
            "wiper" => l.cycle_wiper(),
            "wipe_once" => l.wipe_once(),
            _ => return false,
        }
        true
    }

    /// `steering_wheel` rad, dương là trái, như `CarSim.get_state()`. `flash`, `horn`: đang giữ.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn advance(
        &mut self,
        delta: f64,
        steering_wheel: f64,
        brake: f64,
        handbrake: f64,
        reverse: bool,
        flash: bool,
        horn: bool,
    ) {
        self.lights.advance(
            delta,
            Inputs {
                steering_wheel,
                brake,
                handbrake,
                reverse,
                flash,
                horn,
            },
        );
    }

    /// Đèn đang sáng thật (xi nhan đã tính nhịp nháy) và vị trí các công tắc.
    #[func]
    fn get_state(&self) -> VarDictionary {
        let o = self.lights.output();
        let turn = match self.lights.turn() {
            None => "",
            Some(Side::Left) => "left",
            Some(Side::Right) => "right",
        };
        let headlamps = match self.lights.headlamps() {
            Headlamps::Off => "off",
            Headlamps::Position => "position",
            Headlamps::Low => "low",
        };
        let wiper_mode = match self.lights.wiper_mode() {
            WiperMode::Off => "off",
            WiperMode::Intermittent => "intermittent",
            WiperMode::Slow => "slow",
            WiperMode::Fast => "fast",
        };
        vdict! {
            "daylight" => o.daylight,
            "position" => o.position,
            "low" => o.low,
            "high" => o.high,
            "brake" => o.brake,
            "reverse" => o.reverse,
            "handbrake" => o.handbrake,
            "turn_left" => o.turn_left,
            "turn_right" => o.turn_right,
            "hazard" => o.hazard,
            "horn" => o.horn,
            // 0 nằm nghỉ, 1 hết hành trình.
            "wiper" => o.wiper,
            // Đếm số lần xi nhan đổi sáng tắt, số lượt gạt: tiếng tích tắc và tiếng gạt bám theo.
            "clicks" => o.clicks as i64,
            "strokes" => o.strokes as i64,
            // Cần gạt đang ở đâu, kể cả khi đèn khẩn cấp che xi nhan.
            "turn" => turn,
            "headlamps" => headlamps,
            "wiper_mode" => wiper_mode,
        }
    }
}
