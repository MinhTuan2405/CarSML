//! Đèn, xi nhan, còi và gạt mưa: công tắc nào đang bật, đèn nào đang sáng ở thời điểm này. Không biết gì về hình hay tiếng.
//!
//! Dùng: các hàm `cycle_headlamps`, `press_turn`... ứng với một lần bấm; `advance` gọi mỗi khung hình; `output` là kết quả.

use serde::{Deserialize, Serialize};
use std::f64::consts::{PI, TAU};

/// Nhịp nháy, Hz: 90 lần/phút. `[ước]` theo khoảng 90 ± 30 lần/phút của UN R48 mục 6.5.9; chưa đối chiếu được nguyên văn
/// quy định đó hay QCVN 09.
pub const BLINK_HZ: f64 = 1.5;
/// Phần thời gian sáng trong một nhịp. `[ước]`
const BLINK_DUTY: f64 = 0.5;
/// Vô lăng phải đánh về phía xi nhan quá góc này thì mấu tự trả mới ăn. `[ước]`
const CANCEL_ARM: f64 = 50.0 * PI / 180.0;
/// Đã ăn rồi mà vô lăng về trong góc này thì xi nhan tắt. `[ước]`
const CANCEL_AT: f64 = 15.0 * PI / 180.0;
/// Chân phanh chạm quá mức này là đèn phanh sáng. `[ước]`
const BRAKE_ON: f64 = 0.03;
/// Gạt chậm và nhanh, chu kỳ/giây: 45 và 65 lần/phút. `[ước]` trong khuôn FMVSS 104 (49 CFR 571.104 mục S4.1.1): một mức
/// từ 45 trở lên, mức chậm từ 20, hai mức cách nhau ít nhất 15.
const WIPE_SLOW_HZ: f64 = 45.0 / 60.0;
const WIPE_FAST_HZ: f64 = 65.0 / 60.0;
/// Gạt gián đoạn: nghỉ giữa hai lần, giây. `[ước]`
const WIPE_PAUSE: f64 = 4.0;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum Headlamps {
    #[default]
    Off,
    /// Đèn vị trí (đèn kích thước).
    Position,
    /// Đèn cốt.
    Low,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Side {
    Left,
    Right,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum WiperMode {
    #[default]
    Off,
    Intermittent,
    Slow,
    Fast,
}

/// Điều xe và người lái đang làm ở khung hình này.
#[derive(Clone, Copy, Debug, Default)]
pub struct Inputs {
    /// rad, dương là trái, như `VehicleSim`.
    pub steering_wheel: f64,
    /// 0..1.
    pub brake: f64,
    pub handbrake: f64,
    pub reverse: bool,
    /// Đang giữ cần nháy pha, giữ còi.
    pub flash: bool,
    pub horn: bool,
}

/// Đèn nào đang sáng thật. Xi nhan ở đây đã tính nhịp nháy.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Output {
    /// Đèn chạy ban ngày: sáng khi công tắc đèn tắt.
    pub daylight: bool,
    pub position: bool,
    pub low: bool,
    pub high: bool,
    pub brake: bool,
    pub reverse: bool,
    pub handbrake: bool,
    pub turn_left: bool,
    pub turn_right: bool,
    pub hazard: bool,
    pub horn: bool,
    /// Vị trí cần gạt: 0 nằm nghỉ, 1 hết hành trình.
    pub wiper: f64,
    /// Tăng một mỗi lần xi nhan đổi sáng hay tắt: tiếng tích và tắc bám theo số này.
    pub clicks: u64,
    /// Tăng một mỗi lần cần gạt bắt đầu một lượt đi hay về.
    pub strokes: u64,
}

/// Tuần tự hóa được để lưu chuyến đi: công tắc, nhịp nháy và lượt gạt đang dở. Hai bộ đếm tiếng và đầu vào của khung hình thì
/// không lưu, xem `restore`.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct CarLights {
    headlamps: Headlamps,
    high: bool,
    turn: Option<Side>,
    /// Vô lăng đã đánh đủ góc về phía xi nhan.
    armed: bool,
    hazard: bool,
    /// Thời gian trong nhịp nháy, tính bằng nhịp, 0..1.
    blink: f64,
    lit: bool,
    #[serde(skip)]
    clicks: u64,
    wiper: WiperMode,
    /// Lượt gạt đang chạy, 0..1 là đi rồi về; None là đang nằm nghỉ.
    wipe: Option<f64>,
    rest: f64,
    #[serde(skip)]
    strokes: u64,
    #[serde(skip)]
    inputs: Inputs,
}

