# Đổi dáng đầu và đuôi xe người chơi. prep_player_sedan.py gọi restyle() trước khi gộp node.
#
# Cách làm: coi mỗi đầu xe là một mặt trụ trải phẳng. Điểm trên vỏ ghi bằng (u, z): u là cung ngang tính từ giữa xe, z là độ cao, mét.
# 1. Bỏ phần vỏ nằm trong vùng thay, giữ dải vỏ gốc sát nắp ca-pô, hông và hốc bánh.
# 2. Dựng mặt cong mịn (thin plate) đi qua mép vỏ gốc và các chỗ vỏ gốc còn phẳng, nên mặt mới nối liền mặt cũ.
# 3. Cắt hình mới (lưới tản nhiệt, đèn, hốc gió) bằng các đường viền ghi trong phần "Hình vẽ", mép nào cũng bo tròn và có thành gập vào trong.
import re

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

AXIS, R0 = 1.2, 1.2  # trục của mặt trụ cách giữa xe AXIS mét; u = góc * R0


# ---------- Hình phẳng ----------
def rounded(pts, radii, closed=True, step=0.008):
    """Đường gấp khúc -> đường bo góc, chia đoạn đều. radii: một số, hoặc mỗi góc một số."""
    P = np.array(pts, float)
    n = len(P)
    rad = np.broadcast_to(np.array(radii, float), (n,))
    out = []
    for i in range(n):
        if not closed and i in (0, n - 1) or rad[i] <= 0:
            out.append(P[i:i + 1])
            continue
        a, b, c = P[i - 1], P[i], P[(i + 1) % n]
        da, dc = a - b, c - b
        la, lc = np.linalg.norm(da), np.linalg.norm(dc)
        da, dc = da / la, dc / lc
        half = np.arccos(np.clip(da @ dc, -1, 1)) / 2
        if half > 1.55:
            out.append(P[i:i + 1])
            continue
        t = min(rad[i] / np.tan(half), 0.48 * la, 0.48 * lc)
        r = t * np.tan(half)
        mid = da + dc
        center = b + mid / np.linalg.norm(mid) * r / np.sin(half)
        p, q = b + da * t, b + dc * t
        a0, a1 = (np.arctan2(*(x - center)[::-1]) for x in (p, q))
        d = (a1 - a0 + np.pi) % (2 * np.pi) - np.pi
        k = max(3, int(np.ceil(abs(d) / 0.16)), int(np.ceil(abs(d) * r / step)))
        an = a0 + d * np.linspace(0, 1, k + 1)
        out.append(center + r * np.c_[np.cos(an), np.sin(an)])
    Q = np.concatenate(out)
    res = []
    m = len(Q)
    for i in range(m if closed else m - 1):
        a, b = Q[i], Q[(i + 1) % m]
        length = np.linalg.norm(b - a)
        if length < 1e-6:
            continue
        k = max(1, int(np.ceil(length / step)))
        res.append(a + (b - a) * (np.arange(k) / k)[:, None])
    if not closed:
        res.append(Q[-1:])
    return np.concatenate(res)


def area(P):
    x, y = P[:, 0], P[:, 1]
    return (x * np.roll(y, -1) - y * np.roll(x, -1)).sum() / 2


def mirror(P):
    """Hình đối xứng qua giữa xe, giữ chiều đi."""
    return P[::-1] * [-1, 1]


def whole(half):
    """Nửa phải (đi từ giữa xe trên cùng, vòng ra ngoài, về giữa xe dưới cùng) -> cả hình."""
    half = np.array(half, float)
    left = half[::-1] * [-1, 1]
    return np.concatenate([half, left[(1 if half[-1, 0] == 0 else 0):(-1 if half[0, 0] == 0 else None)]])


def offset(P, e, closed=True):
    """Dời đường sang trái chiều đi một khoảng e (một số, hoặc mỗi điểm một số)."""
    d = np.roll(P, -1, 0) - P
    if not closed:
        d[-1] = d[-2]
    d /= np.linalg.norm(d, axis=1)[:, None] + 1e-15
    before = np.roll(d, 1, 0)
    if not closed:
        before[0] = d[0]
    n1, n2 = np.c_[-before[:, 1], before[:, 0]], np.c_[-d[:, 1], d[:, 0]]
    n = n1 + n2
    n /= np.linalg.norm(n, axis=1)[:, None] + 1e-15
    miter = 1 / np.maximum((n * n2).sum(1), 0.5)
    return P + n * (np.broadcast_to(e, (len(P),)) * miter)[:, None]


def inside(Q, P):
    """Điểm nào của Q nằm trong đa giác P."""
    x, y = Q[:, 0], Q[:, 1]
    res = np.zeros(len(Q), bool)
    for a, b in zip(P, np.roll(P, -1, 0)):
        if a[1] == b[1]:
            continue
        hit = (a[1] > y) != (b[1] > y)
        res ^= hit & (x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0])
    return res


def seg_dist(Q, A, B):
    """Khoảng cách từ mỗi điểm Q tới đoạn gần nhất trong các đoạn A-B."""
    best = np.full(len(Q), 1e9)
    for a, b in zip(A, B):
        ab = b - a
        t = np.clip(((Q - a) @ ab) / (ab @ ab + 1e-18), 0, 1)
        best = np.minimum(best, np.linalg.norm(Q - a - t[:, None] * ab, axis=1))
    return best


def loop_dist(Q, P):
    return seg_dist(Q, P, np.roll(P, -1, 0))


