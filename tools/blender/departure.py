"""Blender 5.3 -b -P tools/blender/departure.py -- OUT [frame numbers]"""
import bpy, math, os, sys
from math import pi, sin, cos
sys.path.insert(0,os.path.dirname(__file__))
import cabview2 as b

s,cam=b.scene_base()
s.render.resolution_x,s.render.resolution_y=336,140
s.eevee.taa_render_samples=6
s.render.filter_size=0.75
s.render.fps=25
s.frame_start=1
s.frame_end=60
# Batched, flat-shaded geometry. Local +Y points down the line.
mats={}
def mat(c):
    if c not in mats:
        m,n=b.node_mat(c)
        e=n.nodes.new('ShaderNodeEmission')
        e.inputs[0].default_value=(*[(v/255)**2.2 for v in bytes.fromhex(c)],1)
        n.links.new(e.outputs[0],n.nodes.new('ShaderNodeOutputMaterial').inputs[0])
        mats[c]=m
    return mats[c]
class Mesh:
    def __init__(self):
        self.v=[]; self.f=[]; self.c=[]
    def face(self,pts,c):
        i=len(self.v); self.v.extend(pts)
        self.f.append(tuple(range(i,len(self.v)))); self.c.append(c)
    def box(self,x,y,z,w,d,h,c,top=None,side=None):
        a,b=x-w/2,x+w/2; l,r=y-d/2,y+d/2; q,t=z-h/2,z+h/2
        v=[(i,j,k) for k in(q,t) for i,j in ((a,l),(b,l),(b,r),(a,r))]
        for ids,col in zip(((0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)),
                           (side or c,top or c,side or c,c,side or c,c)):
            self.face([v[i] for i in ids],col)
    def link(self,name):
        mesh=bpy.data.meshes.new(name);mesh.from_pydata(self.v,[],self.f)
        cols=list(dict.fromkeys(self.c))
        for c in cols:mesh.materials.append(mat(c))
        mesh.polygons.foreach_set('material_index',[cols.index(c) for c in self.c])
        obj=bpy.data.objects.new(name,mesh);s.collection.objects.link(obj)
        return obj

ink='172039'; steel='7786a2'; silver='bdcbdc'; light='edf6ff'; band='00ff00'
# Build the skin from profile sections. UVs are texel coordinates on the
# original car sheets, so glass, trim and the line paint stay registered.
train=Mesh(); B=train.box
skin=[]; strips=[]
def surface(name, rows, texture, mask=None):
    mesh=bpy.data.meshes.new(name)
    coords=[p[:3] for row in rows for p in row]
    n=len(rows[0])
    faces=[(j,j+1,j+1+n,j+n) for j in range(len(coords)-n) if j%n!=n-1]
    mesh.from_pydata(coords,[],faces)
    uv=mesh.uv_layers.new()
    st=[p[3:] for row in rows for p in row]
    for loop in mesh.loops:uv.data[loop.index].uv=st[loop.vertex_index]
    obj=bpy.data.objects.new(name,mesh);s.collection.objects.link(obj)
    obj.data.materials.append(texture)
    skin.append(obj)
    if mask: strips.append((obj,mask))
def texture(path,tint=(1,1,1)):
    return b.textured(path,os.path.join(b.ART,path+'.webp'),tint)
for j in range(3):
    y=-19.76*j
    lead=j==0
    side='side_car_lead' if lead else 'side_car_mid'
    rows=[]
    for v,x in [(0,1.25),(19,1.39),(25,1.45),(72,1.45),(81,1.34),(92,1.23)]:
        row=[]
        for u in (0,6,320,333,349,365):
            # A small return around the windscreen, with inset bogies.
            a=max(0,(u-330)/35) if lead else 0
            row.append((x-.23*a*a, y-19.7+19.7*u/365-.22*a*max(0,v-36)/56,
                        .38+v*.048,u/365,v/(92 if lead else 109)))
        rows.append(row)
    surface('Carriage',rows,texture(side,(1.13,1.13,1.15)),texture(side+'_stripe'))
    B(0,y-9.94,2.62,2.46,19.38,2.6,'564e63','aca2ad','48455c')
    B(0,y-9.99,4.15,2.56,19.08,.16,'bcb2ba','eee4da')
    for k in [3,9.5,16]:
        B(0,y-k,4.39,1.85,3.53,.33,'756c85','d6cad0','92899d')
        for u in range(12): B(.93,y-k-1.4+u*.25,4.41,.02,.13,.16,ink)
        B(0,y-k,.91,2.28,3.8,.47,'353048',steel,ink)
    B(0,y-9.9,.395,2.95,19.7,.012,'302b42')
