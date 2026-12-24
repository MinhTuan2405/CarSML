"""Cần số của xe người chơi, dựng bằng số. Model gốc chỉ có núm chọn số điện tử cao 4,5 cm, không có rãnh, nên không cho thấy đang ở số nào.

Trả bốn object: GateAuto, GateManual (bệ có rãnh và chữ) và ShiftAuto, ShiftManual (cần, gốc ở khớp cầu dưới bệ). Game hiện một cặp
theo hộp số và nghiêng cần, xem game/player/shifter.gd. COLUMN, ROW, PIVOT phải khớp file đó.
Hệ trục riêng của mọi object ở đây: X sang phải xe, Y về trước, Z vuông góc mặt bệ; z = 0 là mặt bệ.
"""
import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from restyle_sedan import material

COLUMN, ROW, PIVOT = 0.013, 0.010, 0.10  # khoảng cách cột, hàng trên mặt bệ và độ sâu khớp cầu, mét
CENTER = (0.052, -0.488)  # giữa bệ trên bảng điều khiển trung tâm (x, y của model)
HALF = (0.033, 0.066)
SLOT = 0.0065  # rộng rãnh
SHAFT = 0.0042

# Vị trí (cột, hàng), như SLOTS trong shifter.gd.
AUTO = {'P': (0, 2), 'R': (0, 1), 'N': (0, 0), 'D': (0, -1), 'S': (0, -2), 'M': (-1, -1)}
MANUAL = {'R': (-1.5, 2), '1': (-0.5, 2), '2': (-0.5, -2), '3': (0.5, 2), '4': (0.5, -2), '5': (1.5, 2), '6': (1.5, -2)}


def new(name, mat, build, smooth=False):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    build(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    if smooth:
        me.shade_smooth()
        me.set_sharp_from_angle(angle=0.6)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def box(lo, hi, bevel=0.0):
    def build(bm):
        lo_, hi_ = Vector(lo), Vector(hi)
        bmesh.ops.create_cube(bm, size=1, matrix=Matrix.Translation((lo_ + hi_) / 2) @ Matrix.Diagonal((*(hi_ - lo_), 1)))
        if bevel:
            bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=3, profile=0.5, affect='EDGES')
    return build


def lathe(profile, squash=(1, 1), n=48):
    """Khối tròn xoay quanh Z: [(bán kính, cao)], điểm đầu và cuối được bịt kín."""
    def build(bm):
        t = np.arange(n) * 2 * np.pi / n
        rings = [[bm.verts.new((r * np.cos(a) * squash[0], r * np.sin(a) * squash[1], z)) for a in t] for r, z in profile]
        for a, b in zip(rings, rings[1:]):
            for i in range(n):
                bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
        bm.faces.new(rings[0][::-1])
        bm.faces.new(rings[-1])
    return build


def text(char, mat, at, size, z):
    curve = bpy.data.curves.new('t', 'FONT')
    curve.body, curve.size, curve.align_x, curve.align_y = char, size, 'CENTER', 'CENTER'
    curve.resolution_u = 3
    o = bpy.data.objects.new('t', curve)
    me = bpy.data.meshes.new_from_object(o)
    bpy.data.objects.remove(o)
    me.transform(Matrix.Translation((*at, z)))
    me.materials.clear()
    me.materials.append(mat)
    o = bpy.data.objects.new('Mark', me)
    bpy.context.scene.collection.objects.link(o)
    return o


def groove(a, b, mat, width, z, unit=(COLUMN, ROW)):
    """Rãnh thẳng từ ô a tới ô b, vẽ là dải tối đặt sát mặt."""
    p, q = (np.array(v) * unit for v in (a, b))
    lo, hi = np.minimum(p, q) - width / 2, np.maximum(p, q) + width / 2
    return new('Groove', mat, box((*lo, z - 0.0002), (*hi, z)))


def h_pattern():
    out = [((-1.5, 0), (1.5, 0)), ((-1.5, 0), (-1.5, 2))]
    return out + [((c, -2), (c, 2)) for c in (-0.5, 0.5, 1.5)]


def console_plane(console):
    """Mặt bảng điều khiển ngay dưới bệ: ma trận đặt bệ, nằm trên điểm cao nhất ở đó."""
    tree = BVHTree.FromPolygons([v.co[:] for v in console.data.vertices], [p.vertices[:] for p in console.data.polygons])
    pts = []
    for u in np.linspace(-1, 1, 9):
        for v in np.linspace(-1, 1, 17):
            x, y = CENTER[0] + u * HALF[0], CENTER[1] + v * HALF[1]
            hit = tree.ray_cast(Vector((x, y, 0.75)), Vector((0, 0, -1)))[0]
            if hit:
                pts.append(hit[:])
    pts = np.array(pts)
    A = np.c_[np.ones(len(pts)), pts[:, :2] - CENTER]
    fit = np.linalg.lstsq(A, pts[:, 2], rcond=None)[0]
    over = pts[:, 2] - A @ fit
    normal = Vector((-fit[1], -fit[2], 1)).normalized()
    right = Vector((-1, 0, 0))
    ahead = normal.cross(right).normalized()
    right = ahead.cross(normal)
    print(f'@@bệ cần số: {len(pts)} điểm, mặt nghiêng {np.degrees(np.arccos(normal.z)):.1f} độ, chỗ nhô cao nhất {over.max() * 1000:.1f} mm, trũng nhất {-over.min() * 1000:.1f} mm')
    top = Vector((*CENTER, fit[0])) + normal * (min(over.max(), 0.003) + 0.002)
    return Matrix.Translation(top) @ Matrix((right, ahead, normal)).transposed().to_4x4()


