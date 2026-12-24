"""Dựng xe máy bằng mã: xe số và xe tay ga, không theo mẫu của hãng nào, không chữ, không logo, biển số trống.

blender -b --python tools/people/bikes.py -- <xe_so|xe_ga> <file .glb> <file .json số đo>
Kích thước chính nằm ở cast.BIKES (dáng người lái đọc cùng bảng đó). Đầu xe hướng -Y, gốc trên mặt đất.

Vật liệu: `Paint` là vỏ sơn, ảnh không có, đổi màu bằng albedo_color; `Parts` là mọi thứ còn lại, màu, độ nhám, độ kim loại lấy từ
bảng màu nhỏ (mỗi đỉnh trỏ vào giữa một ô nên không lem); `Lamp_*` là mặt đèn, bật bằng emission như xe người chơi.
"""
import json
import math
import pathlib
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import cast

V = Vector
# tên -> (màu, nhám, kim loại)
PALETTE = {
    "rubber": ("151516", 0.95, 0.0), "black": ("1d1e20", 0.55, 0.0), "gloss": ("111214", 0.25, 0.0), "seat": ("1b1a1a", 0.85, 0.0),
    "steel": ("a9abae", 0.32, 1.0), "chrome": ("d4d6d8", 0.10, 1.0), "engine": ("7c7e80", 0.50, 0.9), "dark": ("3a3b3d", 0.60, 0.6),
    "mirror": ("c4ccd4", 0.04, 1.0), "glass": ("b9c2c8", 0.08, 0.1), "red": ("6e0d0c", 0.20, 0.0), "amber": ("a85a10", 0.20, 0.0),
    "plate": ("dcdcd6", 0.60, 0.0), "dial": ("2b3036", 0.15, 0.0), "reflector": ("8a1512", 0.15, 0.2), "disc": ("8d8f92", 0.35, 1.0)}
CELL = 16
NAMES = list(PALETTE)


def material(name, color=(0.8, 0.8, 0.8), rough=0.5, metal=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = rough
    shader.inputs["Metallic"].default_value = metal
    return mat


def srgb(text):
    return [int(text[i:i + 2], 16) / 255 for i in (0, 2, 4)]


def linear(c):
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]


def palette_material():
    n = len(NAMES)
    color, orm = np.ones((CELL, CELL * n, 4), np.float32), np.ones((CELL, CELL * n, 4), np.float32)
    for i, name in enumerate(NAMES):
        c, rough, metal = PALETTE[name]
        color[:, i * CELL:(i + 1) * CELL, :3] = srgb(c)
        orm[:, i * CELL:(i + 1) * CELL, :3] = (1, rough, metal)
    mat = material("Parts")
    t = mat.node_tree
    shader = next(x for x in t.nodes if x.type == "BSDF_PRINCIPLED")
    for label, data, space in (("bang_mau", color, "sRGB"), ("bang_mau_orm", orm, "Non-Color")):
        image = bpy.data.images.new(label, CELL * n, CELL)
        image.colorspace_settings.name = space
        image.pixels.foreach_set(data.ravel())
        image.pack()
        tex = t.nodes.new("ShaderNodeTexImage")
        tex.image = image
        if space == "sRGB":
            t.links.new(tex.outputs[0], shader.inputs["Base Color"])
        else:
            split = t.nodes.new("ShaderNodeSeparateColor")
            t.links.new(tex.outputs[0], split.inputs[0])
            t.links.new(split.outputs[1], shader.inputs["Roughness"])
            t.links.new(split.outputs[2], shader.inputs["Metallic"])
    return mat


