"""Chuyển động của người: đi, đứng, ngồi xe. Tính từ công thức và IK hai khúc, không dùng bản thu nào.

Lúc chân trụ chạm đất thì điểm chạm (gót, cả bàn, rồi mũi) lùi đúng bằng tốc độ của clip nên bàn chân không trượt.
"""
import math

import bpy
from mathutils import Matrix, Quaternion, Vector

import cast

V = Vector
FPS = 30
AHEAD, UP, LEFT = V((0, -1, 0)), V((0, 0, 1)), V((1, 0, 0))


def turn(axis, degrees):
    return Matrix.Rotation(math.radians(degrees), 3, axis)


def smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def frame(along, hint):
    """Khung vuông góc có trục z theo `along`, trục y nghiêng về `hint`."""
    z = along.normalized()
    y = (hint - z * hint.dot(z)).normalized()
    return Matrix((y.cross(z), y, z)).transposed()


def aim(rest_along, rest_hint, along, hint):
    return frame(along, hint) @ frame(rest_along, rest_hint).transposed()


class Body:
    """Xương ở dáng gốc. Dáng là {xương: phép quay so với dáng gốc, trong trục của cả người}; xương không nêu thì quay theo xương cha."""

    def __init__(self, rig, palms):
        """`palms`: {l, r: (cổ tay tới khớp ngón giữa, ngón út sang ngón trỏ)} ở dáng gốc, vì xương ngón tay đã gộp vào bàn tay."""
        self.rig, self.palm = rig, palms
        self.bones = [b for b in rig.data.bones]  # cha đứng trước con
        self.head = {b.name: b.head_local.copy() for b in self.bones}
        self.rest = {b.name: b.matrix_local.to_3x3() for b in self.bones}
        self.last = {}

    def begin(self, name):
        self.action = bpy.data.actions.new(name)
        self.action.use_fake_user = True
        self.rig.animation_data_create()
        self.rig.animation_data.action = self.action
        self.last = {}

    def solve(self, turns, shift):
        """Vị trí đầu xương và phép quay của mọi xương."""
        place, rot = {}, {}
        for b in self.bones:
            n, p = b.name, b.parent and b.parent.name
            rot[n] = turns.get(n, rot[p] if p else Matrix.Identity(3))
            place[n] = place[p] + rot[p] @ (self.head[n] - self.head[p]) if p else self.head[n].copy()
            if n == "pelvis":
                place[n] = place[n] + shift
        return place, rot

    def key(self, time, turns, shift):
        place, rot = self.solve(turns, shift)
        matrix = {b.name: Matrix.Translation(place[b.name]) @ (rot[b.name] @ self.rest[b.name]).to_4x4() for b in self.bones}
        for b in self.bones:
            pose, p = self.rig.pose.bones[b.name], b.parent
            local = matrix[b.name] if not p else matrix[p.name] @ p.matrix_local.inverted() @ b.matrix_local
            basis = local.inverted() @ matrix[b.name] if p else b.matrix_local.inverted() @ matrix[b.name]
            q = basis.to_quaternion()
            if b.name in self.last and q.dot(self.last[b.name]) < 0:
                q.negate()
            self.last[b.name] = q
            pose.rotation_mode = "QUATERNION"
            pose.rotation_quaternion = q
            pose.keyframe_insert("rotation_quaternion", frame=time * FPS)
            if b.name == "pelvis":
                pose.location = basis.to_translation()
                pose.keyframe_insert("location", frame=time * FPS)

    def limb(self, turns, start, names, target, hint):
        """IK hai khúc: đầu khúc ba tới `target`, khớp giữa gập về phía `hint`. `start` là chỗ khớp gốc."""
        a, b, c = names
        h = self.head
        one, two = (h[b] - h[a]).length, (h[c] - h[b]).length
        way = target - start
        far = min(max(way.length, abs(one - two) + 1e-3), (one + two) * 0.9995)
        along = way.normalized()
        side = (hint - along * hint.dot(along)).normalized()
        cos = (one * one + far * far - two * two) / (2 * one * far)
        joint = start + along * one * cos + side * one * math.sqrt(max(0.0, 1 - cos * cos))
        rest_way = h[c] - h[a]
        rest_hint = (h[b] - h[a]) - rest_way * ((h[b] - h[a]).dot(rest_way) / rest_way.length_squared)
        if names[0].startswith("thigh"):  # chân gốc gần thẳng nên chỗ gập không cho biết hướng gối
            rest_hint = AHEAD
        end = start + along * far
        turns[a] = aim(h[b] - h[a], rest_hint, joint - start, side)
        turns[b] = aim(h[c] - h[b], rest_hint, end - joint, side)

    def hand(self, turns, side, along, across):
        rest_along, rest_across = self.palm[side]
        turns["hand_" + side] = aim(rest_along, rest_across, along, across)

    def trunk(self, turns, pelvis, chest, head):
        """Quay chậu, ngực, đầu; các đốt ở giữa chia đều."""
        p, c, e = (m.to_quaternion() for m in (pelvis, chest, head))
        turns["pelvis"] = pelvis
        for name, share in [("spine_01", 0.33), ("spine_02", 0.66), ("spine_03", 1.0)]:
            turns[name] = p.slerp(c, share).to_matrix()
        turns["neck_01"] = c.slerp(e, 0.5).to_matrix()
        turns["head"] = head

    def hang_arm(self, turns, side, swing, elbow, away, chest):
        """Tay buông: `swing` độ ra trước, khuỷu gập `elbow` độ, `away` độ ra ngoài."""
        out = LEFT if side == "l" else -LEFT
        lean = Matrix.Identity(3).to_quaternion().slerp(chest.to_quaternion(), 0.6).to_matrix()
        plane = lean @ turn("Z", (-3 if side == "l" else 3))
        down = plane @ (turn("X", -swing) @ (V((0, 0, -1)) + out * math.tan(math.radians(away)))).normalized()
        fore = plane @ (turn("X", -swing - elbow) @ (V((0, 0, -1)) + out * math.tan(math.radians(away * 0.2)))).normalized()
        h = self.head
        a, b, c = "upperarm_" + side, "lowerarm_" + side, "hand_" + side
        rest_a, rest_b = h[b] - h[a], h[c] - h[b]
        ahead = plane @ turn("X", -swing) @ AHEAD
        turns[a] = aim(rest_a, rest_b, down, ahead)
        turns[b] = aim(rest_b, -rest_a, fore, plane @ turn("X", -swing - elbow) @ AHEAD)
        # Lòng bàn tay hướng vào đùi, ngón trỏ ở phía trước.
        self.hand(turns, side, fore + ahead * 0.10 - out * 0.05, ahead)


