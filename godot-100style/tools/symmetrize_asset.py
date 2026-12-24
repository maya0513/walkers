"""Native Blender pose mirroring, quaternion blending, keyframing and glTF export.
The joint trajectories come from the captured actions; this does not synthesize a gait.
"""
from pathlib import Path
import bpy,json,math,os,sys
from mathutils import Vector,Quaternion,Matrix
ROOT=Path(__file__).resolve().parents[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.scene.render.fps=60
bpy.ops.import_scene.gltf(filepath=str(ROOT/'source/retargeting/retargeted.glb'))
rig=next(o for o in bpy.context.scene.objects if o.type=='ARMATURE');rig.name='Humanoid'
for t in list(rig.animation_data.nla_tracks):rig.animation_data.nla_tracks.remove(t)
bpy.context.view_layer.objects.active=rig
bpy.ops.object.select_all(action='DESELECT');rig.select_set(True)
bpy.ops.object.mode_set(mode='POSE');bpy.ops.pose.select_all(action='SELECT')
for b in rig.pose.bones:b.rotation_mode='QUATERNION'
names=[b.name for b in rig.pose.bones]
selection=json.loads((ROOT/'source/mocap_selection.json').read_text())
meta=json.loads((ROOT/'source/retargeting/retargeted_metadata.json').read_text())
ratio=meta['clips']['Walk']['ground_speed_m_s']/selection['Walk']['measured_speed_m_s']

def getpose():
 return {b.name:(b.location.copy(),b.rotation_quaternion.copy(),Vector((1,1,1))) for b in rig.pose.bones}
def setpose(p):
 for b in rig.pose.bones:
  b.location,b.rotation_quaternion,b.scale=p[b.name]
 bpy.context.view_layer.update()
def mirror(p):
 setpose(p);bpy.ops.pose.copy();bpy.ops.pose.paste(flipped=True);return getpose()
def blend(a,b,t):
 return {k:(a[k][0].lerp(b[k][0],t),a[k][1].slerp(b[k][1],t),Vector((1,1,1))) for k in names}
def read(a,f):
 rig.animation_data.action=a
 if a.slots:rig.animation_data.action_slot=a.slots[0]
 bpy.context.scene.frame_set(int(f),subframe=f-int(f));bpy.context.view_layer.update();return getpose()
original={}
for name,spec in selection.items():
 a=bpy.data.actions[name];start,end=a.frame_range;n=round(spec['length_s']*60)
 original[name]=[read(a,float(start+(end-start)*i/n)) for i in range(n+1)]
rig.animation_data.action=None
for a in list(bpy.data.actions):bpy.data.actions.remove(a)
# Fixed reference-pose edits, before endpoint blending and mirroring. These
# preserve captured timing/trajectories; no frame-dependent gait is generated.
reference_offsets={}
for name,seq in original.items():
 foot_yaw=12.0 if name=='Walk' or 'Walk' in name else 10.0 if name=='Jog' or 'Jog' in name else 22.0 if name.startswith('Turn') else 0.0
 spine_pitch=-6.0 if name=='Jog' or 'Jog' in name else 0.0
 leg_abduction=3.0 if name.startswith('Turn') else 1.0 if foot_yaw else 0.0
 reference_offsets[name]={'foot_outward_yaw_degrees':foot_yaw,'spine_pitch_degrees':spine_pitch,'leg_abduction_degrees':leg_abduction}
 for i,p in enumerate(seq):
  setpose(p)
  for bone,angle,axis in [('Spine',spine_pitch,'X'),('LeftUpperLeg',-leg_abduction,'Y'),('RightUpperLeg',leg_abduction,'Y'),('LeftFoot',foot_yaw,'Z'),('RightFoot',-foot_yaw,'Z')]:
   if angle:
    b=rig.pose.bones[bone];pivot=b.matrix.translation.copy()
    b.matrix=Matrix.Translation(pivot)@Matrix.Rotation(math.radians(angle),4,axis)@Matrix.Translation(-pivot)@b.matrix
    bpy.context.view_layer.update()
  seq[i]=getpose()
raw_turns={name:([mirror(p) for p in original[name]] if selection[name].get('mirror_input') else list(original[name])) for name in ['Turn90L','Turn180L']}
poses={}
turn_walk_phase=.45
for name in ('Idle','Walk','Jog'):
 src=original[name];n=len(src)-1
 if name=='Idle':
  p=blend(src[0],mirror(src[0]),.5)
  p=blend(p,mirror(p),.5);poses[name]=[p for _ in range(n+1)]
 else:
  half=n//2;assert n%2==0
  first=[blend(src[i],mirror(src[i+half]),.5) for i in range(half+1)]
  poses[name]=first[:-1]+[mirror(p) for p in first]
  poses[name][-1]=poses[name][0]
for name in [n for n in selection if n not in poses]:
 src=original[name]
 if selection[name].get('mirror_input'):src=[mirror(p) for p in src]
 first=poses['Idle'][0] if name.startswith(('Start','Turn')) else poses['Jog' if 'Jog' in name else 'Walk'][0]
 last=poses['Jog' if 'Jog' in name else 'Walk'][0] if name.startswith('Start') else poses['Idle'][0]
 if name.startswith('Turn'):last=poses['Walk'][round((len(poses['Walk'])-1)*turn_walk_phase)]
 # Short standard pose crossfades join existing capture endpoints to the shared poses.
 for i in range(9):
  t=i/8;t=t*t*(3-2*t)
  src[i]=blend(first,src[i],t)
 # A runner lowers the bent forearms while stopping; allow a short standard
 # pose blend rather than snapping the wrists down in the last 0.13 seconds.
 end_blend=24 if name=='StopJogL' else 8
 for i in range(end_blend+1):
  t=i/end_blend;t=t*t*(3-2*t)
  src[-1-i]=blend(last,src[-1-i],t)
 if name=='StopJogL':
  # The runner starts raising both arms for capture calibration after the
  # braking step. Blend the upper body to the existing Idle pose before that
  # preparation, while retaining the captured lower-body deceleration.
  upper=[b.name for b in rig.pose.bones if b.name=='Spine' or rig.pose.bones['Spine'] in b.parent_recursive]
  for i in range(8,len(src)):
   t=min(1.,(i-8)/16);t=t*t*(3-2*t)
   combined=blend(src[i],poses['Idle'][0],t)
   for bone in upper:src[i][bone]=combined[bone]
 if name=='Turn180L':
  # The selected take begins just after the performer's calibration stance.
  # Use the existing relaxed Idle upper body, fading to the captured arms.
  upper=[b.name for b in rig.pose.bones if b.name=='Spine' or rig.pose.bones['Spine'] in b.parent_recursive]
  for i in range(min(33,len(src))):
   t=max(0.,min(1.,(i-16)/16));t=t*t*(3-2*t)
   combined=blend(poses['Idle'][0],src[i],t)
   for bone in upper:src[i][bone]=combined[bone]
 if name.startswith('Turn'):
  # Reuse the calm captured Walk arm cycle. The half-turn take contains an
  # arm flourish after calibration; fading back to it made the hands surge
  # forward. One existing two-step cycle ends at the exact walking exit phase.
  shoulders=[rig.pose.bones[s+'Shoulder'] for s in ['Left','Right']]
  arms=[b.name for b in rig.pose.bones if b in shoulders or any(s in b.parent_recursive for s in shoulders)]
  walk=poses['Walk'];period=len(walk)-1
  for i in range(len(src)):
   cursor=((turn_walk_phase+i/(len(src)-1))%1.0)*period
   j=int(cursor);arm_pose=blend(walk[j],walk[j+1],cursor-j)
   t=min(1.,i/16);t=t*t*(3-2*t)
   arm_pose=blend(poses['Idle'][0],arm_pose,t)
   for bone in arms:src[i][bone]=arm_pose[bone]
 poses[name]=src
# Root is a separate, native root-motion channel. Keep pelvis height in Hips.
for name,seq in list(poses.items()):
 roots=selection[name]['root_samples_m_rad'];n=len(seq)-1
 turn=name.startswith('Turn')
 for i,p in enumerate(seq):
  setpose(p)
  row=roots[min(i,len(roots)-1)]
  x,z=float(row[0])*ratio,float(row[2])*ratio;yaw=float(row[3])
  if name.startswith(('Start','Stop')):
   # These are forward locomotion actions, not strafing actions. Preserve the
   # captured forward deceleration; discard incidental lateral capture travel.
   x=0.0
  if turn:
   # Keep the captured stepping travel. Removing it planted the lead foot
   # and made the following step appear to advance then retract.
   target=math.radians(90 if '90' in name else 180)
   yaw=yaw/roots[-1][3]*target
   z*=2.0 if '90' in name else 1.0
  transform=Matrix.Translation(Vector((x,-z,0)))@Matrix.Rotation(yaw,4,'Z')
  bone=rig.pose.bones['Root']
  bone.matrix=rig.matrix_world.inverted()@transform@rig.matrix_world@bone.bone.matrix_local
  bpy.context.view_layer.update();seq[i]=getpose()
 if name.endswith('L'):
  poses[name[:-1]+'R']=[mirror(p) for p in seq]
# Calibrate the captured walking turn's entry stance to the shared Idle.
# The source begins with the following foot already in front. Native IK
# targets align that initial stance to Idle, so entering
# from standing does not first pull the lead foot backwards. Capture swing
# heights, landing order and travel remain the guide; no new gait is solved.
target_tracks={};rotation_tracks={}
for name in ['Turn90L','Turn180L']:
 turn_seq=poses[name];n=len(turn_seq)-1;raw_targets=[];raw_rotations=[]
 raw_turn=raw_turns[name]
 source_ankles=selection[name]['source_ankles_m_blender_z_up']
 for i,p in enumerate(raw_turn):
  p=p.copy();p['Root']=turn_seq[i]['Root'];setpose(p)
  # Use native BVH ankle positions, preserving recorded world-space steps
  # across the different leg lengths and rest offsets of the target body.
  raw_targets.append({side:Vector(source_ankles[i][side])*ratio for side in ['Left','Right']})
  raw_rotations.append({side:(rig.matrix_world@rig.pose.bones[side+'Foot'].matrix).to_quaternion() for side in ['Left','Right']})
 setpose(turn_seq[0]);initial={side:(rig.matrix_world@rig.pose.bones[side+'Foot'].matrix).translation.copy() for side in ['Left','Right']}
 initial_rotations={side:(rig.matrix_world@rig.pose.bones[side+'Foot'].matrix).to_quaternion() for side in ['Left','Right']}
 setpose(turn_seq[-1]);ending={side:(rig.matrix_world@rig.pose.bones[side+'Foot'].matrix).translation.copy() for side in ['Left','Right']}
 ending_rotations={side:(rig.matrix_world@rig.pose.bones[side+'Foot'].matrix).to_quaternion() for side in ['Left','Right']}
 turn_targets=[];turn_rotations=[]
 for i,row in enumerate(raw_targets):
  targets={};rotations={}
  for side in ['Left','Right']:
   start,end=((0.,.5) if side=='Left' else (.5,.95)) if '90' in name else (0.,.20)
   t=max(0.,min(1.,(i/n-start)/(end-start)));t=t*t*(3-2*t)
   displacement=row[side]-raw_targets[0][side];displacement.y*=2 if '90' in name else 1
   target=initial[side]+displacement
   if '180' in name:
    # Rest-stance width is body-local. A constant world-space offset swaps
    # its side during a half turn and places the ankle across the pelvis.
    offsets={s:initial[s]-raw_targets[0][s] for s in ['Left','Right']}
    center=(offsets['Left']+offsets['Right'])*.5
    local=offsets[side]-center
    # Attach the stance calibration to the recorded foot heading. Rotating
    # it with the pelvis dragged a planted foot while the body caught up.
    yaw=(raw_rotations[i][side]@raw_rotations[0][side].inverted()).to_euler('XYZ').z
    target=row[side]+center+Matrix.Rotation(yaw,3,'Z')@local
   correction=initial_rotations[side]@raw_rotations[0][side].inverted()
   rotations[side]=correction.slerp(Quaternion(),t)@raw_rotations[i][side]
   targets[side]=target
  turn_targets.append(targets)
  turn_rotations.append(rotations)
 # Align the walking endpoint's root to the captured supporting lead foot.
 # This is a fixed native pose/root blend, retaining the captured foot path;
 # resetting the feet to an unrelated Idle endpoint caused the third step.
 root_adjustment=turn_targets[-1]['Left']-ending['Left'];root_adjustment.z=0
 endpoint_frames=16
 for i,p in enumerate(turn_seq):
  # Root and ankle goals must use the same endpoint blend. Moving the pelvis
  # early put it beyond the supporting foot before the following step landed.
  t=max(0.,min(1.,(i-(n-endpoint_frames))/endpoint_frames));t=t*t*(3-2*t)
  setpose(p);b=rig.pose.bones['Root'];world=rig.matrix_world@b.matrix
  world.translation+=root_adjustment*t;b.matrix=rig.matrix_world.inverted()@world
  bpy.context.view_layer.update();turn_seq[i]=getpose()
 for side in ending:ending[side]+=root_adjustment
 for i in range(n-endpoint_frames+1,n+1):
  t=(i-(n-endpoint_frames))/endpoint_frames;t=t*t*(3-2*t)
  for side in ['Left','Right']:
   turn_targets[i][side]=turn_targets[i][side].lerp(ending[side],t)
   turn_rotations[i][side]=turn_rotations[i][side].slerp(ending_rotations[side],t)
 poses[name[:-1]+'R']=[mirror(p) for p in turn_seq]
 target_tracks[name]=turn_targets
 rotation_tracks[name]=turn_rotations
# Preserve every source sample at 60 Hz. No duration compression.
goal_tracks={};rotation_corrections={};convert=Quaternion((1,0,0),-math.pi/2)
for name,seq in target_tracks.items():
 count=len(seq)-1;end=count;rows=[];corrections=[]
 for i in range(count+1):
  f=end*i/count;j=int(f);row={};qs={};setpose(poses[name][i])
  for side in ['Left','Right']:
   v=seq[j][side].lerp(seq[min(j+1,end)][side],f-j)
   row[side]=[v.x,v.z,-v.y]
   q=rotation_tracks[name][j][side].slerp(rotation_tracks[name][min(j+1,end)][side],f-j)
   current=(rig.matrix_world@rig.pose.bones[side+'Foot'].matrix).to_quaternion()
   delta=convert@(q@current.inverted())@convert.inverted();qs[side]=[delta.x,delta.y,delta.z,delta.w]
  rows.append(row)
  corrections.append(qs)
 goal_tracks[name]=rows
 rotation_corrections[name]=corrections
 goal_tracks[name[:-1]+'R']=[{s:[-p[0],p[1],p[2]] for s,p in [('Left',r['Right']),('Right',r['Left'])]} for r in rows]
 rotation_corrections[name[:-1]+'R']=[{s:[q[0],-q[1],-q[2],q[3]] for s,q in [('Left',r['Right']),('Right',r['Left'])]} for r in corrections]
(ROOT/'source/retargeting/turn_foot_targets.json').write_text(json.dumps({'fps':60,'method':'Captured foot paths with native pose-blend entry stance calibration and walking endpoint; targets for standard TwoBoneIK3D','clips':goal_tracks,'rotation_corrections':rotation_corrections},indent=2)+'\n')
# Export only these fifteen actions. Every action has dense native TRS keys.
for name,seq in poses.items():
 action=bpy.data.actions.new(name);action.use_fake_user=True;rig.animation_data.action=action
 for frame,p in enumerate(seq):
  setpose(p)
  for b in rig.pose.bones:
   for path in ('location','rotation_quaternion','scale'):b.keyframe_insert(data_path=path,frame=frame,group=b.name)
 print('SYMMETRIC',name,len(seq),'frames',flush=True)
 for slot in action.slots:
  for layer in action.layers:
   for strip in layer.strips:
    bag=strip.channelbag(slot)
    if bag:
     for fc in bag.fcurves:
      for kp in fc.keyframe_points:kp.interpolation='LINEAR'
assert len(bpy.data.actions)==15
rig.animation_data.action=bpy.data.actions['Idle']
rig.animation_data.action_slot=rig.animation_data.action.slots[0]
bpy.context.scene.frame_set(0)
bpy.ops.object.mode_set(mode='OBJECT')
sys.path.insert(0,str(ROOT/'tools'))
from mesh_cleanup import clean_midline
clean_midline(next(o for o in bpy.context.scene.objects if o.type=='MESH'))
bpy.ops.object.select_all(action='SELECT')
rig['license']='Geometry CC0-1.0; 100STYLE motion CC-BY-4.0; Quaternius relaxed fingers CC0-1.0.'
rig['instructions']='15 baked 60 Hz actions. Idle opens upright. Root stores horizontal travel and yaw. MPFB is not required.'
for f in ('CREDITS.md','licenses/CC-BY-4.0.txt','licenses/CC0-1.0.txt'):
 t=bpy.data.texts.new(f.rsplit('/',1)[-1]);t.write((ROOT/'addons/godot_100style/assets'/f).read_text())
bpy.context.scene.unit_settings.system='METRIC'
bpy.context.scene.frame_start=0;bpy.context.scene.frame_end=max(len(s)-1 for s in poses.values())
for area in bpy.context.screen.areas:
 if area.type=='VIEW_3D':
  area.spaces.active.region_3d.view_distance=3.2;area.spaces.active.region_3d.view_location=(0,0,.9)
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'source/character.blend'))
bpy.ops.export_scene.gltf(filepath=str(ROOT/'addons/godot_100style/assets/gray_humanoid.glb'),export_format='GLB',
 use_selection=True,export_animations=True,export_animation_mode='ACTIONS',export_frame_range=False,
 export_force_sampling=True,export_bake_animation=True,export_skins=True,export_yup=True)