class Kit:
    """Gom mặt lưới của một node. Màu là tên trong PALETTE, "paint", hay tên vật liệu Lamp_*."""

    def __init__(self):
        self.verts, self.faces, self.colors, self.smooth = [], [], [], []

    def add(self, verts, faces, color, smooth=True):
        base = len(self.verts)
        self.verts += [V(v) for v in verts]
        for f in faces:
            self.faces.append([base + i for i in f])
            self.colors.append(color)
            self.smooth.append(smooth)

    def loft(self, rings, color, caps=True, closed=True):
        n = len(rings[0])
        verts = [v for ring in rings for v in ring]
        faces = []
        for k in range(len(rings) - 1):
            for i in range(n if closed else n - 1):
                j = (i + 1) % n
                faces.append((k * n + i, k * n + j, (k + 1) * n + j, (k + 1) * n + i))
        if caps:
            faces += [tuple(range(n)), tuple(range((len(rings) - 1) * n, len(rings) * n))]
        self.add(verts, faces, color)

    def hull(self, slices, sides, color, square=0.75, x=0.0, detail=1):
        """Vỏ cong theo trục dọc xe: các lát [y, z, nửa rộng, nửa dày], nội suy trơn thêm `detail` lát giữa hai lát."""
        pts = [np.array(s, float) for s in slices]
        full = []
        for i in range(len(pts) - 1):
            a, b, c, d = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
            for k in range(detail + 1):
                t = k / (detail + 1)
                full.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
        full.append(pts[-1])
        rings = []
        for i, s in enumerate(full):
            a, b = full[max(i - 1, 0)], full[min(i + 1, len(full) - 1)]
            way = V((0, b[0] - a[0], b[1] - a[1])).normalized()
            up = V((1, 0, 0)).cross(way)
            ring = []
            for n in range(sides):
                q = 2 * math.pi * n / sides
                u, w = math.cos(q), math.sin(q)
                ring.append(V((x, s[0], s[1])) + V((1, 0, 0)) * math.copysign(abs(u) ** square, u) * max(s[2], 0.004)
                            + up * math.copysign(abs(w) ** square, w) * max(s[3], 0.004))
            rings.append(ring)
        self.loft(rings, color)

    def tube(self, points, radius, sides, color, detail=0):
        pts = [V(p) for p in points]
        radii = radius if isinstance(radius, (list, tuple)) else [radius] * len(pts)
        if detail:
            more, wide = [], []
            for i in range(len(pts) - 1):
                a, b, c, d = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
                for k in range(detail + 1):
                    t = k / (detail + 1)
                    more.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
                    wide.append(radii[i] + (radii[i + 1] - radii[i]) * t)
            pts, radii = more + [pts[-1]], wide + [radii[-1]]
        rings, side = [], None
        for i, p in enumerate(pts):
            way = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            if side is None:
                side = way.orthogonal().normalized()
            side = (side - way * side.dot(way)).normalized()
            up = way.cross(side)
            rings.append([p + (side * math.cos(2 * math.pi * k / sides) + up * math.sin(2 * math.pi * k / sides)) * radii[i] for k in range(sides)])
        self.loft(rings, color)

    def lathe(self, rings, sides, at, axis, color, caps=False, squash=None):
        """Mặt tròn xoay quanh `axis` đi qua `at`: các [bán kính, vị trí dọc trục]."""
        turn = V((0, 0, 1)).rotation_difference(V(axis)).to_matrix()
        out = []
        for r, z in rings:
            out.append([V(at) + turn @ V((max(r, 1e-4) * math.cos(2 * math.pi * k / sides) * (squash or 1), max(r, 1e-4) * math.sin(2 * math.pi * k / sides), z)) for k in range(sides)])
        self.loft(out, color, caps=caps)

    def box(self, at, size, color, turn=None, bevel=0.0):
        """Hộp vát cạnh: tâm, kích thước đủ ba chiều."""
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        for v in bm.verts:
            v.co = V((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
        if bevel:
            bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2, affect="EDGES", profile=0.5)
        bm.verts.index_update()
        turn = turn or Matrix.Identity(3)
        self.add([V(at) + turn @ v.co for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], color, smooth=bool(bevel))
        bm.free()

    def build(self, name, materials, origin=(0, 0, 0)):
        mesh = bpy.data.meshes.new(name)
        origin = V(origin)
        mesh.from_pydata([v - origin for v in self.verts], [], self.faces)
        used = []
        for c in self.colors:
            m = "Paint" if c == "paint" else c if c.startswith("Lamp_") else "Parts"
            if m not in used:
                used.append(m)
        for m in used:
            mesh.materials.append(materials[m])
        uv = mesh.uv_layers.new(name="UVMap")
        for p, c, s in zip(mesh.polygons, self.colors, self.smooth):
            m = "Paint" if c == "paint" else c if c.startswith("Lamp_") else "Parts"
            p.material_index, p.use_smooth = used.index(m), s
            u = (NAMES.index(c) + 0.5) / len(NAMES) if c in PALETTE else 0.5
            for i in p.loop_indices:
                uv.data[i].uv = (u, 0.5)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.location = origin
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=2e-4)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        # Cạnh gấp trên 40 độ thì sắc, còn lại trơn.
        mesh.set_sharp_from_angle(angle=math.radians(40))
        return obj


def wheel(k, b, at, fine, rear, spokes):
    """Bánh quanh trục X. Mâm đúc nan chữ Y hoặc nan hoa, đĩa phanh hoặc tang trống."""
    r, w = b["wheel"], b["tire"][1 if rear else 0]
    n = 24 if fine else 10
    at = V(at)
    tire = [[r - 0.062, -w * 0.62], [r - 0.045, -w * 0.95], [r - 0.018, -w * 0.92], [r - 0.004, -w * 0.5], [r, 0], [r - 0.004, w * 0.5], [r - 0.018, w * 0.92], [r - 0.045, w * 0.95], [r - 0.062, w * 0.62]]
    k.lathe(tire if fine else [tire[0], tire[2], tire[6], tire[8]], n, at, (1, 0, 0), "rubber")
    if not fine:
        # Xa thì mâm là vành sáng quanh một đĩa xám: mắt đọc ra nan hoa.
        for s in (-1, 1):
            k.lathe([[r - 0.055, s * w * 0.66], [r - 0.095, s * w * 0.60]], n, at, (1, 0, 0), "steel")
            k.lathe([[r - 0.095, s * w * 0.60], [0.0, s * w * 0.5]], n, at, (1, 0, 0), "dark")
        return
    rim = r - 0.06
    k.lathe([[rim - 0.018, -w * 0.45], [rim, -w * 0.68], [rim + 0.004, -w * 0.62], [rim - 0.004, 0], [rim + 0.004, w * 0.62], [rim, w * 0.68], [rim - 0.018, w * 0.45], [rim - 0.018, -w * 0.45]], n, at, (1, 0, 0), "steel")
    k.lathe([[0.0, -0.062], [0.030, -0.060], [0.036, -0.03], [0.036, 0.03], [0.030, 0.060], [0.0, 0.062]], 14, at, (1, 0, 0), "engine")
    for i in range(spokes):
        a = 2 * math.pi * i / spokes
        out = V((0, math.sin(a), math.cos(a)))
        side = V((0, math.cos(a), -math.sin(a)))
        mid = out * rim * 0.55
        k.tube([at + out * 0.028, at + mid], [0.013, 0.011], 5, "black")
        for s in (-1, 1):
            k.tube([at + mid * 0.96, at + (out * math.cos(0.30) + side * s * math.sin(0.30)) * (rim - 0.012)], [0.011, 0.009], 4, "black")
    if rear:
        k.lathe([[0.0, 0.052], [0.066, 0.050], [0.072, 0.030], [0.072, 0.0], [0.0, 0.0]], 18, at, (1, 0, 0), "engine")
    else:
        k.lathe([[0.055, -0.052], [0.105, -0.052], [0.105, -0.048], [0.055, -0.048], [0.055, -0.052]], 24, at, (1, 0, 0), "disc")
        k.lathe([[0.0, -0.050], [0.060, -0.050]], 12, at, (1, 0, 0), "dark")


