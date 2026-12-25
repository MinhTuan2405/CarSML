//! Kiểm biển và đèn của một mạng đường: mã biển có thật, biển tốc độ khớp giới hạn của đoạn, nút có đèn đủ vạch dừng, chỗ cột đèn.

use super::build::{Problem, Problems};
use super::curve;
use super::data::{Border, SignData, SlotSide};
use super::lanes::{LaneId, Turn};
use super::mesh::KERB_HEIGHT;
use super::network::{Network, Segment, Slot, StopLine};
use crate::signals::{Movement, State};
use crate::signs::{ARROWS, Library, MOUNTS, SIZES};
use crate::vehicle::Vec3;

use std::f64::consts::PI;

/// Các loại chỗ (`kind`) mà game hiểu.
const KINDS: [&str; 3] = ["sign", "signal", "camera"];
/// Cột đèn đặt tay được cách vạch dừng tối đa chừng này, m.
pub(super) const SIGNAL_REACH: f64 = 15.0;

/// Chiều xe mà vật ở chỗ này quay mặt về.
pub(super) fn direction_of(seg: &Segment, slot: &Slot) -> i32 {
    match (slot.direction, slot.side) {
        (Some(d), _) => d,
        (None, SlotSide::Left) if !seg.one_way() => -1,
        _ => 1,
    }
}

/// Một cụm đèn ở một vạch dừng: các hướng rẽ luôn cùng màu.
#[derive(Clone, Debug)]
pub struct SignalHead {
    pub line: StopLine,
    pub turns: Vec<Turn>,
    /// Cụm chính là đèn tròn; cụm riêng cho một hướng là đèn mũi tên.
    pub main: bool,
}

impl SignalHead {
    pub fn movement(&self) -> Movement {
        (self.line.segment, self.turns[0])
    }
}

impl Network {
    /// Các cụm đèn của mọi nút có đèn, cụm chính của mỗi vạch dừng đứng trước.
    pub fn signal_heads(&self) -> Vec<SignalHead> {
        let mut out = Vec::new();
        for line in self.stop_lines() {
            let Some(plan) = &self.nodes[line.node].signals else {
                continue;
            };
            let mut groups: Vec<Vec<Turn>> = Vec::new();
            for link in &self.links {
                if link.node != line.node || link.from.segment != line.segment {
                    continue;
                }
                let same = |g: &&mut Vec<Turn>| {
                    plan.same_light((line.segment, g[0]), (line.segment, link.turn))
                };
                match groups.iter_mut().find(same) {
                    Some(group) if group.contains(&link.turn) => {}
                    Some(group) => group.push(link.turn),
                    None => groups.push(vec![link.turn]),
                }
            }
            groups.sort_by_key(|g| (!g.contains(&Turn::Straight), usize::MAX - g.len()));
            out.extend(groups.into_iter().enumerate().map(|(i, turns)| SignalHead {
                line,
                turns,
                main: i == 0,
            }));
        }
        out
    }

    /// Chỗ cột đèn nhắc lại bên kia nút, nhìn thẳng từ vạch dừng: (chân cột, hướng xe đang tới).
    pub fn repeater(&self, line: &StopLine) -> (Vec3, f64) {
        let seg = &self.segments[line.segment];
        let turn = if line.direction > 0 { 0.0 } else { PI };
        let heading = seg.curve.heading(line.s) + turn;
        let straight = self.links.iter().find(|l| {
            l.node == line.node && l.from.segment == line.segment && l.turn == Turn::Straight
        });
        if let Some(link) = straight {
            let out = &self.segments[link.to.segment];
            let direction = link.to.direction();
            let end = usize::from(direction < 0);
            let side = usize::from(direction < 0);
            // Qua hết vạch người đi bộ.
            let s = out.from_end(end, out.ends[end].mark + 1.0);
            let shape = out.side_at(s, side);
            let x = f64::from(direction) * (shape.border + 0.8);
            let lift = if out.sides[side].own.border == Border::Kerb {
                KERB_HEIGHT
            } else {
                0.0
            };
            return (out.curve.at(s, x) + Vec3::UP * lift, heading);
        }
        // Ngã ba nhìn từ nhánh cụt: đi thẳng tới hết mặt đường.
        let mut at = seg.curve.at(line.s, (line.x[0] + line.x[1]) / 2.0);
        at.y = self.nodes[line.node].at.y;
        let step = curve::direction(heading) * 0.25;
        let mut inside = false;
        for _ in 0..400 {
            at = at + step;
            let near = (at - self.nodes[line.node].at).length();
            let on_road = self.locate(at, None).is_some();
            inside |= near < 8.0;
            if inside && !on_road {
                break;
            }
        }
        at = at + step * 4.0;
        at.y = self.ground_height(at);
        (at, heading)
    }

