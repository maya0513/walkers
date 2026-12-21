"""Trim existing 100STYLE captures using Blender's native BVH/glTF I/O.
No gait or joint solver. Root trajectories are saved for native Godot Root Motion.
"""
from pathlib import Path
import json, math, os, sys
import bpy
import numpy as np
from mathutils import Matrix,Vector

ROOT=Path(__file__).resolve().parents[1]
SOURCE=ROOT/'source/third_party/100style'
OUT=ROOT/'source/retargeting/input'
# Source frame indices (0 based, original 60 Hz). Pairs are made after retargeting.
SPECS={
 'Idle':('Neutral_ID.bvh',1050,1051,True),
 'Walk':('Neutral_FW.bvh',530,610,True),
 'Jog':('Neutral_FR.bvh',502,548,True),
 'StartWalkL':('Neutral_FW.bvh',260,342,False),
 'StopWalkL':('Neutral_FW.bvh',5860,5926,False),
 'StartJogL':('Neutral_FR.bvh',300,372,False),
 # Forward running deceleration. The calibration arm raise at the end is
 # excluded with a native upper-body pose blend in symmetrize_asset.py.
 'StopJogL':('Neutral_FR.bvh',4238,4310,False),
 # Lead-side stepping turn, followed by the other foot continuing forward.
 # 5932..6006 pivoted on the lead foot, then pulled the other foot back.
 'Turn90L':('Neutral_FW.bvh',6128,6224,False),
 # Independent captured half turn: remove the preceding standing pause,
 # retain the original two-step cadence and curved root trajectory.
 'Turn180L':('Neutral_FW.bvh',7588,7672,False),
}

def wrap(v):return (v+180)%360-180

def import_crop(header,crop,name):
 p=ROOT/'.cache'/f'{name}.bvh'
 p.write_text(header+'MOTION\nFrames: '+str(len(crop))+'\nFrame Time: 0.0166666667\n'+
  '\n'.join(' '.join(f'{v:.7f}' for v in row) for row in crop)+'\n')
 bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
 for a in list(bpy.data.actions):bpy.data.actions.remove(a)
 bpy.ops.import_anim.bvh(filepath=str(p),global_scale=.01,axis_forward='-Z',axis_up='Y',frame_start=0)
 return bpy.context.object