def fender(k, y, z, r, wide, start, end, color, fine, thick=0.006):
    """Chắn bùn ôm bánh, góc tính từ phía trước (0) lên đỉnh (90) ra sau."""
    steps, across = (12, 7) if fine else (4, 3)
    rings = []
    for i in range(steps + 1):
        t = i / steps
        a = math.radians(start + (end - start) * t)
        out = V((0, -math.cos(a), math.sin(a)))
        w = wide / 2 * (0.62 + 0.38 * math.sin(math.pi * min(max(t * 0.9 + 0.08, 0), 1)))
        ring = []
        for layer, flip in ((0.0, 1), (-thick, -1)):
            for j in range(across):
                u = (2 * j / (across - 1) - 1) * flip
                ring.append(V((u * w, y, z)) + out * (r + 0.014 + layer + 0.034 * (1 - abs(u) ** 2.4)))
        rings.append(ring)
    k.loft(rings, color)


def spin(b, degrees=0):
    """Khung của càng lái: trục z là trục lái."""
    return Matrix.Rotation(-math.radians(b["rake"]), 3, "X")


def handlebar(k, b, fine):
    gx, gy, gz = b["grip"]
    for s in (-1, 1):
        k.tube([(0, gy - 0.065, gz - 0.035), (s * 0.10, gy - 0.062, gz + 0.005), (s * 0.20, gy - 0.035, gz + 0.010), (s * (gx - 0.06), gy - 0.008, gz + 0.004), (s * (gx + 0.055), gy + 0.018, gz - 0.006)], 0.0115, 8 if fine else 3, "steel", 2 if fine else 0)
        k.tube([(s * (gx - 0.062), gy - 0.008, gz + 0.004), (s * (gx + 0.058), gy + 0.0185, gz - 0.006)], 0.0165, 10 if fine else 3, "rubber")
        if not fine:
            k.box((s * 0.29, gy - 0.10, gz + 0.215), (0.12, 0.02, 0.07), "gloss")
            continue
        k.lathe([[0.0, 0], [0.019, 0.0], [0.019, 0.012], [0.0, 0.014]], 10, (s * (gx + 0.056), gy + 0.018, gz - 0.006), (s, 0.22, -0.08), "steel")
        # Cụm công tắc, tay phanh.
        k.box((s * (gx - 0.088), gy - 0.014, gz + 0.006), (0.044, 0.048, 0.042), "black", bevel=0.010)
        k.tube([(s * (gx - 0.080), gy - 0.045, gz + 0.004), (s * (gx - 0.02), gy - 0.062, gz - 0.004), (s * (gx + 0.055), gy - 0.036, gz - 0.016)], [0.007, 0.006, 0.0055], 6, "steel", 1)
        # Gương: cần cong, vỏ, mặt gương nhìn về phía người lái.
        top = V((s * 0.292, gy - 0.085, gz + 0.215))
        k.tube([(s * (gx - 0.095), gy - 0.020, gz + 0.02), (s * (gx - 0.085), gy - 0.045, gz + 0.10), (s * (gx - 0.045), gy - 0.080, gz + 0.180), top], 0.0055, 6, "black", 2)
        look = V((-s * 0.20, 1, 0.06)).normalized()
        k.lathe([[0.0, -0.030], [0.036, -0.024], [0.052, -0.008], [0.054, 0.0], [0.049, 0.002]], 18, top, look, "gloss", squash=1.35)
        k.lathe([[0.050, 0.0012], [0.0, 0.0016]], 18, top, look, "mirror", squash=1.35)


def plate(k, at, tilt, fine):
    """Biển số trống: nền trắng, viền tối."""
    turn = Matrix.Rotation(math.radians(tilt), 3, "X")
    if fine:
        k.box(at, (0.196, 0.006, 0.146), "black", turn)
    k.box(V(at) + turn @ V((0, 0.0045, 0)), (0.186, 0.004, 0.136), "plate", turn)


def lamp_face(k, name, at, axis, radius, squash=1.0, dome=0.012, sides=16):
    k.lathe([[radius, 0.0], [radius * 0.86, dome * 0.6], [radius * 0.5, dome * 0.92], [0.0, dome]], sides, at, axis, name, squash=squash)


def wrap_lamp(k, name, spots, half):
    """Mặt đèn uốn theo thân: dải nối các điểm, cao `half` hai phía."""
    verts = []
    for p in spots:
        verts += [V(p) - V((0, 0, half)), V(p) + V((0, 0, half))]
    k.add(verts, [(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1) for i in range(len(spots) - 1)], name)


