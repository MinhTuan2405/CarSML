# Dựng xe người chơi từ model gốc (Volvo S90 của lazercar, CC BY 4.0).
#   blender -b --python tools/prep_player_sedan.py -- <volvo.glb gốc> <game/models/player_sedan.glb> <game/models/player_sedan_lod.glb>
# - Đổi dáng đầu xe, đuôi xe và mâm để không còn là xe của hãng nào: xem restyle_sedan.py.
# - Phần nhìn gần giữ nguyên lưới gốc. Phần khuất hoặc nhìn từ xa mới cắt, mỗi phần có mức lệch cho phép (mm).
# - Gỡ logo và chữ hiệu ở cả lưới lẫn texture, rồi vá kín chỗ gỡ.
# - Gộp thành các node mà game dùng: Body, Outside, WheelFL/FR/RL/RR, Steering, Screen, RearMirror, Speedo, GlassL/GlassR/GlassC.
#   Outside là phần vỏ không thấy được từ ghế lái (cụm đèn, cản, lưới tản nhiệt, gầm, phanh).
#   Bánh xe có gốc ở tâm lốp. Steering có trục Z (trong Godot) trùng trục lái, hướng về người lái.
#   StalkL, StalkR: cần xi nhan và cần gạt mưa, gốc ở đầu trong, trục Z (trong Godot) trùng trục lái.
#   WiperL, WiperR: hai cần gạt, gốc ở trục quay, kèm hoạt cảnh ghi hướng quay từ nằm nghỉ tới hết hành trình.
#   GateAuto, GateManual, ShiftAuto, ShiftManual: bệ và cần số của hai loại hộp số, thay núm chọn số gốc; xem shifter_sedan.py.
#   Vật liệu Lamp_*: từng loại đèn, game bật tắt bằng độ phát sáng.
#   Glass*: mặt kính của ba gương; gốc giữa kính, X sang phải và Y lên theo người nhìn vào gương, UV phủ kín 0..1.
# - Xuất thêm bản rút gọn, không kèm ảnh, cho hình trong gương và để đổ bóng (xem LOD).
import os
import re
import sys
import time

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from restyle_sedan import restyle  # noqa: E402
from shifter_sedan import build_shifter  # noqa: E402

SRC, OUT, OUT_LOD = sys.argv[sys.argv.index('--') + 1:]
LENGTH = 4.96  # chiều dài xe thật, mét

# Object bị gỡ. Phần bị thay khi đổi dáng thì restyle_sedan.py tự gỡ.
LOGO = 'emblem|logo|letter|badge|inscription'
OLD_SHIFTER = '^Shifterknob'

# (mẫu tên object, mức lệch cho phép tính bằng mm; xem cut). Không khớp mẫu nào thì giữ nguyên lưới.
CUT = [
    (r'^Underbody|^Caliper|^Brake Disc|^Wheelhub', 1.0),
    (r'^Floor|Carpet|Pedal|^SeatBelts Rear|^RearShelf|^LeafCatcher', 0.6),
    (r'^Rear Seats|DoorPanelRear', 0.25),
    (r'^Tire', 0.4),
    (r'^SeatBelts Front|^PlasticTrim|^WindsheildWiper', 0.2),
    (r'^Rim (FL|FR|RL|RR)', 0.3),
]

# Bản rút gọn: (mẫu tên object, mức lệch mm; None là bỏ hẳn). Dòng khớp đầu tiên được dùng.
# Phần ngoài thấy được ở mép gương giữ sát hơn; nội thất chỉ còn để đổ bóng nên cắt mạnh.
LOD = [
    (r'^Caliper|^Brake Disc|^Wheelhub|Bolt|Pedal', None),
    (r'^Grille (Mesh|Trim)|^Foglight|^Headlight (Details|Projector)|^Taillight (Edge|Stop)|^Reverselight|Reflector', None),
    (r'^SeatBelts Rear|WindsheildWiper|^Stalk|Turnsignal', None),
    (r'^MIrror_(Glass|Plastic|Black)|^Glass|_Glass_0|^Taillight glass', 0.8),
    (r'^Door (Front|Rear)( Handle)?_(Car Paint|Chrome|Black)|^(Body Frame|QuarterPanel)_Car|^QuarterPanel', 0.3),  # hông xe, ở mép gương
    (r'Car Paint', 1.0),
    (r'_rubber_|_Chrome_|^Door', 2.0),
    (r'^Tire|^Rim', 8.0),
    (r'Seat|^Underbody|null|Carpet', 5.0),
    # Táp-lô che nắng cho hộp giữa và chỗ để chân: hở vài milimét là có đốm nắng lọt vào.
    (r'Dashboard|InfoTainment|Speedo|LeafCatcher', 1.0),
    (r'^SteeringWheel|^MIrror|^Rearview', 1.0),
    (r'', 2.5),
]
# Mỗi vật liệu là một lệnh vẽ cho từng gương và từng tầng bóng, nên bản rút gọn gộp các vật liệu gần giống nhau.
LOD_MATERIALS = {
    'rubber': 'Black_Glossy', 'Metal_Black_Rough': 'Black_Glossy', 'null': 'Black_Glossy', 'Black_Glass': 'Black_Glossy',
    'Plastic': 'Black_Glossy', 'Glass_headlights': 'Glass', 'Lamp_Tail': 'Lamp_Red', 'Lamp_Daylight': 'Chrome', 'Rim_Machined': 'Chrome',
    'Shell': 'LodInterior', 'DoorPanelRear': 'LodInterior', 'DoorPanelFront': 'LodInterior', 'Front_Seat': 'LodInterior',
    'infotainmentScreen': 'LodInterior', 'Speedometer': 'LodInterior', 'Rear_Seats': 'LodInterior', 'Dashboard': 'LodInterior', 'CenterConsole': 'LodInterior', 'Steeringwheel': 'LodInterior',
}