def build_shifter(console):
    """Trả {tên node: ([object], ma trận gốc của node)}; các object đã nằm đúng chỗ trong hệ trục model."""
    plate = material('Shifter_Plate', (0.085, 0.088, 0.093), 0.85)  # nhám và sáng hơn rãnh: bóng thì phản chiếu trần xe, che chữ
    trim = material('Shifter_Chrome', (0.75, 0.77, 0.8), 0.18, 1.0)
    dark = material('Shifter_Slot', (0.002, 0.002, 0.002), 0.95)
    grip = material('Shifter_Grip', (0.018, 0.018, 0.02), 0.55)
    cap = material('Shifter_Cap', (0.018, 0.018, 0.02), 0.9)
    mark = material('Shifter_Mark', (0.9, 0.9, 0.88), 0.6, glow=(0.9, 0.9, 0.88), strength=0.15)
    frame = console_plane(console)
    joint = frame @ Matrix.Translation((0, 0, -PIVOT))

    def gate(grooves, labels):
        w, l = HALF
        out = [new('Trim', trim, box((-w, -l, -0.014), (w, l, -0.0009), 0.0008)),
               new('Plate', plate, box((-w + 0.0016, -l + 0.0016, -0.012), (w - 0.0016, l - 0.0016, 0), 0.0006))]
        out += [groove(a, b, dark, SLOT, 0.0003) for a, b in grooves]
        out += [text(c, mark, at, 0.0088, 0.0004) for c, at in labels.items()]
        return out

    # Chữ của số tự động nằm bên phải rãnh, M nằm bên trái ô của nó; của số sàn nằm ở đầu mỗi rãnh.
    auto = {c: (1.15 * COLUMN, r * ROW) for c, (_, r) in AUTO.items()} | {'M': (-1.9 * COLUMN, -ROW)}
    manual = {c: (x * COLUMN, r * ROW + np.sign(r) * 0.0085) for c, (x, r) in MANUAL.items()}
    parts = {'GateAuto': gate([((0, -2), (0, 2)), ((-1, -1), (0, -1))], auto), 'GateManual': gate(h_pattern(), manual)}

    shaft = [(SHAFT, -0.02), (SHAFT, 0.062), (SHAFT * 0.95, 0.075)]
    parts['ShiftAuto'] = [
        new('Shaft', trim, lathe(shaft), True),
        new('Collar', trim, lathe([(0.0085, 0.050), (0.0125, 0.052), (0.0125, 0.056), (0.0100, 0.058)]), True),
        new('Knob', grip, lathe([(0.0095, 0.056), (0.0125, 0.062), (0.0155, 0.072), (0.0185, 0.084), (0.0200, 0.094), (0.0196, 0.102),
                                 (0.0175, 0.1085), (0.0135, 0.1125), (0.0080, 0.1142), (0.0010, 0.1147)], (0.92, 1.18)), True)]
    top = 0.1132
    parts['ShiftManual'] = [
        new('Shaft', trim, lathe(shaft), True),
        new('Collar', trim, lathe([(0.0070, 0.060), (0.0110, 0.062), (0.0110, 0.067), (0.0085, 0.069)]), True),
        new('Knob', grip, lathe([(0.0085, 0.067), (0.0130, 0.072), (0.0190, 0.079), (0.0225, 0.088), (0.0232, 0.095), (0.0222, 0.102),
                                 (0.0190, 0.1085), (0.0158, 0.1118), (0.0150, 0.1128)]), True),
        new('Cap', cap, lathe([(0.0150, 0.1120), (0.0150, top - 0.0001), (0.0010, top)]))]
    # Sơ đồ số trên đỉnh núm, thu nhỏ từ bệ.
    small = (COLUMN * 0.42, ROW * 0.28)
    parts['ShiftManual'] += [groove(a, b, mark, 0.0007, top + 0.0002, small) for a, b in h_pattern()]
    parts['ShiftManual'] += [text(c, mark, (x * small[0], np.sign(r) * 0.0078), 0.0038, top + 0.0002) for c, (x, r) in MANUAL.items()]
    for objects in parts.values():
        for o in objects:
            o.data.transform(frame)
    return {name: (objects, joint if name.startswith('Shift') else frame) for name, objects in parts.items()}
