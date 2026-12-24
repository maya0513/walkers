"""Independent check of final GLB, including mirrored global deformations at 120 Hz."""
from pathlib import Path
import bpy, math,json,hashlib,os,sys
from mathutils import Matrix,Vector,kdtree
R=Path(__file__).resolve().parents[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.scene.render.fps=60
bpy.ops.import_scene.gltf(filepath=str(R/'addons/godot_100style/assets/gray_humanoid.glb'))
rig=next(o for o in bpy.context.scene.objects if o.type=='ARMATURE')
mesh=next(o for o in bpy.context.scene.objects if o.type=='MESH')
for t in rig.animation_data.nla_tracks:t.mute=True
expected={'Idle','Walk','Jog'}|{b+s for b in ('StartWalk','StopWalk','StartJog','StopJog','Turn90','Turn180') for s in 'LR'}
assert {a.name for a in bpy.data.actions}==expected
for b in rig.pose.bones:b.rotation_mode='QUATERNION'
F=Matrix.Diagonal(Vector((-1,1,1,1)))
rest={b.name:rig.matrix_world@b.bone.matrix_local for b in rig.pose.bones}

def counterpart(n):return n.replace('Left','Right') if n.startswith('Left') else n.replace('Right','Left') if n.startswith('Right') else n

def evaluate(name,frame):
 a=bpy.data.actions[name];rig.animation_data.action=a
 if a.slots:rig.animation_data.action_slot=a.slots[0]
 bpy.context.scene.frame_set(int(frame),subframe=frame-int(frame));bpy.context.view_layer.update()
 rig.pose.bones['Root'].matrix_basis=Matrix.Identity(4)
 bpy.context.view_layer.update()
 return {b.name:rig.matrix_world@b.matrix for b in rig.pose.bones}

def compare(a,b):
 p=0.;angle=0.
 for n in a:
  other=counterpart(n)
  p=max(p,(a[n].translation-(F@b[other].translation)).length)
  da=a[n]@rest[n].inverted();db=F@(b[other]@rest[other].inverted())@F
  delta=da.to_quaternion().rotation_difference(db.to_quaternion())
  angle=max(angle,math.degrees(2*math.atan2(Vector(delta[1:]).length,abs(delta.w))))
 return p,angle
sym={}
for name in ['Idle','Walk','Jog','StartWalkL','StopWalkL','StartJogL','StopJogL','Turn90L','Turn180L']:
 a=bpy.data.actions[name];end=float(a.frame_range[1]);positions=[];angles=[]
 for i in range(round(end*2)+1):
  t=i/2
  p=evaluate(name,t)
  other=name[:-1]+'R' if name.endswith('L') else name
  time=t if name.endswith('L') or name=='Idle' else (t+end/2)%end
  e,angle=compare(p,evaluate(other,time));positions.append(e);angles.append(angle)
 sym[name]={'position_max_m':max(positions),'rotation_max_degrees':max(angles),'samples':len(positions),
  'pass':max(positions)<=.001 and max(angles)<=.1}
 print('SYMMETRY',name,sym[name],flush=True)
# Rest dimensions, gray material, exact mesh and weight bilateral pairing.
rig.animation_data.action=None
for b in rig.pose.bones:b.matrix_basis=Matrix.Identity(4)
bpy.context.view_layer.update()
coords=[mesh.matrix_world@v.co for v in mesh.data.vertices]
height=max(p.z for p in coords)-min(p.z for p in coords)
kd=kdtree.KDTree(len(coords))
for i,p in enumerate(coords):kd.insert(p,i)
kd.balance();mesh_error=0.;weight_error=0.
for i,p in enumerate(coords):
 target=Vector((-p.x,p.y,p.z));_,j,dist=kd.find(target);mesh_error=max(mesh_error,dist)
 weights={mesh.vertex_groups[g.group].name:g.weight for g in mesh.data.vertices[i].groups}
 mirrored={counterpart(mesh.vertex_groups[g.group].name):g.weight for g in mesh.data.vertices[j].groups}
 weight_error=max(weight_error,max([abs(weights.get(k,0)-mirrored.get(k,0)) for k in weights.keys()|mirrored.keys()] or [0]))
shader=next(n for n in mesh.data.materials[0].node_tree.nodes if n.type=='BSDF_PRINCIPLED')
color=list(shader.inputs['Base Color'].default_value)
length_error=0.;scale_error=0.
for name in sorted(expected):
 end=float(bpy.data.actions[name].frame_range[1])
 for frame in range(round(end)+1):
  p=evaluate(name,float(frame))
  for b in rig.pose.bones:
   scale_error=max(scale_error,max(abs(v-1) for v in b.scale))
   if b.parent and b.name!='Hips':
    ref=(rest[b.name].translation-rest[b.parent.name].translation).length
    if ref>.001:
     length=(p[b.name].translation-p[b.parent.name].translation).length
     length_error=max(length_error,abs(length/ref-1))
print('BONE_LENGTH_ERROR',length_error,'SCALE_ERROR',scale_error,flush=True)
posture={}
for name in ['Idle','Walk','Jog']:
 end=float(bpy.data.actions[name].frame_range[1]);leans=[];knees=[];elbows=[]
 for i in range(61):
  p=evaluate(name,end*i/60)
  axis=(p['Neck'].translation-p['Hips'].translation).normalized()
  leans.append(math.degrees(math.acos(max(-1,min(1,axis.z)))))
  for side in ['Left','Right']:
   h,k,f=[p[side+n].translation for n in ('UpperLeg','LowerLeg','Foot')]
   knees.append(math.degrees((k-h).angle(f-k)))
   s,e,w=[p[side+n].translation for n in ('UpperArm','LowerArm','Hand')]
   elbows.append(math.degrees((e-s).angle(w-e)))
 posture[name]={'trunk_mean_degrees':sum(leans)/len(leans),'trunk_max_degrees':max(leans),
  'knee_flexion_range_degrees':[min(knees),max(knees)],'elbow_flexion_range_degrees':[min(elbows),max(elbows)]}
report={'status':'pass' if all(v['pass'] for v in sym.values()) and abs(height-1.78)<.001 and mesh_error<.001 and weight_error<.001 and length_error<.001 and scale_error<.001 else 'fail',
 'blender':bpy.app.version_string,'actions':sorted(expected),'fps':60,'bones':len(rig.data.bones),'rest_height_m':height,
 'mesh_symmetry_max_m':mesh_error,'weight_symmetry_max':weight_error,'max_weight_influences':max(len([g for g in v.groups if g.weight>1e-5]) for v in mesh.data.vertices),
 'material_rgba':color,'image_textures':sum(n.type=='TEX_IMAGE' for n in mesh.data.materials[0].node_tree.nodes),
 'symmetry':sym,'posture':posture,'glb_sha256':hashlib.sha256((R/'addons/godot_100style/assets/gray_humanoid.glb').read_bytes()).hexdigest(),
 'bone_length_max_relative_change':length_error,'pose_scale_max_deviation':scale_error,
 'comparison':'Root travel removed; joint heads and world-rest-relative deformation rotations reflected across X. All bones at 120 Hz.'}
(R/'reports/blender_validation.json').write_text(json.dumps(report,indent=2)+'\n')
print('BLENDER VALIDATION',report['status'],'mesh',mesh_error,'weights',weight_error,'height',height,flush=True)
sys.stdout.flush();os._exit(0 if report['status']=='pass' else 1)