# Phần vỏ không thấy được từ ghế lái, chiếm khoảng một phần tư số tam giác: game tắt đi khi camera ở trong xe.
OUTSIDE = 'headlight|taillight|foglight|grille|bumper|underbody|reverselight|caliper|brake disc|wheelhub'


def group_of(name):
    """Node trong game mà object thuộc về."""
    m = re.search(r'[ _](FL|FR|RL|RR)_', name)
    if m and not re.search('caliper', name, re.I):
        return 'Wheel' + m[1]
    if name.startswith('SteeringWheel'):
        return 'Steering'
    if name.startswith('RearviewMirror_'):
        return 'RearMirror'
    if re.search(OUTSIDE, name, re.I):
        return 'Outside'
    if name.startswith('Stalk'):
        return name.split('_')[0]
    if name.startswith('WindsheildWiper'):
        return 'WiperL' if 'Left' in name else 'WiperR'
    if 'infotainmentScreen' in name:
        return 'Screen'
    if 'Speedometer' in name:
        return 'Speedo'
    return 'Body'


def triangles(mesh):
    mesh.calc_loop_triangles()
    return len(mesh.loop_triangles)


# ---------- Pháp tuyến ----------
def corner_normals(mesh):
    a = np.empty(len(mesh.loops) * 3, np.float32)
    mesh.corner_normals.foreach_get('vector', a)
    return a.reshape(-1, 3)


def edit_keeping_normals(mesh, fn):
    """Sửa lưới bằng bmesh mà không làm mất pháp tuyến gốc. fn(bm, lớp pháp tuyến)."""
    at = mesh.attributes.new('nn', 'FLOAT_VECTOR', 'CORNER')
    at.data.foreach_set('vector', corner_normals(mesh).ravel())
    bm = bmesh.new()
    bm.from_mesh(mesh)
    fn(bm, bm.loops.layers.float_vector['nn'])
    bm.to_mesh(mesh)
    bm.free()
    at = mesh.attributes['nn']
    a = np.empty(len(mesh.loops) * 3, np.float32)
    at.data.foreach_get('vector', a)
    mesh.attributes.remove(at)
    mesh.normals_split_custom_set(a.reshape(-1, 3).tolist())


# ---------- Cắt lưới có kiểm soát ----------
def modifier(o, kind, **kw):
    bpy.context.view_layer.objects.active = o
    m = o.modifiers.new('m', kind)
    for k, v in kw.items():
        setattr(m, k, v)
    bpy.ops.object.modifier_apply(modifier=m.name)


def copy_normals(src, dst):
    """Lấy pháp tuyến của lưới gốc cho lưới đã cắt, nên mặt cong vẫn mịn dù ít tam giác hơn."""
    src.calc_loop_triangles()
    co = np.empty(len(src.vertices) * 3, np.float32)
    src.vertices.foreach_get('co', co)
    co = co.reshape(-1, 3)
    tv = np.empty(len(src.loop_triangles) * 3, np.int32)
    tl = tv.copy()
    src.loop_triangles.foreach_get('vertices', tv)
    src.loop_triangles.foreach_get('loops', tl)
    tv, tl = tv.reshape(-1, 3), tl.reshape(-1, 3)
    tree = BVHTree.FromPolygons(co.tolist(), tv.tolist())
    nor = corner_normals(src)
    flat = np.cross(co[tv[:, 1]] - co[tv[:, 0]], co[tv[:, 2]] - co[tv[:, 0]])
    flat /= np.linalg.norm(flat, axis=1)[:, None] + 1e-12
    n = len(dst.loops)
    vi, first = np.empty(n, np.int32), np.empty(len(dst.polygons), np.int32)
    dst.loops.foreach_get('vertex_index', vi)
    dst.polygons.foreach_get('loop_total', first)
    face = np.repeat(np.arange(len(first)), first)
    v = np.empty(len(dst.vertices) * 3, np.float32)
    dst.vertices.foreach_get('co', v)
    v = v.reshape(-1, 3)
    mid, fn = np.empty(len(first) * 3, np.float32), np.empty(len(first) * 3, np.float32)
    dst.polygons.foreach_get('center', mid)
    dst.polygons.foreach_get('normal', fn)
    mid, fn = mid.reshape(-1, 3)[face], fn.reshape(-1, 3)[face]
    # Nhích vào trong mặt để ở cạnh sắc không lấy nhầm pháp tuyến của mặt bên kia.
    P = v[vi] * 0.92 + mid * 0.08
    hits = [tree.find_nearest(p) for p in P.tolist()]
    H, t = np.array([h[0] for h in hits]), np.array([h[2] for h in hits])
    ok = (flat[t] * fn).sum(1) >= 0.6
    for i in np.nonzero(~ok)[0]:
        near = [q for q in tree.find_nearest_range(P[i].tolist(), 0.0015) if flat[q[2]] @ fn[i] >= 0.6]
        if near:
            q = min(near, key=lambda q: q[3])
            H[i], t[i], ok[i] = q[0], q[2], True
    a, b, c = (co[tv[t, k]] for k in range(3))
    w = np.stack([np.linalg.norm(np.cross(x - H, y - H), axis=1) for x, y in ((b, c), (c, a), (a, b))], 1)
    out = (w[:, :, None] * nor[tl[t]]).sum(1)
    m = np.linalg.norm(out, axis=1)
    ok &= m > 1e-12
    out = np.where(ok[:, None], out / np.maximum(m, 1e-12)[:, None], fn)
    dst.shade_smooth()
    dst.normals_split_custom_set(out.tolist())