rows=[]
for v,z,dy in [(0,.46,0),(23,1.39,.04),(36,2.057,.04),(76,3.94,-.16),(87,4.27,-.21)]:
    rows.append([(x,dy-.09*(abs(x)/1.44)**3,z,u/75,v/96)
                 for u,x in [(2,1.43),(9,1.21),(37,0),(66,-1.21),(73,-1.43)]])
surface('Cab',rows,texture('train_front_base_day',(1.36,1.36,1.44)),texture('train_front_stripe'))
B(0,-.16,1.23,2.24,.21,.8,'383246')
B(0,.15,1.06,.73,.41,.29,ink)
B(0,-.32,4.18,2.1,.27,.21,'5e566f','cec4c4')
for x in [-.97,.97]:
    B(x,.08,1.83,.29,.035,.13,'fff5c7')
cars=train.link('Rapid • EMU')
for obj in skin:obj.parent=cars
windows=[texture('side_car_lead_glass'),texture('side_car_mid_glass'),texture('side_car_mid_glass')]
station=Mesh();B=station.box
# Open platform across the track. The roof ends short of the tactile paving.
B(-4.45,-28,.72,5.6,68,1.44,'6a7386','b2b6c6','424c66')
B(-4.42,-28,1.49,5.78,68,.14,silver,'c2bec1',steel)
B(-2.04,-28,1.58,.39,68,.04,'faca54')
B(-1.68,-28,1.58,.12,68,.04,light)
for i in range(-29,3):
    B(-4.4,2*i,1.57,5.65,.035,.02,'848898')
    B(-7,2*i,2.08,.08,.075,1.08,steel)
B(-7,-28,2.59,.12,68,.09,steel,light)
B(-4.5,-29,5.53,6.1,65,.17,'4b5970','98a8be',steel)
B(-1.45,-29,5.49,.14,65,.36,silver,light)
B(-1.37,-29,5.51,.025,65,.10,'336599')
for i in range(-10,1):
    y=i*6
    B(-4.6,y,3.49,.28,.28,4,'72829b',light,'51617c')
    B(-4.6,y,2.65,.3,.31,.42,'3474b1')
    B(-4.47,y,5.27,5.85,.2,.27,steel)
    B(-2.5,y,5.17,.17,3.9,.09,'fff3cc')
    B(-4.1,y+2,4.54,.16,2.4,.83,ink)
    B(-4,y+2,4.54,.05,2.25,.69,'f4f6ef')
    B(-3.96,y+2,4.43,.04,2.23,.14,'267db1')
    for a in (-.8,.8): B(-4.13,y+2+a,5.12,.04,.04,.5,ink)
    for k in range(4): B(-3.96,y+1.57+k*.27,4.68,.04,.19,.14,ink)
for y in range(6,179,3):
    for x in (-3.1,7):
        B(x,y,.68,.09,.09,1.36,steel)
for x in (-3.1,7):
    for z in (.7,1.35):B(x,92,z,.09,172,.085,steel,light)
for x in [0,3.8]:
    for a in [-.54,.54]:
        B(x+a,56,.335,.076,240,.1,'594e51','c5c5ca')
for i in range(-6,1):
    y=9*i
    for k in range(6 if i<0 else 3):
        B(-4.4,y+k*1.5,5.39,5.9,.07,.09,'403849')
        B(-1.35,y+k*1.5,5.52,.05,.09,.34,'584e68')
    for k in range(3):
        B(-5.7,y+k*.72,2.1,.53,.64,.13,'525587','8597cb')
        B(-5.92,y+k*.72,2.35,.1,.64,.48,'7286c2')
        B(-5.7,y+k*.72,1.85,.08,.1,.5,ink)
    B(-5.44,y-1.8,2.58,.96,1.28,2.08,'ded6cc','fff7ea','b9aeb9')
    B(-4.94,y-1.8,2.91,.05,1.13,1.11,ink)
    for k in range(5):
        for m in range(3):
            B(-4.9,y-2.2+k*.20,2.57+m*.33,.035,.127,.23,['f4be67','6694bd','fee8bc'][int(k+m)%3])
    B(-4.94,y-1.8,1.86,.06,.94,.19,ink)
for k in range(-40,6):
    B(-1.63,k,.66,.18,.16,1.32,'4b465e')
    B(-1.62,k,1.32,.14,.91,.07,'e9e0dc')
    for j in range(5):B(-2.03,k+.2*j,1.608,.31,.04,.02,'d1904e')