# ---- Đi bộ ----

STANCE = 0.62
FLAT_FROM, FLAT_TO = 0.075, 0.30
STRIKE, PUSH = 17.0, 58.0


class Walk:
    def __init__(self, body, speed, period, stoop):
        self.body, self.speed, self.period, self.stoop = body, speed, period, stoop
        self.stride = speed * period
        self.size = self.stride / 1.4
        h = body.head
        self.ankle = h["foot_l"].z
        self.ball = abs(h["ball_l"].y - h["foot_l"].y)
        self.heel = 0.05 * self.ankle / 0.075
        self.leg = (h["calf_l"] - h["thigh_l"]).length + (h["foot_l"] - h["calf_l"]).length
        self.wide = h["thigh_l"].x * 0.62
        self.strike, self.push = STRIKE * min(1, self.size + 0.1), PUSH * min(1.0, 0.35 + 0.65 * self.size)
        self._swing()
        self.lift = 0.022 * self.size
        self.high = self._height()

    def _stance(self, t):
        """(trước, cao, góc bàn chân) của cổ chân; góc dương là mũi ngửa lên."""
        flat = self.stride * (STANCE * 0.5 - 0.07 - t)
        if t < FLAT_FROM:
            pitch, pivot = self.strike * (1 - smooth(t / FLAT_FROM)), -self.heel
        elif t < FLAT_TO:
            pitch, pivot = 0.0, 0.0
        else:
            pitch, pivot = -self.push * ((t - FLAT_TO) / (STANCE - FLAT_TO)) ** 2.0, self.ball
        a = math.radians(pitch)
        arm_s, arm_z = -pivot, self.ankle
        return V((flat + pivot + arm_s * math.cos(a) - arm_z * math.sin(a), arm_z * math.cos(a) + arm_s * math.sin(a), pitch))

    def _swing(self):
        e = 1e-3
        self.a, self.b = self._stance(STANCE), self._stance(0)
        span = 1 - STANCE
        self.va = (self.a - self._stance(STANCE - e)) / e * span
        self.vb = (self._stance(e) - self.b) / e * span
        self.vb.z = 0.0
        self.vb.x *= 0.35
        self.va.z *= 0.5
        self.va.y *= 0.6

    def foot(self, t):
        t %= 1.0
        if t <= STANCE:
            return self._stance(t)
        u = (t - STANCE) / (1 - STANCE)
        u2, u3 = u * u, u * u * u
        p = self.a * (2 * u3 - 3 * u2 + 1) + self.va * (u3 - 2 * u2 + u) + self.b * (3 * u2 - 2 * u3) + self.vb * (u3 - u2)
        # Mũi giày phải khỏi mặt đất: thấp quá thì nâng cổ chân, vào ra êm.
        toe = p.y - self.ankle * math.cos(math.radians(p.z)) + (self.ball + 0.07) * math.sin(math.radians(p.z))
        room = 0.012 * math.sin(math.pi * u) ** 2
        if toe < room:
            p.y += room - toe
        return p

    def hips(self, t):
        a = 2 * math.pi * t
        yaw = -4.5 * self.size * math.cos(a)
        roll = 2.2 * math.sin(a + 0.35)
        sway = 0.016 * math.sin(a - 0.25)
        pelvis = turn("Z", yaw) @ turn("Y", -roll) @ turn("X", 2 + self.stoop * 0.3)
        return pelvis, sway

    def _hip_places(self, t):
        pelvis, sway = self.hips(t)
        h = self.body.head
        return {s: h["pelvis"] + V((sway, 0, 0)) + pelvis @ (h["thigh_" + s] - h["pelvis"]) for s in "lr"}

    def _wave(self, t):
        return -self.lift * math.cos(4 * math.pi * (t - 0.05))

    def _height(self):
        """Chậu cao nhất mà chân nào cũng với tới bàn chân, gối còn hơi chùng."""
        best = 9.0
        for i in range(60):
            t = i / 60
            for s, late in (("l", 0.0), ("r", 0.5)):
                f, hip = self.foot(t + late), self._hip_places(t)[s]
                x = self.wide if s == "l" else -self.wide
                flat = (f.x + hip.y) ** 2 + (x - hip.x) ** 2
                reach = math.sqrt(max((self.leg * 0.998) ** 2 - flat, 0.01))
                best = min(best, f.y + reach - hip.z - self._wave(t))
        return best

    def pose(self, t):
        body, turns = self.body, {}
        pelvis, sway = self.hips(t)
        a = 2 * math.pi * t
        chest = turn("Z", 5.5 * self.size * math.cos(a)) @ turn("X", 3.0 + 2.0 * self.size + self.stoop)
        head = turn("Z", 1.0 * math.cos(a)) @ turn("X", 1.0 + self.stoop * 0.25 - 1.0 * math.cos(2 * a))
        body.trunk(turns, pelvis, chest, head)
        shift = V((sway, 0, self.high + self._wave(t)))
        place, _ = body.solve(turns, shift)
        for s, late, out in (("l", 0.0, 1), ("r", 0.5, -1)):
            f = self.foot(t + late)
            toe_out = turn("Z", 6 * out)
            target = V((self.wide * out, -f.x, f.y))
            body.limb(turns, place["thigh_" + s], ("thigh_" + s, "calf_" + s, "foot_" + s), target, toe_out @ AHEAD)
            level = toe_out @ self.level(s)
            turns["foot_" + s] = toe_out @ turn("X", -f.z) @ self.level(s)
            turns["ball_" + s] = level if f.z < 0 and (t + late) % 1.0 <= STANCE + 0.06 else turns["foot_" + s] @ turn("X", 0)
            swing = -math.cos(a + (0 if s == "l" else math.pi) - 0.15)
            big = 12 + 12 * self.size
            body.hang_arm(turns, s, swing * big - 5 + self.stoop * 0.4, 12 + 8 * self.size * (1 + swing) + self.stoop * 0.6, 10.0, chest)
        return turns, shift

    def level(self, side):
        """Bàn chân gốc chỉ hơi chếch ra ngoài: xoay cho thẳng về trước."""
        way = self.body.head["ball_" + side] - self.body.head["foot_" + side]
        return turn("Z", -math.degrees(math.atan2(way.x, -way.y)))