def xe_so(p, fine):
    """Xe số: khung sống, yếm chắn gió, máy nằm ngang, bánh 17 inch lốp nhỏ."""
    b = cast.BIKES["xe_so"]
    body, steer, n, d = p["Body"], p["Steer"], 14 if fine else 6, 1 if fine else 0
    f, r, w = b["front"], b["rear"], b["wheel"]
    # Càng trước, chắn bùn.
    lean = math.tan(math.radians(b["rake"]))
    top = V((0, b["steer_at"][0], b["steer_at"][1]))
    for s in (-1, 1):
        x = s * 0.062
        k = steer
        crown = V((x, top.y - (0.66 - top.z) * lean - 0.035, 0.66))
        k.tube([(x, f, w), (x, (f + crown.y) / 2 - 0.012, (w + crown.z) / 2 - 0.02)], [0.020, 0.0185], 10 if fine else 3, "dark")
        k.tube([(x, (f + crown.y) / 2 - 0.012, (w + crown.z) / 2 - 0.03), crown], 0.0135, 10 if fine else 3, "chrome")
    steer.box((0, top.y - (0.66 - top.z) * lean - 0.03, 0.665), (0.17, 0.05, 0.03), "black", spin(b), 0.008 if fine else 0)
    fender(steer, f, w, w, 0.125, 8, 158, "paint", fine)
    if fine:
        steer.box((-0.050, f + 0.055, w + 0.075), (0.026, 0.055, 0.07), "dark", Matrix.Rotation(0.6, 3, "X"), 0.006)  # cùm phanh
        steer.tube([(-0.062, f + 0.03, w + 0.13), (-0.075, f + 0.10, 0.62), (-0.09, f + 0.24, 0.95)], 0.004, 5, "rubber", 3)
    # Đầu xe quay theo ghi đông: vỏ, đèn pha, đồng hồ.
    steer.hull([[-0.15, 1.005, 0.05, 0.022], [-0.20, 1.025, 0.105, 0.045], [-0.285, 1.030, 0.135, 0.070], [-0.37, 1.005, 0.130, 0.082], [-0.435, 0.975, 0.095, 0.070], [-0.462, 0.960, 0.055, 0.045]], n, "paint", 0.72, detail=d)
    handlebar(steer, b, fine)
    front = V((0, -0.468, 0.985))
    aim_f = V((0, -1, 0.10)).normalized()
    if fine:
        steer.lathe([[0.090, -0.03], [0.092, 0.012], [0.084, 0.020], [0.078, 0.014]], 24, front, aim_f, "chrome", squash=1.15)
        steer.lathe([[0.079, 0.015], [0.050, -0.012], [0.0, -0.022]], 24, front, aim_f, "mirror", squash=1.15)
        steer.box((0, -0.235, 1.088), (0.15, 0.075, 0.02), "dial", Matrix.Rotation(0.35, 3, "X"), 0.008)
    lamp_face(p["Lamp_Low"], "Lamp_Low", front + aim_f * 0.014, aim_f, 0.080, 1.15, 0.014, 24 if fine else 8)
    # Yếm: tấm cong rộng che chân, thót ở cổ lái; nẹp giữa màu đen.
    leg = [[-0.300, 0.935, 0.065, 0.040], [-0.345, 0.865, 0.125, 0.048], [-0.365, 0.760, 0.185, 0.046], [-0.345, 0.630, 0.215, 0.040], [-0.290, 0.490, 0.205, 0.036], [-0.215, 0.370, 0.165, 0.032], [-0.150, 0.290, 0.105, 0.026]]
    body.hull(leg, n + 4 if fine else 8, "paint", 0.62, detail=d)
    if fine:
        body.hull([[-0.355, 0.905, 0.030, 0.030], [-0.408, 0.780, 0.052, 0.020], [-0.392, 0.640, 0.060, 0.020], [-0.330, 0.490, 0.045, 0.018], [-0.262, 0.390, 0.020, 0.012]], 14, "gloss", 0.7, detail=1)
        for s in (-1, 1):
            # Gờ dọc cánh yếm và hốc gió.
            body.hull([[-0.372, 0.820, 0.012, 0.010], [-0.388, 0.700, 0.020, 0.013], [-0.352, 0.550, 0.022, 0.012], [-0.290, 0.440, 0.010, 0.008]], 10, "black", 0.8, s * 0.120, 1)
    # Xi nhan trước trên yếm.
    for s, name in ((1, "Lamp_Turn_L"), (-1, "Lamp_Turn_R")):
        at, way = V((s * 0.142, -0.400, 0.795)), V((s * 0.45, -1, 0.15)).normalized()
        if fine:
            body.lathe([[0.034, -0.02], [0.036, 0.006], [0.031, 0.008]], 16, at, way, "chrome", squash=1.5)
        lamp_face(p[name], name, at + way * 0.005, way, 0.031, 1.5, 0.012, 14 if fine else 6)
    # Sống giữa nối yếm với thân: thấp để bước chân qua.
    body.hull([[-0.350, 0.800, 0.040, 0.030], [-0.30, 0.740, 0.050, 0.055], [-0.21, 0.620, 0.060, 0.070], [-0.07, 0.545, 0.070, 0.075], [0.07, 0.575, 0.085, 0.085], [0.17, 0.640, 0.105, 0.085]], n, "paint", 0.75, detail=d)
    # Máy nằm: xi lanh chĩa trước, các-te, cánh tản nhiệt.
    body.lathe([[0.0, -0.125], [0.085, -0.120], [0.108, -0.085], [0.112, 0.0], [0.108, 0.085], [0.085, 0.118], [0.0, 0.122]], 22 if fine else 8, (0, 0.05, 0.315), (1, 0, 0), "engine")
    body.box((0, 0.13, 0.33), (0.19, 0.17, 0.15), "engine", None, 0.03 if fine else 0)
    body.hull([[0.0, 0.345, 0.070, 0.066], [-0.09, 0.362, 0.066, 0.062], [-0.17, 0.375, 0.060, 0.056], [-0.205, 0.380, 0.045, 0.044]], 12 if fine else 6, "engine", 0.5, detail=0)
    if fine:
        for i in range(6):
            y = -0.045 - i * 0.021
            body.box((0, y, 0.353 + i * 0.0035), (0.168, 0.006, 0.150), "engine", Matrix.Rotation(-0.16, 3, "X"))
        body.lathe([[0.0, 0.0], [0.062, 0.0], [0.070, -0.012], [0.0, -0.016]], 20, (0.138, 0.05, 0.315), (1, 0, 0), "steel")
        body.tube([(0.03, -0.12, 0.43), (0.04, -0.04, 0.50), (0.0, 0.08, 0.52)], 0.018, 8, "black", 2)
        body.tube([(0.10, -0.26, 0.40), (0.0, -0.30, 0.36), (-0.10, -0.26, 0.40)], 0.008, 6, "steel", 1)
    # Thân sau: vỏ hai bên, đuôi vểnh, yên hai tầng.
    body.hull([[0.06, 0.610, 0.070, 0.070], [0.16, 0.635, 0.110, 0.090], [0.30, 0.655, 0.130, 0.095], [0.48, 0.690, 0.128, 0.080], [0.66, 0.735, 0.108, 0.060], [0.80, 0.775, 0.080, 0.042], [0.895, 0.800, 0.045, 0.026]], n, "paint", 0.72, detail=d)
    body.hull([[0.02, 0.730, 0.050, 0.020], [0.08, 0.742, 0.095, 0.034], [0.20, 0.742, 0.125, 0.040], [0.33, 0.752, 0.130, 0.042], [0.42, 0.782, 0.126, 0.042], [0.56, 0.798, 0.115, 0.036], [0.68, 0.806, 0.095, 0.028], [0.735, 0.808, 0.060, 0.016]], n, "seat", 0.66, detail=d)
    if fine:
        for s in (-1, 1):
            body.hull([[0.18, 0.560, 0.010, 0.012], [0.32, 0.585, 0.022, 0.045], [0.50, 0.625, 0.020, 0.036], [0.64, 0.680, 0.008, 0.014]], 12, "black", 0.8, s * 0.118, 1)
    # Tay dắt sau.
    body.tube([(-0.105, 0.60, 0.785), (-0.118, 0.76, 0.830), (-0.070, 0.875, 0.852), (0.070, 0.875, 0.852), (0.118, 0.76, 0.830), (0.105, 0.60, 0.785)], 0.0115, 8 if fine else 3, "chrome", 3 if fine else 0)
    # Càng sau, hộp xích, phuộc sau.
    for s in (-1, 1):
        body.tube([(s * 0.085, 0.16, 0.315), (s * 0.090, r, w)], [0.022, 0.018], 8 if fine else 3, "black")
        body.tube([(s * 0.108, r - 0.01, w + 0.03), (s * 0.112, r - 0.075, 0.49)], 0.016, 10 if fine else 3, "dark")
        body.tube([(s * 0.112, r - 0.075, 0.47), (s * 0.114, r - 0.13, 0.655)], [0.026, 0.024], 12 if fine else 3, "chrome")
    if fine:
        for s in (-1, 1):
            for i in range(6):
                t = i / 6
                body.lathe([[0.027, -0.003], [0.031, 0.0], [0.027, 0.003]], 9, V((s * 0.113, r - 0.078, 0.48)).lerp(V((s * 0.114, r - 0.125, 0.64)), t), (0, -0.3, 1), "steel")
    body.hull([[0.10, 0.315, 0.016, 0.075], [0.20, 0.312, 0.016, 0.055], [0.50, 0.296, 0.016, 0.050], [0.66, 0.290, 0.016, 0.066], [0.70, 0.290, 0.012, 0.045]], 12 if fine else 5, "black", 0.6, 0.118, 1 if fine else 0)
    # Chắn bùn sau, biển số.
    fender(body, r, w, w, 0.135, 62, 186, "black", fine)
    body.hull([[0.80, 0.735, 0.060, 0.018], [0.885, 0.655, 0.052, 0.012], [0.935, 0.560, 0.045, 0.008]], 8 if fine else 3, "black", 0.6, detail=1 if fine else 0)
    plate(body, (0, 0.936, 0.615), -24, fine)
    # Ống xả bên phải.
    side = 10 if fine else 4
    body.tube([(-0.02, -0.18, 0.325), (-0.055, -0.20, 0.235), (-0.085, -0.10, 0.175), (-0.115, 0.08, 0.175), (-0.135, 0.26, 0.225)], 0.016, side, "chrome", 3 if fine else 0)
    body.tube([(-0.135, 0.25, 0.222), (-0.140, 0.30, 0.242), (-0.150, 0.40, 0.275), (-0.158, 0.78, 0.365), (-0.159, 0.80, 0.370)], [0.018, 0.036, 0.043, 0.040, 0.030], side + 2, "chrome")
    if fine:
        body.tube([(-0.187, 0.42, 0.300), (-0.196, 0.68, 0.362)], [0.018, 0.018], 8, "black")
    # Gác chân lái, gác chân sau, cần số, chân chống.
    px, py, pz = b["peg"]
    body.tube([(-px - 0.05, py, pz - 0.012), (px + 0.05, py, pz - 0.012)], 0.011, 8 if fine else 3, "steel")
    bx, by, bz = b["back_peg"]
    for s in (-1, 1):
        if fine:
            body.tube([(s * (px - 0.045), py, pz - 0.010), (s * (px + 0.050), py, pz - 0.010)], 0.019, 10, "rubber")
        body.tube([(s * 0.10, by - 0.10, bz - 0.05), (s * 0.13, by, bz - 0.014), (s * (bx + 0.045), by, bz - 0.014)], 0.013, 8 if fine else 3, "steel", 1 if fine else 0)
    if fine:
        body.tube([(0.130, 0.10, 0.27), (0.165, 0.10, 0.262), (0.175, -0.08, 0.262), (0.205, -0.085, 0.264)], 0.007, 6, "steel", 2)
        body.tube([(0.07, 0.10, 0.22), (0.10, 0.17, 0.15), (0.115, 0.36, 0.13)], 0.011, 8, "black", 1)
        body.tube([(-0.125, 0.12, 0.27), (-0.165, 0.09, 0.262), (-0.175, -0.07, 0.258), (-0.205, -0.075, 0.262)], 0.007, 6, "steel", 2)
    return tail(p, V((0, 0.892, 0.780)), 0.066, 0.036, 0.125, fine)