impl CarLights {
    pub fn new() -> Self {
        Self::default()
    }

    /// Đưa mọi công tắc về như `saved`. Hai bộ đếm giữ nguyên số đang có: tiếng tích và tiếng gạt phát khi số đổi, nên đổi số ở
    /// đây sẽ thành tiếng thừa.
    pub fn restore(&mut self, saved: &Self) {
        *self = Self {
            clicks: self.clicks,
            strokes: self.strokes,
            ..saved.clone()
        };
    }

    /// Tắt, đèn vị trí, đèn cốt, rồi lại tắt.
    pub fn cycle_headlamps(&mut self) {
        self.headlamps = match self.headlamps {
            Headlamps::Off => Headlamps::Position,
            Headlamps::Position => Headlamps::Low,
            Headlamps::Low => Headlamps::Off,
        };
        // Tắt đèn cốt thì pha cũng nhả, để lần bật sau không chói bất ngờ.
        self.high = false;
    }

    /// Bật tắt pha. Pha chỉ đi cùng đèn cốt, nên đang tắt đèn mà gọi pha thì bật luôn đèn cốt.
    pub fn toggle_high(&mut self) {
        self.high = !self.high;
        if self.high {
            self.headlamps = Headlamps::Low;
        }
    }

    /// Gạt xi nhan. Gạt lại bên đang bật là tắt. Đang bật khẩn cấp vẫn gạt được, có tác dụng khi tắt khẩn cấp.
    pub fn press_turn(&mut self, side: Side) {
        self.turn = (self.turn != Some(side)).then_some(side);
        self.armed = false;
        if !self.hazard {
            self.restart_blink();
        }
    }

    pub fn toggle_hazard(&mut self) {
        self.hazard = !self.hazard;
        self.restart_blink();
    }

    /// Tắt, gián đoạn, chậm, nhanh, rồi lại tắt.
    pub fn cycle_wiper(&mut self) {
        self.wiper = match self.wiper {
            WiperMode::Off => WiperMode::Intermittent,
            WiperMode::Intermittent => WiperMode::Slow,
            WiperMode::Slow => WiperMode::Fast,
            WiperMode::Fast => WiperMode::Off,
        };
        if self.wiper != WiperMode::Off {
            self.start_wipe();
        }
    }

    /// Gạt một lượt rồi thôi.
    pub fn wipe_once(&mut self) {
        self.start_wipe();
    }

    pub fn headlamps(&self) -> Headlamps {
        self.headlamps
    }

    /// Bên đang gạt, kể cả khi đèn khẩn cấp đang che nó.
    pub fn turn(&self) -> Option<Side> {
        self.turn
    }

    pub fn wiper_mode(&self) -> WiperMode {
        self.wiper
    }

    pub fn advance(&mut self, dt: f64, inputs: Inputs) {
        let dt = if dt.is_finite() { dt.max(0.0) } else { 0.0 };
        self.inputs = inputs;
        self.cancel_turn(inputs.steering_wheel);
        self.advance_blink(dt);
        self.advance_wiper(dt);
    }

    pub fn output(&self) -> Output {
        let i = &self.inputs;
        let blinks = |side| self.lit && (self.hazard || self.turn == Some(side));
        Output {
            daylight: self.headlamps == Headlamps::Off,
            position: self.headlamps != Headlamps::Off,
            low: self.headlamps == Headlamps::Low,
            high: self.high || i.flash,
            brake: i.brake > BRAKE_ON,
            reverse: i.reverse,
            handbrake: i.handbrake > BRAKE_ON,
            turn_left: blinks(Side::Left),
            turn_right: blinks(Side::Right),
            hazard: self.hazard,
            horn: i.horn,
            wiper: self.wipe.map_or(0.0, |t| (1.0 - (TAU * t).cos()) / 2.0),
            clicks: self.clicks,
            strokes: self.strokes,
        }
    }