def cadence(speed, leg):
    """Thời gian một chu kỳ hai bước, s: sải chân dài theo căn bậc hai của tốc độ, người thấp thì bước nhanh hơn."""
    step = 0.62 * math.sqrt(speed / 1.3) * leg / 0.80
    return 2 * step / speed


def add_walk(body, name, speed, stoop):
    h = body.head
    leg = (h["calf_l"] - h["thigh_l"]).length + (h["foot_l"] - h["calf_l"]).length
    # Số khung hình chẵn để khung cuối trùng khung đầu và hai chân lệch đúng nửa chu kỳ.
    frames = 2 * round(cadence(speed, leg) * FPS / 2)
    walk = Walk(body, speed, frames / FPS, stoop)
    body.begin(name + "-loop")
    for i in range(frames + 1):
        body.key(i / FPS, *walk.pose((i % frames) / frames))
    return {"speed": speed, "seconds": round(frames / FPS, 4), "loop": True}


# ---- Đứng ----

def add_stand(body, name, stoop, hip, seconds=6.0):
    """Đứng chờ; `hip` là nửa bề ngang hông tính cả quần, để tay buông sát thân mà không lún vào đùi."""
    h = body.head
    upper, fore = (h["lowerarm_l"] - h["upperarm_l"]).length, (h["hand_l"] - h["lowerarm_l"]).length
    away = max(3.0, math.degrees(math.atan((hip + 0.018 - h["upperarm_l"].x) / (upper + 0.2 * fore))))
    frames = round(seconds * FPS)
    leg = (h["calf_l"] - h["thigh_l"]).length + (h["foot_l"] - h["calf_l"]).length
    walk = Walk(body, 1.0, 1.0, stoop)
    body.begin(name + "-loop")
    for i in range(frames + 1):
        a = 2 * math.pi * (i % frames) / frames
        turns = {}
        pelvis = turn("Y", 2.5) @ turn("Z", 4) @ turn("X", stoop * 0.3 + 1)
        chest = turn("Z", 2 + math.sin(a)) @ turn("Y", -1.5) @ turn("X", stoop + 1.5 + 0.7 * math.sin(3 * a))
        head = turn("Z", 13 * math.sin(a) + 5 * math.sin(2 * a + 1)) @ turn("X", stoop * 0.3 + 2 * math.sin(a + 2))
        body.trunk(turns, pelvis, chest, head)
        shift = V((-0.028 + 0.006 * math.sin(a), 0.01, 0))
        feet = {"l": (V((0.125, -0.05, h["foot_l"].z)), 14), "r": (V((-0.075, 0.02, h["foot_r"].z)), -8)}
        place, _ = body.solve(turns, shift)
        need = place["thigh_r"] - feet["r"][0]
        shift.z = math.sqrt((leg * 0.996) ** 2 - need.x ** 2 - need.y ** 2) - need.z
        place, _ = body.solve(turns, shift)
        for s in "lr":
            at, out = feet[s]
            body.limb(turns, place["thigh_" + s], ("thigh_" + s, "calf_" + s, "foot_" + s), at, turn("Z", out) @ AHEAD)
            turns["foot_" + s] = turn("Z", out) @ walk.level(s)
            body.hang_arm(turns, s, -2 + stoop * 0.5 + 1.2 * math.sin(a), 8 + stoop, away, chest)
        body.key(i / FPS, turns, shift)
    return {"speed": 0.0, "seconds": round(frames / FPS, 4), "loop": True}


