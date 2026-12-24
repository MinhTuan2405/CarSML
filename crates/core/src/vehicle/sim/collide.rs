//! Va chạm của thân xe: bật ra bằng xung lực rồi đẩy hết phần lún, để cuối nhịp xe không nằm trong vật cản.

use super::super::world::{Contact, Vec3, World};
use super::{TICK, VehicleSim};

/// Lún dưới mức này coi như chỉ chạm, m.
const CONTACT_SLOP: f64 = 0.001;
/// Bề mặt có pháp tuyến dốc hơn mức này là mặt đường: gầm hoặc nóc xe chạm đất.
const GROUND_NORMAL_Y: f64 = 0.7;
/// Thân xe chìm vào mặt đường sâu hơn mức này (m), cộng quãng đi trong hai nhịp, là chuyện không thể có: điểm chạm đó là
/// mặt trên của hộ lan hay bức tường mà xe đang húc ngang. Đẩy theo nó thì xe bị nhấc lên nóc hộ lan rồi bắn lên trời.
const GROUND_DEPTH: f64 = 0.1;

/// Một điểm chạm đang xử lý.
struct Hit {
    normal: Vec3,
    /// Cánh tay đòn từ trọng tâm.
    arm: Vec3,
    /// Đụng vật đứng (hộ lan, tường) chứ không phải mặt đường.
    wall: bool,
    bounce: f64,
    pushed: f64,
    rubbed: Vec3,
}

impl VehicleSim {
    pub(super) fn resolve_collisions(&mut self, world: &impl World) {
        let mut contacts = std::mem::take(&mut self.contacts);
        let sinkable = GROUND_DEPTH + 2.0 * TICK * self.body.velocity.y.abs();
        for _ in 0..4 {
            contacts.clear();
            world.contacts(&self.body_box(), &mut contacts);
            contacts.retain_mut(|c| {
                if c.depth <= CONTACT_SLOP {
                    return false;
                }
                if is_wall(c.normal) {
                    // Vật đứng đẩy ngang: thân xe nghiêng không được làm xe trèo lên hộ lan.
                    let flat = c.normal.x.hypot(c.normal.z);
                    c.normal = Vec3::new(c.normal.x / flat, 0.0, c.normal.z / flat);
                    c.depth /= flat;
                    return true;
                }
                c.depth < sinkable
            });
            if contacts.is_empty() {
                break;
            }
            self.apply_impulses(&contacts);
            self.push_out(&contacts);
        }
        self.contacts = contacts;
    }

    /// Đụng vật đứng: lực coi như đặt ngang tầm trọng tâm, vì cản xe và phần đầu bẹp dần của xe thật nằm quanh độ cao
    /// đó. Hộp va chạm cứng không bẹp được, đặt lực đúng điểm chạm sẽ hất xe lộn vòng. Chạm mặt đường thì tính đủ ba chiều.
    fn apply_impulses(&mut self, contacts: &[Contact]) {
        let c = self.spec.collision.clone();
        let mut hits: Vec<Hit> = contacts
            .iter()
            .map(|k| {
                let wall = is_wall(k.normal);
                let mut arm = k.point - self.body.center;
                if wall {
                    arm.y = 0.0;
                }
                // Vận tốc bật lại tính một lần từ trước va chạm.
                let approach = self.hit_velocity(arm, wall).dot(k.normal).min(0.0);
                Hit {
                    normal: k.normal,
                    arm,
                    wall,
                    bounce: -c.restitution * approach,
                    pushed: 0.0,
                    rubbed: Vec3::ZERO,
                }
            })
            .collect();
        for _ in 0..10 {
            for h in &mut hits {
                let approach = self.hit_velocity(h.arm, h.wall).dot(h.normal);
                let give = self.give(h.arm, h.normal, h.wall);
                let total = (h.pushed + (h.bounce - approach) / give).max(0.0);
                self.push(h.arm, h.normal * (total - h.pushed), h.wall);
                h.pushed = total;

                let v = self.hit_velocity(h.arm, h.wall);
                let slide = v - h.normal * v.dot(h.normal);
                let slide = if h.wall {
                    Vec3::new(slide.x, 0.0, slide.z)
                } else {
                    slide
                };
                let fast = slide.length();
                if fast < 1e-9 {
                    continue;
                }
                let give = self.give(h.arm, slide * (1.0 / fast), h.wall);
                let mut rubbed = h.rubbed - slide * (1.0 / give);
                let limit = c.friction * h.pushed;
                if rubbed.length() > limit {
                    rubbed = rubbed * (limit / rubbed.length());
                }
                self.push(h.arm, rubbed - h.rubbed, h.wall);
                h.rubbed = rubbed;
            }
        }
    }

    fn hit_velocity(&self, arm: Vec3, wall: bool) -> Vec3 {
        if wall {
            let turn = Vec3::new(0.0, self.body.spin.y, 0.0);
            self.body.velocity + turn.cross(arm)
        } else {
            self.body.point_velocity(arm)
        }
    }

    fn spin_change(&self, arm: Vec3, impulse: Vec3, wall: bool) -> Vec3 {
        if wall {
            Vec3::new(0.0, arm.cross(impulse).y / self.inertia.about.y, 0.0)
        } else {
            self.body.spin_from_impulse(&self.inertia, arm, impulse)
        }
    }

    /// Vận tốc điểm chạm đổi bao nhiêu khi nhận xung lực đơn vị theo `along`.
    fn give(&self, arm: Vec3, along: Vec3, wall: bool) -> f64 {
        1.0 / self.inertia.mass + self.spin_change(arm, along, wall).cross(arm).dot(along)
    }

    fn push(&mut self, arm: Vec3, impulse: Vec3, wall: bool) {
        self.body.spin = self.body.spin + self.spin_change(arm, impulse, wall);
        self.body.velocity = self.body.velocity + impulse * (1.0 / self.inertia.mass);
    }

    fn push_out(&mut self, contacts: &[Contact]) {
        let mut moved = Vec3::ZERO;
        for c in contacts {
            // Bỏ phần đã được đẩy bởi điểm chạm khác cùng hướng.
            let left = c.depth - moved.dot(c.normal);
            if left > 0.0 {
                moved = moved + c.normal * left;
            }
        }
        self.body.center = self.body.center + moved;
        self.sync_pose();
    }
}

fn is_wall(normal: Vec3) -> bool {
    normal.y.abs() <= GROUND_NORMAL_Y
}