RATIO = {}


def cut(o, mm, lo=0.05, steps=4, keep_normals=True):
    """Giảm lưới mà 99,8% điểm lệch không quá mm so với bản gốc (điểm tệ nhất 3 lần mm); pháp tuyến lấy lại từ bản gốc."""
    src = o.copy()
    src.data = o.data.copy()
    bpy.context.collection.objects.link(src)
    # glTF tách đỉnh ở đường nối UV: không hàn lại thì cắt lưới sẽ bung khe.
    base = o.data.copy()
    bm = bmesh.new()
    bm.from_mesh(base)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(base)
    bm.free()
    if 'custom_normal' in base.attributes:
        base.attributes.remove(base.attributes['custom_normal'])
    pts = [v.co for v in base.vertices][::max(1, len(base.vertices) // 15000)]
    kind = re.sub('FL|FR|RL|RR', '', o.name)  # bốn bánh giống nhau: dò một lần
    hi, best = 1.0, None
    known = RATIO.get(kind)
    for _ in range(1 if known else steps):
        r = known or (lo * hi) ** 0.5
        o.data = base.copy()
        modifier(o, 'DECIMATE', ratio=r)
        tree = BVHTree.FromObject(o, bpy.context.evaluated_depsgraph_get())
        d = np.array([tree.find_nearest(p)[3] for p in pts]) * 1000
        if known or np.percentile(d, 99.8) <= mm and d.max() <= mm * 3:
            hi, best = r, o.data
            RATIO[kind] = r
        else:
            lo = r
    if best is None:
        o.data = src.data
    else:
        o.data = best
        if keep_normals:
            copy_normals(src.data, o.data)
        else:
            o.data.shade_smooth()
            o.data.set_sharp_from_angle(angle=0.7)
    bpy.data.objects.remove(src)


# ---------- Vá tâm vô lăng ----------
def thin_plate(xy, val):
    """Mặt mịn đi qua các điểm đã cho; trả về hàm tính giá trị tại điểm mới."""
    def phi(a, b):
        r2 = ((a[:, None] - b[None]) ** 2).sum(-1)
        return r2 * np.log(r2 + 1e-18)
    n = len(xy)
    one = np.c_[np.ones(n), xy]
    A = np.block([[phi(xy, xy) + np.eye(n) * 1e-7, one], [one.T, np.zeros((3, 3))]])
    w = np.linalg.solve(A, np.r_[val, np.zeros((3, val.shape[1]))])
    return lambda q: phi(q, xy) @ w[:n] + np.c_[np.ones(len(q)), q] @ w[n:]


def patch_hub(o, emblem):
    """Bỏ hốc tròn chứa logo giữa vô lăng, phủ bằng mặt cong mịn nối liền với phần da xung quanh. Trả hướng trục lái."""
    E = np.array([v.co for v in emblem.data.vertices])
    c = (E.min(0) + E.max(0)) / 2
    n = np.linalg.svd(E - E.mean(0))[2][2]
    n *= np.sign(n[1])  # hướng về người lái
    ax = np.cross([0, 0, 1.0], n)
    ax /= np.linalg.norm(ax)
    ay = np.cross(n, ax)
    R = np.array([ax, ay, n])
    RAD = 0.0310

    def fn(bm, nn):
        uv = bm.loops.layers.uv.active
        loc = {v: R @ (np.array(v.co) - c) for v in bm.verts}
        near = {v for v, p in loc.items() if abs(p[2]) < 0.009 and np.hypot(p[0], p[1]) < RAD}
        dead = [f for f in bm.faces if any(v in near for v in f.verts)
                and all(np.hypot(*loc[v][:2]) < RAD + 0.015 and abs(loc[v][2]) < 0.009 for v in f.verts)]
        dead_set = set(dead)
        # Đỉnh bị tách ở đường nối nên nhận biết viền bằng vị trí.
        key = lambda v: tuple(np.round(loc[v] * 1e5).astype(int))
        inside, outside = {}, set()
        for f in bm.faces:
            tgt = f in dead_set
            if not tgt and all(np.hypot(*loc[v][:2]) > RAD + 0.03 for v in f.verts):
                continue
            for l in f.loops:
                e = tuple(sorted((key(l.vert), key(l.link_loop_next.vert))))
                (inside.setdefault(e, (l.vert, l.link_loop_next.vert)) if tgt else outside.add(e))
        rim = [p for e, p in inside.items() if e in outside]
        # Mẫu để dựng mặt cong: đỉnh nằm ngay ngoài viền, thuộc mặt trên.
        rim_keys = {key(v) for p in rim for v in p}
        ring, ring_uv, used = [], [], set()
        for f in bm.faces:
            if f in dead_set:
                continue
            for l in f.loops:
                p = loc[l.vert]
                r = np.hypot(p[0], p[1])
                if key(l.vert) not in used and p[2] > -0.004 and (key(l.vert) in rim_keys or RAD < r < RAD + 0.007):
                    used.add(key(l.vert))
                    ring.append(p)
                    ring_uv.append(l[uv].uv[:])
        ring = np.array(ring)
        height = thin_plate(ring[:, :2], ring[:, 2:])
        lin = np.linalg.lstsq(np.c_[np.ones(len(ring)), ring[:, :2]], np.array(ring_uv), rcond=None)[0]
        # Viền cộng các vòng điểm bên trong, chia tam giác Delaunay.
        ids, pts, rim_z = {}, [], []
        for p in rim:
            for v in p:
                if key(v) not in ids:
                    ids[key(v)] = len(pts)
                    pts.append(loc[v][:2])
                    rim_z.append(loc[v][2])
        nb = len(pts)
        rmin = min(np.hypot(*p) for p in pts)
        for i in range(8):
            rr = rmin * 0.93 * i / 7
            for j in range(max(1, i * 8)):
                t = 2 * np.pi * (j + 0.5 * (i % 2)) / max(1, i * 8)
                pts.append(np.array([rr * np.cos(t), rr * np.sin(t)]))
        edges = [(ids[key(a)], ids[key(b)]) for a, b in rim]
        co, _, tri, orig, _, _ = delaunay_2d_cdt([Vector(p) for p in pts], edges, [], 1, 1e-7)
        co = np.array(co)
        z = height(co)[:, 0]
        for i, src in enumerate(orig):
            if src and src[0] < nb:
                z[i] = rim_z[src[0]]
        step = 2e-4
        gx = (height(co + [step, 0]) - height(co - [step, 0]))[:, 0] / (2 * step)
        gy = (height(co + [0, step]) - height(co - [0, step]))[:, 0] / (2 * step)
        N = np.c_[-gx, -gy, np.ones(len(co))]
        N = N / np.linalg.norm(N, axis=1)[:, None] @ R
        W = np.c_[co, z] @ R + c
        mat = dead[0].material_index
        bmesh.ops.delete(bm, geom=dead, context='FACES')
        vs = [bm.verts.new(p) for p in W]
        for t in tri:
            a, b, d = (co[i] for i in t)
            if (b[0] - a[0]) * (d[1] - a[1]) - (b[1] - a[1]) * (d[0] - a[0]) < 0:
                t = t[::-1]
            f = bm.faces.new([vs[i] for i in t])
            f.material_index, f.smooth = mat, True
            for l, i in zip(f.loops, t):
                l[nn] = N[i]
                l[uv].uv = np.array([1, *co[i]]) @ lin
        print(f'@@va vô lăng: bỏ {len(dead)} mặt, thêm {len(tri)}, viền {nb} đỉnh, mẫu {len(ring)}')
    edit_keeping_normals(o.data, fn)
    return n


# ---------- Vá texture ----------
class Tex:
    """Ảnh của model dưới dạng mảng, gốc tọa độ ở góc trên trái như khi xem ảnh."""
    def __init__(self, n):
        self.im = bpy.data.images[f'Image_{n}']
        w, h = self.im.size
        a = np.empty(w * h * 4, np.float32)
        self.im.pixels.foreach_get(a)
        self.a = a.reshape(h, w, 4)[::-1].copy()

    def flat(self, x0, y0, x1, y1):
        """Tô phẳng bằng màu phổ biến nhất trong ô."""
        q = self.a[y0:y1, x0:x1]
        q[:] = np.median(q.reshape(-1, 4), axis=0)
        return self

    def smooth(self, x0, y0, x1, y1):
        """Xóa ô rồi nội suy màu từ viền vào."""
        q = self.a[y0 - 1:y1 + 1, x0 - 1:x1 + 1]
        q[1:-1, 1:-1] = np.median(np.r_[q[0], q[-1], q[:, 0], q[:, -1]], axis=0)
        for _ in range(1500):
            q[1:-1, 1:-1] = (q[:-2, 1:-1] + q[2:, 1:-1] + q[1:-1, :-2] + q[1:-1, 2:]) / 4
        return self

    def clone(self, x0, y0, x1, y1, dx, dy):
        """Chép vân da từ chỗ sạch bên cạnh."""
        self.a[y0:y1, x0:x1] = self.a[y0 + dy:y1 + dy, x0 + dx:x1 + dx].copy()
        return self

    def save(self):
        self.im.pixels.foreach_set(self.a[::-1].astype(np.float32).ravel())
        self.im.update()
        self.im.pack()


def tire_text(n, cx, cy, r0, r1):
    """Hông lốp có chữ Dunlop đúc nổi: giữ các gờ tròn đồng tâm, bỏ chữ, bằng trung vị theo góc ở từng bán kính."""
    t = Tex(n)
    h, w = t.a.shape[:2]
    y, x = np.mgrid[0:h, 0:w]
    r, th = np.hypot(x - cx, y - cy), np.arctan2(y - cy, x - cx)
    m = (r > r0) & (r < r1)
    nx, ny = t.a[..., 0] * 2 - 1, 1 - t.a[..., 1] * 2  # trục y của ảnh hướng xuống
    rad, tan = nx * np.cos(th) + ny * np.sin(th), -nx * np.sin(th) + ny * np.cos(th)
    b = np.round(r).astype(int)
    prof = np.zeros((b[m].max() + 2, 2))
    for i in range(b[m].min(), b[m].max() + 1):
        q = m & (b == i)
        prof[i] = np.median(rad[q]), 0
    R = prof[b[m], 0]
    t.a[..., 0][m] = (R * np.cos(th[m]) + 1) / 2
    t.a[..., 1][m] = (1 - R * np.sin(th[m])) / 2
    t.a[..., 2][m] = (np.sqrt(1 - R ** 2) + 1) / 2
    t.save()


def clean_pillar(objs):
    """Ảnh pháp tuyến của trần và trụ A có đốm nhiễu, nhìn từ ghế lái thành vết móp. Làm phẳng vùng đó."""
    t = Tex(14)
    h, w = t.a.shape[:2]
    area = np.zeros((h, w), bool)
    grid = np.array([(i, j, 24 - i - j) for i in range(25) for j in range(25 - i)]) / 24
    for o in objs:
        m = o.data
        uv = m.uv_layers.active.data
        for f in m.polygons:
            c = f.center
            if abs(c.x) > 0.34 and c.z > 0.96 and c.y < 0.1:
                q = grid @ np.array([uv[i].uv[:] for i in f.loop_indices][:3])
                area[np.clip((1 - q[:, 1]) * h, 0, h - 1).astype(int), np.clip(q[:, 0] * w, 0, w - 1).astype(int)] = True

    for _ in range(2):  # lan thêm hai điểm ảnh để mép không lem
        b = area.copy()
        b[1:] |= area[:-1]
        b[:-1] |= area[1:]
        b[:, 1:] |= area[:, :-1]
        b[:, :-1] |= area[:, 1:]
        area = b
    t.a[area, :3] = 128 / 255, 128 / 255, 1
    t.save()
    print(f'@@tẩy nhiễu trần và trụ A: {area.sum()} điểm ảnh')


def patch_textures():
    for n in (18, 19, 20):  # tựa đầu: Inscription
        Tex(n).clone(858, 438, 918, 462, 0, 40).save()
    t = Tex(18)  # nhãn cờ Thụy Điển ở cạnh ghế trước
    q = t.a[640:1024, 130:285]
    flag = (q[..., 2] > q[..., 0] + 0.08) | (q[..., 0] - q[..., 2] > 0.3)
    for _ in range(3):
        flag[1:] |= flag[:-1]; flag[:-1] |= flag[1:]; flag[:, 1:] |= flag[:, :-1]; flag[:, :-1] |= flag[:, 1:]
    q[flag] = t.a[600, 700]
    t.save()
    for n in (9, 10, 11):  # loa cửa sau: Bowers & Wilkins
        Tex(n).flat(943, 652, 952, 708).flat(962, 632, 978, 706).save()
    for n in (15, 16, 17):  # loa cửa trước: nhãn nhỏ
        Tex(n).flat(264, 783, 277, 802).flat(254, 807, 270, 818).flat(958, 967, 978, 980).flat(945, 975, 953, 988).save()
    for n in (30, 31, 32):  # táp-lô: chữ trên nẹp chrome, hình khắc, nhãn kim loại
        Tex(n).flat(868, 923, 904, 933).flat(527, 300, 556, 318).flat(890, 533, 924, 560).save()
    Tex(1).flat(183, 178, 264, 455).save()  # cùm phanh: Wilwood
    tire_text(8, 701, 256, 180, 236)  # hông lốp: Dunlop
    t = Tex(34)  # đồng hồ: Google và địa danh ở bản đồ mẫu
    for b in [(590, 350, 720, 374), (466, 357, 568, 380), (290, 466, 356, 484), (368, 470, 475, 494), (338, 522, 398, 546),
              (655, 452, 714, 494), (140, 362, 190, 418)]:
        t.smooth(*b)
    t.save()
    t = Tex(35)  # màn hình giữa: Google, Spotify; game vẽ GPS đè lên
    t.a[:] = (0.012, 0.016, 0.024, 1)
    t.save()


# ---------- Cần điều khiển và gạt mưa ----------
def split_sides(o, names):
    """Tách một object thành hai: phần x > 0 (bên trái xe) và phần còn lại, quanh giữa object."""
    lo, hi = extent(o)
    mid, parts = (lo[0] + hi[0]) / 2, []
    for name, left in zip(names, (True, False)):
        c = o.copy()
        c.data = o.data.copy()
        c.name = name
        bpy.context.scene.collection.objects.link(c)
        edit_keeping_normals(c.data, lambda bm, _: bmesh.ops.delete(bm, geom=[f for f in bm.faces if (f.calc_center_median().x > mid) != left], context='FACES'))
        parts.append(c)
    bpy.data.objects.remove(o)
    return parts


def stalk_frame(o, wheel):
    """Gốc ở đầu trong của cần, trục trùng trục lái."""
    a = np.array([v.co[:] for v in o.data.vertices])
    inner = np.argsort(np.abs(a[:, 0] - wheel.translation.x))[:200]
    return Matrix.Translation(Vector(a[inner].mean(0))) @ wheel.to_3x3().to_4x4()


# Hai cần gạt quét cùng chiều, từ nằm ngang chân kính lên phía trụ A bên lái.
WIPE_STEPS = 12


def wiper_poses(o, glass, pivot_x, sweep):
    """Kính cong nên trục quay cố định làm lưỡi gạt chìm vào kính hoặc hở ra. Ở mỗi góc quét, nghiêng cần một chút để lưỡi luôn
    cách kính như lúc nằm nghỉ. Trả gốc quay và danh sách ma trận quay, từ nằm nghỉ tới hết hành trình."""
    a = np.array([v.co[:] for v in o.data.vertices])
    base = a[np.abs(a[:, 0] - pivot_x) < 0.02]
    pivot = (base.min(0) + base.max(0)) / 2
    tree = BVHTree.FromPolygons([v.co[:] for v in glass.data.vertices], [p.vertices[:] for p in glass.data.polygons])
    reach = np.hypot(*(a - pivot)[:, :2].T)
    blade = a[(reach > 0.25)]
    # Chỉ lấy mép dưới của lưỡi, là phần chạm kính.
    keys = np.round(np.hypot(*(blade - pivot)[:, :2].T) / 0.03).astype(int)
    gap = np.array([(Vector(p) - tree.find_nearest(p)[0]).dot(tree.find_nearest(p)[1]) for p in blade.tolist()])
    up = np.sign(np.median(gap))
    pick = np.array([np.nonzero(keys == k)[0][np.argmin(up * gap[keys == k])] for k in np.unique(keys)])
    tip, rest = blade[pick] - pivot, up * gap[pick]
    normal = Vector(tree.find_nearest(Vector(blade.mean(0)))[1]) * up
    side = normal.cross(Vector((0, 0, 1))).normalized()
    slope = normal.cross(side)

    def error(rot):
        """Lệch của lưỡi khỏi khoảng cách kính lúc nghỉ, mét; dương là hở ra."""
        out = []
        for p, r in zip(tip, rest):
            q = Vector(pivot) + rot @ Vector(p)
            hit = tree.find_nearest(q)
            out.append((q - hit[0]).dot(hit[1]) * up - r)
        return np.array(out)
    poses, tilt, worst = [], np.zeros(2), 0
    for i in range(WIPE_STEPS + 1):
        spin = Matrix.Rotation(np.radians(sweep) * i / WIPE_STEPS, 3, normal)
        build = lambda t: Matrix.Rotation(t[0], 3, side) @ Matrix.Rotation(t[1], 3, slope) @ spin
        if i:
            for _ in range(8):  # Gauss-Newton trên hai góc nghiêng
                e = error(build(tilt))
                J = np.stack([(error(build(tilt + d)) - e) / 1e-3 for d in (np.array([1e-3, 0]), np.array([0, 1e-3]))], 1)
                tilt = tilt - np.linalg.lstsq(J, e, rcond=None)[0]
            worst = max(worst, np.abs(error(build(tilt))).max())
        poses.append(build(tilt) if i else Matrix.Identity(3))
    print(f'@@gạt mưa {o.name}: trục {pivot.round(3)}, quét {sweep} độ, lưỡi lệch khỏi kính nhiều nhất {worst * 1000:.1f} mm')
    return Matrix.Translation(Vector(pivot)), poses


def animate_wipers(wipers):
    """Ghi hành trình thành hoạt cảnh dài 1 giây trong file glb; game chỉ lấy hướng quay ở phần hành trình đang tới."""
    scene = bpy.context.scene
    scene.render.fps, scene.frame_start, scene.frame_end = WIPE_STEPS, 0, WIPE_STEPS
    for o, poses in wipers:
        o.rotation_mode = 'QUATERNION'
        o.animation_data_create()
        o.animation_data.action = bpy.data.actions.new('Wipe' + o.name)
        last = None
        for i, R in enumerate(poses):
            q = R.to_quaternion()
            if last and last.dot(q) < 0:
                q.negate()
            last = q
            o.rotation_quaternion = q
            o.keyframe_insert('rotation_quaternion', frame=i)


# ---------- Node ----------
CONTROLS = {'StalkL', 'StalkR', 'WiperL', 'WiperR', 'GateAuto', 'GateManual', 'ShiftAuto', 'ShiftManual'}  # chỉ có ở bản đầy đủ
NODES = {'Body', 'Outside', 'WheelFL', 'WheelFR', 'WheelRL', 'WheelRR', 'Steering', 'Screen', 'RearMirror', 'Speedo'}


def check(extra=frozenset()):
    """Dừng nếu bản sắp xuất thiếu node game cần, sai chiều dài, hoặc còn tên hãng trong tên node, vật liệu."""
    objs = list(bpy.context.scene.objects)
    names = {o.name for o in objs}
    assert names == NODES | extra, f'sai node: {names ^ (NODES | extra)}'
    ends = [(o.matrix_world @ v.co).y for o in objs if o.name in ('Body', 'Outside') for v in o.data.vertices]
    assert abs(max(ends) - min(ends) - LENGTH) < 0.02, f'dài {max(ends) - min(ends):.3f} m, cần {LENGTH}'
    words = names | {m.name for o in objs for m in o.data.materials if m}
    assert not [w for w in words if re.search('volvo|s90|recharge', w, re.I)], 'còn tên hãng'
    print(f'@@kiểm tra: đủ {len(names)} node, dài {max(ends) - min(ends):.3f} m')


def center(objs):
    lo, hi = zip(*(extent(o) for o in objs))
    return Vector((np.min(lo, 0) + np.max(hi, 0)) / 2)


def place(o, frame):
    """Đặt gốc và hướng của node mà không làm lưới xê dịch."""
    o.data.transform(frame.inverted())
    o.matrix_world = frame


def steering_frame(wheel, axis):
    """Gốc ở tâm vành, trục -Y của Blender (Z của Godot) theo trục lái."""
    x = Vector((-1, 0, 0))  # bên phải của người lái
    y = -Vector(axis)
    z = x.cross(y).normalized()
    R = Matrix((x, y, z)).transposed()
    p = np.array([R.transposed() @ v.co for v in wheel.data.vertices])
    return Matrix.Translation(R @ Vector((p.min(0) + p.max(0)) / 2)) @ R.to_4x4()


def split_glass(o, name, want):
    """Tách các mặt kính (want(tâm, pháp tuyến)) thành node riêng, UV trải phẳng theo mép kính."""
    m = o.data
    keep = [p.index for p in m.polygons if want(p.center, p.normal)]
    # Chỉ lấy mặt phẳng lớn nhất: vỏ gương cũng có vài mặt quay cùng hướng nhưng nằm ở độ sâu khác.
    big = max(keep, key=lambda i: m.polygons[i].area)
    n, at = m.polygons[big].normal.copy(), m.polygons[big].center.copy()
    keep = [i for i in keep if abs((m.polygons[i].center - at).dot(n)) < 0.002]
    n = sum((m.polygons[i].normal * m.polygons[i].area for i in keep), Vector()).normalized()
    x = (-n).cross(Vector((0, 0, 1))).normalized()
    R = Matrix((x, -n, x.cross(-n))).transposed()
    ids = sorted({v for i in keep for v in m.polygons[i].vertices})
    p = np.array([R.transposed() @ m.vertices[i].co for i in ids])
    lo, hi = p.min(0), p.max(0)
    new = bpy.data.meshes.new(name)
    at = {v: k for k, v in enumerate(ids)}
    new.from_pydata((p - (lo + hi) / 2).tolist(), [], [[at[v] for v in m.polygons[i].vertices] for i in keep])
    uv = new.uv_layers.new()
    for l in new.loops:
        uv.data[l.index].uv = (p[l.vertex_index] - lo)[[0, 2]] / (hi - lo)[[0, 2]]
    new.materials.append(m.materials[0])
    new.shade_flat()
    g = bpy.data.objects.new(name, new)
    bpy.context.scene.collection.objects.link(g)
    g.matrix_world = Matrix.Translation(R @ Vector((lo + hi) / 2)) @ R.to_4x4()
    dead = set(keep)
    edit_keeping_normals(m, lambda bm, _: bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index in dead], context='FACES'))
    return g


