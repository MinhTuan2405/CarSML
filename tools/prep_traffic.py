# Tách từng xe trong hai bộ của Comrade1280 (CC BY 4.0) thành file riêng, đặt gốc giữa gầm, mũi xe về -Z.
# Mặt đèn được tách thành lưới riêng tên `Lamps`, mỗi loại đèn một vật liệu Lamp_*, xem `lamp_of`.
import bpy,sys,re,mathutils,math
src,out,want=sys.argv[sys.argv.index('--')+1:];V=mathutils.Vector;want=want.split(',')
bpy.ops.wm.read_factory_settings(use_empty=True);bpy.ops.import_scene.gltf(filepath=src)
ms=[o for o in bpy.data.objects if o.type=='MESH' and max(o.dimensions)<18]
# Hai bộ dùng chung một kiểu ảnh đèn: mỗi màu kính là một ô chữ nhật (u trái, u phải, v trên, v dưới; v đếm từ mép trên). Không tam giác nào
# nằm vắt qua hai ô, nên màu của tâm tam giác là màu của cả tam giác. Vài viền mỏng rơi vào khe đen giữa các ô thì lấy ô gần nhất.
PLAIN=[(0,.39,.17,.99),(.40,.62,.40,.85),(.40,.594,.856,.99)]
ROW={'amber':[(.598,.792,.856,.99)],'red':[(.796,.99,.856,.99)]}
CELLS={
    'carpack':{'white':PLAIN+[(.78,.99,.01,.22),(.635,.99,.25,.444)],'amber':ROW['amber']+[(.565,.77,.01,.22),(.635,.99,.456,.644)],'red':ROW['red']+[(.35,.552,.01,.215),(.635,.99,.66,.842)]},
    'service':{'white':PLAIN+[(.80,1,.19,.38),(.728,1,.40,.546)],'amber':ROW['amber']+[(.60,.787,.19,.38),(.728,1,.552,.70)],'red':ROW['red']+[(.40,.585,.19,.38),(.728,1,.708,.845)]},
}[re.sub(r'.*/|\.glb$','',src)]
def color_of(u,v):
    away=lambda r:math.hypot(max(r[0]-u,0,u-r[1]),max(r[2]-v,0,v-r[3]))
    return min((away(r),color) for color,cells in CELLS.items() for r in cells)[1]
# Đèn nào ở chỗ nào trên xe: `c` là tâm tam giác, mét, mũi xe về -Y, bên trái xe là +X. Kính đỏ phía sau vừa là đèn hậu vừa là đèn phanh.
FOG_TOP=.56;ROOF=2.0
def lamp_of(color,c):
    front=c.y<0
    if c.z>ROOF: return 'Lamp_Marker' if color=='amber' else 'Lamp_Unused'
    if color=='amber': return 'Lamp_Turn_L' if c.x>0 else 'Lamp_Turn_R'
    if front: return 'Lamp_Low' if color=='white' and c.z>FOG_TOP else 'Lamp_Fog'
    return 'Lamp_Tail' if color=='red' else 'Lamp_Reverse'
WANTED={'Lamp_Low','Lamp_Tail','Lamp_Turn_L','Lamp_Turn_R'}
def split_lamps(o):
    """Chuyển các tam giác dùng vật liệu kính đèn của `o` sang một lưới mới, trả lưới đó."""
    me=o.data;glass=[i for i,m in enumerate(me.materials) if m and 'optics' in m.name.lower()];uv=me.uv_layers[0].data
    assert glass,f'{o.name}: không có vật liệu kính đèn'
    names=sorted(WANTED|{'Lamp_Fog','Lamp_Reverse','Lamp_Marker','Lamp_Unused'});slot={}
    for n in names:
        m=me.materials[glass[0]].copy();m.name=n;me.materials.append(m);slot[n]=len(me.materials)-1
    area=dict.fromkeys(names,0.0)
    for p in me.polygons:
        p.select=p.material_index in glass
        if p.select:
            u=sum((uv[i].uv for i in p.loop_indices),mathutils.Vector((0,0)))/len(p.loop_indices)
            n=lamp_of(color_of(u.x%1,1-u.y%1),p.center);p.material_index=slot[n];area[n]+=p.area
    missing=[n for n in WANTED if area[n]<.004];assert not missing,f'{o.name}: thiếu {missing}, xem lại CELLS và lamp_of'
    # Phải ở chế độ chọn mặt từ trước khi vào EDIT, không thì Blender suy ra mặt từ các đỉnh đang chọn và tách luôn cả thân xe.
    bpy.context.tool_settings.mesh_select_mode=(False,False,True);whole=len(me.polygons);wanted=sum(p.select for p in me.polygons)
    bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.separate(type='SELECTED');bpy.ops.object.mode_set(mode='OBJECT')
    lamps=[x for x in bpy.context.selected_objects if x is not o][0];lamps.name=lamps.data.name='Lamps'
    assert len(lamps.data.polygons)==wanted and len(o.data.polygons)==whole-wanted,f'{o.name}: tách nhầm mặt'
    for x in (o,lamps):
        bpy.context.view_layer.objects.active=x;bpy.ops.object.material_slot_remove_unused()
    print('@@',o.name,{n[5:]:round(a,3) for n,a in area.items() if a})
    return lamps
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
    split_lamps(bpy.context.view_layer.objects.active)
    bpy.ops.export_scene.gltf(filepath=f'{out}/{w.lower()}.glb',export_format='GLB',use_selection=True)
    [bpy.data.materials.remove(m) for m in list(bpy.data.materials) if m.name.startswith('Lamp_')]
    bpy.data.objects['Lamps'].name=bpy.data.meshes['Lamps'].name='xong'