    /// Mấu trên trục lái: đánh đủ góc về phía xi nhan rồi trả lái thì gạt xi nhan về giữa.
    fn cancel_turn(&mut self, wheel: f64) {
        let Some(side) = self.turn else { return };
        let toward = if side == Side::Left { wheel } else { -wheel };
        if toward > CANCEL_ARM {
            self.armed = true;
        } else if self.armed && toward < CANCEL_AT {
            self.turn = None;
            self.armed = false;
        }
    }

    fn blinking(&self) -> bool {
        self.hazard || self.turn.is_some()
    }

    /// Nhịp mới luôn bắt đầu bằng sáng, để bấm là thấy ngay.
    fn restart_blink(&mut self) {
        self.blink = 0.0;
        self.set_lit(self.blinking());
    }

    fn set_lit(&mut self, lit: bool) {
        if lit != self.lit {
            self.lit = lit;
            self.clicks += 1;
        }
    }

    fn advance_blink(&mut self, dt: f64) {
        if self.blinking() {
            self.blink = (self.blink + dt * BLINK_HZ).fract();
            self.set_lit(self.blink < BLINK_DUTY);
        } else {
            self.set_lit(false);
        }
    }

    fn start_wipe(&mut self) {
        if self.wipe.is_none() {
            self.wipe = Some(0.0);
            self.strokes += 1;
        }
    }