def join(name, parts, before):
    bpy.ops.object.select_all(action='DESELECT')
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = o.data.name = name
    place(o, frames[name]) if name in frames else bpy.ops.object.origin_set(type='ORIGIN_GEOMETRY', center='BOUNDS')
    bpy.context.view_layer.update()
    print('@@node', name, before, '->', triangles(o.data), [round(x, 3) for x in o.location], [round(x, 3) for x in o.dimensions])
    return o


# ---------- Chạy ----------
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
meshes = [o for o in bpy.data.objects if o.type == 'MESH']
for o in meshes:
    world = o.matrix_world.copy()
    o.parent = None
    o.data = o.data.copy()
    o.data.transform(world)
    o.matrix_world = Matrix()
for o in [o for o in bpy.data.objects if o.type != 'MESH']:
    bpy.data.objects.remove(o)

# Gốc tọa độ: giữa xe, trên mặt đất. Tính khi còn đủ object để không lệch so với bản trước.
def extent(o):
    a = np.empty(len(o.data.vertices) * 3, np.float32)
    o.data.vertices.foreach_get('co', a)
    a = a.reshape(-1, 3)
    return a.min(0), a.max(0)


ends = np.array([extent(o) for o in meshes], np.float64)
low, high = ends[:, 0].min(0), ends[:, 1].max(0)
mid = (low + high) / 2
fit = Matrix.Scale(LENGTH / (high[1] - low[1]), 4) @ Matrix.Translation((-mid[0], -mid[1], -low[2]))
for o in meshes:
    o.data.transform(fit)