def xe_ga(p, fine):
    """Xe tay ga: mặt nạ liền chắn bùn, sàn để chân phẳng, thân sau phồng, bánh 14 inch."""
    b = cast.BIKES["xe_ga"]
    body, steer, n, d = p["Body"], p["Steer"], 15 if fine else 6, 1 if fine else 0
    f, r, w = b["front"], b["rear"], b["wheel"]
    for s in (-1, 1):
        steer.tube([(s * 0.070, f, w), (s * 0.068, f + 0.075, 0.45)], 0.021, 10 if fine else 3, "dark")
        steer.tube([(s * 0.068, f + 0.070, 0.44), (s * 0.060, f + 0.135, 0.60)], 0.0145, 10 if fine else 3, "chrome")
    fender(steer, f, w, w, 0.150, 2, 150, "paint", fine)
    if fine:
        steer.box((-0.054, f + 0.055, w + 0.07), (0.026, 0.055, 0.07), "dark", Matrix.Rotation(0.6, 3, "X"), 0.006)
        steer.tube([(-0.066, f + 0.03, w + 0.12), (-0.075, f + 0.12, 0.60)], 0.004, 5, "rubber")
    steer.hull([[-0.160, 1.000, 0.045, 0.020], [-0.210, 1.030, 0.115, 0.040], [-0.300, 1.040, 0.155, 0.062], [-0.385, 1.015, 0.150, 0.070], [-0.450, 0.975, 0.105, 0.056], [-0.478, 0.950, 0.055, 0.034]], n, "paint", 0.70, detail=d)
    handlebar(steer, b, fine)
    if fine:
        steer.box((0, -0.255, 1.100), (0.170, 0.085, 0.018), "dial", Matrix.Rotation(0.42, 3, "X"), 0.008)
    # Đèn pha nằm ở đầu ghi đông, kiểu vát ngang.
    front, way = V((0, -0.489, 0.990)), V((0, -1, 0.30)).normalized()
    if fine:
        steer.lathe([[0.046, -0.03], [0.047, 0.004], [0.041, 0.007]], 24, front, way, "gloss", squash=2.1)
        steer.lathe([[0.042, 0.003], [0.026, -0.012], [0.0, -0.018]], 24, front, way, "mirror", squash=2.1)
    lamp_face(p["Lamp_Low"], "Lamp_Low", front + way * 0.003, way, 0.042, 2.1, 0.010, 24 if fine else 8)
    # Mặt nạ trước.
    body.hull([[-0.335, 0.965, 0.065, 0.040], [-0.392, 0.905, 0.120, 0.062], [-0.440, 0.800, 0.178, 0.082], [-0.452, 0.680, 0.214, 0.088], [-0.415, 0.545, 0.222, 0.080], [-0.340, 0.415, 0.200, 0.062], [-0.255, 0.310, 0.165, 0.044], [-0.205, 0.255, 0.130, 0.028]], n + 4 if fine else 8, "paint", 0.66, detail=d)
    if fine:
        # Nẹp giữa và hốc gió.
        body.hull([[-0.462, 0.880, 0.018, 0.012], [-0.518, 0.790, 0.040, 0.016], [-0.536, 0.690, 0.050, 0.016], [-0.492, 0.560, 0.034, 0.014], [-0.440, 0.480, 0.010, 0.008]], 14, "gloss", 0.75, detail=1)
        for s in (-1, 1):
            body.hull([[-0.452, 0.590, 0.010, 0.008], [-0.440, 0.530, 0.030, 0.014], [-0.395, 0.460, 0.026, 0.012], [-0.355, 0.415, 0.008, 0.006]], 10, "black", 0.8, s * 0.125, 1)
    # Xi nhan vát hai bên mặt nạ.
    for s, name in ((1, "Lamp_Turn_L"), (-1, "Lamp_Turn_R")):
        at, look = V((s * 0.140, -0.527, 0.735)), V((s * 0.62, -1, 0.22)).normalized()
        if fine:
            body.lathe([[0.030, -0.035], [0.032, 0.005], [0.027, 0.007]], 18, at, look, "chrome", squash=1.9)
        lamp_face(p[name], name, at + look * 0.004, look, 0.028, 1.9, 0.010, 16 if fine else 6)
    # Ốp trong, sàn để chân, sườn dưới.
    body.hull([[-0.262, 0.945, 0.055, 0.030], [-0.292, 0.840, 0.135, 0.040], [-0.300, 0.680, 0.190, 0.044], [-0.268, 0.500, 0.196, 0.040], [-0.215, 0.360, 0.180, 0.034]], n if fine else 6, "black", 0.6, detail=d)
    body.hull([[-0.300, 0.285, 0.150, 0.034], [-0.200, 0.280, 0.185, 0.030], [0.0, 0.280, 0.190, 0.030], [0.140, 0.285, 0.175, 0.034]], n if fine else 6, "black", 0.45, detail=0)
    body.hull([[-0.270, 0.235, 0.120, 0.030], [-0.140, 0.225, 0.178, 0.036], [0.060, 0.230, 0.186, 0.040], [0.200, 0.262, 0.165, 0.052]], n if fine else 6, "paint", 0.55, detail=d)
    if fine:
        for i in range(5):
            body.box((0, -0.19 + i * 0.062, 0.312), (0.27, 0.016, 0.006), "rubber", None, 0.002)
        body.box((0, -0.335, 0.775), (0.028, 0.018, 0.028), "steel", None, 0.006)  # ổ khóa
        body.box((0, -0.225, 0.845), (0.012, 0.055, 0.012), "steel", None, 0.003)  # móc treo đồ
    # Thân sau.
    body.hull([[0.030, 0.400, 0.105, 0.105], [0.110, 0.470, 0.140, 0.150], [0.230, 0.545, 0.168, 0.165], [0.390, 0.600, 0.182, 0.145], [0.560, 0.650, 0.170, 0.112], [0.720, 0.705, 0.132, 0.076], [0.850, 0.752, 0.085, 0.046], [0.925, 0.780, 0.045, 0.024]], n + 2 if fine else 8, "paint", 0.72, detail=d)
    if fine:
        for s in (-1, 1):
            body.hull([[0.16, 0.430, 0.010, 0.010], [0.30, 0.470, 0.022, 0.024], [0.50, 0.545, 0.020, 0.020], [0.68, 0.640, 0.008, 0.008]], 10, "gloss", 0.8, s * 0.160, 1)
    body.hull([[0.02, 0.700, 0.070, 0.026], [0.09, 0.732, 0.125, 0.044], [0.22, 0.738, 0.158, 0.048], [0.37, 0.752, 0.164, 0.048], [0.46, 0.782, 0.155, 0.044], [0.60, 0.800, 0.138, 0.038], [0.72, 0.808, 0.108, 0.028], [0.775, 0.808, 0.065, 0.016]], n, "seat", 0.66, detail=d)
    body.tube([(-0.130, 0.62, 0.780), (-0.138, 0.78, 0.830), (-0.080, 0.905, 0.856), (0.080, 0.905, 0.856), (0.138, 0.78, 0.830), (0.130, 0.62, 0.780)], [0.012, 0.015, 0.016, 0.016, 0.015, 0.012], 10 if fine else 3, "dark", 3 if fine else 0)
    # Cụm máy và truyền động bên trái, lọc gió.
    body.hull([[0.13, 0.300, 0.034, 0.070], [0.24, 0.292, 0.042, 0.092], [0.42, 0.275, 0.040, 0.074], [0.58, 0.262, 0.040, 0.086], [0.68, 0.262, 0.030, 0.062]], 18 if fine else 6, "engine", 0.62, 0.128, 1 if fine else 0)
    body.hull([[0.32, 0.385, 0.030, 0.030], [0.42, 0.392, 0.036, 0.048], [0.60, 0.400, 0.032, 0.044], [0.67, 0.405, 0.020, 0.028]], 12 if fine else 5, "black", 0.55, 0.130, 1 if fine else 0)
    body.box((0, 0.22, 0.31), (0.20, 0.20, 0.16), "engine", None, 0.03 if fine else 0)
    if fine:
        for y, rad in ((0.235, 0.058), (0.60, 0.050)):
            body.lathe([[rad, 0.0], [rad * 0.94, 0.010], [rad * 0.5, 0.012], [0.0, 0.010]], 20, (0.164, y, 0.285 if y < 0.5 else 0.262), (1, 0, 0), "dark")
    body.tube([(0.135, r - 0.01, w + 0.03), (0.130, r - 0.045, 0.45)], 0.016, 10 if fine else 3, "dark")
    body.tube([(0.130, r - 0.045, 0.43), (0.120, r - 0.085, 0.60)], 0.026, 12 if fine else 3, "steel")
    # Ống xả bên phải, có ốp chống bỏng.
    side = 12 if fine else 4
    body.tube([(-0.05, 0.12, 0.215), (-0.10, 0.18, 0.165), (-0.135, 0.28, 0.185)], 0.017, side, "dark", 2 if fine else 0)
    body.tube([(-0.137, 0.27, 0.183), (-0.142, 0.32, 0.205), (-0.152, 0.40, 0.232), (-0.166, 0.76, 0.330), (-0.167, 0.785, 0.337)], [0.018, 0.044, 0.054, 0.052, 0.036], side, "gloss")
    if fine:
        body.hull([[0.40, 0.262, 0.008, 0.034], [0.52, 0.296, 0.011, 0.040], [0.66, 0.332, 0.008, 0.032]], 12, "steel", 0.7, -0.212, 1)
    # Đuôi, chắn bùn, biển số.
    fender(body, r, w, w, 0.150, 70, 178, "black", fine)
    body.hull([[0.825, 0.705, 0.075, 0.020], [0.900, 0.630, 0.060, 0.014], [0.945, 0.540, 0.050, 0.008]], 8 if fine else 3, "black", 0.6, detail=1 if fine else 0)
    plate(body, (0, 0.950, 0.590), -22, fine)
    bx, by, bz = b["back_peg"]
    for s in (-1, 1):
        body.tube([(s * 0.155, by - 0.03, bz + 0.02), (s * 0.165, by, bz - 0.014), (s * (bx + 0.045), by, bz - 0.014)], 0.012, 8 if fine else 3, "steel", 1 if fine else 0)
    if fine:
        body.tube([(0.08, 0.14, 0.20), (0.115, 0.20, 0.13), (0.125, 0.38, 0.115)], 0.011, 8, "black", 1)
    return tail(p, V((0, 0.912, 0.762)), 0.078, 0.032, 0.135, fine)