def smooth(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


# ---------- Mặt vỏ ----------
class Skin:
    """Mặt cong r(u, z) quanh trục đứng, sg = -1 ở đầu xe, +1 ở đuôi xe."""
    def __init__(self, sg):
        self.sg, self.pts, self.val, self.soft = sg, [], [], []

    def flat(self, V):
        """Tọa độ xe -> (u, z, r)."""
        s = V[:, 1] * self.sg - AXIS
        return np.c_[np.arctan2(V[:, 0], s) * R0, V[:, 2], np.hypot(V[:, 0], s)]

    def add(self, uzr, spacing, soft=1e-5):
        """Thêm mẫu, thưa bớt theo ô spacing. soft: cho mặt lệch khỏi mẫu một chút để không lượn theo từng mẫu."""
        seen = set()
        for p in uzr:
            k = (int(p[0] // spacing), int(p[1] // spacing))
            if k not in seen:
                seen.add(k)
                self.pts.append(p[:2])
                self.val.append(p[2])
                self.soft.append(soft)

    def fit(self):
        self.P = np.array(self.pts)
        n = len(self.P)
        one = np.c_[np.ones(n), self.P]
        A = np.block([[self._phi(self.P) + np.diag(self.soft), one], [one.T, np.zeros((3, 3))]])
        self.w = np.linalg.solve(A, np.r_[np.array(self.val), np.zeros(3)])
        return self

    def _phi(self, Q):
        r2 = ((Q[:, None] - self.P[None]) ** 2).sum(-1)
        return r2 * np.log(r2 + 1e-18)

    def r(self, Q):
        """Bán kính và hai đạo hàm theo u, z."""
        n, w, out = len(self.P), self.w, []
        for q in np.array_split(Q, len(Q) // 2000 + 1):
            du, dz = q[:, :1] - self.P[:, 0], q[:, 1:] - self.P[:, 1]
            r2 = du * du + dz * dz + 1e-18
            lg = np.log(r2)
            g = 2 * (lg + 1)
            out.append(np.c_[(r2 * lg) @ w[:n] + w[n] + q @ w[n + 1:], (g * du) @ w[:n] + w[n + 1], (g * dz) @ w[:n] + w[n + 2]])
        return np.concatenate(out).T

    def point(self, Q, r):
        t = Q[:, 0] / R0
        return np.c_[r * np.sin(t), self.sg * (AXIS + r * np.cos(t)), Q[:, 1]]

    def at(self, Q, off=0.0):
        """Điểm và pháp tuyến (ra ngoài) ở (u, z), dời off mét theo pháp tuyến."""
        Q = np.asarray(Q, float)
        r, ru, rz = self.r(Q)
        t = Q[:, 0] / R0
        sn, cs, one = np.sin(t), np.cos(t), np.ones(len(Q))
        N = np.cross(np.c_[ru * sn + r * cs / R0, self.sg * (ru * cs - r * sn / R0), 0 * one], np.c_[rz * sn, self.sg * rz * cs, one])
        N /= np.linalg.norm(N, axis=1)[:, None]
        N *= np.sign((N * np.c_[sn, self.sg * cs, 0 * one]).sum(1))[:, None]
        return self.point(Q, r) + N * np.broadcast_to(off, (len(Q),))[:, None], N


# ---------- Mảnh lưới ----------
class Part:
    """Gom đỉnh, mặt và pháp tuyến từng góc rồi tạo object."""
    def __init__(self, name, material):
        self.name, self.material, self.V, self.F, self.N, self.n = name, material, [], [], [], 0

    def add(self, V, F, N=None):
        """F là danh sách chỉ số; N là pháp tuyến theo đỉnh của V, bỏ trống thì tính theo góc cạnh."""
        self.V.append(np.asarray(V, float))
        self.F += [[i + self.n for i in f] for f in F]
        self.N.append(np.zeros((len(V), 3)) if N is None else np.asarray(N, float))
        self.n += len(V)

    def add_oriented(self, V, F, out, N=None):
        """Như add, nhưng lật mặt nào quay ngược hướng out (một hướng cho mỗi đỉnh)."""
        V, out = np.asarray(V, float), np.broadcast_to(out, (len(V), 3))
        fixed = []
        for f in F:
            n = np.cross(V[f[1]] - V[f[0]], V[f[2]] - V[f[0]])
            if len(f) == 4:
                n = n + np.cross(V[f[2]] - V[f[0]], V[f[3]] - V[f[0]])
            fixed.append(f if n @ out[f].sum(0) >= 0 else f[::-1])
        self.add(V, fixed, N)

    def build(self, sharp=0.6):
        V, N = np.concatenate(self.V), np.concatenate(self.N)
        me = bpy.data.meshes.new(self.name)
        me.from_pydata(V.tolist(), [], [list(map(int, f)) for f in self.F])
        me.uv_layers.new(name='UVMap')
        me.materials.append(self.material)
        me.shade_smooth()
        given = np.abs(N).sum(1) > 0
        if not given.all():
            me.set_sharp_from_angle(angle=sharp)
        if given.any():
            vi = np.empty(len(me.loops), np.int32)
            me.loops.foreach_get('vertex_index', vi)
            cn = np.empty(len(me.loops) * 3, np.float32)
            me.corner_normals.foreach_get('vector', cn)
            cn = np.where(given[vi][:, None], N[vi], cn.reshape(-1, 3))
            me.normals_split_custom_set(cn.tolist())
        me.validate(clean_customdata=False)
        o = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(o)
        return o


def strip(n, k, closed):
    """Mặt nối k hàng, mỗi hàng n điểm."""
    return [[a * n + i, a * n + (i + 1) % n, (a + 1) * n + (i + 1) % n, (a + 1) * n + i]
            for a in range(k - 1) for i in range(n if closed else n - 1)]


def triangulate(lines, seeds, h):
    """Chia tam giác vùng chứa các điểm seeds, bị chặn bởi lines [(điểm, khép kín)]. Trả (điểm, tam giác)."""
    pts, edges, ids = [], [], {}

    def vid(p):
        k = (round(p[0] * 1e6), round(p[1] * 1e6))
        if k not in ids:
            ids[k] = len(pts)
            pts.append(p)
        return ids[k]
    for P, closed in lines:
        idx = [vid(p) for p in P]
        edges += [(a, b) for a, b in zip(idx, idx[1:] + idx[:1] if closed else idx[1:]) if a != b]
    P = np.array(pts)
    lo, hi = P.min(0), P.max(0)
    rows = np.arange(lo[1] + h / 2, hi[1], h * 0.866)
    G = np.array([(x + (h / 2) * (j % 2), z) for j, z in enumerate(rows) for x in np.arange(lo[0], hi[0], h)])
    if len(G):
        E = np.array(edges)
        G = G[seg_dist(G, P[E[:, 0]], P[E[:, 1]]) > h * 0.45]
        P = np.concatenate([P, G])
    co, out_edges, tri, _, orig_e, _ = delaunay_2d_cdt([Vector(p) for p in P], edges, [], 0, 1e-7)
    co = np.array(co)
    walls = {tuple(sorted(e)) for e, o in zip(out_edges, orig_e) if o}
    by_edge = {}
    for i, t in enumerate(tri):
        for a, b in zip(t, t[1:] + t[:1]):
            by_edge.setdefault(tuple(sorted((a, b))), []).append(i)
    cen = np.array([co[t].mean(0) for t in tri])
    T = np.array(tri)
    keep, todo = set(), []
    for s in seeds:
        s = np.array(s, float)
        a, b, c = co[T[:, 0]], co[T[:, 1]], co[T[:, 2]]
        side = lambda p, q: (q[:, 0] - p[:, 0]) * (s[1] - p[:, 1]) - (q[:, 1] - p[:, 1]) * (s[0] - p[:, 0])
        d = np.stack([side(a, b), side(b, c), side(c, a)])
        hit = np.nonzero((d >= 0).all(0) | (d <= 0).all(0))[0]
        todo.append(int(hit[0]) if len(hit) else int(np.argmin(((cen - s) ** 2).sum(1))))
    while todo:
        i = todo.pop()
        if i in keep:
            continue
        keep.add(i)
        t = tri[i]
        for a, b in zip(t, t[1:] + t[:1]):
            k = tuple(sorted((a, b)))
            if k not in walls:
                todo += [j for j in by_edge[k] if j not in keep]
    F = [tri[i] for i in sorted(keep)]
    used = sorted({v for t in F for v in t})
    at = {v: i for i, v in enumerate(used)}
    return co[used], [[at[v] for v in t] for t in F]


# ---------- Khối dựng trên mặt vỏ ----------
def ends_taper(P, e, length=0.012):
    """Ở hai đầu đường hở, độ bo thu về 0 để khớp đúng một điểm trên mép vỏ gốc."""
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    return e * smooth(np.minimum(s, s[-1] - s) / length)


def panel(part, skin, lines, seeds, rim=None, off=0.0, h=0.013, rho=0.0025, depth=0.022):
    """Tấm vỏ trên mặt skin. lines: [(điểm, khép kín[, độ bo])], tấm nằm bên trái chiều đi; mép bo tròn bán kính rho rồi gập vào depth.
    rim: [(hai điểm uz, hai điểm xyz, hai pháp tuyến)] là mép vỏ gốc mà tấm phải khớp đúng từng đỉnh."""
    inner = []
    turn = np.linspace(0, np.pi / 2, 5)
    for P, closed, *own in lines:
        bevel = own[0] if own else rho
        e = np.full(len(P), bevel) if closed else ends_taper(P, bevel)
        full, small = offset(P, e, closed), P
        inner.append((full, closed))
        # Hướng ra khỏi tấm, tính trên mặt cong.
        pa, N = skin.at(small, off)
        out = pa - skin.at(offset(P, np.full(len(P), 0.004), closed), off)[0]
        out -= (out * N).sum(1)[:, None] * N
        out /= np.linalg.norm(out, axis=1)[:, None]
        rows, nor = [], []
        for t in turn:
            Q = offset(P, e * (1 - np.sin(t)), closed)
            p, n = skin.at(Q, off)
            rows.append(p - n * (e * (1 - np.cos(t)))[:, None])
            nor.append(n * np.cos(t) + out * np.sin(t))
        rows.append(rows[-1] - N * depth)
        nor.append(out)
        n, k = len(P), len(rows)
        part.add_oriented(np.concatenate(rows), strip(n, k, closed), np.concatenate(nor), np.concatenate(nor))
    known = {}
    for uz, xyz, nn in rim or []:
        inner.append((np.array(uz), False))
        for q, x, m in zip(uz, xyz, nn):
            known[(round(q[0] * 1e6), round(q[1] * 1e6))] = x, m
    Q, F = triangulate(inner, seeds, h)
    p, n = skin.at(Q, off)
    hits = 0
    for i, q in enumerate(Q):
        k = (round(q[0] * 1e6), round(q[1] * 1e6))
        k = next((c for c in ((k[0] + a, k[1] + b) for a in (0, 1, -1) for b in (0, 1, -1)) if c in known), None)
        if k:
            p[i], n[i] = known[k]
            hits += 1
    part.add_oriented(p, F, n, n)
    return hits


def fill(part, skin, P, off, h=0.012, analytic=True):
    """Phủ kín hình P ở độ sâu off (số, hoặc hàm của điểm uz)."""
    Q, F = triangulate([(P, True)], [P.mean(0)] if inside(P.mean(0)[None], P)[0] else [offset(P, 0.004 * np.sign(area(P)))[0]], h)
    p, n = skin.at(Q, off(Q) if callable(off) else off)
    part.add_oriented(p, F, n, n if analytic else None)


def sweep(part, skin, P, profile, closed=True, cap=True):
    """Quét mặt cắt profile [(sang trái, độ cao)] dọc theo đường P. Mặt cắt khép kín, đi ngược chiều kim đồng hồ."""
    rows = []
    for e, o in profile:
        rows.append(skin.at(offset(P, e, closed), o)[0])
    n, k = len(P), len(profile)
    V = np.concatenate(rows)
    F = strip(n, k, closed) + [[(k - 1) * n + i, (k - 1) * n + (i + 1) % n, (i + 1) % n, i] for i in range(n if closed else n - 1)]
    mid = np.tile(np.mean(rows, 0), (k, 1))
    part.add_oriented(V, F, V - mid)
    if cap and not closed:
        for i, s in ((0, 1), (n - 1, -1)):
            f = [a * n + i for a in range(k)]
            q = V[f]
            c = q.mean(0)
            d = V[i] - V[i + s]
            part.add_oriented(np.r_[q, c[None]], [[a, (a + 1) % k, k] for a in range(k)], np.tile(d, (k + 1, 1)))


def bar(w, top, bottom, r=0.0015):
    """Mặt cắt chữ nhật vát góc: rộng w, từ độ cao bottom tới top."""
    a = w / 2
    return [(-a, bottom), (a, bottom), (a, top - r), (a - r, top), (-a + r, top), (-a, top - r)]


def honeycomb(part, skin, P, cell, wall, front, deep):
    """Lưới tổ ong phủ hình P, thò ra sau mép vỏ một ô. cell: bề ngang ô; wall: bề dày nan."""
    R = cell / np.sqrt(3)
    lo, hi = P.min(0) - cell, P.max(0) + cell
    ang = np.radians(np.arange(6) * 60)  # ô nằm ngang, cạnh trên dưới song song mặt đất
    centers = np.array([(x, z + (cell / 2) * (i % 2))
                        for i, x in enumerate(np.arange(-int(hi[0] / (1.5 * R) + 1), int(hi[0] / (1.5 * R) + 2)) * 1.5 * R)
                        for z in np.arange(lo[1], hi[1], cell)])
    # Cột giữa luôn cùng pha để hai nửa đối xứng.
    k = np.round(centers[:, 0] / (1.5 * R)).astype(int)
    centers[:, 1] = np.round((centers[:, 1] - lo[1]) / cell - 0.25) * cell + lo[1] + (np.abs(k) % 2) * cell / 2
    centers = np.unique(centers.round(6), axis=0)
    ok = inside(centers, P) | (loop_dist(centers, P) < cell * 0.75)
    ring = np.c_[np.cos(ang), np.sin(ang)]
    levels = [(R, front), (R - wall / 2 + 0.0008, front), (R - wall / 2, front - 0.0008), (R - wall / 2 - 0.0008, front - deep)]
    C = centers[ok]
    Q = np.concatenate([(C[:, None] + ring[None] * rad).reshape(-1, 2) for rad, _ in levels])
    off = np.repeat([o for _, o in levels], len(C) * 6)
    p, n = skin.at(Q, off)
    m = len(C) * 6
    F, out = [], n.copy()
    towards = np.repeat(skin.at(C)[0], 6, 0)
    for lv in (2, 3):
        d = towards - p[lv * m:(lv + 1) * m]
        d -= (d * n[lv * m:(lv + 1) * m]).sum(1)[:, None] * n[lv * m:(lv + 1) * m]
        out[lv * m:(lv + 1) * m] = d / np.linalg.norm(d, axis=1)[:, None]
    for c in range(len(C)):
        for i in range(6):
            a, b = c * 6 + i, c * 6 + (i + 1) % 6
            F += [[lv * m + a, lv * m + b, (lv + 1) * m + b, (lv + 1) * m + a] for lv in range(3)]
    part.add_oriented(p, F, out)


def lathe(part, center, axis, profile, n=40, caps=False):
    """Khối tròn xoay: profile [(bán kính, dọc trục)]."""
    axis = np.array(axis, float) / np.linalg.norm(axis)
    x = np.cross(axis, [0, 0, 1.0])
    x /= np.linalg.norm(x)
    y = np.cross(axis, x)
    t = np.arange(n) * 2 * np.pi / n
    ring = np.cos(t)[:, None] * x + np.sin(t)[:, None] * y
    V = np.concatenate([np.array(center) + ring * r + axis * a for r, a in profile])
    V0 = len(V)
    F = strip(n, len(profile), True)
    d = np.diff(np.array(profile, float), axis=0)
    slope = np.r_[d[:1], d]
    out = np.concatenate([ring * a - axis * r for r, a in slope])  # pháp tuyến bên trái chiều đi của mặt cắt
    part.add_oriented(V[:V0], F, out)


# ---------- Vỏ gốc ----------
def cut_away(o, skin, zone):
    """Bỏ các mặt có tâm nằm trong zone. Trả mép còn lại [(uz, xyz, pháp tuyến)] và các đỉnh vỏ gốc quanh đó (u, z, r)."""
    res = []
    keep_normals(o.data, lambda bm, nn: res.extend(_cut(bm, nn, skin, zone)))
    return res


def _cut(bm, nn, skin, zone):
    faces = list(bm.faces)
    C = np.array([f.calc_center_median() for f in faces])
    uzr = skin.flat(C)
    dead = inside(uzr[:, :2], zone) & (C[:, 1] * skin.sg > AXIS)
    radial = np.c_[np.sin(uzr[:, 0] / R0), skin.sg * np.cos(uzr[:, 0] / R0), np.zeros(len(C))]
    facing = (np.array([f.normal for f in faces]) * radial).sum(1) > 0.25
    key = lambda v: tuple(int(round(c * 1e5)) for c in v.co)
    gone, stay = {}, {}
    for f, d, ok in zip(faces, dead, facing):
        if not ok:
            continue
        for l in f.loops:
            e = tuple(sorted((key(l.vert), key(l.link_loop_next.vert))))
            if d:
                gone[e] = 1
            else:
                stay[e] = (l.vert.co[:], l.link_loop_next.vert.co[:], l[nn][:], l.link_loop_next[nn][:])
    rim = []
    for e in gone.keys() & stay.keys():
        a, b, na, nb = stay[e]
        q = skin.flat(np.array([a, b]))
        rim.append((q[:, :2], np.array([a, b]), np.array([na, nb])))
    keepers = np.array([v.co[:] for f, d, ok in zip(faces, dead, facing) if ok and not d for v in f.verts])
    near = skin.flat(keepers) if len(keepers) else np.zeros((0, 3))
    bmesh.ops.delete(bm, geom=[f for f, d in zip(faces, dead) if d], context='FACES')
    return rim, near


def keep_normals(me, fn):
    """Sửa lưới bằng fn(bm, lớp pháp tuyến) mà giữ nguyên pháp tuyến gốc."""
    nor = np.empty(len(me.loops) * 3, np.float32)
    me.corner_normals.foreach_get('vector', nor)
    at = me.attributes.new('nn', 'FLOAT_VECTOR', 'CORNER')
    at.data.foreach_set('vector', nor)
    bm = bmesh.new()
    bm.from_mesh(me)
    fn(bm, bm.loops.layers.float_vector['nn'])
    bm.to_mesh(me)
    bm.free()
    at = me.attributes['nn']
    a = np.empty(len(me.loops) * 3, np.float32)
    at.data.foreach_get('vector', a)
    me.attributes.remove(at)
    me.normals_split_custom_set(a.reshape(-1, 3).tolist())


def verts_facing(o, skin):
    """Đỉnh của mặt quay ra ngoài, dạng (u, z, r)."""
    me = o.data
    n = len(me.polygons)
    c, nr = np.empty(n * 3, np.float32), np.empty(n * 3, np.float32)
    me.polygons.foreach_get('center', c)
    me.polygons.foreach_get('normal', nr)
    c, nr = c.reshape(-1, 3), nr.reshape(-1, 3)
    t = skin.flat(c)[:, 0] / R0
    ok = ((nr * np.c_[np.sin(t), skin.sg * np.cos(t), np.zeros(n)]).sum(1) > 0.25) & (c[:, 1] * skin.sg > AXIS)
    ids = sorted({v for i in np.nonzero(ok)[0] for v in me.polygons[int(i)].vertices})
    return skin.flat(np.array([me.vertices[i].co[:] for i in ids]))


def on_skin(rim, skin, tol=0.0012):
    """Bỏ các cạnh mép đã cuộn vào trong, lệch khỏi mặt vỏ quá tol."""
    return [e for e in rim if np.abs(skin.flat(e[1])[:, 2] - skin.r(e[0])[0]).max() < tol]


def snap(P, rim):
    """Kéo hai đầu đường hở vào đỉnh gần nhất trên mép vỏ gốc."""
    R = np.concatenate([q for q, _, _ in rim])
    P = P.copy()
    for i in (0, -1):
        j = np.argmin(((R - P[i]) ** 2).sum(1))
        d = np.linalg.norm(R[j] - P[i])
        if d > 0.035:
            raise ValueError(f'đầu đường viền {P[i]} cách mép vỏ {d * 1000:.0f} mm')
        P[i] = R[j]
    return P


def material(name, color, rough, metal=0.0, alpha=1.0, glow=None, strength=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*color, 1)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    b.inputs['Alpha'].default_value = alpha
    if alpha < 1:
        m.surface_render_method = 'BLENDED'
    if glow:
        b.inputs['Emission Color'].default_value = (*glow, 1)
        b.inputs['Emission Strength'].default_value = strength
    return m


# ---------- Hình vẽ: đầu xe ----------
# Nửa phải của từng đường viền, (u, z) tính bằng mét.
LAMP = [(0.557, 0.738), (0.6215, 0.7575), (0.660, 0.768), (0.710, 0.7735), (0.800, 0.783), (0.900, 0.7885), (1.000, 0.7905), (1.022, 0.7910),
        (1.040, 0.7865), (1.0600, 0.7775), (1.003, 0.748), (0.900, 0.722), (0.750, 0.702), (0.600, 0.692), (0.524, 0.694)]
LAMP_TIP = 9
# Đúng mép cản của xe gốc (u, z, r), để khe với nắp ca-pô vẫn hẹp và đều.
HOOD_EDGE = [(0.6205, 0.7588, 1.2329), (0.6181, 0.7613, 1.2365), (0.6157, 0.7643, 1.2386), (0.6113, 0.7675, 1.2380), (0.6046, 0.7714, 1.2361), (0.5935, 0.7773, 1.2329),
             (0.5804, 0.7842, 1.2293), (0.5684, 0.7900, 1.2263), (0.5622, 0.7926, 1.2245), (0.5462, 0.7940, 1.2199), (0.5274, 0.7959, 1.2149), (0.5052, 0.7986, 1.2096),
             (0.4856, 0.8021, 1.2056), (0.4712, 0.8056, 1.2028), (0.4631, 0.8087, 1.2009), (0.4586, 0.8113, 1.1996), (0.4473, 0.8121, 1.1977), (0.4106, 0.8133, 1.1908),
             (0.3415, 0.8152, 1.1801), (0.2956, 0.8165, 1.1737), (0.2435, 0.8180, 1.1674), (0.1868, 0.8195, 1.1617), (0.1265, 0.8206, 1.1574), (0.0638, 0.8213, 1.1550),
             (0.0000, 0.8215, 1.1542)]
HOOD_LINE = [q[:2] for q in HOOD_EDGE]
ARCH = [(1.0345, 0.395), (1.0265, 0.350), (1.0205, 0.305), (1.0145, 0.262), (0.998, 0.246), (0.970, 0.2295), (0.900, 0.2235), (0.600, 0.2235), (0, 0.2235)]
GRILLE = [(0, 0.768), (0.300, 0.766), (0.440, 0.756), (0.492, 0.735), (0.455, 0.668), (0.375, 0.622), (0, 0.612)]
INTAKE = [(0, 0.478), (0.400, 0.472), (0.470, 0.448), (0.575, 0.338), (0.540, 0.312), (0, 0.306)]
POCKET = [(0.715, 0.492), (0.905, 0.520), (0.930, 0.500), (0.880, 0.375), (0.820, 0.345), (0.668, 0.340), (0.655, 0.362)]
# Viền cụm đèn của model gốc: mép vỏ quanh đó cuộn vào trong nên không lấy làm mẫu.
OLD_LAMP = [(0.500, 0.690), (0.560, 0.742), (0.612, 0.762), (0.660, 0.768), (0.800, 0.783), (1.000, 0.788), (1.058, 0.777), (1.000, 0.730), (0.940, 0.685),
            (0.800, 0.655), (0.585, 0.640)]
FRONT_ZONE = [(0, 1.0), (1.068, 1.0), (1.068, 0.740), (1.020, 0.600), (1.005, 0.500), (1.000, 0.395), (1.300, 0.395), (1.300, 0.100), (0, 0.100)]


def front(named, mats):
    skin, made = Skin(-1), []
    bumper, glass = named['Bumper Front_Car Paint_0'], named['Glass Headlight_Glass headlights_0']
    old, lens = verts_facing(bumper, skin), verts_facing(glass, skin)
    zone = whole(FRONT_ZONE)
    rim, near = cut_away(bumper, skin, zone)
    ring = np.concatenate([np.c_[q, skin.flat(p)[:, 2]] for q, p, _ in rim])
    skin.add(ring, 0.004, 1e-7)
    edge = np.array(HOOD_EDGE)
    skin.add(np.concatenate([edge, edge * [-1, 1, 1]]), 0.004, 1e-7)
    near = near[loop_dist(near[:, :2], zone) < 0.05]
    skin.add(near, 0.015)
    u, z = np.abs(old[:, 0]), old[:, 1]
    hood = loop_dist(np.c_[u, z], np.array(HOOD_LINE + HOOD_LINE[::-1])) < 0.006
    good = (u < 0.45) & (z > 0.787) | hood
    good |= (u > 0.93) & (z > 0.28) & (np.abs(z - 0.357) > 0.014) & (np.hypot(u - 0.965, z - 0.485) > 0.03) & (u < 1.0 + 0.3 * np.maximum(z - 0.36, 0))
    good &= inside(old[:, :2], zone) & ((loop_dist(np.c_[u, z], np.array(OLD_LAMP)) > 0.014) | hood)
    hard = hood[good] | (u[good] > 0.93)
    skin.add(old[good][hard], 0.02)
    skin.add(old[good][~hard], 0.02, 1e-3)
    u, z = np.abs(lens[:, 0]), lens[:, 1]
    # Chỉ lấy phần nằm trong cụm đèn mới; lấy cả phần dưới thì sơn dưới đèn gợn lên theo mép kính cũ.
    skin.add(lens[inside(np.c_[u, z], np.array(OLD_LAMP)) & (loop_dist(np.c_[u, z], np.array(OLD_LAMP)) > 0.014) & (z > 0.70)], 0.02, 1e-3)
    # Cằm: nhô nhẹ hơn bản gốc.
    u = np.arange(-0.80, 0.81, 0.04)
    for z, r in ((0.225, 1.248), (0.262, 1.266), (0.290, 1.268)):
        skin.add(np.c_[u, np.full(len(u), z), r + 0.045 * smooth(np.abs(u) / 0.5) - 0.095 * smooth((np.abs(u) - 0.5) / 0.55)], 0.001, 1e-3)
    # Mũi: không cho phồng quá đầu xe gốc.
    u = np.arange(-0.40, 0.41, 0.08)
    for z, r in ((0.700, 1.264), (0.620, 1.268), (0.540, 1.268)):
        skin.add(np.c_[u, np.full(len(u), z), r + 0.024 * smooth(np.abs(u) / 0.38)], 0.001, 1e-3)
    skin.fit()

    paint = Part('Bumper Front_Car Paint_0', bumper.data.materials[0])
    lamp = rounded(LAMP, [0.02, 0, 0, 0, 0, 0, 0, 0.03, 0.03, 0, 0.03, 0.05, 0.05, 0.03, 0.014])
    # Sơn nằm bên trái chiều đi: từ gờ hốc bánh phải, vòng dưới đèn, theo mép ca-pô sang trái, rồi ngược lại ở mép dưới.
    near_lamp = offset(rounded(LAMP[LAMP_TIP:] + LAMP[:2], [0, 0.03, 0.05, 0.05, 0.03, 0.014, 0.02, 0], False), 0.002, False)
    top = np.concatenate([[(1.0662, 0.7758), (1.0643, 0.7768)], near_lamp[:-1], rounded(HOOD_LINE, 0, False)])
    top = np.concatenate([top, top[-2::-1] * [-1, 1]])
    bottom = rounded(ARCH, [0, 0.1, 0.1, 0.02, 0.05, 0.05, 0.1, 0, 0], False)
    bottom = np.concatenate([bottom * [-1, 1], bottom[-2::-1]])
    top, bottom = snap(top, rim), snap(bottom, rim)
    grille = rounded(whole(GRILLE), 0.022)
    intake = rounded(whole(INTAKE), 0.018)
    pocket = rounded(POCKET, 0.018)
    holes = [grille, intake, pocket, mirror(pocket)]
    holes = [P if area(P) < 0 else P[::-1] for P in holes]
    hits = panel(paint, skin, [(top, False, 0.001), (bottom, False)] + [(P, True) for P in holes], [(0, 0.55)], rim, depth=0.024)
    print(f'@@đầu xe: mép vỏ {len(rim)} cạnh, khớp {hits} đỉnh, {len(skin.P)} mẫu')
    made.append((paint, bumper))

    mesh, back = Part('Grille Mesh_Black Glossy_0', mats['black']), Part('Grille Back_Black Glossy_0', mats['void'])
    trim, plastic = Part('Grille Trim_Chrome_0', mats['chrome']), Part('Bumper Front_Plastic_0', mats['plastic'])
    for P in (grille, intake):
        honeycomb(mesh, skin, P, 0.034, 0.0065, -0.013, 0.016)
        fill(back, skin, offset(P, -0.02 * np.sign(area(P))), -0.045, 0.03)
    # Nẹp mảnh ở nửa dưới lưới trên và một thanh ngang chia lưới dưới.
    sweep(trim, skin, offset(grille, 0.0045 * np.sign(area(grille))), bar(0.006, -0.001, -0.010))
    sweep(plastic, skin, offset(intake, 0.0045 * np.sign(area(intake))), bar(0.008, -0.002, -0.022))  # che đầu nan tổ ong
    blade = rounded([(-0.60, 0.386), (0, 0.392), (0.60, 0.386)], 0.3, False)
    sweep(plastic, skin, blade, bar(0.022, -0.006, -0.03, 0.004), False)
    for m in (1, -1):
        P = pocket * [m, 1]
        P = P if area(P) > 0 else P[::-1]
        fill(plastic, skin, offset(P, -0.006), lambda Q, P=P: -0.010 - 0.024 * smooth(loop_dist(Q, P) / 0.06), 0.012, False)
        fog = rounded([(0.735, 0.445), (0.880, 0.462), (0.876, 0.446), (0.735, 0.430)], 0.005) * [m, 1]
        fog = fog if area(fog) > 0 else fog[::-1]
        housing = Part('Foglight_Chrome_0', mats['chrome']) if m == 1 else housing
        sweep(housing, skin, offset(fog, -0.002), bar(0.005, -0.018, -0.045))
        light = Part('Foglight Glass_Glass headlights_0', mats['daylight']) if m == 1 else light
        fill(light, skin, fog, -0.022, 0.01)
    # Môi gió: gờ nhựa đen ôm mép dưới, mỏng dần về hai bên.
    lip = rounded([(-0.955, 0.262), (-0.85, 0.258), (-0.5, 0.254), (0, 0.253), (0.5, 0.254), (0.85, 0.258), (0.955, 0.262)], 0.2, False, 0.012)
    t = smooth((0.955 - np.abs(lip[:, 0])) / 0.12)
    prof = [(-0.030, -0.02), (-0.029, 0.010), (-0.022, 0.0145), (-0.012, 0.0145), (0.006, 0.0035), (0.0085, -0.006)]
    rows = [skin.at(offset(lip, e * (0.35 + 0.65 * t), False), o * t - 0.004 * (1 - t))[0] for e, o in prof]
    rows.append(rows[0] + [0, 0.10, 0])  # gập vào gầm cho kín
    V, k = np.concatenate(rows), len(rows)
    plastic.add_oriented(V, strip(len(lip), k, False), V - np.tile(rows[1] + [0, 0.05, 0.03], (k, 1)))
    made += [(mesh, None), (back, None), (trim, None), (plastic, None), (housing, None), (light, None)]

    # Đèn trước: hộp đen, hai bóng chiếu tròn, dải sáng mảnh dọc mép trên.
    parts = {k: Part(*v) for k, v in dict(
        lens=('Glass Headlight_Glass headlights_0', mats['clear']), edge=('Glass Headlight_Black Glass_0', mats['black']),
        box=('Headlight Housing_Black Glossy_0', mats['black']), chrome=('Headlight Details_Chrome_0', mats['chrome']),
        low=('Headlight Projector Low_0', mats['low']), high=('Headlight Projector High_0', mats['high']), day=('Headlight Daylight_0', mats['daylight']),
        turnL=('Headlight Turnsignal L_0', mats['turnL']), turnR=('Headlight Turnsignal R_0', mats['turnR'])).items()}
    for m in (1, -1):
        L = lamp if m == 1 else mirror(lamp)
        L = L if area(L) > 0 else L[::-1]
        fill(parts['lens'], skin, offset(L, -0.001), -0.0025, 0.013)
        sweep(parts['edge'], skin, offset(L, 0.001), bar(0.009, -0.0035, -0.02))
        fill(parts['box'], skin, offset(L, -0.004), lambda Q, L=L: -0.006 - 0.050 * smooth(loop_dist(Q, L) / 0.022), 0.008)
        eye = rounded([(0.585, 0.752), (0.70, 0.764), (0.86, 0.777), (0.985, 0.777)], 0.2, False) * [m, 1]
        sweep(parts['day'], skin, eye, bar(0.0075, -0.012, -0.024), False)
        sweep(parts['chrome'], skin, offset(eye, -0.0075 * m, False), bar(0.004, -0.011, -0.030), False)
        # Bóng ngoài là đèn cốt, bóng trong là đèn pha.
        for u, beam in ((0.665, 'high'), (0.770, 'low')):
            c, _ = skin.at([[u * m, 0.725]], -0.046)
            ax = np.array([0.22 * m, -1, 0.0])
            lathe(parts['chrome'], c[0], ax, [(0.0215, 0.0), (0.0235, 0.018), (0.0255, 0.018), (0.0265, 0.014), (0.0265, -0.01)])
            a = np.linspace(np.pi / 2, 0.02, 9)
            lathe(parts[beam], c[0], ax, [(0.0220 * np.sin(x), 0.004 + 0.012 * np.cos(x)) for x in a])
        fin = rounded([(0.835, 0.727), (0.955, 0.752)], 0, False) * [m, 1]
        sweep(parts['chrome'], skin, fin, bar(0.004, -0.018, -0.05), False)
        # Xi nhan: thanh dài ở góc ngoài, dưới dải sáng ban ngày.
        fin = rounded([(0.835, 0.741), (0.975, 0.765)], 0, False) * [m, 1]
        sweep(parts['turnL' if m == 1 else 'turnR'], skin, fin, bar(0.0085, -0.012, -0.05), False)
    made += [(p, None) for p in parts.values()]
    return made


# ---------- Hình vẽ: đuôi xe ----------
TAIL = [(0.6250, 0.7950), (0.6250, 0.9115), (0.670, 0.9095), (0.710, 0.9072), (0.750, 0.9050), (0.790, 0.9026), (0.826, 0.8988), (0.8395, 0.8925),
        (0.8500, 0.8830), (0.8690, 0.8625), (0.9065, 0.8030), (0.875, 0.7985), (0.800, 0.7965)]
TAIL_MID = [(0, 0.9110), (0.350, 0.9130), (0.6225, 0.9115), (0.6225, 0.7950), (0.530, 0.8045), (0.420, 0.8440), (0, 0.8520)]
TRUNK = [(0.6225, 0.7920), (0.6225, 0.7750), (0.600, 0.7340), (0.545, 0.6780), (0.505, 0.6365), (0.462, 0.6110), (0.410, 0.6055), (0.330, 0.6025), (0.210, 0.5995),
         (0.090, 0.5965), (0, 0.5958)]
PLATE = [(0, 0.8090), (0.292, 0.8060), (0.280, 0.6700), (0, 0.6680)]
# Mép trên cản sau gốc có một bậc ở góc, trước kia nằm khuất dưới đèn. LEDGE là mép gốc, từ (0.86) tới (1.0503) vuốt lại thành đường cong đều.
LEDGE = [(0.860, 0.6777), (0.895, 0.6785), (0.930, 0.6789), (0.9661, 0.6788), (0.9700, 0.6784), (0.9719, 0.6778), (0.9736, 0.6766), (0.9753, 0.6742),
         (0.9813, 0.6705), (0.9942, 0.6653), (1.0175, 0.6589), (1.0503, 0.6529)]


def ledge(u):
    """Độ cao mép trên cản sau sau khi vuốt."""
    (a, za), (b, zb) = LEDGE[0], LEDGE[-1]
    t = np.clip((np.abs(u) - a) / (b - a), 0, 1)
    return za + (zb - za) * t * t * (3 - 2 * t) - 0.13 * (b - a) * t * t * (t - 1)


# Khe với nắp cốp rộng đều 2,5 mm: các điểm giữa là TRUNK dời sang ngang.
FILLER = [(u, float(ledge(u)) + 0.0012) for u in np.linspace(1.035, 0.875, 17)] + [
    (0.750, 0.6757), (0.5456, 0.6748), (0.6021, 0.7325), (0.6250, 0.7743), (0.6250, 0.7930), (0.800, 0.7945), (0.875, 0.7965), (0.9080, 0.8020)]
QUARTER_ZONE = [(0.850, 0.8060), (0.940, 0.8060), (1.000, 0.800), (1.050, 0.760), (1.050, 0.600), (0.850, 0.600)]
OLD_TAIL = [(0.6235, 0.914), (0.750, 0.9065), (0.826, 0.900), (0.848, 0.886), (0.870, 0.8614), (0.910, 0.797), (0.970, 0.681), (0.540, 0.6745), (0.565, 0.722), (0.640, 0.740)]
BUMPER_ZONE = [(0, 0.556), (0.220, 0.556), (0.360, 0.546), (0.930, 0.541), (0.930, 0.100), (0, 0.100)]
BUMPER_LOW = [(0.930, 0.2490), (0.860, 0.2610), (0.790, 0.2830), (0.700, 0.3450), (0.630, 0.3700), (0.540, 0.3780), (0, 0.3830)]


def lower_ledge(bm, skin):
    """Hạ góc trên của cản sau gốc xuống đường ledge(). Đỉnh trượt dọc theo mặt cản, tắt dần trong 7 cm phía dưới."""
    verts = list(bm.verts)
    q = skin.flat(np.array([v.co[:] for v in verts]))
    old = np.interp(np.abs(q[:, 0]), *np.array(LEDGE).T)
    drop = np.minimum(ledge(q[:, 0]) - old, 0) * smooth((q[:, 1] - old + 0.07) / 0.066)
    drop[(np.abs(q[:, 0]) <= LEDGE[0][0]) | (np.abs(q[:, 0]) >= LEDGE[-1][0]) | (np.array([v.co.y for v in verts]) < AXIS)] = 0
    for v, p in zip(verts, skin.point(q[:, :2] + np.c_[0 * drop, drop], q[:, 2] - 0.115 * drop)):  # mặt cản ở đây ngả vào 0,115 m mỗi mét cao
        v.co = p


def rear(named, mats):
    made = []
    trunk, body, bumper = (named[n + '_Car Paint_0'] for n in ('Trunk', 'Body Frame', 'Bumper Rear'))
    paint = trunk.data.materials[0]

    # Nắp cốp, đèn và phần hông quanh đèn là một mặt liền.
    skin = Skin(1)
    old, lens = verts_facing(trunk, skin), verts_facing(named['Taillight glass_Glass_0'], skin)
    zone = whole(QUARTER_ZONE)
    rims = []
    for m in (1, -1):
        Z = np.array(QUARTER_ZONE) * [m, 1]
        seat = np.array(OLD_TAIL) * [m, 1]  # vành gập đỡ cụm đèn cũ, chìm dưới đèn
        cut_away(body, skin, offset(seat, 0.004 * np.sign(area(seat))))
        rim, near = cut_away(body, skin, Z)
        rims.append(rim)
        edge = np.array(OLD_TAIL) * [m, 1]
        for q, d, soft in ((np.concatenate([np.c_[q, skin.flat(p)[:, 2]] for q, p, _ in rim]), 0.004, 1e-7), (near[loop_dist(near[:, :2], Z) < 0.05], 0.015, 1e-5)):
            skin.add(q[(loop_dist(q[:, :2], edge) > 0.010) & (q[:, 1] > 0.668)], d, soft)
    cut_away(trunk, skin, np.array([(-0.9, 0.915), (0.9, 0.915), (0.9, 0.3), (-0.9, 0.3)]))
    u, z = np.abs(old[:, 0]), old[:, 1]
    skin.add(old[(z < 0.695) & (u < 0.52) | (z > 0.90) & (z < 0.92) & (u < 0.33) | (u > 0.52) & (z > 0.76) & (z < 0.83)], 0.02)
    u, z = np.abs(lens[:, 0]), lens[:, 1]
    skin.add(lens[(u > 0.40) & (u < 0.62) & (z > 0.86) & (z < 0.905)
                  | inside(np.c_[u, z], np.array(OLD_TAIL)) & (loop_dist(np.c_[u, z], np.array(OLD_TAIL)) > 0.014) & (np.abs(z - 0.802) > 0.014)], 0.02)
    skin.fit()

    lid, side = Part('Trunk_Car Paint_0', paint), Part('Body Frame_Car Paint_0', paint)
    mid = rounded(whole(TAIL_MID), [0.1, 0.1, 0.003, 0.003, 0.05, 0.08, 0.3, 0.08, 0.05, 0.003, 0.003, 0.1][:len(whole(TAIL_MID))])
    half = rounded(TAIL_MID[3:], [0, 0.05, 0.08, 0], False)  # mép trên của nắp cốp chạy dưới đèn, cách 3 mm
    half = offset(half, -0.003, False)
    half = half if half[:, 1].mean() < rounded(TAIL_MID[3:], 0, False)[:, 1].mean() else offset(half, 0.006, False)
    half[-1, 0] = 0
    low = rounded(TRUNK, [0, 0.05, 0.08, 0.1, 0.08, 0.05, 0.1, 0.2, 0.2, 0.2, 0], False)
    low = low[1:] if np.hypot(*(low[0] - half[0])) < 0.004 else low
    loop = np.concatenate([half[::-1] * [1, 1], low[:-1], (low * [-1, 1])[::-1], (half * [-1, 1])[:-1]])
    loop = loop if area(loop) > 0 else loop[::-1]
    plate = rounded(whole(PLATE), 0.02)
    plate = plate if area(plate) < 0 else plate[::-1]
    panel(lid, skin, [(loop, True, 0.0015), (plate, True)], [(0, 0.63)], depth=0.02)
    fill(lid, skin, offset(plate, 0.004), -0.012, 0.02)
    hits = 0
    for m, rim in zip((1, -1), rims):
        rim = on_skin(rim, skin)
        F = rounded([(1.0469, 0.6545)] + FILLER, [0] * 18 + [0.1, 0.0015, 0.08, 0.05, 0.002, 0.05, 0.02, 0], False) * [m, 1]
        F = snap(F[::-1] if m == 1 else F, rim)
        # Tấm nằm bên trái chiều đi.
        hits += panel(side, skin, [(F, False)], [(0.80 * m, 0.74)], rim, rho=0.0015, depth=0.02)
    print(f'@@đuôi xe: mép hông {sum(map(len, rims))} cạnh, khớp {hits} đỉnh, {len(skin.P)} mẫu')
    made += [(lid, trunk), (side, body)]

    parts = {k: Part(*v) for k, v in dict(
        lens=('Taillight glass_Glass_0', mats['red']), edge=('Taillight Edge_Black Glossy_0', mats['black']),
        box=('Taillight Housing_Black Glossy_0', mats['black']), glow=('Taillight Glow_0', mats['tail']),
        turnL=('Taillight Turnsignal L_0', mats['turnL']), turnR=('Taillight Turnsignal R_0', mats['turnR']),
        stop=('Taillight Stop_0', mats['stop']), white=('Reverselight_0', mats['white'])).items()}
    tail = rounded(TAIL, [0.003, 0.003, 0, 0, 0, 0, 0.03, 0.02, 0.03, 0.05, 0.0015, 0.05, 0.05])
    for L in (mid, tail, mirror(tail)):
        L = L if area(L) > 0 else L[::-1]
        fill(parts['lens'], skin, offset(L, -0.0005), -0.0015, 0.013)
        sweep(parts['edge'], skin, offset(L, 0.0005), bar(0.006, -0.0025, -0.018))
        fill(parts['box'], skin, offset(L, -0.002), lambda Q, L=L: -0.004 - 0.028 * smooth(loop_dist(Q, L) / 0.016), 0.008)
    # Dải sáng ngang nối liền hai bên, hai vạch phanh ngắn và một vạch xi nhan ở góc, đèn lùi ở phần nắp cốp.
    sweep(parts['glow'], skin, rounded([(-0.608, 0.8860), (0, 0.8830), (0.608, 0.8860)], 0.5, False), bar(0.013, -0.007, -0.022), False)
    for m in (1, -1):
        k = [m, 1]
        sweep(parts['glow'], skin, rounded([(0.638, 0.8860), (0.780, 0.8800), (0.838, 0.8720)], 0.1, False) * k, bar(0.013, -0.007, -0.022), False)
        for a, b, c, lamp in ((0.859, 0.863, 0.846, 'stop'), (0.841, 0.844, 0.858, 'stop'), (0.819, 0.821, 0.870, 'turnL' if m == 1 else 'turnR')):
            # Xi nhan nằm sát mặt kính, để màu cam không bị kính đỏ nhuộm.
            wide, top = (0.010, -0.010) if lamp == 'stop' else (0.014, 0.0005)
            sweep(parts[lamp], skin, rounded([(0.640, a), (c, b)], 0, False) * k, bar(wide, top, -0.026), False)
        fill(parts['white'], skin, (lambda P: P if area(P) > 0 else P[::-1])(rounded([(0.500, 0.834), (0.606, 0.826), (0.606, 0.856), (0.470, 0.858)], 0.004) * k), -0.010, 0.012)
    # Tấm chắn đen sau khe giữa đèn và gờ nắp cốp: khe hở là có vệt nắng lọt vào bóng xe.
    seal = Part('Taillight Seal_null_0', mats['void'])
    Q = [np.c_[np.linspace(-0.618, 0.618, 80), np.full(80, z)] for z in (0.895, 0.915, 0.940)]
    rows = [skin.at(q, -0.022)[0] for q in Q] + [skin.at(Q[-1], -0.10)[0]]
    seal.add_oriented(np.concatenate(rows), strip(80, 4, False), [0, 1, 0.2])
    # Tấm lót nằm ngang trong khoang cốp: chặn nắng lọt qua khe giữa kính sau và nắp cốp.
    seal.add_oriented([(-0.67, 1.86, 0.80), (0.67, 1.86, 0.80), (0.62, 2.28, 0.80), (-0.62, 2.28, 0.80)], [[0, 1, 2, 3]], [0, 0, 1])
    made += [(p, None) for p in parts.values()] + [(seal, None)]

    # Cản sau.
    skin = Skin(1)
    keep_normals(bumper.data, lambda bm, _: lower_ledge(bm, skin))
    old = verts_facing(bumper, skin)
    Z = whole(BUMPER_ZONE)
    rim, near = cut_away(bumper, skin, Z)
    skin.add(np.concatenate([np.c_[q, skin.flat(p)[:, 2]] for q, p, _ in rim]), 0.004, 1e-7)
    skin.add(near[(loop_dist(near[:, :2], Z) < 0.035) & (near[:, 1] < 0.562)], 0.015)  # phía trên gờ là mặt kệ, đã gập sang hướng khác
    top = np.concatenate([np.c_[q, skin.flat(p)[:, 2]] for q, p, _ in rim])
    top = top[top[:, 1] > 0.535]
    top = top[np.abs(top[:, 0]) < 0.93]
    # Mép gốc lởm chởm vài mm, nên lấy đường cong chẵn đi qua nó. Gần hông không đặt mẫu, nhường cho vỏ gốc.
    even = lambda u: np.stack([u ** k for k in (0, 2, 4, 6)], 1)
    fit = np.linalg.lstsq(even(top[:, 0]), top[:, 2], rcond=None)[0]
    u = np.arange(-0.60, 0.61, 0.05)
    for z in (0.535, 0.500, 0.460, 0.400, 0.330, 0.260):
        skin.add(np.c_[u, np.full(len(u), z), even(u) @ fit - 0.004 - 0.31 * (0.535 - z)], 0.001, 1e-3)
    skin.fit()
    cover = Part('Bumper Rear_Car Paint_0', paint)
    low = rounded(BUMPER_LOW, [0, 0.1, 0.1, 0.08, 0.06, 0.1, 0], False)
    low = snap(np.concatenate([low * [-1, 1], low[-2::-1]]), rim)
    hits = panel(cover, skin, [(low, False)], [(0, 0.50)], rim, depth=0.025)
    print(f'@@cản sau: mép vỏ {len(rim)} cạnh, khớp {hits} đỉnh, {len(skin.P)} mẫu')
    made.append((cover, bumper))
    dark, refl = Part('Bumper Rear Diffuser_Plastic_0', mats['plastic']), Part('Bumper Rear Reflector_0', mats['reflector'])
    P = rounded(whole([(0, 0.395), (0.560, 0.390), (0.650, 0.380), (0.720, 0.352), (0.800, 0.295), (0.890, 0.262), (0.890, 0.240), (0, 0.236)]), 0.02)
    P = P if area(P) > 0 else P[::-1]
    fill(dark, skin, P, lambda Q: -0.014 - 0.02 * smooth((0.33 - Q[:, 1]) / 0.08), 0.015, False)
    base = np.c_[np.linspace(-0.89, 0.89, 60), np.full(60, 0.241)]
    a, _ = skin.at(base, -0.034)
    dark.add_oriented(np.concatenate([a, a - [0, 0.18, 0]]), strip(60, 2, False), [0, 0, -1])
    for u in (0.14, 0.42):
        for m in (1, -1):
            sweep(dark, skin, np.array([(u * m, z) for z in np.linspace(0.350, 0.240, 14)]), bar(0.009, -0.004, -0.045, 0.002), False)
    for m in (1, -1):
        sweep(refl, skin, rounded([(0.690, 0.432), (0.835, 0.440)], 0, False) * [m, 1], bar(0.018, 0.002, -0.006), False)
    made += [(dark, None), (refl, None)]
    return made


# ---------- Hình vẽ: mâm ----------
SPOKES = 9


def rims(named, mats):
    """Giữ vành ngoài của mâm gốc để khít lốp, thay nan và mặt giữa: chín nan thẳng, mặt phay sáng, cạnh sơn đen."""
    made = []
    for w in ('FL', 'FR', 'RL', 'RR'):
        o = named[f'Rim {w}_Rims.001_0']
        me = o.data
        V = np.empty(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get('co', V)
        V = V.reshape(-1, 3)
        c = (V.min(0) + V.max(0)) / 2
        side = np.sign(c[0])
        face = np.abs(V[:, 0]).max()  # mép ngoài cùng của vành
        far = np.hypot(V[:, 1] - c[1], V[:, 2] - c[2])

        def drop(bm, _):
            bm.verts.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if min(far[v.index] for v in f.verts) < 0.264], context='FACES')
        keep_normals(me, drop)
        me.materials[0] = mats['rim']  # ảnh bề mặt cũ còn in hình nan cũ
        metal, dark = Part(f'Rim Spokes {w}_Metal_0', mats['rim']), Part(f'Rim Sides {w}_Black Glossy_0', mats['black'])
        at = lambda r, t, a: np.stack([side * (face + a), c[1] + r * np.cos(t), c[2] + r * np.sin(t)], -1)
        # Dọc nan: bán kính, nửa bề rộng, độ lùi của mặt nan so với mép vành.
        r = np.linspace(0.040, 0.2590, 15)
        k = (r - r[0]) / (r[-1] - r[0])
        half = 0.0150 - 0.0055 * np.sin(np.pi * np.minimum(k * 1.15, 1)) + 0.004 * k ** 4
        back = -0.040 + 0.034 * k ** 1.6
        for i in range(SPOKES):
            t = 2 * np.pi * i / SPOKES + np.pi / 2
            row = lambda s, d: at(r, t + np.arcsin(np.clip(s * half / r, -1, 1)), back + d)
            n = len(r)
            metal.add_oriented(np.concatenate([row(-1, -0.0015), row(-0.88, 0), row(0.88, 0), row(1, -0.0015)]), strip(n, 4, False), [side, 0, 0])
            V2 = np.concatenate([row(-1.25, -0.040), row(-1, -0.0015), row(1, -0.0015), row(1.25, -0.040)])
            ax = at(r, t, back - 0.02)
            F = [f for f in strip(n, 4, False) if not n <= f[0] < 2 * n]
            dark.add_oriented(V2, F, V2 - np.tile(ax, (4, 1)))
        hub, ax = [side * face, c[1], c[2]], [side, 0, 0]
        lathe(dark, hub, ax, [(0.030, -0.0425), (0.062, -0.0425), (0.066, -0.046), (0.070, -0.080)])
        lathe(metal, hub, ax, [(0.0005, -0.030), (0.020, -0.0305), (0.0265, -0.0325), (0.0285, -0.036), (0.0285, -0.044)])
        lathe(dark, hub, ax, [(0.2425, -0.205), (0.2455, -0.100), (0.2495, -0.045), (0.2570, -0.014), (0.2600, -0.0065)])  # lòng mâm
        lathe(metal, hub, ax, [(0.2600, -0.0065), (0.2625, -0.0030), (0.2655, -0.0018)])
        made += [(metal, None), (dark, None)]
    return made


TURN_COLOR = (0.55, 0.24, 0.05)


def mirror_signals(o):
    """Phần phản quang của xi nhan trên gương: chia hai vật liệu trái, phải để nháy riêng."""
    me = o.data
    me.materials.clear()
    for name in ('Lamp_Turn_L', 'Lamp_Turn_R'):
        me.materials.append(bpy.data.materials[name])
    for f in me.polygons:
        f.material_index = 0 if f.center.x > 0 else 1


FRONT_GONE = (r'^(Grille|LowerGrille|Null_null|Foglight|Emblem|FrontCamera|Bumper Front_Plastic|Chrome trim Headlight|Emitters Headlight|'
              r'Glass Headlight|Glass Runninglight|Glass Turnsignal|Logo Headlight|Misc Headlight|Plastic bits|Reflector Headlight|'
              r'Reflector Highbeam|Reflector Runninglight|Reflector Turnsignal|Shell Headlight)')
REAR_GONE = (r'^(Chrome Frame T|Diffuser|Exhaust System|Frame (2 |Reverse|T)|Lettering Rear|Lightbulb|MainReflectors|'
             r'Reflector (2|3|Cubes|ReverseLight|Trunk)|Side Diffuser|Taillight glass)')


def restyle(named, ends=('front', 'rear', 'rims')):
    """Sửa trong cảnh, xóa object cũ bị thay. named: tên -> object. Trả (tên object bị bỏ, object mới)."""
    look = bpy.data.materials.get
    mats = dict(black=look('Black_Glossy'), chrome=look('Chrome'), plastic=look('Plastic'), clear=look('Glass_headlights'), void=look('null'),
                # Đèn bật tắt được: game/player/lights.gd tìm các vật liệu này theo tên rồi đổi độ phát sáng.
                low=material('Lamp_Low', (0.10, 0.11, 0.12), 0.04, 0.6),
                high=material('Lamp_High', (0.10, 0.11, 0.12), 0.04, 0.6),
                turnL=material('Lamp_Turn_L', TURN_COLOR, 0.2),
                turnR=material('Lamp_Turn_R', TURN_COLOR, 0.2),
                reflector=material('Rear_Reflector', (0.55, 0.01, 0.015), 0.15),
                daylight=material('Lamp_Daylight', (0.9, 0.93, 0.95), 0.25, glow=(0.9, 0.95, 1.0), strength=0.8),
                rim=material('Rim_Machined', (0.62, 0.63, 0.65), 0.28, 0.9),
                red=material('Lamp_Red', (0.20, 0.003, 0.006), 0.04, alpha=0.66),
                tail=material('Lamp_Tail', (0.75, 0.02, 0.02), 0.3, glow=(1.0, 0.03, 0.02), strength=0.7),
                stop=material('Lamp_Stop', (0.55, 0.01, 0.015), 0.15),
                white=material('Lamp_Reverse', (0.85, 0.87, 0.9), 0.2))
    made, gone = [], []
    for end, build, pattern in (('front', front, FRONT_GONE), ('rear', rear, REAR_GONE), ('rims', rims, r'^Rim Emblem')):
        if end in ends:
            made += build(named, mats)
            gone += [n for n in named if re.search(pattern, n)]
    for n in gone:
        bpy.data.objects.remove(named[n])
    mirror_signals(named['MirrorTurnsignal Reflector_Metal Turnsignal_0'])
    new = []
    for part, host in made:
        o = part.build()
        if host is None:
            new.append(o)
            continue
        bpy.ops.object.select_all(action='DESELECT')
        host.select_set(True)
        o.select_set(True)
        bpy.context.view_layer.objects.active = host
        bpy.ops.object.join()
    return gone, new