import shutil
shutil.copyfile(ROOT/'addons/godot_100style/assets/gray_humanoid.glb',ROOT/'source/retargeting/symmetric.glb')
(ROOT/'source/retargeting/symmetry_build.json').write_text(json.dumps({'fps':60,'source_to_target_scale':ratio,
 'turn_exit_walk_phase':turn_walk_phase,
 'method':'Blender Pose Copy/Paste Flipped; quaternion midpoint; mirrored half cycles and paired actions',
 'reference_pose_offsets':reference_offsets,'turn_translation':'Captured stepping X/Z retained; native root motion drives collision movement',
 'idle_reference_edit':'Native Godot TwoBoneIK3D during retargeting: ankles 0.10m forward under pelvis; pelvis raised 0.005m; flatten plantar marker pitch; Spine +2.5 degrees. Shared Idle and action endpoints.',
 'start_stop_translation':'Captured forward Z retained; lateral root X removed for every sample',
 'turn_entry_stance':'Native BVH ankle displacement aligned to Idle at frame zero. Turn90 forward displacement scaled 2x; orientation entry fades over lead swing 0-50% and following swing 50-95%. Turn180 retains source travel; stance-width offsets rotate with each captured foot heading, with common translation retained, and orientation entry fades over first 20%. Root endpoint aligned to supporting lead foot; last 16 source frames blend root/ankles together into Walk endpoint. Godot TwoBoneIK3D applies targets.',
 'Turn180_upper_body':'Idle torso through frame 16, pose blend to captured torso over frames 16-32. Both turns use the existing Walk shoulder/arm/hand cycle at phase 0.45..1.45 with a 16-frame Idle entry; the captured arm flourish is excluded.',
 'StopJog_upper_body':'Native pose blend to Idle from frame 8 to 24; excludes capture-calibration arm raise, preserves captured legs',
 'turn_composition':'Turn90: Neutral_FW 6128..6224 (mirrored) lead-side forward step followed by the other foot; 8-frame blend into opposite-foot-forward Walk, without returning to Idle. Turn180: independent Neutral_FW 7588..7672 capture, curved root trajectory. Both turns retain source timing at 60 Hz; no quarter-turn repetition or duration compression. Foot reference yaw 22 degrees, hip abduction 3 degrees. Native IK aligns body yaw between foot directions, retaining captured foot targets.',
 'clips':{n:{'frames':len(s),'length':(len(s)-1)/60,'loop':n in ('Idle','Walk','Jog')} for n,s in poses.items()}},indent=2)+'\n')
sys.stdout.flush();os._exit(0)
