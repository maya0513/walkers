"""In-memory negative mutations for numerical replay provenance.

Open source/character.blend. Nothing is saved to the Blender source file.
"""
import copy
import hashlib
import json
import os
from pathlib import Path
import sys
import bpy

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'));sys.path.insert(0,str(ROOT/'.cache/authoring'))
import build_character as build
import motion_authoring as motion
from coupled_solution import CoupledAuthor
from coupled_body import geometry_fingerprint


def main():
    before=hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest()
    rig,body=bpy.data.objects['Humanoid'],bpy.data.objects['Humanoid_CC0']
    names=set(build.NAMES.values());rest={b.name:b.matrix_local.copy() for b in rig.data.bones if b.name in names}
    build.DESC={b.name:[c.name for c in b.children_recursive if c.name in rest] for b in rig.data.bones}
    seeds=json.loads((ROOT/'source/locomotion_solution.json').read_text())
    motion.configure_profile(next(iter(seeds.values())).get('authoring_profile','baseline'))
    author=CoupledAuthor(rest,body,build.solve_leg,build.aim,build.world_rotate,seed_solutions=seeds)
    baseline=geometry_fingerprint(author)
    filenames=('motion_authoring.py','periodic_support.py','body_dynamics.py','coupled_body.py','refine_support.py',
        'joint_swing.py','swing_trajectory.py','coupled_solution.py','build_character.py','coupled_optimizer.py','contact_wrench.py',
        'foot_geometry.py','swing_foot.py','support_posture.py','recovery_order.py','analyze_swing_polynomials.py')
    solution={'status':'unvalidated_candidate','clip':'Jog','duration':motion.DURATIONS['Jog'],'duty':motion.DUTIES['Jog'],
        'input_geometry':baseline,'authoring_settings':copy.deepcopy(motion.profile_settings()),
        'source_sha256':{n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest() for n in filenames}}
    checks=[]
    def reject(label,expected,document=solution):
        try:author.apply_coupled(document)
        except ValueError as error:
            assert expected in str(error),(label,str(error));checks.append(label);return
        raise AssertionError(label+' was not rejected')
    left,right=body.vertex_groups['LeftFoot'],body.vertex_groups['RightFoot']
    left.name='temporary_left_foot';right.name='LeftFoot';left.name='RightFoot'
    assert geometry_fingerprint(author)!=baseline
    reject('vertex group index/name swap rejected','rig/mesh')
    right.name='temporary_right_foot';left.name='LeftFoot';right.name='RightFoot'
    assert geometry_fingerprint(author)==baseline
    original_location=body.location.copy();body.location.x+=.01
    reject('object-space translation rejected','rig/mesh')
    body.location=original_location
    # Bone parents are read from the actual rig, not a cached Author dictionary.
    bpy.context.view_layer.objects.active=rig
    bpy.ops.object.mode_set(mode='EDIT')
    original=rig.data.edit_bones['LeftFoot'].parent.name
    rig.data.edit_bones['LeftFoot'].parent=rig.data.edit_bones['Hips']
    bpy.ops.object.mode_set(mode='OBJECT')
    reject('changed bone parent rejected','rig/mesh')
    bpy.ops.object.mode_set(mode='EDIT');rig.data.edit_bones['LeftFoot'].parent=rig.data.edit_bones[original]
    bpy.ops.object.mode_set(mode='OBJECT')
    original_deform=rig.data.bones['LeftFoot'].use_deform
    rig.data.bones['LeftFoot'].use_deform=not original_deform
    reject('changed deformation flag rejected','rig/mesh')
    rig.data.bones['LeftFoot'].use_deform=original_deform
    assert geometry_fingerprint(author)==baseline
    rate=motion.LANDING_RATES['Jog'];motion.LANDING_RATES['Jog']=rate+10.
    reject('same profile name with changed contact rate rejected','settings differ')
    motion.LANDING_RATES['Jog']=rate
    bad=copy.deepcopy(solution);bad['source_sha256']['coupled_solution.py']='0'*64
    reject('changed replay code rejected','replay code changed',bad)
    assert hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest()==before
    report={'status':'pass','scope':'semantic replay provenance mutations, not motion acceptance',
        'checks':checks,'source_blend_unchanged':True,'geometry_fingerprint':baseline}
    (ROOT/'reports/coupled_semantics_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    os._exit(0)
