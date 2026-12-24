"""Static final-GLB checks in Blender, independent of the runtime controller."""
from pathlib import Path
import bpy,json,math,hashlib,os,sys
from mathutils import Matrix,Vector
R=Path(__file__).resolve().parents[1]
def main():
 bpy.ops.wm.read_factory_settings(use_empty=True);bpy.context.scene.render.fps=60
 bpy.ops.import_scene.gltf(filepath=str(R/'addons/godot_100style/assets/gray_humanoid.glb'))
 rig=next(o for o in bpy.context.scene.objects if o.type=='ARMATURE')
 for track in rig.animation_data.nla_tracks:track.mute=True
 rest={b.name:rig.matrix_world@b.bone.matrix_local for b in rig.pose.bones}
 limits=json.loads((R/'tests/pose_limits.json').read_text());motion=json.loads((R/'addons/godot_100style/assets/motion_data.json').read_text())
 metrics={};failures=[];checks={}
 def check(name,ok,value):
  checks[name]={'pass':bool(ok),'value':value}
  if not ok:failures.append(name)
 manifest=json.loads((R/'addons/godot_100style/assets/asset_manifest.json').read_text())
 check('bundle_hashes_current',manifest['glb_sha256']==hashlib.sha256((R/'addons/godot_100style/assets/gray_humanoid.glb').read_bytes()).hexdigest() and manifest['motion_data_sha256']==hashlib.sha256((R/'addons/godot_100style/assets/motion_data.json').read_bytes()).hexdigest(),'GLB + contact metadata match the asset manifest')
 def pose(name,frame,remove_root=True):
  a=bpy.data.actions[name];rig.animation_data.action=a
  if a.slots:rig.animation_data.action_slot=a.slots[0]
  bpy.context.scene.frame_set(int(frame),subframe=frame-int(frame))
  if remove_root:rig.pose.bones['Root'].matrix_basis=Matrix.Identity(4)
  bpy.context.view_layer.update()
  return {b.name:rig.matrix_world@b.matrix for b in rig.pose.bones}
 def markers(p,side):
  foot=rest[side+'Foot'].translation;toe=rest[side+'Toes'].translation
  heel=p[side+'Foot']@rest[side+'Foot'].inverted()@Vector((foot.x,foot.y+.025,.012))
  tip=p[side+'Toes']@rest[side+'Toes'].inverted()@Vector((toe.x,toe.y-.04,.012))
  return heel,tip
 for name in ['Idle','Walk','Jog']:
  n=round(motion['clips'][name]['length']*60);leans=[];yaws=[];laterals=[];coverage={'Left':0,'Right':0}
  for i in range(n+1):
   p=pose(name,float(i));axis=p['Neck'].translation-p['Hips'].translation
   leans.append(math.degrees(math.acos(max(-1,min(1,axis.normalized().z)))))
   for side,sign in [('Left',1),('Right',-1)]:
    if name=='Idle' or motion['clips'][name]['contacts'][side][i]<.5:continue
    coverage[side]+=1
    heel,tip=markers(p,side)
    v=tip-heel;yaws.append(sign*math.degrees(math.atan2(v.x,-v.y)))
    laterals.append(sign*(heel.x-p['Hips'].translation.x))
  m={'trunk_mean_degrees':sum(leans)/len(leans),'trunk_max_degrees':max(leans)}
  check(name+'_trunk',max(leans)<=limits[name]['trunk_max_degrees'],max(leans))
  if name!='Idle':
   check(name+'_contact_coverage',min(coverage.values())>=4,coverage)
   m['support_samples_by_side']=coverage
  if yaws:
   m.update(support_foot_outward_min_degrees=min(yaws),support_foot_outward_mean_degrees=sum(yaws)/len(yaws),support_foot_outward_max_degrees=max(yaws),support_heel_lateral_min_m=min(laterals))
   check(name+'_foot_progression',min(yaws)>=limits[name]['support_foot_outward_min_degrees'] and sum(yaws)/len(yaws)>=limits[name]['support_foot_outward_mean_min_degrees'] and max(yaws)<=limits[name]['support_foot_outward_max_degrees'],m)
   check(name+'_support_not_crossed',min(laterals)>=limits[name]['support_heel_lateral_min_m'],min(laterals))
  metrics[name]=m
 # A vertical trunk alone missed a body pitched forward over feet placed far
 # behind the pelvis. Check the complete standing silhouette and both knees.
 p=pose('Idle',0.)
 ankles=(p['LeftFoot'].translation+p['RightFoot'].translation)*.5
 offset=abs(p['Hips'].translation.y-ankles.y)
 axis=p['Head'].translation-ankles
 lean=math.degrees(math.atan2(abs(axis.y),axis.z))
 knees=[]
 for side in ['Left','Right']:
  upper=p[side+'UpperLeg'].translation;knee=p[side+'LowerLeg'].translation;foot=p[side+'Foot'].translation
  knees.append(math.degrees((knee-upper).angle(foot-knee)))
 check('Idle_feet_under_pelvis',offset<=limits['Idle']['ankle_hips_forward_max_m'],offset)
 check('Idle_whole_body_upright',lean<=limits['Idle']['ankle_head_lean_max_degrees'],lean)
 check('Idle_knees_relaxed',max(knees)<=limits['Idle']['knee_flexion_max_degrees'],knees)
 metrics['Idle'].update(ankle_hips_forward_m=offset,ankle_head_lean_degrees=lean,knee_flexion_degrees=knees)
 for name in ['Turn90L','Turn90R','Turn180L','Turn180R']:
  n=round(motion['clips'][name]['length']*60);start=None;distance=0.
  for i in range(n+1):
   p=pose(name,float(i),False)['Root'].translation
   if start is None:start=p.copy()
   distance=max(distance,(p-start).length)
  quarters=2 if '180' in name else 1
  check(name+'_stepping_travel',limits['turn_quarter_travel_min_m']<=distance<=quarters*limits['turn_quarter_travel_max_m'],distance)
  rows=motion['clips'][name]['samples'];sign=1 if name.endswith('L') else -1
  yaw=[r['root_yaw']*sign for r in rows]
  # At exactly pi, the equivalent quaternion may be represented as -pi.
  for i in range(1,len(yaw)):
   while yaw[i]-yaw[i-1]<-math.pi:yaw[i]+=math.tau
   while yaw[i]-yaw[i-1]>math.pi:yaw[i]-=math.tau
  backwards=max(0,max(a-b for a,b in zip(yaw,yaw[1:])))
  check(name+'_yaw_does_not_reverse',math.degrees(backwards)<=limits['turn_yaw_reverse_max_degrees'],math.degrees(backwards))
  angles=[];lateral=[];foot_headings={'Left':[],'Right':[]}
  for i in range(n+1):
   p=pose(name,float(i))
   for side,sign in [('Left',1),('Right',-1)]:
    heel,tip=markers(p,side);v=tip-heel
    angles.append(sign*math.degrees(math.atan2(v.x,-v.y)))
    lateral.append(sign*(heel.x-p['Hips'].translation.x))
   p=pose(name,float(i),False)
   for side in foot_headings:
    heel,tip=markers(p,side);v=tip-heel
    foot_headings[side].append(math.atan2(v.x,-v.y))
  check(name+'_feet_never_inward',min(angles)>=limits['turn_foot_outward_min_degrees'],min(angles))
  check(name+'_feet_never_cross',min(lateral)>=limits['turn_heel_lateral_min_m'],min(lateral))
  lead='Left' if name.endswith('L') else 'Right';trail='Right' if lead=='Left' else 'Left';turn_sign=1 if lead=='Left' else -1
  pairs=[];quarter=n
  for start in range(0,n,quarter):
   onset={}
   for side in foot_headings:
    baseline=foot_headings[side][start]
    onset[side]=next((i-start for i in range(start,min(n,start+quarter)+1) if turn_sign*((foot_headings[side][i]-baseline+math.pi)%math.tau-math.pi)>math.radians(15)),None)
   pairs.append(onset)
  check(name+'_lead_foot_first',all(p[lead] is not None and p[trail] is not None and p[lead]<p[trail] for p in pairs),pairs)
  # A rotating planted foot passed the old angular-onset test. The leading
  # ankle must actually advance during the first swing, without a backstep.
  opening=[pose(name,float(i),False)[lead+'Foot'].translation for i in range(quarter//2+1)]
  forward=[-(p.y-opening[0].y) for p in opening]
  lift=max(p.z-opening[0].z for p in opening)
  if '90' in name:
   check(name+'_lead_steps_forward',max(forward)>=limits['turn_lead_forward_min_m'] and min(forward)>=-limits['turn_lead_backward_max_m'] and lift>=.01,{'forward_max_m':max(forward),'backward_max_m':-min(forward),'lift_m':lift})
  else:
   horizontal=max(Vector((p.x-opening[0].x,p.y-opening[0].y)).length for p in opening)
   check(name+'_lead_opens_half_turn',horizontal>=.10 and lift>=.01,{'horizontal_displacement_m':horizontal,'lift_m':lift})
  # The following foot should finish its forward step, not step out and
  # retract to an unrelated standing endpoint. Check each quarter's tail
  # along its final heading in world space, independent of root travel.
  retractions=[]
  for end in [n]:
   heading=Matrix.Rotation(turn_sign*math.pi*(1 if '180' in name else .5),3,'Z')@Vector((0,-1,0))
   path=[pose(name,float(i),False)[trail+'Foot'].translation.dot(heading) for i in range(end-quarter//3,end+1)]
   retractions.append(max(path)-path[-1])
  check(name+'_following_foot_does_not_retract',max(retractions)<=limits['turn_following_retraction_max_m'],retractions)
  metrics[name]={'foot_outward_min_degrees':min(angles),'heel_lateral_min_m':min(lateral),'step_onsets_frames':pairs}
  # Sparse panorama poses missed a one-frame 20 cm knee flip. Evaluate every
  # final frame, including the entry and exit, before any runtime IK.
  paths={b:[] for b in ['LeftLowerLeg','RightLowerLeg','LeftFoot','RightFoot','LeftHand','RightHand']}
  for i in range(n+1):
   p=pose(name,float(i),False)
   for bone,path in paths.items():
    point=p[bone].translation
    path.append(p['Chest'].inverted()@point if bone.endswith('Hand') else point.copy())
  def step(path):return max((b-a).length for a,b in zip(path,path[1:]))
  def second(path):return max((path[i+1]-2*path[i]+path[i-1]).length for i in range(1,len(path)-1))
  temporal={'knee_step_m':max(step(paths[s+'LowerLeg']) for s in ['Left','Right']),
   'knee_second_difference_m':max(second(paths[s+'LowerLeg']) for s in ['Left','Right']),
   'ankle_second_difference_m':max(second(paths[s+'Foot']) for s in ['Left','Right']),
   'hand_chest_speed_m_s':max(step(paths[s+'Hand'])*60 for s in ['Left','Right'])}
  for key,limit in [('knee_step_m','turn_knee_frame_step_max_m'),('knee_second_difference_m','turn_knee_second_difference_max_m'),('ankle_second_difference_m','turn_ankle_second_difference_max_m'),('hand_chest_speed_m_s','turn_hand_chest_speed_max_m_s')]:
   check(name+'_'+key,temporal[key]<=limits[limit],temporal[key])
  metrics[name]['temporal']=temporal
 # Prevent either build-time retiming or a return to repeated 90-degree clips.
 selection=json.loads((R/'source/mocap_selection.json').read_text())
 for name in ['Turn90L','Turn180L']:
  check(name+'_capture_cadence',abs(motion['clips'][name]['length']-selection[name]['length_s'])<1/120,{'final_s':motion['clips'][name]['length'],'source_s':selection[name]['length_s']})
 quarter_source=(selection['Turn90L']['file'],selection['Turn90L']['first_frame_0_based'],selection['Turn90L']['last_frame_0_based'])
 half_source=(selection['Turn180L']['file'],selection['Turn180L']['first_frame_0_based'],selection['Turn180L']['last_frame_0_based'])
 check('Turn180_independent_capture',quarter_source!=half_source,{'quarter':quarter_source,'half':half_source})
 for name,clip in motion['clips'].items():
  if not name.startswith(('Start','Stop')):continue
  # Read evaluated GLB transforms, so stale contact metadata cannot conceal
  # an accidentally lateral or still-moving stopping clip.
  n=round(clip['length']*60);path=[pose(name,float(i),False)['Root'].translation for i in range(n+1)]
  lateral=max(abs(p.x-path[0].x) for p in path)
  check(name+'_root_forward_only',lateral<=limits['forward_action_root_lateral_max_m'],lateral)
  if name.startswith('Stop'):
   tail=max((p-path[-1]).length for p in path[-13:])
   check(name+'_braking_tail_settles',tail<=limits['stop_final_0_2s_travel_max_m'],tail)
 for name,clip in motion['clips'].items():
  peak=0.
  for i in range(round(clip['length']*60)+1):
   p=pose(name,float(i));axis=(p['Neck'].translation-p['Hips'].translation).normalized()
   for side in ['Left','Right']:
    arm=(p[side+'LowerArm'].translation-p[side+'UpperArm'].translation).normalized()
    peak=max(peak,math.degrees(arm.angle(-axis)))
  check(name+'_no_calibration_arm_raise',peak<=limits['all_clips_upper_arm_elevation_max_degrees'],peak)
 report={'status':'pass' if not failures else 'fail','failures':failures,'checks':checks,'metrics':metrics,
  'asset_sha256':hashlib.sha256((R/'addons/godot_100style/assets/gray_humanoid.glb').read_bytes()).hexdigest(),
  'limits_sha256':hashlib.sha256((R/'tests/pose_limits.json').read_bytes()).hexdigest(),
  'method':'Static Blender evaluation of delivered GLB at 60 Hz, root removed for posture. Rest-space plantar markers deformed by foot/toe matrices, same definition as metadata. No gameplay or force measurement.'}
 (R/'reports/pose_validation.json').write_text(json.dumps(report,indent=2)+'\n')
 print('POSE CONTRACT',report['status'],failures,metrics,flush=True)
 return 0 if not failures else 1
try:result=main()
except Exception:
 import traceback;traceback.print_exc();result=1
sys.stdout.flush();sys.stderr.flush();os._exit(result)
