"""Reopen the delivered Blender file, including saved Actions and attribution."""
from pathlib import Path
import bpy, hashlib, json, os, sys, math, traceback
from mathutils import Vector
R=Path(__file__).resolve().parents[1]
def fail(kind, value, tb):
 traceback.print_exception(kind,value,tb)
 (R/'reports/editable_validation.json').write_text(json.dumps({'status':'fail','reason':str(value)})+'\n')
 sys.stdout.flush();sys.stderr.flush();os._exit(1)
sys.excepthook=fail
bpy.ops.wm.open_mainfile(filepath=str(R/'source/character.blend'))
expected={'Idle','Walk','Jog'}|{n+s for n in ('StartWalk','StopWalk','StartJog','StopJog','Turn90','Turn180') for s in 'LR'}
rig=next(o for o in bpy.context.scene.objects if o.type=='ARMATURE')
assert set(a.name for a in bpy.data.actions)==expected
assert all(a.use_fake_user for a in bpy.data.actions)
assert rig.animation_data.action.name=='Idle'
assert bpy.context.scene.render.fps==60
assert len(rig.data.bones)==53
assert all(n in bpy.data.texts for n in ('CREDITS.md','CC-BY-4.0.txt','CC0-1.0.txt'))
assert len([o for o in bpy.context.scene.objects if o.type=='MESH'])==1
assert not any(i.source=='FILE' for i in bpy.data.images if i.users)
assert bpy.data.texts['CREDITS.md'].as_string()==(R/'addons/godot_100style/assets/CREDITS.md').read_text()
motion=json.loads((R/'addons/godot_100style/assets/motion_data.json').read_text())
durations={}
for action in bpy.data.actions:
 seconds=(action.frame_range[1]-action.frame_range[0])/60
 durations[action.name]=seconds
 assert abs(seconds-motion['clips'][action.name]['length'])<.0001,(action.name,seconds,motion['clips'][action.name]['length'])
# The saved idle must be still and centred on the collision origin.
idle=bpy.data.actions['Idle'];positions=[]
for frame in (0,30,60,90,120):
 bpy.context.scene.frame_set(frame);bpy.context.view_layer.update()
 hips=rig.matrix_world@rig.pose.bones['Hips'].matrix
 positions.append(list(hips.translation))
assert max(math.dist(p,positions[0]) for p in positions)<1e-5
assert math.hypot(positions[0][0],positions[0][1])<.06
# Compare saved actions with an independent GLB import at the same seconds.
saved={a.name:a for a in bpy.data.actions}
for name,action in saved.items():action.name='saved/'+name
objects=set(bpy.context.scene.objects)
bpy.ops.import_scene.gltf(filepath=str(R/'addons/godot_100style/assets/gray_humanoid.glb'))
reference=next(o for o in bpy.context.scene.objects if o not in objects and o.type=='ARMATURE')
for r in [rig,reference]:
 for track in r.animation_data.nla_tracks:track.mute=True
position_error=0.;angle_error=0.
for name in expected:
 rig.animation_data.action=saved[name];rig.animation_data.action_slot=saved[name].slots[0]
 action=bpy.data.actions[name];reference.animation_data.action=action;reference.animation_data.action_slot=action.slots[0]
 for fraction in [0,.25,.5,.75,1]:
  frame=motion['clips'][name]['length']*60*fraction
  bpy.context.scene.frame_set(int(frame),subframe=frame-int(frame));bpy.context.view_layer.update()
  for bone in rig.pose.bones:
   a=rig.matrix_world@bone.matrix;b=reference.matrix_world@reference.pose.bones[bone.name].matrix
   position_error=max(position_error,(a.translation-b.translation).length)
   delta=a.to_quaternion().rotation_difference(b.to_quaternion())
   angle_error=max(angle_error,math.degrees(2*math.atan2(Vector(delta[1:]).length,abs(delta.w))))
assert position_error<.0001 and angle_error<.01,(position_error,angle_error)
report={'status':'pass','blender':bpy.app.version_string,'actions':sorted(expected),
 'fake_user_actions':15,'fps':60,'bones':53,'credits_embedded':True,'external_textures':False,
 'idle_hips_positions_m':positions,'action_durations_s':durations,
 'glb_comparison_position_max_m':position_error,'glb_comparison_rotation_max_degrees':angle_error,
 'glb_sha256':hashlib.sha256((R/'addons/godot_100style/assets/gray_humanoid.glb').read_bytes()).hexdigest(),
 'blend_sha256':hashlib.sha256((R/'source/character.blend').read_bytes()).hexdigest()}
(R/'reports/editable_validation.json').write_text(json.dumps(report,indent=2)+'\n')
print('EDITABLE BLEND PASS',flush=True)
sys.stdout.flush();os._exit(0)
