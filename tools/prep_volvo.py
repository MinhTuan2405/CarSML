# Volvo S90 (lazercar, CC BY 4.0): bỏ logo, giảm lưới, tách bộ phận chuyển động.
import bpy,re,sys,os,mathutils
src,out=sys.argv[sys.argv.index('--')+1:];V=mathutils.Vector
bpy.ops.wm.read_factory_settings(use_empty=True);bpy.ops.import_scene.gltf(filepath=src)
ms=[o for o in bpy.data.objects if o.type=='MESH']
print('@@chrome',[o.name for o in ms if any(x and x.name in('Chrome','chrome.001') for x in o.data.materials)])
for o in list(ms):
    if re.search('emblem|logo|letter|text|badge|recharge|inscription',o.name,re.I):ms.remove(o);bpy.data.objects.remove(o)
for o in ms:
    mw=o.matrix_world.copy();o.parent=None;o.data=o.data.copy();o.data.transform(mw);o.matrix_world=mathutils.Matrix()
for o in [o for o in bpy.data.objects if o.type!='MESH']:bpy.data.objects.remove(o)
P=[v.co for o in ms for v in o.data.vertices];lo=V(map(min,zip(*P)));hi=V(map(max,zip(*P)));k=4.96/(hi.y-lo.y);c=(lo+hi)/2
T=mathutils.Matrix.Scale(k,4)@mathutils.Matrix.Translation((-c.x,-c.y,-lo.z))
IN='dashboard|steering|stalk|vent|centerconsole|speedo|infotain|doorpanelfront'
G={}
def key(n):
    m=re.search(r'[ _](FL|FR|RL|RR)_',n)
    if m and not re.search('caliper',n,re.I):return 'Wheel'+m[1]
    if re.match('SteeringWheel',n):return 'Steering'
    if n.startswith('MIrror_Glass') or n.startswith('MIrror_Chrome'):return 'MirrorGlass'
    if 'infotainment' in n.lower():return 'Screen'
    if re.search('^RearviewMirror_',n):return 'RearMirror'
    if re.search('Speedometer',n):return 'Speedo'
    return 'Body'
for o in ms:
    o.data.transform(T)
    if any(x and x.name=='infotainmentScreen' for x in o.data.materials):o.name='infotainment'
    if any(x and x.name=='Speedometer' for x in o.data.materials):o.name='Speedometer'
    n=len(o.data.polygons);r=1 if n<1500 or any(x and x.name=='Car_Paint' for x in o.data.materials) else (.45 if re.search(IN,o.name,re.I) else .22)
    if r<1:
        bpy.context.view_layer.objects.active=o;d=o.modifiers.new('d','DECIMATE');d.ratio=r;bpy.ops.object.modifier_apply(modifier='d')
    G.setdefault(key(o.name),[]).append(o)
for g,l in G.items():
    bpy.ops.object.select_all(action='DESELECT');[x.select_set(True) for x in l];bpy.context.view_layer.objects.active=l[0]
    if len(l)>1:bpy.ops.object.join()
    o=bpy.context.view_layer.objects.active;o.name=g;bpy.ops.object.origin_set(type='ORIGIN_GEOMETRY',center='BOUNDS')
    print('@@',g,len(o.data.polygons),[round(x,3) for x in o.location],[round(x,3) for x in o.dimensions],[m.name for m in o.data.materials][:6] if g!='Body' else '')
for m in bpy.data.materials:
    b=m.node_tree and m.node_tree.nodes.get('Principled BSDF')
    if b and m.name in('Glass','Black_Glass'):
        print('@@g',m.name,b.inputs['Alpha'].default_value,list(b.inputs['Base Color'].default_value))
for i in bpy.data.images:
    if i.size[0]>1024:i.scale(1024,1024)
bpy.ops.export_scene.gltf(filepath=out,export_format='GLB',export_yup=True)