bpy.ops.preferences.addon_enable(module='io_anim_bvh')
report={}
for name,(filename,first,last,loop) in SPECS.items():
 header,motion=(SOURCE/filename).read_text().split('MOTION')
 d=np.array([np.fromstring(l,sep=' ') for l in motion.strip().splitlines()[2:] if l.strip()])
 crop=d[first:last+1].copy();n=len(crop)-1
 yaw=np.unwrap(np.radians(crop[:,3]));heading=float(np.mean(yaw))
 turn=name.startswith('Turn')
 if turn:heading=float(yaw[0])
 c,s=np.cos(heading),np.sin(heading)
 raw=crop[:,[0,2]]-crop[0,[0,2]]
 path=np.column_stack([c*raw[:,0]-s*raw[:,1],s*raw[:,0]+c*raw[:,1]])/100
 crop[:,3]=wrap(crop[:,3]-np.degrees(heading))
 roots=np.zeros((n+1,4))
 neck=0.
 if name not in ('Idle','Walk'):
  neck=float(np.clip(np.mean(crop[:,[4,7,10,13,16,19,22]].sum(axis=1))-22,0,20))
  crop[:,19]-=neck
 phase=0
 mirror_input=False
 if name=='Idle':
  # A frozen capture still has a world-space starting position. Idle must
  # share the collision origin and the start/stop endpoint reference.
  crop[:,0]=0;crop[:,2]=0
  crop=np.repeat(crop[:1],121,axis=0);roots=np.zeros((121,4));n=120
 elif loop:
  distance=float(np.linalg.norm(path[-1]));roots[:,2]=np.linspace(0,distance,n+1)
  # Keep measured cyclic pelvis translation, remove only net travel.
  residual=path-np.linspace(0,1,n+1)[:,None]*path[-1]
  crop[:,0]=residual[:,0]*100;crop[:,2]=residual[:,1]*100
 else:
  crop[:,0]=0;crop[:,2]=0
  roots[:,0]=path[:,0];roots[:,2]=path[:,1]
  if turn:
   root_yaw=yaw-yaw[0]
   # Existing capture heading is the root rotation; local gait stays relative.
   crop[:,3]=0
   roots[:,3]=root_yaw
   # L is positive local yaw. Native Blender mirroring creates the R variant.
   if roots[-1,3]<0:
    roots[:,0]*=-1;roots[:,3]*=-1
    # Mirroring the full pose is deferred to Blender's Paste Pose Flipped.
    mirror_input=True
   else:mirror_input=False
  else:mirror_input=False
 if loop and name!='Idle':
  rig=import_crop(header,crop,name)
  foot=[]
  for frame in range(n):
   bpy.context.scene.frame_set(frame);foot.append(rig.pose.bones['LeftAnkle'].head.y)
  phase=int(np.argmin(foot))
  crop=np.roll(crop[:-1],-phase,axis=0);crop=np.concatenate([crop,crop[:1]],axis=0)
  for k in range(5):
   t=(k+1)/5;idx=-5+k
   crop[idx,:3]=crop[idx,:3]*(1-t)+crop[0,:3]*t
   crop[idx,3:]+=wrap(crop[0,3:]-crop[idx,3:])*t
 rig=import_crop(header,crop,name);rig.name='Mocap';rig.animation_data.action.name=name
 turn_feet=[]
 if turn:
  # Preserve the source ankle trajectories through native BVH evaluation.
  # Rotation-only humanoid retargeting can turn a different rest-leg offset
  # into an unwanted backward ankle arc. These positional goals let standard
  # TwoBoneIK3D preserve the actual recorded step on the target proportions.
  for frame in range(n+1):
   bpy.context.scene.frame_set(frame);bpy.context.view_layer.update();feet={}
   row=roots[frame];sign=-1 if mirror_input else 1
   transform=Matrix.Translation(Vector((row[0]*sign,-row[2],0)))@Matrix.Rotation(row[3]*sign,4,'Z')
   for side in ['Left','Right']:
    v=transform@rig.pose.bones[side+'Ankle'].head
    if mirror_input:v.x=-v.x
    feet[('Right' if side=='Left' else 'Left') if mirror_input else side]=list(v)
   turn_feet.append(feet)
 if name.startswith(('Start','Stop')):
  # L joins the loop's left-foot-forward phase. Use the captured opposite
  # side when necessary, via the same native flipped-paste stage as the pairs.
  bpy.context.scene.frame_set(n if name.startswith('Start') else 0)
  mirror_input=rig.pose.bones['LeftAnkle'].head.y>rig.pose.bones['RightAnkle'].head.y
  if mirror_input:roots[:,0]*=-1
 bpy.context.scene.frame_set(0)
 # Skeleton-only glTF needs a Skin for the native Godot importer.
 mesh=bpy.data.meshes.new('ReferenceMarker');mesh.from_pydata([(0,0,0),(.001,0,0),(0,.001,0)],[],[(0,1,2)])
 marker=bpy.data.objects.new('ReferenceMarker',mesh);bpy.context.collection.objects.link(marker);marker.parent=rig
 marker.vertex_groups.new(name='Hips').add([0,1,2],1.,'REPLACE')
 mod=marker.modifiers.new('Armature','ARMATURE');mod.object=rig;marker.select_set(True)
 bpy.context.scene.render.fps=60;bpy.context.scene.frame_start=0;bpy.context.scene.frame_end=n
 bpy.ops.export_scene.gltf(filepath=str(OUT/f'mocap_{name.lower()}.glb'),export_format='GLB',use_selection=True,
  export_animations=True,export_animation_mode='ACTIONS',export_frame_range=True,export_force_sampling=True,
  export_bake_animation=True,export_skins=True,export_yup=True)
 report[name]={'file':filename,'first_frame_0_based':first,'last_frame_0_based':last,'loop':loop,
  'length_s':n/60,'phase_offset_frames':phase,'seam_frames':5 if loop and name!='Idle' else 0,
  'neck_reference_pitch_correction_degrees':neck,'heading_removed_degrees':np.degrees(heading),
  'root_samples_m_rad':roots.tolist(),'mirror_input':bool(mirror_input),
  'measured_speed_m_s':float(roots[-1,2]/(n/60)) if name in ('Walk','Jog') else 0.}
 if turn:report[name]['source_ankles_m_blender_z_up']=turn_feet
 if name=='Turn180L':report[name]['final_composition']={'method':'Independent captured half turn; original 60 Hz cadence; no repeated quarter turn'}
 print('PREPARED',name,n+1,'frames',flush=True)
(ROOT/'source/mocap_selection.json').write_text(json.dumps(report,indent=2)+'\n')
sys.stdout.flush();os._exit(0)
