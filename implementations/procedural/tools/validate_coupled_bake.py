"""Compare saved Blender Actions/skin to reconstructed coupled controls.

This is a replay-equivalence gate, separate from physical/visual acceptance.
Open the isolated candidate .blend and pass its numerical result documents.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import sys
import bpy
import numpy as np

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
sys.path.insert(0,str(ROOT/'.cache/authoring'))
import build_character as build
from motion_authoring import Author,configure_profile
from coupled_optimizer import CoupledCycle
from coupled_body import geometry_fingerprint


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--seed',type=Path,required=True)
    p.add_argument('--solution',type=Path,action='append',required=True)
    p.add_argument('--output',type=Path,required=True)
    args=p.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    rig,body=bpy.data.objects['Humanoid'],bpy.data.objects['Humanoid_CC0']
    rig['foot_ik_Left']=rig['foot_ik_Right']=0.
    rig['preview_root_motion']=0.
    for track in rig.animation_data.nla_tracks:track.mute=True
    names=set(build.NAMES.values());rest={b.name:b.matrix_local.copy() for b in rig.data.bones if b.name in names}
    build.DESC={b.name:[c.name for c in b.children_recursive if c.name in rest] for b in rig.data.bones}
    seeds=json.loads(args.seed.read_text());profile=next(iter(seeds.values())).get('authoring_profile','baseline')
    configure_profile(profile)
    author=Author(rest,body,build.solve_leg,build.aim,build.world_rotate,seed_solutions=seeds)
    results={}
    for path in args.solution:
        solution=json.loads(path.read_text());name=solution['clip']
        cycle=CoupledCycle(author,name,solution['controls'])
        expected=cycle.evaluate(np.asarray(solution['parameters']))
        rig.animation_data.action=bpy.data.actions[name]
        points={n:[] for n in cycle.model.names}
        skins={s:[] for s in ('Left','Right')}
        for i in range(cycle.count):
            bpy.context.scene.frame_set(i);bpy.context.view_layer.update()
            for n in points:points[n].append(list(rig.matrix_world@rig.pose.bones[n].matrix.translation))
            obj=body.evaluated_get(bpy.context.evaluated_depsgraph_get());mesh=obj.to_mesh()
            for side in skins:
                skins[side].append([list(obj.matrix_world@mesh.vertices[j].co) for j in author.sole_indices[side]])
            obj.to_mesh_clear()
        errors={n:float(np.linalg.norm(np.asarray(rows)-expected['state']['positions'][n],axis=1).max()) for n,rows in points.items()}
        skin_errors={s:float(np.linalg.norm(np.asarray(skins[s])-expected['state']['skin'][j],axis=2).max()) for j,s in enumerate(('Left','Right'))}
        assert max(errors.values())<.0001,(name,errors)
        assert max(skin_errors.values())<.0001,(name,skin_errors)
        results[name]={'samples':cycle.count,'joint_error_max_m':errors,'sole_skin_error_max_m':skin_errors,
            'solution_sha256':hashlib.sha256(path.read_bytes()).hexdigest()}
    report={'status':'pass','scope':'saved Blender Action and modifier-deformed skin vs numeric controls; no naturalness acceptance',
        'blend_sha256':hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest(),
        'input_geometry':geometry_fingerprint(author),
        'replay_model_sha256':{n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest() for n in ('coupled_body.py','coupled_optimizer.py')},
        'clips':results}
    args.output.parent.mkdir(parents=True,exist_ok=True);args.output.write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();os._exit(0)
