"""Compare the fast offline model to the existing Blender/mathutils author.

blender -b source/character.blend --python tools/validate_coupled_body.py
No character or Action is replaced. Physical naturalness is a separate test.
"""
import hashlib
import json
import os
from pathlib import Path
import sys
import time
import bpy
import numpy as np

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
import build_character as build
from motion_authoring import Author,DURATIONS
from coupled_body import CoupledBody,mechanics
from body_dynamics import center_of_mass,angular_momentum,MODEL_VERSION


def main():
    rig,body=bpy.data.objects['Humanoid'],bpy.data.objects['Humanoid_CC0']
    names=set(build.NAMES.values())
    rest={b.name:b.matrix_local.copy() for b in rig.data.bones if b.name in names}
    build.DESC={b.name:[c.name for c in b.children_recursive if c.name in rest] for b in rig.data.bones}
    seeds=json.loads((ROOT/'source/locomotion_solution.json').read_text())
    author=Author(rest,body,build.solve_leg,build.aim,build.world_rotate,seed_solutions=seeds)
    results={}
    for name in ('Walk','Jog'):
        model=CoupledBody(author,name)
        phases=np.arange(round(DURATIONS[name]*60))/round(DURATIONS[name]*60)
        # Include arbitrary body rotations/arm variations to catch fixed-pose
        # agreement that fails once a whole-body optimizer changes the torso.
        torso=np.c_[.035*np.sin(2*np.pi*phases),.025*np.cos(2*np.pi*phases),.04*np.sin(4*np.pi*phases)]
        from periodic_support import periodic_curve
        author.torso_curves[name]=periodic_curve(torso)
        root=np.asarray([author.root_curves[name](p) for p in phases])
        targets=[];angles=[];arms=[]
        for phase in phases:
            targets.append([list(author.foot(name,s,(phase+offset)%1)[0]) for s,offset in (('Left',0.),('Right',.5))])
            angles.append([author.foot_angles(name,(phase+offset)%1) for offset in (0.,.5)])
            gain,lag=author.arm_parameters[name]
            arm=np.asarray([author.body_tracks[name,'arm']((phase+offset+lag)%1) for offset in (0.,.5)])
            arm[:,0]*=gain;arms.append(arm)
        start=time.perf_counter()
        reference=[author.pose(name,float(p))[0] for p in phases]
        blender_seconds=time.perf_counter()-start
        start=time.perf_counter()
        fast=model.evaluate(phases,root,torso,np.asarray(arms),np.asarray(targets),np.asarray(angles),return_skin=True)
        vector_seconds=time.perf_counter()-start
        mass_joints=('Hips','Neck','Head',*[s+n for s in ('Left','Right') for n in ('UpperLeg','LowerLeg','Foot','Toes','UpperArm','LowerArm','Hand','MiddleProximal')])
        position_errors={n:float(np.max(np.linalg.norm(fast['positions'][n]-np.asarray([list(p[n].translation) for p in reference]),axis=1))) for n in mass_joints}
        skin_errors={side:float(np.max(np.linalg.norm(fast['skin'][j]-np.asarray([author.skinned_sole(p,side) for p in reference]),axis=2))) for j,side in enumerate(('Left','Right'))}
        com,momentum=mechanics(fast['positions'],DURATIONS[name]/len(phases))
        reference_positions=[{n:np.asarray(m.translation,dtype=float) for n,m in p.items()} for p in reference]
        com_reference=np.asarray([center_of_mass(p) for p in reference_positions])
        momentum_reference=angular_momentum(reference_positions,DURATIONS[name]/len(phases))
        com_error=float(np.linalg.norm(com-com_reference,axis=1).max())
        momentum_error=float(np.linalg.norm(momentum-momentum_reference,axis=1).max())
        print('COUPLED_BODY_DIAGNOSTIC',name,'position',max(position_errors.values()),'skin',skin_errors,'COM',com_error,
            'bone_rotation_errors',{n:float(np.max(abs(fast['rotations'][:,model.index[n]]@model.rest_rotation[model.index[n]]-
                np.asarray([list(map(list,p[n].to_3x3())) for p in reference])))) for n in ('LeftLowerLeg','LeftFoot','LeftToes','RightToes')},flush=True)
        assert max(position_errors.values())<.0001,position_errors
        assert max(skin_errors.values())<.0001,skin_errors
        assert com_error<.00005 and momentum_error<.0001,(com_error,momentum_error)
        results[name]={'samples':len(phases),'mass_joint_position_errors_m':position_errors,
            'sole_vertex_error_max_m':skin_errors,'com_error_max_m':com_error,
            'angular_momentum_error_max_kg_m2ps':momentum_error,
            'blender_seconds':blender_seconds,'vector_seconds':vector_seconds,'speedup':blender_seconds/vector_seconds}
    report={'status':'pass','scope':'float64 kinematic/skin/mass-model equivalence, not motion acceptance',
        'blender':bpy.app.version_string,
        'source_sha256':hashlib.sha256((ROOT/'tools/coupled_body.py').read_bytes()).hexdigest(),
        'mass_model_sha256':hashlib.sha256((ROOT/'tools/body_dynamics.py').read_bytes()).hexdigest(),'mass_model_version':MODEL_VERSION,
        'blend_sha256':hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest(),'clips':results}
    (ROOT/'reports/coupled_body_equivalence.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();os._exit(0)