    /// Làn này ở vạch dừng phía trước đang thấy đèn gì, còn bao lâu. `turn` là hướng định rẽ; không ghi thì lấy hướng chính của làn.
    /// Không có khi cuối làn không phải nút có đèn, hoặc làn không được rẽ hướng đó.
    pub fn signal_at(
        &self,
        lane: LaneId,
        turn: Option<Turn>,
        time: f64,
    ) -> Option<(StopLine, State)> {
        let mut turns: Vec<Turn> = self.next_lanes(lane).map(|l| l.turn).collect();
        turns.sort_by_key(|t| *t != Turn::Straight);
        let turn = match turn {
            Some(t) => turns.contains(&t).then_some(t)?,
            None => *turns.first()?,
        };
        let line = self
            .stop_lines()
            .into_iter()
            .find(|l| l.segment == lane.segment && l.direction == lane.direction())?;
        let plan = self.nodes[line.node].signals.as_ref()?;
        Some((line, plan.state((lane.segment, turn), time)))
    }

    /// Chỗ cột đèn khai trong file cho vạch dừng này, nếu có.
    pub(super) fn signal_slot(&self, line: &StopLine) -> Option<&Slot> {
        let seg = &self.segments[line.segment];
        seg.slots.iter().find(|slot| {
            slot.kind == "signal"
                && direction_of(seg, slot) == line.direction
                && (slot.s - line.s).abs() <= SIGNAL_REACH
        })
    }

    /// Kiểm biển và đèn. `text` là nội dung file đã dựng ra mạng này, để nêu đúng dòng.
    pub fn check_signs(&self, text: &str, library: &Library) -> Vec<Problem> {
        let mut problems = Problems::new(text);
        for (i, seg) in self.segments.iter().enumerate() {
            for (j, slot) in seg.slots.iter().enumerate() {
                let key = format!("segments/{i}/slots/{j}");
                let at = Some(seg.curve.point(slot.s));
                let mut bad = |reason: String| {
                    problems.add_at(
                        &key,
                        format!("đoạn \"{}\", chỗ \"{}\"", seg.id, slot.id),
                        reason,
                        at,
                    );
                };
                self.check_slot(seg, slot, library, &mut bad);
            }
        }
        self.check_signals(&mut problems);
        problems.found.sort_by_key(|p| p.line);
        problems.found
    }

    fn check_slot(
        &self,
        seg: &Segment,
        slot: &Slot,
        library: &Library,
        bad: &mut dyn FnMut(String),
    ) {
        if !KINDS.contains(&slot.kind.as_str()) {
            bad(format!(
                "không có loại chỗ \"{}\"; biển thì ghi \"kind\": \"sign\" và mã ở \"signs\"",
                slot.kind
            ));
            return;
        }
        if slot.kind == "signal" {
            let used = self.stop_lines().iter().any(|line| {
                self.nodes[line.node].signals.is_some()
                    && std::ptr::eq(&self.segments[line.segment], seg)
                    && self.signal_slot(line).is_some_and(|s| s.id == slot.id)
            });
            if !used {
                bad(format!(
                    "cột đèn không thuộc vạch dừng nào: cần nằm trong {SIGNAL_REACH} m quanh vạch dừng của nút có \"signals\""
                ));
            }
        }
        if slot.kind != "sign" {
            return;
        }
        // Chưa có mã thì là chỗ để dành: game không dựng gì ở đó. Đã ghi cỡ hay kiểu đặt thì là quên mã.
        if slot.signs.is_empty() && (slot.size.is_some() || slot.mount.is_some()) {
            bad("chưa ghi mã biển (\"signs\")".into());
        }
        if slot.signs.len() > library.mounting.max_per_post {
            bad(format!(
                "một cột mang nhiều nhất {} biển",
                library.mounting.max_per_post
            ));
        }
        if let Some(size) = &slot.size
            && !SIZES.contains(&size.as_str())
        {
            bad(format!("không có cỡ biển \"{size}\", chọn trong {SIZES:?}"));
        }
        if let Some(mount) = &slot.mount
            && !MOUNTS.contains(&mount.as_str())
        {
            bad(format!(
                "không có kiểu đặt \"{mount}\", chọn trong {MOUNTS:?}"
            ));
        }
        for sign in &slot.signs {
            let Some(kind) = library.find(&sign.code) else {
                bad(format!("không có mã biển \"{}\"", sign.code));
                continue;
            };
            if kind.category == "phu" {
                bad(format!(
                    "\"{}\" là biển phụ, phải ghi ở \"extra\" của biển chính",
                    sign.code
                ));
            }
            if let Some(extra) = &sign.extra {
                match library.find(&extra.code) {
                    None => bad(format!("không có mã biển phụ \"{}\"", extra.code)),
                    Some(k) if k.category != "phu" => {
                        bad(format!("\"{}\" không phải biển phụ", extra.code));
                    }
                    Some(k) if k.layout.is_some() && extra.text.trim().is_empty() => {
                        bad(format!("biển phụ \"{}\" thiếu chữ (\"text\")", extra.code));
                    }
                    _ => {}
                }
            }
            for group in &sign.groups {
                if !ARROWS.contains(&group.arrow.as_str()) {
                    bad(format!(
                        "không có mũi tên \"{}\", chọn trong {ARROWS:?}",
                        group.arrow
                    ));
                }
            }
            let wordless = match kind.layout.as_deref() {
                None | Some("exit_here") => false,
                Some("directions") => {
                    sign.groups.is_empty() || sign.groups.iter().any(|g| g.lines.is_empty())
                }
                Some(_) => sign.text.is_empty(),
            };
            if wordless {
                bad(format!(
                    "biển \"{}\" cần chữ: \"text\", riêng biển chỉ hướng là \"groups\"",
                    sign.code
                ));
            }
            if kind.layout.as_deref() == Some("exit_distance") && sign.km.is_none() {
                bad(format!("biển \"{}\" cần số km (\"km\")", sign.code));
            }
            if let Some(range) = &kind.value {
                match sign.value {
                    Some(v) if range.allowed.contains(&v) => {}
                    Some(v) => bad(format!("biển \"{}\" không có số {v}", sign.code)),
                    None => bad(format!("biển \"{}\" cần số (\"value\")", sign.code)),
                }
            }
            self.check_speed(seg, slot, sign, bad);
        }
    }

