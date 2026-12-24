"""Dựng và chụp bốn cụm lá thành ảnh nền trong cho cây ven đường và cây cảnh.

Dùng: blender -b --python tools/town/bake_leaves.py
Ra: game/world/town/tex/leaves.webp, 2 x 2 ô:
    hai ô trên  cành lá bầu dục của cây bóng mát
    dưới trái   chậu cây lá dài        dưới phải   hoa giấy
"""
import math
import pathlib
import random

import bpy
from mathutils import Euler, Matrix, Vector

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "game/world/town/tex/leaves.webp"
SIZE = 1024
rng = random.Random(4)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def material(name, color, light):
    """Màu lá đổi theo từng lá (thuộc tính `tone`), gân giữa sáng hơn."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nodes, links = m.node_tree.nodes, m.node_tree.links
    tone = nodes.new("ShaderNodeAttribute")
    tone.attribute_name = "tone"
    ramp = nodes.new("ShaderNodeMixRGB")
    ramp.inputs[1].default_value = (*color, 1)
    ramp.inputs[2].default_value = (*light, 1)
    links.new(tone.outputs["Fac"], ramp.inputs[0])
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    links.new(ramp.outputs[0], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.6
    return m


GREEN = material("leaf", (0.035, 0.085, 0.012), (0.17, 0.27, 0.045))
FLOWER = material("flower", (0.42, 0.02, 0.16), (0.78, 0.09, 0.32))
WOOD = material("wood", (0.07, 0.05, 0.03), (0.07, 0.05, 0.03))


class Clump:
    def __init__(self, name):
        self.name, self.v, self.f, self.tone, self.mat = name, [], [], [], []

    def leaf(self, at, direction, up, length, width, mat=0, tone=0.5, steps=6, curl=0.25, point=1.0):
        d = direction.normalized()
        side = d.cross(up).normalized()
        n = side.cross(d).normalized()
        start = len(self.v)
        for i in range(steps + 1):
            t = i / steps
            half = width / 2 * math.sin(math.pi * min(1, t ** 0.75 * 0.97 + 0.02)) ** point
            mid = at + d * (length * t) - n * (curl * length * t * t)
            for s in (-1, 0, 1):
                # Hai nửa lá gập lên theo gân giữa.
                self.v.append(mid + side * (s * half) + n * (abs(s) * half * 0.35))
                self.tone.append(min(1, max(0, tone + (0.25 if s == 0 else 0) + 0.15 * t)))
        for i in range(steps):
            for k in (0, 1):
                a = start + i * 3 + k
                self.f.append((a, a + 1, a + 4, a + 3))
                self.mat.append(mat)

    def stem(self, a, b, ra, rb):
        d = (b - a).normalized()
        x = d.cross(Vector((0.3, 0.2, 1))).normalized()
        y = d.cross(x)
        start = len(self.v)
        for p, r in ((a, ra), (b, rb)):
            for k in range(6):
                self.v.append(p + x * (math.cos(k * math.pi / 3) * r) + y * (math.sin(k * math.pi / 3) * r))
                self.tone.append(0.4)
        for k in range(6):
            self.f.append((start + k, start + (k + 1) % 6, start + 6 + (k + 1) % 6, start + 6 + k))
            self.mat.append(2)

    def build(self, cell):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata([tuple(v) for v in self.v], [], self.f)
        for m in (GREEN, FLOWER, WOOD):
            mesh.materials.append(m)
        mesh.polygons.foreach_set("material_index", self.mat)
        mesh.polygons.foreach_set("use_smooth", [True] * len(self.f))
        attribute = mesh.attributes.new("tone", "FLOAT", "POINT")
        attribute.data.foreach_set("value", self.tone)
        o = bpy.data.objects.new(self.name, mesh)
        scene.collection.objects.link(o)
        # Co vừa ô 1 x 1, chừa mép để ảnh thu nhỏ không lẫn ô bên.
        lo = [min(v[i] for v in self.v) for i in (0, 1)]
        hi = [max(v[i] for v in self.v) for i in (0, 1)]
        k = 0.94 / max(hi[0] - lo[0], hi[1] - lo[1])
        o.scale = (k, k, k)
        o.location = (cell[0] + 0.5 - k * (lo[0] + hi[0]) / 2, cell[1] + 0.5 - k * (lo[1] + hi[1]) / 2, 0)


def jitter(v, a):
    return Vector((v.x + rng.uniform(-a, a), v.y + rng.uniform(-a, a), v.z + rng.uniform(-a, a)))


def branch(name, cell):
    """Cành chính và các nhánh con, lá mọc so le, tỏa kín một mảng gần tròn."""
    c = Clump(name)
    for k in range(11):
        a = k * 2.4 + rng.uniform(-0.3, 0.3)
        reach = rng.uniform(0.55, 0.95)
        base = Vector((0, 0, rng.uniform(-0.15, 0.15)))
        end = Vector((math.cos(a) * reach, math.sin(a) * reach, rng.uniform(-0.2, 0.25)))
        c.stem(base, end, 0.012, 0.004)
        d = (end - base).normalized()
        count = 13
        for i in range(count):
            t = 0.22 + 0.8 * i / count
            side = d.cross(Vector((0, 0, 1))) * (1 if i % 2 else -1)
            out = jitter(d * 0.7 + side * rng.uniform(0.5, 1.0), 0.3)
            up = jitter(Vector((0, 0, 1)), 0.55)
            at = base.lerp(end, min(t, 1))
            c.leaf(at, out, up, rng.uniform(0.2, 0.3), rng.uniform(0.085, 0.13), tone=rng.uniform(0, 0.75) * (0.55 + 0.45 * t), curl=rng.uniform(0.05, 0.4))
    c.build(cell)


def pot_plant(cell):
    c = Clump("pot")
    for i in range(34):
        a = rng.uniform(0.05, math.pi - 0.05)
        lean = Vector((math.cos(a) * rng.uniform(0.35, 1.0), 0.35 + math.sin(a), rng.uniform(-0.6, 0.6)))
        base = Vector((rng.uniform(-0.1, 0.1), 0, rng.uniform(-0.08, 0.08)))
        c.leaf(base, lean, jitter(Vector((0, 0, 1)), 0.5), rng.uniform(0.6, 1.05), rng.uniform(0.07, 0.13), tone=rng.uniform(0.1, 0.8), steps=9, curl=rng.uniform(0.1, 0.45))
    c.build(cell)


def bougainvillea(cell):
    c = Clump("hoa giay")
    for k in range(13):
        a = k * 2.4
        reach = rng.uniform(0.5, 1.0)
        end = Vector((math.cos(a) * reach, math.sin(a) * reach, rng.uniform(-0.2, 0.2)))
        c.stem(Vector((0, 0, 0)), end, 0.01, 0.003)
        for i in range(17):
            at = jitter(Vector((0, 0, 0)).lerp(end, 0.2 + 0.8 * i / 17), 0.07)
            flower = rng.random() < 0.62
            turn = rng.uniform(0, 6.28)
            for q in range(3 if flower else 1):
                d = Vector((math.cos(turn + q * 2.1), math.sin(turn + q * 2.1), 0.35))
                at.z += 0.02 if flower else 0
                c.leaf(at, d, jitter(Vector((0, 0, 1)), 0.3), rng.uniform(0.1, 0.15), rng.uniform(0.08, 0.11), mat=1 if flower else 0, tone=rng.uniform(0.1, 0.8), curl=0.1)
    c.build(cell)


branch("a", (0, 1))
branch("b", (1, 1))
pot_plant((0, 0))
bougainvillea((1, 0))

camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
camera.data.type = "ORTHO"
camera.data.ortho_scale = 2
camera.location = (1, 1, 5)
scene.collection.objects.link(camera)
scene.camera = camera
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 1.6
sun.data.angle = 0.6
sun.rotation_euler = Euler((-0.55, 0.35, 0))
scene.collection.objects.link(sun)
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
next(n for n in world.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (1, 1, 1, 1)
scene.render.engine = "CYCLES"
scene.cycles.samples = 48
scene.cycles.use_denoising = False
scene.render.film_transparent = True
scene.render.resolution_x = scene.render.resolution_y = SIZE * 2
scene.view_settings.view_transform = "Standard"
scene.render.image_settings.file_format = "WEBP"
scene.render.image_settings.quality = 90
scene.render.image_settings.color_mode = "RGBA"
scene.render.filepath = str(OUT)
bpy.ops.render.render(write_still=True)
print("@@", OUT)
