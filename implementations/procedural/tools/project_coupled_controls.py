"""Project a numerical initial guess into a finer C2 control space.

The result is a warm start, not a completed motion or accepted solution.
Doubling the cardinal cubic controls preserves the old curves exactly.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import sys
import bpy

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'));sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
import build_character as build
from motion_authoring import Author,configure_profile
from coupled_optimizer import CoupledCycle,LAYOUT,LEGACY_LAYOUT,slsqp_cost_scale
from coupled_solution import PeriodicControls
from refine_support import periodic_control_basis
from seed_centroidal_controls import validate_output_paths,atomic_write


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--seed',type=Path,required=True);p.add_argument('--warm-start',type=Path,required=True)
    p.add_argument('--controls',type=int,required=True);p.add_argument('--output',type=Path,required=True)
    args=p.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    # Resolve the parent, not the final file: resolving the file first would
    # hide a symlink and could overwrite another candidate or an input.
    output=args.output.absolute().parent.resolve()/args.output.name
    if not output.parent.is_relative_to(ROOT/'.cache/authoring_candidates'):raise ValueError('Warm-start projection must remain in candidate storage')
    inputs=[args.seed.resolve(),args.warm_start.resolve(),Path(bpy.data.filepath).resolve()]
    validate_output_paths(inputs,[output],output.parent)
    input_hashes={str(path):hashlib.sha256(path.read_bytes()).hexdigest() for path in inputs}
    warm=json.loads(args.warm_start.read_text());seeds=json.loads(args.seed.read_text())
    seed_digest=hashlib.sha256(args.seed.read_bytes()).hexdigest()
    if warm.get('parameter_layout') not in (LAYOUT,LEGACY_LAYOUT) or warm.get('seed_sha256')!=seed_digest:raise ValueError('Different numerical layout or seed')
    name=warm['clip'];configure_profile(seeds[name].get('authoring_profile','baseline'))
    rig,body=bpy.data.objects['Humanoid'],bpy.data.objects['Humanoid_CC0']
    names=set(build.NAMES.values());rest={b.name:b.matrix_local.copy() for b in rig.data.bones if b.name in names}
    build.DESC={b.name:[c.name for c in b.children_recursive if c.name in rest] for b in rig.data.bones}
    author=Author(rest,body,build.solve_leg,build.aim,build.world_rotate,seed_solutions=seeds)
    cycle=CoupledCycle(author,name,args.controls)
    phases=np.arange(960)/960;basis=periodic_control_basis(phases,args.controls)
    projected={};errors={}
    for key in ('root_controls','torso_controls','arm_controls','pelvis_pitch_controls'):
        old=PeriodicControls(warm[key]);new=np.linalg.lstsq(basis,old(phases),rcond=None)[0]
        projected[key]=new
        errors[key]=float(abs(PeriodicControls(new)(phases)-old(phases)).max())
    initial=10+np.r_[((projected['root_controls']-cycle.root0)/.1).ravel(),
        ((projected['torso_controls']-cycle.torso0)/.1).ravel(),
        ((projected['arm_controls']-cycle.arm0)/.1).ravel(),(projected['pelvis_pitch_controls']/.1).ravel(),
        ((np.asarray(warm['swing_guides_radians'])-cycle.guide_keys)/.1).ravel(),
        np.asarray(warm['parameters'][-5:])-10. if warm.get('parameter_layout')==LAYOUT else np.zeros(5)]
    if args.controls==2*warm['controls'] and max(errors.values())>1e-8:raise ValueError('Nested cubic control projection did not preserve curves')
    report={'status':'warm_start_projection_only','parameter_layout':LAYOUT,'seed_sha256':seed_digest,
        'clip':name,'controls':args.controls,'parameters':initial.tolist(),
        'from_controls':warm['controls'],'curve_errors':errors,
        'warm_start_sha256':hashlib.sha256(args.warm_start.read_bytes()).hexdigest(),
        'acceptance_scope':'initial guess for a fresh current-model evaluation; cannot be baked as a completed solution'}
    if warm.get('slsqp_objective_scale') is not None:
        # Refining the spline space must not undo stable restart conditioning.
        report['slsqp_objective_scale']=slsqp_cost_scale(0.,warm['slsqp_objective_scale'])
    if input_hashes!={str(path):hashlib.sha256(path.read_bytes()).hexdigest() for path in inputs}:
        raise RuntimeError('Projection inputs changed while computing the warm start')
    report['input_sha256']=input_hashes
    output.parent.mkdir(parents=True,exist_ok=True)
    validate_output_paths(inputs,[output],output.parent)
    atomic_write(output,report)
    print('CONTROL_PROJECTION',json.dumps({'clip':name,'controls':args.controls,'curve_errors':errors}),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    os._exit(0)
