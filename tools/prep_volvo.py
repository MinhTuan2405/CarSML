# Dựng xe người chơi từ model gốc (Volvo S90 của lazercar, CC BY 4.0).
#   blender -b --python tools/prep_volvo.py -- <volvo.glb gốc> <game/models/volvo.glb>
# - Phần nhìn gần giữ nguyên lưới gốc. Phần khuất hoặc nhìn từ xa mới cắt, mỗi phần có mức lệch cho phép (mm).
# - Gỡ logo và chữ hiệu ở cả lưới lẫn texture, rồi vá kín chỗ gỡ.
# - Gộp thành các node mà game dùng: Body, WheelFL/FR/RL/RR, Steering, MirrorGlass, Screen, RearMirror, Speedo.
import re
import sys
import time

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

SRC, OUT = sys.argv[sys.argv.index('--') + 1:]
LENGTH = 4.96  # chiều dài xe thật, mét

# Object bị gỡ. FrontCamera là miếng nhựa đỡ logo, bỏ logo thì nó trơ ra giữa lưới tản nhiệt.
LOGO = 'emblem|logo|letter|badge|inscription|frontcamera'

# (mẫu tên object, mức lệch cho phép tính bằng mm; xem cut). Không khớp mẫu nào thì giữ nguyên lưới.
CUT = [
    (r'^Underbody|^Exhaust System_(Black|null)|^Caliper|^Brake Disc|^Wheelhub', 1.0),
    (r'^Floor|Carpet|Pedal|^SeatBelts Rear|^RearShelf|^LeafCatcher', 0.6),
    (r'^Emitters Headlight|^Misc Headlight|^Reflector|^MainReflectors|^Diffuser|^Frame|^Plastic bits', 0.1),
    (r'^Rear Seats|DoorPanelRear', 0.25),
    (r'^Tire', 0.4),
    (r'^SeatBelts Front|^PlasticTrim|^WindsheildWiper|^LowerGrille', 0.2),
    (r'^Rim (FL|FR|RL|RR)', 0.3),
]


def group_of(name):
    """Node trong game mà object thuộc về."""
    m = re.search(r'[ _](FL|FR|RL|RR)_', name)
    if m and not re.search('caliper', name, re.I):
        return 'Wheel' + m[1]
    if name.startswith('SteeringWheel'):
        return 'Steering'
    if name.startswith(('MIrror_Glass', 'MIrror_Chrome')):
        return 'MirrorGlass'
    if name.startswith('RearviewMirror_'):
        return 'RearMirror'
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


def cut(o, mm):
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
    lo, hi, best = 0.05, 1.0, None
    if kind in RATIO:
        lo = hi = RATIO[kind]
    for _ in range(1 if lo == hi else 4):
        r = (lo * hi) ** 0.5
        o.data = base.copy()
        modifier(o, 'DECIMATE', ratio=r)
        tree = BVHTree.FromObject(o, bpy.context.evaluated_depsgraph_get())
        d = np.array([tree.find_nearest(p)[3] for p in pts]) * 1000
        if np.percentile(d, 99.8) <= mm and d.max() <= mm * 3:
            hi, best = r, o.data
            RATIO[kind] = r
        else:
            lo = r
    if best is None:
        o.data = src.data
    else:
        o.data = best
        copy_normals(src.data, o.data)
    bpy.data.objects.remove(src)


# ---------- Vá lưới tản nhiệt ----------
def patch_grille(o):
    """Ba nan giữa bị cắt đôi để chừa chỗ cho logo: thay bằng bản sao của nan liền kề còn nguyên."""
    def fn(bm, _):
        faces, seen = {}, set()
        for f in bm.faces:  # gom mặt theo nan dựa vào tâm x; khung lưới thì trải hết bề ngang
            if f in seen:
                continue
            stack, island = [f], []
            seen.add(f)
            while stack:
                a = stack.pop()
                island.append(a)
                for v in a.verts:
                    for b in v.link_faces:
                        if b not in seen:
                            seen.add(b)
                            stack.append(b)
            xs = [v.co.x for a in island for v in a.verts]
            if max(xs) - min(xs) < 0.03:
                faces.setdefault(round((max(xs) + min(xs)) / 2 / 0.0386), []).extend(island)

        def z_range(fs):
            z = [v.co.z for f in fs for v in f.verts]
            return min(z), max(z)
        for slot in (-1, 0, 1):
            donor = 2 if slot >= 0 else -2
            z0, z1 = z_range(faces[donor])
            t0, t1 = z_range(faces[slot])
            geom = bmesh.ops.duplicate(bm, geom=faces[donor])['geom']
            shift, front = (slot - donor) * 0.03857, min(v.co.y for f in faces[slot] for v in f.verts)
            dy = front - min(v.co.y for f in faces[donor] for v in f.verts)
            for v in (g for g in geom if isinstance(g, bmesh.types.BMVert)):
                v.co.x += shift
                v.co.y += dy
                v.co.z = t0 + (v.co.z - z0) * (t1 - t0) / (z1 - z0)
        bmesh.ops.delete(bm, geom=[f for s in (-1, 0, 1) for f in faces[s]], context='FACES')
    edit_keeping_normals(o.data, fn)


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
    """Bỏ hốc tròn chứa logo giữa vô lăng, phủ bằng mặt cong mịn nối liền với phần da xung quanh."""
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
    for n in (39, 40, 41):  # đèn trước: VOLVO và nhãn Volvo Active High Beam
        Tex(n).smooth(3, 858, 26, 942).smooth(356, 766, 496, 802).save()
    Tex(38).smooth(530, 308, 634, 336).save()  # đèn sau: VOLVO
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
    Tex(33).flat(0, 0, 1024, 1024).save()  # cần số pha lê: Orrefors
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
patch_grille(named['Grille_Black Glossy_0'])
patch_hub(named['SteeringWheel_Steeringwheel_0'], named['SteeringWheel Emblem_Steeringwheel_0'])
for o in [o for o in meshes if re.search(LOGO, o.name, re.I)]:
    print('@@gỡ', o.name)
    meshes.remove(o)
    bpy.data.objects.remove(o)
patch_textures()
clean_pillar([named['Shell_Shell_0'], named['Shell_Shell_0.001']])

groups, before = {}, {}
for o in meshes:
    g, n = group_of(o.name), triangles(o.data)
    before[g] = before.get(g, 0) + n
    mm = next((mm for pat, mm in CUT if re.search(pat, o.name)), None)
    if mm and n >= 1500:
        name, t = o.name, time.time()
        cut(o, mm)
        print(f'@@cắt {name}: {n} -> {triangles(o.data)} (cho lệch {mm} mm) {time.time() - t:.1f}s', flush=True)
    groups.setdefault(g, []).append(o)
for g, parts in groups.items():
    bpy.ops.object.select_all(action='DESELECT')
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = o.data.name = g
    bpy.ops.object.origin_set(type='ORIGIN_GEOMETRY', center='BOUNDS')
    print('@@node', g, before[g], '->', triangles(o.data), [round(x, 3) for x in o.location], [round(x, 3) for x in o.dimensions])
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', export_yup=True)
