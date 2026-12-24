# Tách từng xe trong hai bộ của Comrade1280 (CC BY 4.0) thành file riêng, đặt gốc giữa gầm, mũi xe về -Z.
import bpy,sys,re,mathutils,math
src,out,want=sys.argv[sys.argv.index('--')+1:];V=mathutils.Vector;want=want.split(',')
bpy.ops.wm.read_factory_settings(use_empty=True);bpy.ops.import_scene.gltf(filepath=src)
ms=[o for o in bpy.data.objects if o.type=='MESH' and max(o.dimensions)<18]
def ctr(o):
    P=[o.matrix_world@V(x) for x in o.bound_box];return sum(P,V())/8
C={o:ctr(o) for o in ms}
for w in want:
    b=[o for o in ms if re.match(w+r'([ _]body|_)',o.name,re.I)];main=max(b,key=lambda o:len(o.data.polygons));c=C[main]
    g=set(b)|{o for o in ms if re.match('wheel',o.name,re.I) and (C[o]-c).xy.length<2.6}
    a=main.matrix_world.to_euler().z;R=mathutils.Matrix.Rotation(-a,4,'Z')@mathutils.Matrix.Translation((-c.x,-c.y,0));N=[]
    for o in g:
        n=o.copy();n.data=o.data.copy();n.data.transform(R@o.matrix_world);n.parent=None;n.matrix_world=mathutils.Matrix();bpy.context.scene.collection.objects.link(n);N.append(n)
    P=[v.co for o in N for v in o.data.vertices];lo=V(map(min,zip(*P)));hi=V(map(max,zip(*P)))
    q=mathutils.Matrix.Translation((-(lo.x+hi.x)/2,-(lo.y+hi.y)/2,-lo.z));q=(mathutils.Matrix.Rotation(math.pi/2,4,'Z')@q) if hi.x-lo.x>hi.y-lo.y else q
    [o.data.transform(q) for o in N]
    bpy.ops.object.select_all(action='DESELECT');[o.select_set(True) for o in N];bpy.context.view_layer.objects.active=N[0]
    if len(N)>1:bpy.ops.object.join()
    bpy.context.view_layer.objects.active.name=w;d=hi-lo;print('@@',w,[round(x,2) for x in d],len(bpy.context.view_layer.objects.active.data.polygons))
    bpy.ops.export_scene.gltf(filepath=f'{out}/{w.lower()}.glb',export_format='GLB',use_selection=True)