    /// Số trên biển tốc độ phải là giới hạn mà lõi áp dụng ngay sau biển (hoặc ngay trước, với biển hết hạn chế).
    fn check_speed(
        &self,
        seg: &Segment,
        slot: &Slot,
        sign: &SignData,
        bad: &mut dyn FnMut(String),
    ) {
        let ahead = f64::from(direction_of(seg, slot));
        let Some(value) = sign.value else {
            return;
        };
        // Tốc độ tối thiểu là của cả mặt cắt, không đổi theo lý trình.
        if sign.code == "R.306" {
            if seg.min_kmh != Some(value) {
                bad(format!(
                    "biển \"R.306\" ghi {value} nhưng tốc độ tối thiểu của đoạn (\"min_kmh\") là {}",
                    seg.min_kmh
                        .map_or("không có".into(), |v| format!("{v} km/h"))
                ));
            }
            return;
        }
        let (s, what) = match sign.code.as_str() {
            "P.127" => {
                let extra = sign.extra.as_ref();
                let distance = extra
                    .filter(|e| e.code == "S.502")
                    .and_then(|e| e.text.split_whitespace().next()?.parse::<f64>().ok());
                (slot.s + ahead * (0.5 + distance.unwrap_or(0.0)), "sau")
            }
            "IE.452" => (slot.s + ahead * 0.5, "sau"),
            "DP.134" => (slot.s - ahead * 0.5, "trước"),
            _ => return,
        };
        let limit = seg.speed_kmh(s.clamp(0.0, seg.length()));
        if (limit - value).abs() > 0.1 {
            bad(format!(
                "biển \"{}\" ghi {value} nhưng giới hạn ngay {what} biển là {limit} km/h",
                sign.code
            ));
        }
    }

    fn check_signals(&self, problems: &mut Problems) {
        let lines = self.stop_lines();
        let spots = self.spots();
        for (i, node) in self.nodes.iter().enumerate() {
            let Some(plan) = &node.signals else {
                continue;
            };
            for arm in &node.arms {
                let seg = &self.segments[arm.segment];
                let direction = arm.incoming();
                if seg.lanes(direction) == 0 {
                    continue;
                }
                let mut bad = |reason: &str| {
                    problems.add_at(
                        &format!("nodes/{i}/junction/signals"),
                        format!("nút \"{}\"", node.id),
                        format!("nhánh \"{}\" {reason}", seg.id),
                        Some(node.at),
                    );
                };
                if !lines
                    .iter()
                    .any(|l| l.node == i && l.segment == arm.segment)
                {
                    bad("có đèn nhưng thiếu vạch dừng");
                }
                if !spots.iter().any(|s| {
                    s.kind == "signal" && s.segment == arm.segment && s.direction == direction
                }) {
                    bad("có đèn nhưng thiếu chỗ đặt cột đèn");
                }
                if !plan
                    .phases
                    .iter()
                    .any(|p| p.moves.iter().any(|m| m.0 == arm.segment))
                {
                    bad("không có pha xanh nào");
                }
            }
        }
    }
}