named = {o.name: o for o in meshes}
meshes.remove(named['Stalks _Steeringwheel_0'])
for o in split_sides(named.pop('Stalks _Steeringwheel_0'), ('StalkL', 'StalkR')):
    named[o.name] = o
    meshes.append(o)
STEERING_AXIS = patch_hub(named['SteeringWheel_Steeringwheel_0'], named['SteeringWheel Emblem_Steeringwheel_0'])
for o in [o for o in meshes if re.search(f'{LOGO}|{OLD_SHIFTER}', o.name, re.I)]:
    print('@@gỡ', o.name)
    meshes.remove(o)
    bpy.data.objects.remove(o)
# Đếm tam giác của model gốc trước khi thay phần nào, để so trước và sau.
before = {}
for o in meshes:
    before[group_of(o.name)] = before.get(group_of(o.name), 0) + triangles(o.data)
gone, new = restyle({o.name: o for o in meshes})
print(f'@@đổi dáng: bỏ {len(gone)} object, thêm {len(new)}, {sum(triangles(o.data) for o in new)} tam giác')
meshes = [o for name, o in named.items() if name not in gone and not re.search(f'{LOGO}|{OLD_SHIFTER}', name, re.I)] + new
patch_textures()
clean_pillar([named['Shell_Shell_0'], named['Shell_Shell_0.001']])

