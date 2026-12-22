import sys,os,math,bpy
from math import pi
sys.path.insert(0,os.path.dirname(__file__))
import cabview2 as b
s,cam=b.scene_base()
cam.location=(0,-3.75,1.27);cam.data.lens=25
s.render.resolution_x=640;s.render.resolution_y=360;s.render.fps=24
s.eevee.taa_render_samples=20;s.render.filter_size=.85
s.frame_end=72
co=bpy.data.collections.new("Cabin");s.collection.children.link(co)
def mat(name,col,metal=0):
 m=bpy.data.materials.new(name);m.use_nodes=True
 p=m.node_tree.nodes.get('Principled BSDF')
 p.inputs[0].default_value=(*col,1);p.inputs['Metallic'].default_value=metal;p.inputs['Roughness'].default_value=.46
 return m
wall=mat('Vanilla',(.91,.76,.61));edge=mat('Indigo',(.041,.045,.084));teal=mat('Sea glass',(.035,.28,.32));rib=mat('Piping',(.11,.47,.45));chrome=mat('Aluminium',(.55,.51,.53),.46);gold=mat('Ochre',(.94,.36,.09))
light=b.flat('Light',(1,.92,.68),(1,1,1))
def B(x,y,z,w,d,h,m,r=0):
 o=b.box((w,d,h),(x,y,z),m,co)
 if r:
  mod=o.modifiers.new('Round','BEVEL');mod.width=r;mod.segments=3
 return o
B(0,0,.42,7,.14,.84,wall);B(0,0,2.43,7,.16,.78,wall)
B(0,-1,-.06,8,4,.12,edge);B(0,-1,2.68,8,4,.14,wall)
for x in [-2.26,0,2.26]:
 B(x,0,1.44,.17,.16,1.28,wall,.025)
 B(x,-.09,1.44,.086,.035,1.28,chrome,.01)
for x in [-1.13,1.13]:
 for a in [-1,1]:
  B(x+a*1.047,-.057,1.44,.067,.078,1.22,edge,.018)
  B(x,-.06,1.44+a*.596,2.16,.08,.068,edge,.016)
 B(x,-.098,2.302,1.95,.04,.32,chrome,.018)
 for j in range(5):
  xx=x-.76+j*.38
  B(xx,-.13,2.3,.35,.03,.28,[teal,wall,gold,rib,wall][j])
  for k in range(3):B(xx-.035,-.15,2.36-.05*k,.21-.05*k,.01,.014,wall if j not in (1,4) else gold)
for x in [-2.55,2.55]:
 B(x,0,1.28,.53,.21,2.57,wall)
 B(x,-.13,1.4,.37,.03,1.24,chrome,.025)
 B(x,-.16,1.4,.3,.03,1.15,edge,.02)
 B(x,-.22,.64,.44,.06,.08,gold)
B(0,-.35,.25,4.35,.56,.43,edge,.04)
for j in range(8):
 x=(j-3.5)*.53
 B(x,-.22,.733,.524,.22,.551,teal,.059).rotation_euler.x=-.15
 B(x,-.465,.47,.524,.613,.154,teal,.061)
 B(x,-.31,.925,.426,.024,.022,rib,.008)
 B(x,-.768,.461,.418,.016,.012,rib)
for x in [-2.18,2.18]:
 B(x,-.475,.59,.1,.69,.6,wall,.05)
 B(x,-.73,1.6,.054,.054,1.97,chrome,.025)
B(0,-.69,2.54,6,.052,.05,chrome,.024)
B(0,-.22,2.58,6,.22,.03,light,.012)
for i in range(-4,5):
 x=i*.48
 root=bpy.data.objects.new('Hanger',None);co.objects.link(root);root.location=(x,-.69,2.54)
 o=B(0,0,-.166,.046,.024,.314,edge,.007);o.parent=root
 bpy.ops.mesh.primitive_torus_add(major_radius=.094,minor_radius=.016,location=(0,0,-.387),rotation=(pi/2,0,0))
 o=bpy.context.object;o.data.materials.append(wall);o.parent=root
 for f in range(1,73,3):
  root.rotation_euler.y=.095*math.sin(f*pi/18+i*.08);root.keyframe_insert('rotation_euler',frame=f)
def travel(o,dist):
 o.location.x+=dist/2;o.keyframe_insert('location',frame=1);o.location.x-=dist;o.keyframe_insert('location',frame=73)
sky=b.textured('Dusk',os.path.join(b.ART,'side_seaside_far_evening.webp'),(1.25,1.2,1.2),cutout=False)
travel(b.plane(39,6.85,(8,12,1.93),(pi/2,0,0),sky,co),2.7)
for i in range(-4,5):
 travel(B(i*5.4,1.8,1,.11,.13,5,edge),30)
 travel(B(i*5.4,1.8,1.9,.28,.14,.095,chrome),30)
for z in [.97,1.08]:B(0,1.47,z,21,.05,.035,edge)
from mathutils import Vector
for loc,power,color,size in [((2,2,2),550,(1,.48,.18),1.1),((-2,-3,2.1),140,(.62,.66,1),4),((0,-1.1,2.5),75,(1,.76,.58),3)]:
 bpy.ops.object.light_add(type='AREA',location=loc);o=bpy.context.object;o.data.use_shadow=False;o.data.energy=power*.55;o.data.color=color;o.data.size=size;o.rotation_euler=(Vector((0,-.4,.53))-o.location).to_track_quat('-Z','Y').to_euler()
s.world=bpy.data.worlds.new('Evening');s.world.color=(.18,.135,.19)
s.render.film_transparent=False
s.render.filepath=os.path.join(b.OUT,'seat_')
for ob in s.objects:
 if ob.animation_data and ob.animation_data.action:
  for layer in ob.animation_data.action.layers:
   for strip in layer.strips:
    for bag in strip.channelbags:
     for fc in bag.fcurves:
      for key in fc.keyframe_points:key.interpolation="LINEAR"
s.frame_set(1);bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath('docs/captures/three_methods/01.blend'))
bpy.ops.render.render(animation=True)