def tail(p, at, half, high, turn_x, fine):
    """Đèn hậu giữa đuôi và hai xi nhan sau."""
    body = p["Body"]
    spots = [at + V((half * u, 0.034 * (1 - u * u), 0)) for u in ([-1, -0.6, -0.2, 0.2, 0.6, 1] if fine else [-1, 0, 1])]
    body.box(at + V((0, -0.008, 0)), (half * 2 + 0.012, 0.045, high * 2 + 0.012), "gloss", None, 0.010 if fine else 0)
    wrap_lamp(p["Lamp_Tail"], "Lamp_Tail", spots, high)
    for s, name in ((1, "Lamp_Turn_L"), (-1, "Lamp_Turn_R")):
        spot, way = at + V((s * turn_x, 0.0, -0.020)), V((s * 0.35, 1, 0)).normalized()
        if fine:
            body.tube([at + V((s * half * 0.8, -0.03, -0.020)), spot - way * 0.012], 0.010, 8, "black")
            body.lathe([[0.012, -0.034], [0.026, -0.012], [0.027, 0.002], [0.024, 0.004]], 14, spot, way, "gloss", squash=1.35)
        lamp_face(p[name], name, spot + way * 0.002, way, 0.024, 1.35, 0.010, 14 if fine else 6)


def far_mesh(name, build, b, materials):
    """Bản xa: cùng hình, ít cạnh, một node; đèn vẫn tách riêng để bật được từ xa."""
    parts = {k: Kit() for k in ("Body", "Steer", "Lamp_Low", "Lamp_Tail", "Lamp_Turn_L", "Lamp_Turn_R")}
    build(parts, False)
    body = parts["Body"]
    for y, rear in ((b["front"], False), (b["rear"], True)):
        wheel(body, b, (0, y, b["wheel"]), False, rear, 0)
    steer = parts["Steer"]
    base = len(body.verts)
    body.verts += steer.verts
    body.faces += [[base + i for i in f] for f in steer.faces]
    body.colors += steer.colors
    body.smooth += steer.smooth
    out = {"Far": body.build("Far", materials)}
    for k in list(parts)[2:]:
        out["Far" + k] = parts[k].build("Far" + k, materials)
    return out