groups = {}
for o in meshes:
    g, n = group_of(o.name), triangles(o.data)
    mm = next((mm for pat, mm in CUT if re.search(pat, o.name)), None)
    if mm and n >= 1500:
        name, t = o.name, time.time()
        cut(o, mm)
        print(f'@@cắt {name}: {n} -> {triangles(o.data)} (cho lệch {mm} mm) {time.time() - t:.1f}s', flush=True)
    groups.setdefault(g, []).append(o)

# Gốc và hướng của node quay được: tính một lần, dùng cho cả hai bản.
frames = {g: Matrix.Translation(center([o for o in parts if o.name.startswith('Tire')]))
          for g, parts in groups.items() if g.startswith('Wheel')}
frames['Steering'] = steering_frame(named['SteeringWheel_Steeringwheel_0'], STEERING_AXIS)
for g in ('StalkL', 'StalkR'):
    frames[g] = stalk_frame(named[g], frames['Steering'])
wipes = {}
for g, pivot_x, sweep in (('WiperL', 0.615, -78), ('WiperR', 0.067, -72)):
    frames[g], wipes[g] = wiper_poses(groups[g][0], named['Windsheild _Glass_0'], pivot_x, sweep)

spare = []  # bản sao để làm bản rút gọn, cất ngoài cảnh tới khi xuất xong bản chính
for g, parts in groups.items():
    for o in parts:
        mm = next(mm for pat, mm in LOD if re.search(pat, o.name))
        if mm:
            c = o.copy()
            c.data = o.data.copy()
            c['kind'], c['mm'] = o.name, mm
            spare.append((g, c))