    /// Đã rời chỗ nghỉ thì luôn gạt hết lượt, dù công tắc vừa tắt.
    fn advance_wiper(&mut self, dt: f64) {
        let Some(from) = self.wipe else {
            self.rest += dt;
            if self.wiper == WiperMode::Intermittent && self.rest >= WIPE_PAUSE {
                self.start_wipe();
            }
            return;
        };
        let hz = if self.wiper == WiperMode::Fast {
            WIPE_FAST_HZ
        } else {
            WIPE_SLOW_HZ
        };
        let to = from + dt * hz;
        if from < 0.5 && to >= 0.5 {
            self.strokes += 1;
        }
        self.wipe = Some(to);
        if to >= 1.0 {
            self.rest = 0.0;
            self.wipe = None;
            if matches!(self.wiper, WiperMode::Slow | WiperMode::Fast) {
                self.start_wipe();
                self.wipe = Some(to.fract());
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const DT: f64 = 1.0 / 60.0;

    fn run(l: &mut CarLights, seconds: f64, inputs: Inputs) {
        for _ in 0..(seconds / DT).round() as usize {
            l.advance(DT, inputs);
        }
    }

    fn wheel(degrees: f64) -> Inputs {
        Inputs {
            steering_wheel: degrees.to_radians(),
            ..Default::default()
        }
    }

    #[test]
    fn headlamp_switch_goes_round() {
        let mut l = CarLights::new();
        let seen: Vec<_> = (0..4)
            .map(|_| {
                let o = l.output();
                l.cycle_headlamps();
                (o.daylight, o.position, o.low)
            })
            .collect();
        assert_eq!(
            seen,
            [
                (true, false, false),
                (false, true, false),
                (false, true, true),
                (true, false, false)
            ]
        );
    }

    #[test]
    fn high_beam_needs_low_beam_and_drops_with_it() {
        let mut l = CarLights::new();
        l.toggle_high();
        assert!(l.output().low && l.output().high);
        l.toggle_high();
        assert!(l.output().low && !l.output().high);
        l.toggle_high();
        l.cycle_headlamps();
        assert!(!l.output().low && !l.output().high);
        l.cycle_headlamps();
        l.cycle_headlamps();
        assert!(l.output().low && !l.output().high);
    }

    #[test]
    fn flash_lasts_only_while_held() {
        let mut l = CarLights::new();
        let held = Inputs {
            flash: true,
            ..Default::default()
        };
        l.advance(DT, held);
        assert!(l.output().high && !l.output().low);
        l.advance(DT, Inputs::default());
        assert!(!l.output().high);
    }

    #[test]
    fn blinks_at_the_legal_rate() {
        for fps in [30.0, 60.0, 144.0] {
            let mut l = CarLights::new();
            l.press_turn(Side::Left);
            assert!(l.output().turn_left, "sáng ngay khi gạt");
            let mut lit = 0;
            let frames = (60.0 * fps) as usize;
            for _ in 0..frames {
                l.advance(1.0 / fps, Inputs::default());
                lit += usize::from(l.output().turn_left);
                assert!(!l.output().turn_right);
            }
            let per_minute = l.output().clicks as f64 / 2.0;
            assert!((per_minute - 90.0).abs() <= 1.0, "{per_minute} lần/phút");
            assert!((lit as f64 / frames as f64 - 0.5).abs() < 0.03);
        }
    }

    #[test]
    fn turn_signal_cancels_after_the_corner() {
        for (side, sign) in [(Side::Left, 1.0), (Side::Right, -1.0)] {
            let mut l = CarLights::new();
            l.press_turn(side);
            run(&mut l, 1.0, wheel(0.0));
            run(&mut l, 1.0, wheel(120.0 * sign));
            assert_eq!(l.turn(), Some(side), "chưa trả lái thì chưa tắt");
            run(&mut l, 0.1, wheel(30.0 * sign));
            assert_eq!(l.turn(), Some(side));
            run(&mut l, 0.1, wheel(5.0 * sign));
            assert_eq!(l.turn(), None);
            assert!(!l.output().turn_left && !l.output().turn_right);
        }
    }

    #[test]
    fn small_or_opposite_steering_keeps_the_signal() {
        let mut l = CarLights::new();
        l.press_turn(Side::Left);
        run(&mut l, 0.5, wheel(20.0));
        run(&mut l, 0.5, wheel(0.0));
        run(&mut l, 0.5, wheel(-200.0));
        run(&mut l, 0.5, wheel(0.0));
        assert_eq!(l.turn(), Some(Side::Left));
        l.press_turn(Side::Left);
        assert_eq!(l.turn(), None);
    }

    #[test]
    fn hazard_overrides_and_remembers_the_signal() {
        let mut l = CarLights::new();
        l.press_turn(Side::Right);
        l.toggle_hazard();
        let o = l.output();
        assert!(o.turn_left && o.turn_right && o.hazard);
        run(&mut l, 0.4, Inputs::default());
        assert!(!l.output().turn_left && !l.output().turn_right);
        l.toggle_hazard();
        let o = l.output();
        assert!(!o.turn_left && o.turn_right && !o.hazard);
        l.toggle_hazard();
        l.press_turn(Side::Right);
        l.toggle_hazard();
        assert!(!l.output().turn_right);
    }

    #[test]
    fn pedals_and_gear_drive_their_lamps() {
        let mut l = CarLights::new();
        l.advance(DT, Inputs::default());
        let o = l.output();
        assert!(!o.brake && !o.reverse && !o.handbrake && !o.horn);
        l.advance(
            DT,
            Inputs {
                brake: 0.2,
                handbrake: 1.0,
                reverse: true,
                horn: true,
                ..Default::default()
            },
        );
        let o = l.output();
        assert!(o.brake && o.reverse && o.handbrake && o.horn);
    }

    #[test]
    fn wiper_speeds_and_parking() {
        // (số lần bấm, số lượt đi về trong 60 giây)
        for (presses, cycles) in [(1, 11.0), (2, 45.0), (3, 65.0)] {
            let mut l = CarLights::new();
            for _ in 0..presses {
                l.cycle_wiper();
            }
            let mut top: f64 = 0.0;
            for _ in 0..3600 {
                l.advance(DT, Inputs::default());
                top = top.max(l.output().wiper);
            }
            let got = l.output().strokes as f64 / 2.0;
            assert!((got - cycles).abs() <= 1.0, "mức {presses}: {got}");
            assert!(top > 0.99);
        }
        let mut l = CarLights::new();
        l.wipe_once();
        run(&mut l, 0.6, Inputs::default());
        assert!(l.output().wiper > 0.5);
        run(&mut l, 10.0, Inputs::default());
        assert_eq!((l.output().wiper, l.output().strokes), (0.0, 2));
    }

    #[test]
    fn switching_off_mid_sweep_returns_to_rest() {
        let mut l = CarLights::new();
        l.cycle_wiper();
        l.cycle_wiper();
        l.cycle_wiper();
        run(&mut l, 0.3, Inputs::default());
        l.cycle_wiper();
        assert_eq!(l.wiper_mode(), WiperMode::Off);
        let before = l.output().wiper;
        l.advance(DT, Inputs::default());
        assert!((l.output().wiper - before).abs() < 0.1, "không nhảy về");
        run(&mut l, 2.0, Inputs::default());
        assert_eq!(l.output().wiper, 0.0);
    }
}