station.link('Island platform')
tile=bpy.data.collections.new('Permanent way')
tex=os.path.join(b.ROOT,'docs/art/gen/cab_tex/px/track_topdown.png')
for x in [0,3.8]:
    b.plane(3.6,120,(x,60,.28),(0,0,0),b.textured('Ballast',tex,(.89,.86,.87),(1,25),cutout=False),tile)
b.plane(11,120,(1.8,60,.02),(0,0,0),mat('73737c'),tile)
b.lay(s,tile,3)
def ease(t):
    t=max(0,min(1,t));return t*t*(3-2*t)
for i in range(60):
    t=i/59
    turn=ease((t-.34)/.56)
    y=6+4*t+5*t*t+12*max(0,(t-.39)/.61)**2
    cars.location.y=4*t+5*t*t
    cam.location=((12.6-3*ease(t/.5))*(1-ease((t-.46)/.44)),y,3.05+.46*sin(pi*t)-.65*t)
    cam.rotation_euler=(pi/2-.055*(1-turn),0,1.98+.24*ease(t/.42)-2.22*turn)
    cam.keyframe_insert('location',frame=i+1);cam.keyframe_insert('rotation_euler',frame=i+1)
    cars.keyframe_insert('location',frame=i+1)
# Catenary is a separate pass for routes without overhead power.
wire=bpy.data.collections.new('Catenary')
b.masts(b.paints('day'),wire)
poles=[]
for i in range(2):
    inst=bpy.data.objects.new('Portal',None)
    inst.instance_type='COLLECTION'
    inst.instance_collection=wire
    inst.location=(0,16+120*i,0)
    s.collection.objects.link(inst)
    poles.append(inst)
s.frame_set(1)
s.render.filepath='//frames/'
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(b.OUT,'Departure.blend'))
road=[o for o in s.objects if o.name.startswith("Permanent way") or o.name=="Island platform"]
for obj in poles:obj.hide_render=True
for i in (list(map(int,b.ARGS[1:])) or range(60)):
    s.frame_set(i+1)
    s.render.filepath=os.path.join(b.OUT,f'{i:02}.png')
    bpy.ops.render.render(write_still=True)

if not b.ARGS[1:]:
    for obj in s.objects:
        if obj!=cam:obj.hide_render=True
    for obj,mask in strips:
        obj.hide_render=False
        obj.data.materials[0]=mask
    for i in range(40):
        s.frame_set(i+1)
        s.render.filepath=os.path.join(b.OUT,f'stripe{i:02}.png')
        bpy.ops.render.render(write_still=True)

    for obj,mask in strips:obj.hide_render=True
    for obj in poles:obj.hide_render=False
    for i in range(60):
        s.frame_set(i+1)
        s.render.filepath=os.path.join(b.OUT,f'wire{i:02}.png')
        bpy.ops.render.render(write_still=True)

    for obj in poles:obj.hide_render=True
    for obj,glass in zip(skin,windows):
        obj.hide_render=False
        obj.data.materials[0]=glass
    for i in range(40):
        s.frame_set(i+1)
        s.render.filepath=os.path.join(b.OUT,f'glass{i:02}.png')
        bpy.ops.render.render(write_still=True)
    for obj in skin:obj.hide_render=True
    tube=Mesh()
    for y in range(20,194,6):
        for x in [-4,8]:
            tube.box(x,y,3.6,.3,.32,7.2,'473f50')
            tube.box(x+(.2 if x<0 else -.2),y,3,.16,.68,.24,'ffdb90')
        tube.box(2,y,6.94,12,.38,.31,'544851')
    tube.box(2,76,7.16,32,250,.3,'231e30')
    tube.link('Tunnel ribs')
    wall=b.textured('tunnel',os.path.join(b.ART,'side_tunnel.webp'),(.75,.73,.88),(17.5,1),cutout=False)
    for x,y in [(-8,-30),(-4.2,115),(8.2,124)]:
        o=b.plane(210,7.3,(x,y,3.55),(pi/2,0,pi/2),wall,bpy.data.collections.new('wall pieces'))
        s.collection.objects.link(o)
    for i in range(60):
        s.frame_set(i+1)
        s.render.filepath=os.path.join(b.OUT,f'tube{i:02}.png')
        bpy.ops.render.render(write_still=True)

    # A 24 m seamless loop. The ribs, panels, ties and fence all repeat at 24 m.
    for obj in road:obj.hide_render=False
    cam.animation_data_clear()
    cam.rotation_euler=(pi/2,0,0)
    for i in range(30):
        cam.location=(0,27+.8*i,2.4)
        s.render.filepath=os.path.join(b.OUT,f'loop{i:02}.png')
        bpy.ops.render.render(write_still=True)