# Dựng sau khi đã chép bản rút gọn: gương và bóng không cần cần số.
for g, (parts, frame) in build_shifter(named['CenterConsole_CenterConsole_0']).items():
    groups[g], frames[g], before[g] = parts, frame, 0

glasses = [split_glass(named['MIrror_Chrome_0'], 'GlassL', lambda c, n: c.x > 0),
           split_glass(named['MIrror_Chrome_0'], 'GlassR', lambda c, n: c.x < 0),
           split_glass(named['RearviewMirror_Shell_0'], 'GlassC', lambda c, n: n.dot(Vector((0.13, 0.98, -0.12)).normalized()) > 0.998)]
for o in [o for o in groups['Body'] if not o.data.polygons]:  # tách hết mặt kính rồi thì không còn gì
    groups['Body'].remove(o)
    bpy.data.objects.remove(o)
for g, parts in groups.items():
    join(g, parts, before[g])
for o in glasses:
    print('@@node', o.name, triangles(o.data), [round(x, 3) for x in o.location], [round(x, 3) for x in o.dimensions])
check({'GlassL', 'GlassR', 'GlassC'} | CONTROLS)
animate_wipers([(bpy.data.objects[g], poses) for g, poses in wipes.items()])
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', export_yup=True)

# ---------- Bản rút gọn ----------
for o in list(bpy.data.objects):
    if o.name in bpy.context.scene.objects:
        bpy.data.objects.remove(o)
RATIO.clear()
groups = {}
for g, o in spare:
    bpy.context.scene.collection.objects.link(o)
    o.name = o['kind']
    if triangles(o.data) > 300:
        cut(o, o['mm'], 0.004, 5, 'Car Paint' in o.name)
    for slot in o.material_slots:
        to = LOD_MATERIALS.get(slot.material.name)
        if to:
            slot.material = bpy.data.materials.get(to) or bpy.data.materials.new(to)
    for uv in list(o.data.uv_layers)[1:]:
        o.data.uv_layers.remove(uv)
    groups.setdefault(g, []).append(o)
total = 0
for g, parts in groups.items():
    total += triangles(join(g, parts, sum(triangles(o.data) for o in parts)).data)
print('@@bản rút gọn:', total, 'tam giác')
check()
bpy.ops.export_scene.gltf(filepath=OUT_LOD, export_format='GLB', export_yup=True, export_image_format='NONE')
