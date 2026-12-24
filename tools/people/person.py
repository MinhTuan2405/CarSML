"""Dựng một người từ MakeHuman: thân, quần áo, tóc, một tấm ảnh chung, bản gần, bản xa, xương và chuyển động.

blender -b --python tools/people/person.py -- <tên trong cast.CAST> <thư mục makehuman> <file .glb> <file .json số đo>
Cần MPFB đã cài vào BLENDER_USER_RESOURCES (tools/build_models.sh lo). Chỉ nhận món đồ ghi CC0 trong bảng kê của gói.
"""
import json
import math
import os
import pathlib
import re
import sys
import zipfile

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import barycentric_transform

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import cast
import motion

V = Vector
ATLAS = 1024
FINGERS = ("index", "middle", "pinky", "ring", "thumb")


def rgb(text):
    return np.array([int(text[i:i + 2], 16) / 255 for i in (0, 2, 4)], np.float32)


def linear(c):
    return tuple(float(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c)


# ---- Nguồn ----

class Source:
    def __init__(self, folder):
        self.root = pathlib.Path(folder) / "assets"
        self.license = {}
        for pack in (self.root / "packs").glob("*.json"):
            for name, about in json.loads(pack.read_text()).items():
                self.license[name] = (about["license"], about.get("author") or "MakeHuman", pack.stem)
        with zipfile.ZipFile(next(pathlib.Path(folder).glob("makehuman_system_assets*.zip"))) as pack:
            self.system = {"/".join(pathlib.PurePosixPath(n).parts[-3:-1]) for n in pack.namelist()}
        self.used = {}

    def file(self, asset, suffix):
        folder = self.root / asset
        name = folder.name
        # Món của gói hệ thống không phải lúc nào cũng nằm trong bảng kê theo tên thư mục; cả gói đó là CC0.
        known = ("CC0", "MakeHuman", "makehuman_system_assets") if asset in self.system else ("không rõ", "", "")
        license, author, pack = self.license.get(name, known)
        if license != "CC0":
            raise SystemExit(f"LỖI: {asset} có giấy phép {license}, chỉ dùng CC0")
        # Có món bảng kê ghi CC0 mà trong file lại ghi AGPL hay CC BY: hai nơi mâu thuẫn thì không dùng.
        for path in [*folder.glob("*.mhclo"), *folder.glob("*.mhmat")]:
            for line in path.read_text(errors="replace").splitlines():
                said = re.match(r"[#/ ]*licen[sc]e\b[: ]*(.*)", line, re.I)
                if said and not re.match(r"cc-?0|creative commons zero", said[1], re.I):
                    raise SystemExit(f"LỖI: {asset}: bảng kê ghi CC0 nhưng {path.name} ghi '{said[1]}'")
        self.used[asset] = {"author": author, "pack": pack, "license": license}
        return str(next(folder.glob("*" + suffix)))

    def picture(self, asset):
        """Ảnh màu khai trong .mhmat."""
        mat = pathlib.Path(self.file(asset, ".mhmat"))
        for line in mat.read_text(errors="replace").splitlines():
            if line.startswith("diffuseTexture "):
                return str(mat.parent / line.split(None, 1)[1].strip())
        raise SystemExit(f"LỖI: {mat} không có ảnh màu")


def pixels(path):
    image = bpy.data.images.load(path)
    w, h = image.size
    data = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(data)
    bpy.data.images.remove(image)
    return data.reshape(h, w, 4)


def new_image(name, data):
    h, w = data.shape[:2]
    image = bpy.data.images.new(name, w, h, alpha=True)
    image.alpha_mode = "CHANNEL_PACKED"
    image.pixels.foreach_set(np.clip(data, 0, 1).astype(np.float32).ravel())
    image.update()
    return image


# ---- Vải ----

def flowers(ground, ink, size=512, seed=3):
    """Hoa nhỏ rải đều, lặp được theo hai chiều; ô ảnh là 24 cm vải."""
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[0:size, 0:size] / size
    out = np.ones((size, size, 4), np.float32)
    out[..., :3] = rgb(ground)
    for i in range(34):
        cx, cy = rng.random(2)
        r, a0 = rng.uniform(0.022, 0.05), rng.uniform(0, 6.3)
        dx, dy = (x - cx + 0.5) % 1 - 0.5, (y - cy + 0.5) % 1 - 0.5
        d, a = np.hypot(dx, dy), np.arctan2(dy, dx)
        petal = d < r * (0.62 + 0.38 * np.cos(5 * (a - a0)))
        out[petal, :3] = rgb(ink) * (1 if i % 3 else 0.75) + (0 if i % 3 else 0.12)
        out[d < r * 0.22, :3] = rgb(ground) * 0.6 + 0.3
    return out


def stripes(ground, ink, size=512):
    out = np.ones((size, size, 4), np.float32)
    out[..., :3] = rgb(ground)
    x = np.arange(size) / size * 12 % 1
    out[:, x < 0.22, :3] = rgb(ink)
    return out


def eye_picture(size=512):
    """Hai con mắt tự vẽ, đúng chỗ trong UV của eyes/low-poly: lòng trắng, mống nâu sẫm viền tối, đồng tử, đốm sáng.
    Ảnh nâu của MakeHuman có mống to và tối: mắt châu Á hẹp mí nên từ một mét chỉ thấy hai hốc đen."""
    y, x = np.mgrid[0:size, 0:size] / size
    out = np.ones((size, size, 4), np.float32)
    out[..., :3] = (0.90, 0.88, 0.85)
    for cx, cy in ((0.7057, 0.7022), (0.2900, 0.2900)):
        d = np.hypot(x - cx, y - cy)
        ring = lambda r, soft: np.clip((r - d) / soft + 0.5, 0, 1)[..., None]
        ray = 1 + 0.12 * np.sin(23 * np.arctan2(y - cy, x - cx))
        iris = np.array([0.36, 0.21, 0.12]) * (1.15 - 0.45 * np.clip(d / 0.088, 0, 1) ** 3)[..., None] * ray[..., None]
        for color, mask in ((np.array([0.16, 0.09, 0.06]), ring(0.092, 0.012)), (iris, ring(0.082, 0.010)), (np.array([0.03, 0.025, 0.025]), ring(0.034, 0.008))):
            out[..., :3] = out[..., :3] * (1 - mask) + color * mask
        glint = np.clip((0.013 - np.hypot(x - cx - 0.026, y - cy - 0.034)) / 0.006 + 0.5, 0, 1)[..., None]
        out[..., :3] = out[..., :3] * (1 - glint) + 0.97 * glint
    return out


def fill_background(data):
    """Ảnh vải chừa nền khác màu quanh các mảnh; đổi nền thành màu vải để mép mảnh không lộ viền."""
    corner = data[3, 3, :3]
    back = np.abs(data[..., :3] - corner).max(-1) < 0.03
    if 0.05 < back.mean() < 0.9:
        data[back, :3] = data[~back, :3].mean(0)
    return data


# ---- Lưới ----

def active(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def tris(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def settle(obj, name):
    """Bản sao đã áp mọi modifier và dáng xương đang có, còn nhóm trọng số."""
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph), preserve_all_data_layers=True, depsgraph=graph)
    new = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(new)
    for g in obj.vertex_groups:
        new.vertex_groups.new(name=g.name)
    mesh.materials.clear()
    for layer in list(mesh.uv_layers)[1:]:
        mesh.uv_layers.remove(layer)
    if mesh.uv_layers:
        mesh.uv_layers[0].name = "src"
    return new


def edit(obj, change):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    change(bm)
    bm.to_mesh(obj.data)
    bm.free()


def keep_piece(obj, high):
    """Bộ đồ gồm áo và quần là hai mảnh rời: giữ mảnh trên hoặc mảnh dưới."""
    def change(bm):
        left, pieces = set(bm.verts), []
        while left:
            piece, todo = set(), [left.pop()]
            while todo:
                v = todo.pop()
                piece.add(v)
                near = [e.other_vert(v) for e in v.link_edges if e.other_vert(v) in left]
                left.difference_update(near)
                todo += near
            pieces.append((sum(v.co.z for v in piece) / len(piece), piece))
        best = (max if high else min)(pieces, key=lambda p: p[0])[0]
        bmesh.ops.delete(bm, geom=[v for z, p in pieces if z != best for v in p], context="VERTS")
    edit(obj, change)


def reduce(obj, target):
    count = tris(obj)
    if count <= target:
        return
    m = obj.modifiers.new("d", "DECIMATE")
    m.ratio = target / count
    m.use_collapse_triangulate = True
    active(obj)
    bpy.ops.object.modifier_apply(modifier="d")


def box_uv(obj, scale):
    """Chiếu vải lên theo ba mặt hộp, `scale` mét một ô ảnh."""
    layer = obj.data.uv_layers[0]
    for p in obj.data.polygons:
        n = p.normal
        for i in p.loop_indices:
            c = obj.data.vertices[obj.data.loops[i].vertex_index].co
            layer.data[i].uv = (c.y / scale, c.z / scale) if abs(n.x) > max(abs(n.y), abs(n.z)) else (c.x / scale, (c.z if abs(n.y) >= abs(n.z) else c.y) / scale)


def weight_all(obj, name):
    g = obj.vertex_groups.get(name) or obj.vertex_groups.new(name=name)
    g.add(range(len(obj.data.vertices)), 1.0, "REPLACE")


def new_part(name, verts, faces, uvs=None, bone=None, closed=True):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    layer = mesh.uv_layers.new(name="src")
    if uvs:
        for p in mesh.polygons:
            for i, uv in zip(p.loop_indices, uvs[p.index]):
                layer.data[i].uv = uv
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    if closed:
        edit(obj, lambda bm: bmesh.ops.recalc_face_normals(bm, faces=bm.faces))
    if bone:
        weight_all(obj, bone)
    return obj


def lathe(rings, sides, at, tilt=0.0, squash=1.0):
    """Mặt tròn xoay từ các [bán kính, cao], u chạy quanh vòng, v chạy theo mặt cắt. `squash` là dài theo trước sau."""
    verts, faces, uvs = [], [], []
    spin = Matrix.Rotation(math.radians(tilt), 3, "X")
    for r, z in rings:
        for i in range(sides):
            a = 2 * math.pi * i / sides
            verts.append(at + spin @ V((r * math.cos(a), r * math.sin(a) * squash, z)))
    for k in range(len(rings) - 1):
        for i in range(sides):
            j = (i + 1) % sides
            faces.append((k * sides + i, k * sides + j, (k + 1) * sides + j, (k + 1) * sides + i))
            u, w, v0, v1 = i / sides, (i + 1) / sides, k / (len(rings) - 1), (k + 1) / (len(rings) - 1)
            uvs.append(((u, v0), (w, v0), (w, v1), (u, v1)))
    return verts, faces, uvs


# ---- Dựng ----

class Person:
    def __init__(self, name, source):
        self.name, self.spec, self.source = name, cast.CAST[name], source
        self.parts = []  # (obj, ảnh nguồn, dùng AO hay không, tint)

    def add(self, obj, image, ao=True, tint=False, near=1.0):
        obj["ao"], obj["near"] = ao, near
        self.parts.append((obj, image, tint))
        return obj

    def flat(self, color, tint=False):
        data = np.ones((8, 8, 4), np.float32)
        data[..., :3] = rgb(color)
        return new_image("flat", data)

    def make(self):
        from bl_ext.user_default.mpfb.services.humanservice import HumanService
        spec, src = self.spec, self.source
        for o in list(bpy.data.objects):
            bpy.data.objects.remove(o)
        macro = {"proportions": 0.6, "cupsize": 0.45, "firmness": 0.6, "race": {"asian": 1.0, "caucasian": 0.0, "african": 0.0}, **spec["body"]}
        base = HumanService.create_human(macro_detail_dict=macro)
        self._face(base)
        rig = HumanService.add_builtin_rig(base, "game_engine")
        brow_kind = "eyebrows/" + ("eyebrow012" if spec["body"]["gender"] > 0.5 else "eyebrow001")
        put = lambda asset, kind: HumanService.add_mhclo_asset(src.file(asset, ".mhclo"), base, kind, 0, "NONE")
        clothes = [(p, put(p["asset"], "Clothes")) for p in spec["parts"]]
        eyes = put("eyes/low-poly", "Eyes")
        brows = put(brow_kind, "Eyebrows")
        hair = put("hair/" + spec["hair"][0], "Hair")
        self._pose_fingers(rig, 1.2 if spec.get("rides") else 0.48)

        # Nhóm "Delete" của bộ đồ tính cho cả bộ, mà ở đây có người chỉ mặc nửa bộ: tự tìm phần da khuất (_drop_covered).
        for m in [m for m in base.modifiers if m.name.startswith("Delete")]:
            base.modifiers.remove(m)
        body = settle(base, "body")
        clothes = [(p, settle(o, p["asset"].split("/")[1])) for p, o in clothes]
        eyes, brows, hair = settle(eyes, "eyes"), settle(brows, "brows"), settle(hair, "hair")
        for o in list(bpy.data.objects):
            if o.type == "MESH" and o.name not in [x.name for x in [body, eyes, brows, hair] + [c for _, c in clothes]]:
                bpy.data.objects.remove(o)
        self._merge_fingers(rig, [body])
        self.rig = rig

        for part, obj in clothes:
            if "z" in part:
                keep_piece(obj, part["z"] == "high")
        self._drop_inside_head(body)
        self._drop_covered(body, [o for _, o in clothes])
        reduce(body, 4000)
        skin = pixels(src.picture("skins/" + spec["skin"]))
        skin[..., 3] = 1
        grey = skin[..., :3].mean(-1, keepdims=True)
        skin[..., :3] = grey + (skin[..., :3] - grey) * spec.get("skin_color", 0.9)
        self.add(body, new_image("skin", skin))
        self.head = self._head_box(body)

        self.add(eyes, new_image("eye", eye_picture()), ao=False)
        brow = pixels(src.picture(brow_kind))
        brow[..., :3] = rgb(spec["hair"][1]) * 0.65 + np.array([0.46, 0.34, 0.27]) * 0.35
        # Sợi mảnh bị cắt theo alpha thì đứt thành chấm: làm dày rồi trơn.
        solid = brow[..., 3]
        reach = max(2, solid.shape[0] // 260)
        for axis in (0, 1):
            solid = np.max([np.roll(solid, k, axis) for k in range(-reach, reach + 1)], axis=0)
        for axis in (0, 1):
            solid = np.mean([np.roll(solid, k, axis) for k in range(-reach, reach + 1)], axis=0)
        brow[..., 3] = solid
        reduce(brows, 160)
        self.add(brows, new_image("brow", brow), ao=False)

        self.shirt = next(o for (p, o) in clothes if p.get("tint"))
        self._lengthen(spec.get("longer", 0.0))
        self._tuck(next(o for p, o in clothes if "pants" in p["asset"] or p.get("z") == "low"))
        for part, obj in clothes:
            reduce(obj, part["tris"])
            self.add(obj, self._cloth(part, obj), tint=part.get("tint", False))

        reduce(hair, 1900)
        strands = pixels(src.picture("hair/" + spec["hair"][0]))
        light = strands[..., :3].mean(-1, keepdims=True)
        seen = strands[..., 3] > 0.5
        strands[..., :3] = rgb(spec["hair"][1]) * (0.55 + 0.6 * light / max(light[seen].mean(), 1e-3))
        self.hair = self.add(hair, new_image("hair", strands), ao=False)

        hats = [o for p, o in clothes if "hat" in p["asset"] or "fedora" in p["asset"]]
        for hat in hats:
            self._press_hair(hat)
        for extra in spec.get("extra", []):
            getattr(self, "_" + extra)()
        total = sum(tris(o) for o, _, _ in self.parts)
        if total > cast.NEAR_LIMIT - 200:
            for obj, _, _ in self.parts:
                if tris(obj) > 800:
                    reduce(obj, int(tris(obj) * (cast.NEAR_LIMIT - 500) / total))

    def _drop_covered(self, body, cover):
        """Bỏ da nằm hẳn dưới vải: từ đó nhìn ra theo hướng nào quanh pháp tuyến cũng gặp vải. Chừa một vòng lưới ở mép vải."""
        graph = bpy.context.evaluated_depsgraph_get()
        trees = [BVHTree.FromObject(o, graph) for o in cover]
        # Lưới còn nhóm đỉnh của MPFB không phải xương: chỉ xét nhóm mang tên xương.
        bones = {b.name for o in bpy.data.objects if o.type == "ARMATURE" for b in o.data.bones}
        names = {g.index: g.name for g in body.vertex_groups if g.name in bones}
        hidden = set()
        for v in body.data.vertices:
            pull = [g for g in v.groups if g.group in names]
            bone = names[max(pull, key=lambda g: g.weight).group] if pull else ""
            if bone in ("pelvis", "spine_01", "spine_02", "thigh_l", "thigh_r"):
                hidden.add(v.index)  # ai cũng mặc áo và quần dài
                continue
            if bone == "head" or bone.startswith("hand"):
                continue
            ways = [v.normal] + [(v.normal + d * 0.6).normalized() for d in (V((0, 0, 1)), V((0, 0, -1)))]
            if all(any(t.ray_cast(v.co - v.normal * 0.012, way, 0.09)[0] for t in trees) for way in ways):
                hidden.add(v.index)
        def change(bm):
            bm.verts.ensure_lookup_table()
            deep = [v for v in bm.verts if v.index in hidden and all(e.other_vert(v).index in hidden for e in v.link_edges)]
            bmesh.ops.delete(bm, geom=deep, context="VERTS")
        edit(body, change)

    def _lengthen(self, more):
        """Kéo phần dưới của áo dài xuống, để cúi hay ngồi không hở lưng."""
        z = [v.co.z for v in self.shirt.data.vertices]
        low, span = min(z), (max(z) - min(z)) * 0.4
        for v in self.shirt.data.vertices:
            v.co.z -= more * max(0.0, 1 - (v.co.z - low) / span) ** 1.5
        self.shirt.data.update()

    def _tuck(self, pants):
        """Áo bỏ ngoài quần: ép cạp quần vào trong áo để không xuyên ra."""
        tree = BVHTree.FromObject(self.shirt, bpy.context.evaluated_depsgraph_get())
        deep = 0.018 if self.spec.get("rides") else 0.010
        hem = min(v.co.z for v in self.shirt.data.vertices)
        y = sum(v.co.y for v in pants.data.vertices if v.co.z > hem) / max(1, sum(v.co.z > hem for v in pants.data.vertices))
        for v in pants.data.vertices:
            if v.co.z < hem - 0.02:
                continue
            axis = V((0, y, max(v.co.z, hem + 0.015)))
            way = v.co - axis
            way.z = 0
            hit = tree.ray_cast(axis, way.normalized())
            if hit[0] is not None and way.length > hit[3] - deep:
                v.co.xy = (axis + way.normalized() * (hit[3] - deep)).xy
        pants.data.update()
        # Phần quần nằm sâu trong áo: bỏ, để lúc ngồi, lúc cúi không trồi ra.
        edit(pants, lambda bm: bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z > hem + 0.05], context="VERTS"))

    def _face(self, base):
        """Nét mặt bình thường: mặt gốc của MakeHuman có đầu lông mày thấp và khóe miệng trễ, nhìn như đang cau."""
        from bl_ext.user_default.mpfb.services.locationservice import LocationService
        from bl_ext.user_default.mpfb.services.targetservice import TargetService
        folder = pathlib.Path(LocationService.get_mpfb_data("targets"))
        for name, weight in {**cast.FACE, **self.spec.get("face", {})}.items():
            path = folder / f"{name}.target.gz"
            TargetService.load_target(base, str(path), weight=weight, name=path.name.split(".")[0])

    def _pose_fingers(self, rig, curl):
        """Uốn ngón tay vào lòng bàn tay rồi coi đó là dáng gốc: đi bộ thì tay thả lỏng, lái xe thì nắm tay lái."""
        bones = rig.data.bones
        self.palms = {}
        for s in "lr":
            head = lambda n: bones[f"{n}_{s}"].head_local
            along = head("middle_01") - head("hand")
            across = head("index_01") - head("pinky_01")
            self.palms[s] = (along.copy(), across.copy())
            axis = across.normalized() * (1 if s == "l" else -1)
            inward = along.cross(across).normalized() * (1 if s == "l" else -1)
            sign = 1 if (Matrix.Rotation(0.1, 3, axis) @ along - along).dot(inward) > 0 else -1
            for f in FINGERS:
                angles = (8, 22, 25) if f == "thumb" else (52, 62, 42)
                # Dáng gốc xòe ngón: khép về phía ngón giữa trước khi uốn.
                first, second = bones[f"{f}_01_{s}"], bones[f"{f}_02_{s}"]
                here = second.head_local - first.head_local
                there = bones[f"middle_02_{s}"].head_local - head("middle_01")
                close = Quaternion().slerp(here.rotation_difference(there), 0.35 if f == "thumb" else 0.8).to_matrix()
                for k, angle in enumerate(angles, 1):
                    pose = rig.pose.bones[f"{f}_0{k}_{s}"]
                    pose.rotation_mode = "QUATERNION"
                    local = pose.bone.matrix_local.to_3x3().inverted() @ axis
                    bend = Matrix.Rotation(math.radians(angle * curl) * sign, 3, local)
                    if k == 1:
                        rest = pose.bone.matrix_local.to_3x3()
                        bend = bend @ (rest.inverted() @ close @ rest)
                    pose.rotation_quaternion = bend.to_quaternion()
        bpy.context.view_layer.update()

    def _merge_fingers(self, rig, objs):
        active(rig)
        bpy.ops.object.mode_set(mode="POSE")
        bpy.ops.pose.armature_apply(selected=False)
        bpy.ops.object.mode_set(mode="EDIT")
        for b in [b for b in rig.data.edit_bones if b.name.split("_")[0] in FINGERS]:
            rig.data.edit_bones.remove(b)
        bpy.ops.object.mode_set(mode="OBJECT")
        for o in objs:
            names = {g.index: g.name for g in o.vertex_groups}
            for s in "lr":
                hand = o.vertex_groups["hand_" + s]
                for v in o.data.vertices:
                    w = sum(g.weight for g in v.groups if names[g.group].split("_")[0] in FINGERS and names[g.group].endswith("_" + s))
                    if w:
                        hand.add([v.index], w, "ADD")

    def _drop_inside_head(self, body):
        """Bỏ khoang miệng, hốc mũi: mảnh kín nằm trong đầu, nhìn ngoài không thấy."""
        uv = body.data.uv_layers[0].data
        drop = set()
        for p in body.data.polygons:
            c = sum((uv[i].uv for i in p.loop_indices), V((0, 0))) / len(p.loop_indices)
            # Ba mảnh đỏ trong ảnh da: lưỡi, răng lợi và vòm miệng.
            if (c.x < 0.16 and 0.53 < c.y < 0.65) or (c.x > 0.74 and c.y < 0.15):
                drop.add(p.index)
        def change(bm):
            bm.faces.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[bm.faces[i] for i in drop], context="FACES")
            # Bịt khe môi bằng chính màu môi, không thì nhìn thấu vào trong đầu.
            layer = bm.loops.layers.uv.active
            head = body.vertex_groups["head"].index
            weights = bm.verts.layers.deform.active
            left = {e for e in bm.edges if e.is_boundary and all(v[weights].get(head, 0) > 0.3 for v in e.verts)}
            while left:
                ring, todo = [], [left.pop()]
                while todo:
                    e = todo.pop()
                    ring.append(e)
                    near = [o for v in e.verts for o in v.link_edges if o in left]
                    left.difference_update(near)
                    todo += near
                points = [v.co for e in ring for v in e.verts]
                if abs(sum(p.x for p in points) / len(points)) > 0.004 or max(p.x for p in points) < 0.012:
                    continue  # hốc mắt, lỗ mũi
                known = {v: v.link_loops[0][layer].uv.copy() for e in ring for v in e.verts}
                for face in bmesh.ops.holes_fill(bm, edges=ring, sides=0)["faces"]:
                    face.smooth = True
                    for loop in face.loops:
                        loop[layer].uv = known[loop.vert]
                print("@@ bịt khe môi:", len(ring), "cạnh, cao", round(sum(p.z for p in points) / len(points), 3))
        edit(body, change)

    def _head_box(self, body):
        g = body.vertex_groups["head"].index
        own = [v.co for v in body.data.vertices if any(x.group == g and x.weight > 0.6 for x in v.groups)]
        lo, hi = V(map(min, zip(*own))), V(map(max, zip(*own)))
        return lo, hi

    def _cloth(self, part, obj):
        kind, *colors = part["cloth"]
        if kind != "image":
            # Vải tự vẽ không cần UV gốc: trải lại để không mảnh nào chồng mảnh nào, bóng AO mới không lem.
            obj.data.uv_layers.new(name="own").active = True
            active(obj)
            bpy.ops.object.mode_set(mode="EDIT")
            bpy.ops.mesh.select_all(action="SELECT")
            bpy.ops.uv.smart_project(angle_limit=math.radians(72), island_margin=0.0)
            bpy.ops.object.mode_set(mode="OBJECT")
        if kind == "image":
            data = fill_background(pixels(self.source.picture(part["asset"])))
            if part.get("z") == "low":
                # Miếng da ở cạp quần jeans (chỗ in nhãn): tô thành màu vải.
                label = data[..., 0] > data[..., 2] + 0.03
                data[label, :3] = data[~label, :3].mean(0)
            data[..., 3] = 1
            return new_image("cloth", data)
        if kind == "flat":
            return self.flat(colors[0])
        box_uv(obj, 0.24 if kind == "flower" else 0.16)
        return new_image("cloth", (flowers if kind == "flower" else stripes)(*colors))

    # Đồ tự dựng.

    def _press_hair(self, hat, only_above=None):
        """Ép tóc vào trong mũ, để tóc không xuyên ra ngoài."""
        tree = BVHTree.FromObject(hat, bpy.context.evaluated_depsgraph_get())
        lo, hi = self.head
        middle = V(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z + (hi.z - lo.z) * 0.55))
        for obj in (self.hair,):
            for v in obj.data.vertices:
                way = v.co - middle
                if way.z < -0.02:
                    continue
                hit = tree.ray_cast(middle, way.normalized())
                if hit[0] is not None and way.length > hit[3] - 0.008:
                    v.co = middle + way.normalized() * max(hit[3] - 0.008, 0.03)
            obj.data.update()

    def _mu_bao_hiem(self):
        """Mũ bảo hiểm nửa đầu có lưỡi trai và quai, kiểu phổ biến ở Việt Nam, không nhãn."""
        lo, hi = self.head
        mid = V(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2 + 0.004, 0))
        rx, ry = (hi.x - lo.x) / 2 + 0.020, (hi.y - lo.y) / 2 + 0.018
        brim = lo.z + (hi.z - lo.z) * 0.60
        tall = hi.z + 0.026 - brim
        rings = []
        for k in range(9):
            a = math.pi / 2 * k / 8
            rings.append([rx * max(math.cos(a), 0.0) ** 0.85 + (0.0 if k < 8 else 1e-4), tall * math.sin(a)])
        rings = [[rx - 0.014, 0.006], [rx + 0.003, -0.004], [rx + 0.004, 0.006]] + rings
        verts, faces, uvs = lathe(rings, 28, V((mid.x, mid.y, brim)), 4, ry / rx)
        shell = new_part("helmet", verts, faces, uvs, "head")
        data = np.ones((64, 8, 4), np.float32)
        data[..., :3] = rgb(self.spec["helmet"])
        data[8:15, :, :3] = 0.06  # viền cao su
        data[34:38, :, :3] = data[34:38, :, :3] * 0.35 + 0.1  # một sọc trang trí
        self.add(shell, new_image("helmet", data))
        # Lưỡi trai.
        verts, faces, uvs = [], [], []
        n = 10
        for row, (out, drop) in enumerate(((0.0, 0.012), (0.030, 0.006), (0.058, -0.006), (0.056, -0.010), (0.0, 0.002))):
            for i in range(n + 1):
                a = math.radians(-58 + 116 * i / n)
                reach = out * math.cos(a) ** 0.7
                verts.append(V((mid.x + math.sin(a) * (rx + reach * 0.4), mid.y - math.cos(a) * (ry + reach), brim + drop + 0.004)))
        for row in range(4):
            for i in range(n):
                q = row * (n + 1) + i
                faces.append((q, q + 1, q + n + 2, q + n + 1))
                uvs.append(((0, 0), (1, 0), (1, 1), (0, 1)))
        self.add(new_part("visor", verts, faces, uvs, "head"), self.flat("1b1b1d"))
        self._press_hair(shell)
        self._strap(brim)

    def _strap(self, top):
        """Quai: dải ôm mặt từ mép mũ xuống dưới cằm, dò theo da."""
        body = self.parts[0][0]
        tree = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
        lo, hi = self.head
        y = lo.y + (hi.y - lo.y) * 0.44
        middle = V(((lo.x + hi.x) / 2, y, lo.z + (hi.z - lo.z) * 0.45))
        verts, faces, uvs, n = [], [], [], 18
        for i in range(n + 1):
            a = math.radians(-112 + 224 * i / n)
            way = V((math.sin(a), -0.24 * math.cos(a), -math.cos(a))).normalized()
            for side in (-1, 1):
                start = middle + V((0, side * 0.007, 0))
                hit = tree.ray_cast(start + way * 0.25, -way)
                verts.append((hit[0] if hit[0] else start + way * 0.09) + way * 0.004)
        for i in range(n):
            faces.append((2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2))
            uvs.append(((0, 0), (1, 0), (1, 1), (0, 1)))
        self.add(new_part("strap", verts, faces, uvs, "head"), self.flat("202023"), ao=False)

    def _non_la(self):
        """Nón lá: chóp lá xếp nan, vành cật, quai lụa."""
        lo, hi = self.head
        mid = V(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2 + 0.012, hi.z - 0.043))
        rings = [[0.198, -0.004], [0.150, 0.036], [0.075, 0.096], [0.012, 0.140], [0.0005, 0.147], [0.013, 0.146], [0.080, 0.101], [0.155, 0.041], [0.204, 0.001], [0.204, -0.006], [0.198, -0.004]]
        verts, faces, uvs = lathe(rings, 32, mid, 7)
        hat = new_part("non_la", verts, faces, uvs, "head")
        h, w = 256, 512
        y, x = np.mgrid[0:h, 0:w] / np.array([h, w]).reshape(2, 1, 1)
        rng = np.random.default_rng(5)
        leaf = np.repeat(rng.uniform(0.90, 1.05, 64), w // 64)[None, :]
        data = np.ones((h, w, 4), np.float32)
        tone = leaf * (0.94 + 0.06 * np.cos(x * 64 * 2 * math.pi)) * (1 - 0.16 * (np.abs((y * 40) % 1 - 0.5) < 0.12))
        data[..., :3] = rgb("ecdcb4") * tone[..., None]
        self.add(hat, new_image("non", data))
        self._press_hair(hat)
        self._strap(mid.z)

    def _khau_trang(self):
        """Khẩu trang vải: lưới trơn căng qua sống mũi, má và cằm, nằm ngoài da vài milimét."""
        tree = BVHTree.FromObject(self.parts[0][0], bpy.context.evaluated_depsgraph_get())
        lo, hi = self.head
        tall = hi.z - lo.z
        middle = V((0, lo.y + (hi.y - lo.y) * 0.55, 0))
        cols, rows = 16, 9
        far = np.zeros((rows + 1, cols + 1))
        spots = {}
        for r in range(rows + 1):
            for c in range(cols + 1):
                side = 2 * c / cols - 1
                top = lo.z + tall * (0.50 - 0.13 * abs(side) ** 1.5)
                low = lo.z + tall * (0.02 + 0.16 * abs(side) ** 1.5)
                a = math.radians(80 * side)
                at = middle + V((0, 0, low + (top - low) * r / rows))
                way = V((math.sin(a), -math.cos(a), 0))
                hit = tree.ray_cast(at + way * 0.3, -way)
                far[r, c] = 0.3 - hit[3] if hit[0] is not None else 0.0
                spots[r, c] = (at, way)
        # Vải bắc cầu qua chỗ lõm: lấy chỗ nhô nhất quanh đó rồi làm trơn, không bao giờ thấp hơn da.
        pad = np.pad(far, 1, mode="edge")
        cloth = np.max([pad[1 + i:pad.shape[0] - 1 + i, 1 + j:pad.shape[1] - 1 + j] for i in (-1, 0, 1) for j in (-1, 0, 1)], axis=0)
        for _ in range(6):
            pad = np.pad(cloth, 1, mode="edge")
            cloth = (pad[1:-1, 1:-1] * 2 + pad[:-2, 1:-1] + pad[2:, 1:-1] + pad[1:-1, :-2] + pad[1:-1, 2:]) / 6
            cloth = np.maximum(cloth, far)
        verts = [spots[r, c][0] + spots[r, c][1] * float(cloth[r, c] + 0.004) for r in range(rows + 1) for c in range(cols + 1)]
        faces = [(q, q + 1, q + cols + 2, q + cols + 1) for r in range(rows) for q in range(r * (cols + 1), r * (cols + 1) + cols)]
        uvs = [((0, 0), (1, 0), (1, 1), (0, 1))] * len(faces)
        self.add(new_part("mask", verts, faces, uvs, "head", closed=False), self.flat("7f9aa8"), ao=False)

    def _ba_lo(self):
        """Ba lô học sinh: túi bo góc sau lưng, hai quai cắt từ mặt áo."""
        shirt = self.shirt
        h = self.rig.data.bones
        top, low = h["clavicle_l"].head_local.z + 0.02, h["spine_01"].head_local.z + 0.01
        tree = BVHTree.FromObject(shirt, bpy.context.evaluated_depsgraph_get())
        middle = V((0, h["spine_03"].head_local.y, (top + low) / 2))
        hit = tree.ray_cast(middle + V((0, 0.5, 0)), V((0, -1, 0)))
        back = hit[0].y
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0, back + 0.062, (top + low) / 2 - 0.01))
        bag = bpy.context.object
        bag.name = "bag"
        bag.scale = (0.29, 0.13, top - low)
        bpy.ops.object.transform_apply(location=True)
        m = bag.modifiers.new("b", "BEVEL")
        m.width, m.segments = 0.045, 4
        bpy.ops.object.modifier_apply(modifier="b")
        # Túi nhỏ phía ngoài.
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0, back + 0.128, (top + low) / 2 - 0.075))
        pocket = bpy.context.object
        pocket.scale = (0.22, 0.05, (top - low) * 0.42)
        bpy.ops.object.transform_apply(location=True)
        m = pocket.modifiers.new("b", "BEVEL")
        m.width, m.segments = 0.022, 3
        bpy.ops.object.modifier_apply(modifier="b")
        for obj, color in ((bag, "2f4a6b"), (pocket, "263c58")):
            obj.data.materials.clear()
            obj.data.uv_layers[0].name = "src"
            weight_all(obj, "spine_03")
            self.add(obj, self.flat(color))
        strap = shirt.copy()
        strap.data = shirt.data.copy()
        strap.name = "bag_strap"
        bpy.context.scene.collection.objects.link(strap)
        def change(bm):
            for x in (0.062, 0.098, -0.062, -0.098):
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(x, 0, 0), plane_no=(1, 0, 0))
            floor = (top + low) / 2 - 0.02
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, floor), plane_no=(0, 0, -1), clear_outer=True)
            wrong = [f for f in bm.faces if not 0.062 < abs(f.calc_center_median().x) < 0.098]
            bmesh.ops.delete(bm, geom=wrong, context="FACES")
            bm.normal_update()
            for v in bm.verts:
                v.co += v.normal * 0.007
        edit(strap, change)
        self.add(strap, self.flat("1f3047"))

    # ---- Một tấm ảnh chung ----

    def bake(self):
        scene = bpy.context.scene
        scene.render.engine = "CYCLES"
        scene.cycles.device = "CPU"
        scene.cycles.samples = 1
        scene.render.threads_mode, scene.render.threads = "FIXED", 6
        for n, (obj, image, tint) in enumerate(self.parts):
            mesh = obj.data
            mesh.materials.clear()
            for p in mesh.polygons:
                p.use_smooth = True
            mat = bpy.data.materials.new(f"part{n}")
            mat.use_nodes = True
            t = mat.node_tree
            t.nodes.clear()
            uv, tex = t.nodes.new("ShaderNodeUVMap"), t.nodes.new("ShaderNodeTexImage")
            emit, out = t.nodes.new("ShaderNodeEmission"), t.nodes.new("ShaderNodeOutputMaterial")
            uv.uv_map, tex.image, emit.name = "src", image, "emit"
            tex.name = "tex"
            t.links.new(uv.outputs[0], tex.inputs[0])
            t.links.new(tex.outputs[0], emit.inputs[0])
            t.links.new(emit.outputs[0], out.inputs[0])
            goal = t.nodes.new("ShaderNodeTexImage")
            goal.name = "goal"
            t.nodes.active = goal
            mesh.materials.append(mat)
            atlas = mesh.uv_layers.new(name="atlas")
            atlas.active = True
            atlas.active_render = True
        self._scalp()
        everything = [o for o, _, _ in self.parts]
        # Ảnh dành chỗ theo diện tích thật; mặt được gấp ba, tóc và mũ nhỏ hơn.
        for n, obj in enumerate(everything):
            self._spread(obj, V((100 * n, 0)))
        active(everything[0])
        for o in everything:
            o.select_set(True)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.select_all(action="SELECT")
        bpy.ops.uv.pack_islands(rotate=True, scale=True, merge_overlap=True, margin_method="FRACTION", margin=0.004)
        bpy.ops.object.mode_set(mode="OBJECT")

        color = self._bake_pass("color", 1)
        alpha = self._bake_pass("alpha", 1)
        shade = self._bake_pass("ao", 24)
        image = np.ones((ATLAS, ATLAS, 4), np.float32)
        image[..., :3] = color[..., :3] * (0.5 + 0.5 * np.maximum(shade[..., :1], 0.4))
        image[..., 3] = alpha[..., 0]
        self.atlas = new_image("atlas_" + self.name, image)
        folder = pathlib.Path(bpy.app.tempdir)
        self.atlas.filepath_raw = str(folder / f"{self.name}.png")
        self.atlas.file_format = "PNG"
        self.atlas.save()

    def _scalp(self):
        """Chân tóc: nhuộm da dưới tóc sang màu tóc, nhạt dần ra ngoài, để mép tóc cắt theo alpha không in răng cưa lên da sáng."""
        body, hair = self.parts[0][0], self.hair
        image = next(i for o, i, _ in self.parts if o is hair)
        w, h = image.size
        pic = np.empty(w * h * 4, np.float32)
        image.pixels.foreach_get(pic)
        pic = pic.reshape(h, w, 4)
        mesh = hair.data
        mesh.calc_loop_triangles()
        loops = [t.loops[:] for t in mesh.loop_triangles]
        tree = BVHTree.FromPolygons([v.co for v in mesh.vertices], [t.vertices[:] for t in mesh.loop_triangles])
        uv = (mesh.uv_layers.get("own") or mesh.uv_layers["src"]).data
        head = body.vertex_groups["head"].index
        lo, hi = self.head
        cover = np.zeros(len(body.data.vertices))
        for v in body.data.vertices:
            if v.co.z < lo.z + (hi.z - lo.z) * 0.45 or not any(g.group == head and g.weight > 0.5 for g in v.groups):
                continue
            hit, _, face, _ = tree.ray_cast(v.co - v.normal * 0.004, v.normal, 0.05)
            if hit is None:
                continue
            a, b, c = (mesh.vertices[mesh.loops[i].vertex_index].co for i in loops[face])
            at = barycentric_transform(hit, a, b, c, *(uv[i].uv.to_3d() for i in loops[face]))
            cover[v.index] = pic[int(at.y % 1 * h) % h, int(at.x % 1 * w) % w, 3]
        ends = np.array([e.vertices[:] for e in body.data.edges])
        for _ in range(5):
            total, count = cover.copy(), np.ones(len(cover))
            for i, j in ((0, 1), (1, 0)):
                np.add.at(total, ends[:, i], cover[ends[:, j]])
                np.add.at(count, ends[:, i], 1)
            cover = total / count
        cover = np.clip((cover - 0.6) / 0.35, 0, 1)
        layer = body.data.attributes.new("scalp", "FLOAT", "POINT")
        layer.data.foreach_set("value", cover.astype(np.float32))
        seen = pic[..., 3] > 0.5
        t = body.data.materials[0].node_tree
        read, mix = t.nodes.new("ShaderNodeAttribute"), t.nodes.new("ShaderNodeMix")
        read.attribute_name, mix.data_type, mix.name = "scalp", "RGBA", "color"
        mix.inputs[7].default_value = (*linear(pic[seen, :3].mean(0)), 1)
        t.links.new(read.outputs["Fac"], mix.inputs[0])
        t.links.new(t.nodes["tex"].outputs[0], mix.inputs[6])

    def _spread(self, obj, apart):
        """UV `atlas` = UV gốc phóng theo diện tích thật của phần đó, để pack giữ đúng tỉ lệ giữa các phần.
        Mỗi phần nằm ở một chỗ riêng (`apart`), vì pack coi các mảnh chồng nhau là một mảnh (tóc, hai ống quần đối xứng)."""
        layers = obj.data.uv_layers
        src, dst = (layers.get("own") or layers["src"]).data, layers["atlas"].data
        real = flat = 0.0
        for p in obj.data.polygons:
            real += p.area
            c = [src[i].uv for i in p.loop_indices]
            flat += abs(sum(c[i].x * c[i - 1].y - c[i - 1].x * c[i].y for i in range(len(c)))) / 2
        k = math.sqrt(real / max(flat, 1e-9)) * {"hair": 0.55, "eyes": 2.0, "brows": 1.6, "non_la": 0.6, "bag": 0.4, "pocket": 0.4, "helmet": 0.7}.get(obj.name.split(".")[0], 1.0)
        g = obj.vertex_groups.get("head") if obj.name.startswith("body") else None
        for p in obj.data.polygons:
            for i in p.loop_indices:
                dst[i].uv = src[i].uv * k + apart
        if g:
            # Mảnh đầu trong ảnh da nằm bên phải, tách rời: phóng riêng.
            for p in obj.data.polygons:
                c = sum((src[i].uv for i in p.loop_indices), V((0, 0))) / len(p.loop_indices)
                if c.x > 0.62 and c.y > 0.13:
                    for i in p.loop_indices:
                        dst[i].uv = src[i].uv * k * 1.9 + apart + V((50, 0))

    def _bake_pass(self, kind, samples):
        goal = bpy.data.images.new("goal_" + kind, ATLAS, ATLAS, alpha=False, float_buffer=False)
        if kind != "color":
            goal.colorspace_settings.name = "Non-Color"
        scene = bpy.context.scene
        scene.cycles.samples = samples
        if scene.world is None:
            scene.world = bpy.data.worlds.new("w")
        scene.world.light_settings.distance = 0.07
        for obj, _, _ in self.parts:
            t = obj.data.materials[0].node_tree
            t.nodes["goal"].image = goal
            emit = t.nodes["emit"]
            for link in list(emit.inputs[0].links):
                t.links.remove(link)
            mixed = t.nodes.get("color")
            t.links.new(t.nodes["tex"].outputs[1] if kind == "alpha" else mixed.outputs[2] if mixed else t.nodes["tex"].outputs[0], emit.inputs[0])
        bpy.ops.object.select_all(action="DESELECT")
        for obj, _, _ in self.parts:
            if kind != "ao" or obj["ao"]:
                obj.select_set(True)
        bpy.context.view_layer.objects.active = self.parts[0][0]
        for obj, _, _ in self.parts:
            # Tóc là các dải có alpha: để nó che thì trán có vệt tối theo hình dải.
            obj.hide_render = kind == "ao" and obj in (self.hair, self.parts[2][0])
        if kind == "ao":
            goal.pixels.foreach_set(np.ones(ATLAS * ATLAS * 4, np.float32))
        bpy.ops.object.bake(type="AO" if kind == "ao" else "EMIT", margin=6, use_clear=kind != "ao")
        data = np.empty(ATLAS * ATLAS * 4, np.float32)
        goal.pixels.foreach_get(data)
        return data.reshape(ATLAS, ATLAS, 4)

    # ---- Bản gần, bản xa, xuất ----

    def _material(self, name, color):
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        t = mat.node_tree
        shader = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
        tex = t.nodes.new("ShaderNodeTexImage")
        tex.image = self.atlas
        shader.inputs["Roughness"].default_value = 0.82
        shader.inputs["Metallic"].default_value = 0.0
        if color:
            mix = t.nodes.new("ShaderNodeMix")
            mix.data_type, mix.blend_type = "RGBA", "MULTIPLY"
            mix.inputs[0].default_value = 1.0
            mix.inputs[7].default_value = (*linear(rgb(color)), 1)
            t.links.new(tex.outputs[0], mix.inputs[6])
            t.links.new(mix.outputs[2], shader.inputs["Base Color"])
        else:
            t.links.new(tex.outputs[0], shader.inputs["Base Color"])
            # Tóc và lông mày: cắt theo alpha, không trộn.
            cut = t.nodes.new("ShaderNodeMath")
            cut.operation, cut.inputs[1].default_value = "GREATER_THAN", 0.45
            t.links.new(tex.outputs[1], cut.inputs[0])
            t.links.new(cut.outputs[0], shader.inputs["Alpha"])
        mat.use_backface_culling = False
        return mat

    def assemble(self):
        person, shirt = self._material("Person", None), self._material("Shirt", self.spec["shirt"])
        near = self._join("Near", person, shirt, None)
        far = self._join("Far", person, shirt, cast.FAR_LIMIT)
        self.near, self.far = near, far
        for obj, _, _ in self.parts:
            bpy.data.objects.remove(obj)
        # Đế giày nằm đúng mặt đất.
        floor = min(v.co.z for v in near.data.vertices)
        for obj in (near, far):
            obj.data.transform(Matrix.Translation((0, 0, -floor)))
        self.rig.data.transform(Matrix.Translation((0, 0, -floor)))
        self.rig.name = self.rig.data.name = "Rig"
        for obj in (near, far):
            obj.parent = self.rig
            m = obj.modifiers.new("Armature", "ARMATURE")
            m.object = self.rig

    def _join(self, name, person, shirt, limit):
        copies = []
        whole = sum(tris(o) for o, _, _ in self.parts)
        share = {"body": 1.25, "eyes": 0.0, "brows": 0.0, "strap": 0.0, "hair": 0.8, "bag_strap": 0.5}
        weight = {o: share.get(o.name.split(".")[0], 1.0) * tris(o) ** 0.8 for o, _, _ in self.parts}
        total = sum(weight.values())
        for obj, _, tint in self.parts:
            if limit and weight[obj] == 0:
                continue
            c = obj.copy()
            c.data = obj.data.copy()
            bpy.context.scene.collection.objects.link(c)
            c.data.materials.clear()
            # Khẩu trang của bản gần là vật liệu riêng để ẩn được; bản xa gộp chung.
            c.data.materials.append(shirt if tint else self._material("Mask", None) if obj.name.startswith("mask") and not limit else person)
            for layer in ("src", "own"):
                if layer in c.data.uv_layers:
                    c.data.uv_layers.remove(c.data.uv_layers[layer])
            if limit:
                reduce(c, max(12, int(limit * 0.97 * weight[obj] / total)))
            copies.append(c)
        bpy.ops.object.select_all(action="DESELECT")
        for c in copies:
            c.select_set(True)
        bpy.context.view_layer.objects.active = copies[0]
        bpy.ops.object.join()
        obj = bpy.context.object
        if limit:
            reduce(obj, limit - 5)
        obj.name = obj.data.name = name
        # Chỉ giữ nhóm của xương, tối đa bốn xương một đỉnh.
        bones = {b.name for b in self.rig.data.bones}
        for g in [g for g in obj.vertex_groups if g.name not in bones]:
            obj.vertex_groups.remove(g)
        bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
        bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
        m = obj.modifiers.new("t", "TRIANGULATE")
        bpy.ops.object.modifier_apply(modifier="t")
        loose = [v for v in obj.data.vertices if not v.groups]
        assert not loose, f"{name}: {len(loose)} đỉnh không theo xương nào"
        return obj

    def _hip(self, head):
        """Nửa bề ngang của hông và đùi, tính cả quần áo, ở khoảng cao của bàn tay buông."""
        reach = (head["lowerarm_l"] - head["upperarm_l"]).length + (head["hand_l"] - head["lowerarm_l"]).length
        wrist = head["upperarm_l"].z - reach
        own = {g.index for g in self.near.vertex_groups if g.name.startswith(("pelvis", "thigh", "spine"))}
        return max(abs(v.co.x) for v in self.near.data.vertices
                   if wrist - 0.16 < v.co.z < wrist + 0.04 and max(v.groups, key=lambda g: g.weight).group in own)

    def animate(self):
        body = motion.Body(self.rig, self.palms)
        clips, stoop = {}, self.spec.get("stoop", 0.0)
        if self.spec.get("rides"):
            for bike in cast.BIKES:
                clips.update(motion.add_ride(body, bike))
        else:
            slow, fast = self.spec["walk"]
            clips["dung"] = motion.add_stand(body, "dung", stoop, self._hip(body.head))
            clips["di_cham"] = motion.add_walk(body, "di_cham", slow, stoop)
            clips["di_nhanh"] = motion.add_walk(body, "di_nhanh", fast, stoop)
        self.rig.animation_data.action = None
        for b in self.rig.pose.bones:
            b.matrix_basis = Matrix()
        return clips

    def export(self, path):
        bpy.ops.object.select_all(action="DESELECT")
        for o in (self.rig, self.near, self.far):
            o.select_set(True)
        bpy.context.scene.render.fps = motion.FPS
        bpy.ops.export_scene.gltf(
            filepath=path, export_format="GLB", use_selection=True, export_animations=True, export_animation_mode="ACTIONS",
            export_force_sampling=True, export_optimize_animation_size=True, export_image_format="WEBP", export_image_quality=88,
            export_yup=True, export_extras=False, export_tangents=False)


def main():
    name, folder, out, report = sys.argv[sys.argv.index("--") + 1:]
    source = Source(folder)
    person = Person(name, source)
    person.make()
    person.bake()
    person.assemble()
    clips = person.animate()
    if os.environ.get("PEOPLE_BLEND"):
        bpy.ops.wm.save_as_mainfile(filepath=f"{os.environ['PEOPLE_BLEND']}/{name}.blend")
    person.export(out)
    lo, hi = (V(f(c) for c in zip(*(v.co for v in person.near.data.vertices))) for f in (min, max))
    about = {"height": round(hi.z, 3), "triangles": {"Near": tris(person.near), "Far": tris(person.far)},
             "bones": len(person.rig.data.bones), "texture": ATLAS, "materials": ["Person", "Shirt"] + ["Mask"] * ("khau_trang" in person.spec.get("extra", [])), "clips": clips,
             "sources": {k: f"{v['author']}, {v['pack']}, {v['license']}" for k, v in sorted(source.used.items())}}
    pathlib.Path(report).write_text(json.dumps(about, ensure_ascii=False, indent=1))
    print("@@", name, f"cao {about['height']} m, gần {about['triangles']['Near']}, xa {about['triangles']['Far']} tam giác,", ", ".join(clips))


main()