# ---- Ngồi xe ----

def _sit(body, bike, back, steer, foot_down):
    b = cast.BIKES[bike]
    h, turns = body.head, {}
    seat = b["back_seat" if back else "seat"]
    lean = 4 if back else (9 if bike == "xe_so" else 7)
    pelvis = turn("X", -6)
    # Đánh lái hết cỡ thì tay ngoài phải với: vai xoay theo ghi đông, người chồm tới.
    lean += 7 * (steer / cast.STEER) ** 2
    chest = turn("X", lean) @ turn("Z", steer * 0.35)
    head = turn("X", 3) @ turn("Z", steer * 0.5)
    if foot_down and not back:
        pelvis = turn("Y", 5) @ pelvis
    body.trunk(turns, pelvis, chest, head)
    # Khớp háng cao hơn mặt yên chừng 9,5 cm.
    hips = (h["thigh_l"] + h["thigh_r"]) / 2
    size = (h["head"].z - hips.z) / 0.62
    shift = V((0.035 if foot_down and not back else 0, seat[0], seat[1] + 0.095 * size)) - V((0, hips.y, hips.z))
    place, _ = body.solve(turns, shift)
    peg = b["back_peg" if back else "peg"]
    sole = h["foot_l"].z
    flat = Walk(body, 1.0, 1.0, 0)
    for s, out in (("l", 1), ("r", -1)):
        at, toe, knee = V((peg[0] * out, peg[1], peg[2])), 10 * out, V((0.16 * out, -1, 0.35))
        # Gầm bàn chân tựa lên chỗ để chân; xe ga thì cả bàn chân nằm trên sàn.
        ankle = at + V((0, 0.02 if bike == "xe_ga" and not back else 0.075, sole))
        if foot_down and s == "l" and not back:
            ankle, toe, knee = V((0.33, 0.02, sole + 0.012)), 16, V((0.35, -1, 0.1))
        if back:
            knee = V((0.30 * out, -1, 0.4))
        body.limb(turns, place["thigh_" + s], ("thigh_" + s, "calf_" + s, "foot_" + s), ankle, knee)
        turns["foot_" + s] = turn("Z", toe) @ flat.level(s)
        if back:
            # Hai tay vịn hông người lái.
            hold = V((0.175 * out, b["seat"][0] + 0.03, b["seat"][1] + 0.20))
            along, across, elbow = V((-0.12 * out, -1, -0.12)), V((-0.15 * out, 0.1, 1)), V((0.9 * out, 0.2, -0.7))
        else:
            axis = V((0, math.sin(math.radians(b["rake"])), math.cos(math.radians(b["rake"]))))
            pivot = V((0, *b["steer_at"]))
            wheel = Matrix.Rotation(math.radians(steer), 3, axis)
            hold = pivot + wheel @ (V((b["grip"][0] * out, b["grip"][1], b["grip"][2])) - pivot)
            along, across, elbow = wheel @ V((-0.10 * out, -1, -0.28)), wheel @ V((-out, -0.25, 0.0)), V((0.75 * out, 0.35, -0.8))
        palm = body.palm[s][0].length
        wrist = hold - along.normalized() * palm * 0.92 + (V((0.022 * out, 0, 0)) if back else V((0, 0, 0.022)))
        body.limb(turns, place["upperarm_" + s], ("upperarm_" + s, "lowerarm_" + s, "hand_" + s), wrist, elbow)
        body.hand(turns, s, along, across)
    return turns, shift


def add_ride(body, bike):
    """Clip ngồi xe `bike`: lái (giây 0 là lái hết trái, giữa clip là thẳng, cuối là hết phải), chống chân, ngồi sau."""
    clips = {}
    body.begin("lai_" + bike)
    for i in range(FPS + 1):
        # Góc dương quay ngược kim đồng hồ nhìn từ trên: đầu xe hướng -Y nên là sang trái.
        body.key(i / FPS, *_sit(body, bike, False, cast.STEER * (1 - 2 * i / FPS), False))
    clips["lai_" + bike] = {"seconds": 1.0, "loop": False, "steer": cast.STEER}
    for name, back, down in (("chong_chan_", False, True), ("ngoi_sau_", True, False)):
        body.begin(name + bike)
        for i in (0, 1):
            body.key(i, *_sit(body, bike, back, 0.0, down))
        clips[name + bike] = {"seconds": 1.0, "loop": False}
    return clips
