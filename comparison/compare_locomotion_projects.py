"""Read-only comparison of two delivered GLBs, evaluated by Blender 5.3.1.

Measures actual imported bone poses, not authoring IK targets. Speeds and
durations are reported separately; differing native speeds are never hidden
by retiming the reference. No reference animation is copied to production.
"""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import sys

import bpy
from mathutils import Matrix,Vector

ROOT=Path(__file__).resolve().parents[1]
PROCEDURAL=ROOT/'implementations/procedural'
CAPTURED=ROOT/'implementations/captured-motion'


def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()


def angle(a,b):
    return math.degrees(a.angle(b)) if min(a.length,b.length)>1e-8 else 0.


def span(values):return {'min':min(values),'max':max(values),'range':max(values)-min(values)}


def inspect(root,reference):
    asset=root/('addons/walkers2/assets/gray_humanoid.glb' if reference else 'addons/walkers/assets/humanoid.glb')
    meta=root/('addons/walkers2/assets/motion_data.json' if reference else 'addons/walkers/assets/motions.json')
    info=json.loads(meta.read_text())
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps=60
    bpy.ops.import_scene.gltf(filepath=str(asset))
    rig=next(o for o in bpy.context.scene.objects if o.type=='ARMATURE')
    rig.animation_data_create()
    for track in rig.animation_data.nla_tracks:track.mute=True
    result={'asset':str(asset),'glb_sha256':sha(asset),'metadata_sha256':sha(meta),'bone_count':len(rig.data.bones),'clips':{}}
    for name in ('Idle','Walk','Jog'):
        action=next(a for a in bpy.data.actions if a.name==name or a.name.endswith('|'+name))
        rig.animation_data.action=None
        for bone in rig.pose.bones:bone.matrix_basis=Matrix.Identity(4)
        rig.animation_data.action=action
        start,end=action.frame_range
        duration=info['clips'][name]['length' if reference else 'duration']
        speed=info['clips'][name].get('ground_speed_m_s' if reference else 'nominal_speed',0.)
        count=max(1,round(duration*60))
        measures={k:[] for k in ('trunk_lean_degrees','left_knee_degrees','right_knee_degrees','left_elbow_degrees','right_elbow_degrees','head_height_m','hips_height_m')}
        trajectories={n:[] for n in ('Hips','LeftFoot','LeftLowerLeg','LeftHand')}
        for i in range(count):
            frame=start+(end-start)*i/count
            bpy.context.scene.frame_set(math.floor(frame),subframe=frame%1)
            bpy.context.view_layer.update()
            p={b.name:rig.matrix_world@b.matrix.translation for b in rig.pose.bones}
            origin=p.get('Root',Vector()).copy();origin.z=0.
            for side in ('Left','Right'):
                h,k,a=[p[side+n] for n in ('UpperLeg','LowerLeg','Foot')]
                measures[side.lower()+'_knee_degrees'].append(angle(k-h,a-k))
                s,e,w=[p[side+n] for n in ('UpperArm','LowerArm','Hand')]
                measures[side.lower()+'_elbow_degrees'].append(angle(e-s,w-e))
            measures['trunk_lean_degrees'].append(angle(p['Neck']-p['Hips'],Vector((0,0,1))))
            measures['head_height_m'].append(p['Head'].z)
            measures['hips_height_m'].append(p['Hips'].z)
            for bone in trajectories:trajectories[bone].append(p[bone]-origin)
        metric={key:span(values) for key,values in measures.items()}
        dt=duration/count
        joint_timing={}
        if name!='Idle':
            for side in ('left','right'):
                angles=measures[side+'_knee_degrees']
                velocities=[(angles[(i+1)%count]-angles[i])/dt for i in range(count)]
                maximum=max(range(count),key=lambda i:abs(velocities[i]))
                joint_timing[side+'_knee']={'maximum_adjacent_angular_speed_degrees_per_second':abs(velocities[maximum]),
                    'maximum_speed_phase':maximum/count,
                    'method':'native-frame geometric knee-angle differences, duplicate endpoint excluded; not anatomical angular velocity or an acceptance verdict'}
        smoothness={}
        for bone,positions in trajectories.items():
            if name=='Idle':continue
            velocities=[(positions[(i+1)%count]-positions[i])/dt for i in range(count)]
            changes=[(velocities[(i+1)%count]-velocities[i]).length for i in range(count)]
            smoothness[bone]={'max_adjacent_velocity_change_mps':max(changes),'rms_adjacent_velocity_change_mps':math.sqrt(sum(v*v for v in changes)/count),
                'maximum_change_phase':changes.index(max(changes))/count}
        result['clips'][name]={'duration_seconds':duration,'native_speed_mps':speed,'cadence_steps_per_minute':120/duration if name!='Idle' else None,
            'step_length_m':speed*duration/2 if name!='Idle' else 0.,'samples':count,'pose_ranges':metric,
            'cyclic_in_place_smoothness':smoothness,'cyclic_joint_timing':joint_timing}
    if sha(asset)!=result['glb_sha256'] or sha(meta)!=result['metadata_sha256']:
        raise RuntimeError('Compared input changed during evaluation')
    return result


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--reference-root',type=Path,default=CAPTURED)
    p.add_argument('--output',type=Path,default=ROOT/'comparison/walkers2_comparison.json')
    args=p.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    report={'status':'measured_comparison_not_acceptance','blender':bpy.app.version_string,
        'method':'independently import final GLBs; sample actual FK at native 60Hz; world Z up; Root horizontal translation removed only for in-place smoothness; terminal duplicate excluded',
        'limits':['Different native speeds, step lengths, models and source phases; this is not a controlled same-speed biomechanical experiment.',
                  'No root/ground-force model or foot-contact labels are used to declare naturalness. No reference poses or animation tracks are exported.',
                  'Local reference snapshot matches its own asset manifest; GitHub connector returned 404, so remote HEAD is unverified.'],
        'reference_attribution':'100STYLE — Ian Mason, Sebastian Starke, Taku Komura; CC BY 4.0; processed for Walkers2. Reference motions are comparison-only; Walkers CC0 assets are not replaced.'}
    report['walkers']=inspect(PROCEDURAL,False)
    report['walkers2']=inspect(args.reference_root,True)
    manifest=json.loads((args.reference_root/'addons/walkers2/assets/asset_manifest.json').read_text())
    if manifest['glb_sha256']!=report['walkers2']['glb_sha256']:raise RuntimeError('Reference GLB differs from reference manifest')
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(report,indent=2,ensure_ascii=False)+'\n')
    print('LOCOMOTION_COMPARISON '+str(args.output),flush=True)
    os._exit(0)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