def main():
    name, out, report = sys.argv[sys.argv.index("--") + 1:]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    b, build = cast.BIKES[name], {"xe_so": xe_so, "xe_ga": xe_ga}[name]
    materials = {"Parts": palette_material(), "Paint": material("Paint", linear(srgb(cast.PAINTS["do" if name == "xe_so" else "trang"])), 0.28)}
    for lamp, color in (("Lamp_Low", "e8ecee"), ("Lamp_Tail", "7a0f0c"), ("Lamp_Turn_L", "b8661a"), ("Lamp_Turn_R", "b8661a")):
        materials[lamp] = material(lamp, linear(srgb(color)), 0.12)
    parts = {k: Kit() for k in ("Body", "Steer", "Lamp_Low", "Lamp_Tail", "Lamp_Turn_L", "Lamp_Turn_R")}
    build(parts, True)
    group = lambda label, at, parent, turn=None: _empty(label, at, parent, turn)
    near = group("Near", (0, 0, 0), None)
    pivot = V((0, *b["steer_at"]))
    nodes = {"Body": parts["Body"].build("Body", materials)}
    # `Steer` có trục Y (sau khi xuất) trùng trục lái: quay quanh trục đó là lái.
    steer = group("Steer", pivot, near, spin(b))
    low = parts["Steer"].build("SteerBody", materials)
    lamps = {k: parts[k].build(k, materials) for k in list(parts)[2:]}
    fork = {}
    for label, y, rear in (("WheelF", b["front"], False), ("WheelR", b["rear"], True)):
        k = Kit()
        at = V((0, y, b["wheel"]))
        wheel(k, b, at, True, rear, 5)
        fork[label] = k.build(label, materials, at)
    bpy.context.view_layer.update()
    for obj, parent in [(nodes["Body"], near), (low, steer), (lamps["Lamp_Low"], steer), (fork["WheelF"], steer), (fork["WheelR"], near)] + [(lamps[k], near) for k in ("Lamp_Tail", "Lamp_Turn_L", "Lamp_Turn_R")]:
        keep = obj.matrix_world.copy()
        obj.parent = parent
        obj.matrix_world = keep
    far = far_mesh(name, build, b, materials)
    for k, obj in far.items():
        if k != "Far":
            obj.parent = far["Far"]
    bpy.context.view_layer.update()
    count = lambda objs: sum(len(o.data.polygons) for o in objs)
    fine = [nodes["Body"], low, *lamps.values(), *fork.values()]
    points = [o.matrix_world @ v.co for o in fine for v in o.data.vertices]
    lo, hi = V(map(min, zip(*points))), V(map(max, zip(*points)))
    bars = b["grip"][0] * 2 + 0.13
    about = {"size": [round(hi.x - lo.x, 2), round(hi.z - lo.z, 2), round(hi.y - lo.y, 2)], "bars": round(bars, 2), "wheel_radius": b["wheel"],
             "wheelbase": round(b["rear"] - b["front"], 3), "steer_limit": cast.STEER, "triangles": {"Near": count(fine), "Far": count(far.values())},
             "materials": sorted(materials)}
    if PEOPLE_BLEND := __import__("os").environ.get("PEOPLE_BLEND"):
        bpy.ops.wm.save_as_mainfile(filepath=f"{PEOPLE_BLEND}/{name}.blend")
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_yup=True, export_animations=False, export_image_format="AUTO")
    pathlib.Path(report).write_text(json.dumps(about, ensure_ascii=False, indent=1))
    print("@@", name, {o.name: len(o.data.polygons) for o in fine})
    print("@@", name, "rộng, cao, dài", about["size"], "tam giác", about["triangles"])


def _empty(label, at, parent, turn):
    obj = bpy.data.objects.new(label, None)
    bpy.context.scene.collection.objects.link(obj)
    obj.matrix_world = Matrix.Translation(V(at)) @ (turn.to_4x4() if turn else Matrix())
    if parent:
        obj.parent = parent
    return obj


main()
