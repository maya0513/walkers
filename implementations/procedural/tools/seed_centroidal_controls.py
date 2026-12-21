"""Prepare an isolated contact-conditioned COM initial guess for Jog.

This is not a motion solver or a bakeable solution. The force pulse is an
authored initial guess, never a measured force or a naturalness certificate.
Use coupled_optimizer with the emitted seed and warm parameters afterwards.
"""
import argparse
import copy
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'));sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
from periodic_support import vertical_com
from coupled_optimizer import CoupledCycle,LAYOUT,warm_parameters,slsqp_cost_scale


def contact_pulse(phases,duty,ramp_fraction=.15):
    """Nonnegative, periodic support impulses; half total impulse per foot."""
    if not 0.<duty<.5 or not 0.<ramp_fraction<=.5:
        raise ValueError('Jog support and ramp fractions outside valid intervals')
    phases=np.asarray(phases,dtype=float)
    if phases.ndim!=1 or len(phases)<8 or not np.isfinite(phases).all():
        raise ValueError('Invalid phase samples')
    def smooth(t):
        t=np.clip(t,0.,1.);return t**3*(10-15*t+6*t*t)
    result=[]
    for offset in (0.,.5):
        u=((phases+offset)%1)/duty
        pulse=smooth(u/ramp_fraction)*smooth((1-u)/ramp_fraction)*(u<1.)
        if pulse.mean()<=0.:raise ValueError('No sampled support impulse')
        result.append(pulse/(2*pulse.mean()))
    return np.stack(result,axis=1)


def encode_controls(cycle,root,torso,arms,pitch,guides,foot_parameters):
    return 10.+np.r_[((root-cycle.root0)/.1).ravel(),((torso-cycle.torso0)/.1).ravel(),
        ((arms-cycle.arm0)/.1).ravel(),(pitch/.1).ravel(),((guides-cycle.guide_keys)/.1).ravel(),
        np.asarray(foot_parameters)-10.]


def validate_output_paths(inputs,outputs,directory):
    for index,target in enumerate(outputs):
        if target.is_symlink() or not target.resolve().is_relative_to(directory.resolve()):
            raise ValueError('Output leaves its candidate directory or is a symlink')
        for source in [*inputs,*outputs[:index]]:
            if source.resolve()==target.resolve() or (target.exists() and source.exists() and os.path.samefile(source,target)):
                raise ValueError('Output aliases a source input or another output')


def atomic_write(path,value):
    # Replacing the named candidate also avoids modifying an unrelated inode
    # if an existing regular output had another hard link elsewhere.
    temporary=None
    try:
        with tempfile.NamedTemporaryFile(mode='w',encoding='utf-8',dir=path.parent,delete=False) as file:
            temporary=Path(file.name);file.write(json.dumps(value,indent=2)+'\n')
        os.replace(temporary,path)
    finally:
        if temporary is not None:temporary.unlink(missing_ok=True)


def main():
    import bpy
    import build_character as build
    import motion_authoring as motion
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--seed',type=Path,required=True)
    p.add_argument('--warm-start',type=Path,required=True)
    p.add_argument('--output-dir',type=Path,required=True)
    p.add_argument('--mean-root-height',type=float,default=.90)
    p.add_argument('--profile',choices=('centroidal_jog','recovery_jog','rocker_recovery','coherent_recovery','loaded_recovery','balanced_recovery'),default='centroidal_jog')
    p.add_argument('--vertical-mode',choices=('contact','preserve'),default='contact',
        help='Fit a new contact-pulse initial guess, or preserve a previously refined root shape while transferring the profile')
    p.add_argument('--swing-mode',choices=('warm','authored'),default='warm',
        help='Retain prior joint keyposes, or initialize the selected profile from its authored recovery poses')
    args=p.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    output=args.output_dir.resolve()
    if not output.is_relative_to(ROOT/'.cache/authoring_candidates'):
        raise ValueError('COM initial guesses must remain in isolated candidate storage')
    if not .85<=args.mean_root_height<=1.:
        raise ValueError('Invalid initial root height')
    inputs=[args.seed.resolve(),args.warm_start.resolve(),Path(bpy.data.filepath).resolve()]
    outputs=[output/n for n in ('seed.json','jog_warm.json','seed_report.json')]
    validate_output_paths(inputs,outputs,output)
    digest=lambda path:hashlib.sha256(path.read_bytes()).hexdigest()
    before={str(path):digest(path) for path in inputs}
    seeds=json.loads(args.seed.read_text());warm=json.loads(args.warm_start.read_text())
    if warm.get('clip')!='Jog' or warm.get('seed_sha256')!=digest(args.seed) or warm.get('parameter_layout')!=LAYOUT:
        raise ValueError('Expected Jog full-body controls made from this explicit seed')
    # These copied arrays are priors only. Mark the profile transfer rather
    # than pretending that the old seed was solved at the new cadence.
    motion.configure_profile(args.profile);settings=motion.profile_settings()
    priors=copy.deepcopy(seeds)
    for name,prior in priors.items():
        prior.update(status='unvalidated_seed_transfer',authoring_profile=args.profile,authoring_settings=settings,
            prior_seed_sha256=digest(args.seed),duration=motion.DURATIONS[name],duty=motion.DUTIES[name],
            acceptance_scope='initial guess only; not force-balanced or accepted animation')
    rig,body=bpy.data.objects['Humanoid'],bpy.data.objects['Humanoid_CC0']
    names=set(build.NAMES.values());rest={bone.name:bone.matrix_local.copy() for bone in rig.data.bones if bone.name in names}
    build.DESC={bone.name:[c.name for c in bone.children_recursive if c.name in rest] for bone in rig.data.bones}
    author=motion.Author(rest,body,build.solve_leg,build.aim,build.world_rotate,seed_solutions=priors)
    cycle=CoupledCycle(author,'Jog',int(warm['controls']))
    if warm.get('input_geometry')!=__import__('coupled_body').geometry_fingerprint(author):
        raise ValueError('Warm controls and current rig/mesh differ')
    # Decode current full-body controls using their explicit recorded arrays;
    # never reuse parameters relative to a different root/torso baseline.
    root=np.asarray(warm['root_controls'],dtype=float).copy()
    torso=np.asarray(warm['torso_controls'],dtype=float)
    arms=np.asarray(warm['arm_controls'],dtype=float)
    pitch=np.asarray(warm['pelvis_pitch_controls'],dtype=float)
    guides=cycle.guide_keys.copy() if args.swing_mode=='authored' else np.asarray(warm['swing_guides_radians'],dtype=float)
    # Recenter the prior without discarding its fore/aft phase. Zeroing the
    # whole curve destroyed the leg/body coordination of the warm start.
    root[:,1]-=root[:,1].mean();root[:,2]+=args.mean_root_height-root[:,2].mean()
    initial=encode_controls(cycle,root,torso,arms,pitch,guides,warm['parameters'][-5:])
    # Validate dimensions and finite values through the shared layout reader.
    initial=warm_parameters({'parameter_layout':LAYOUT,'parameters':initial},len(cycle.initial))
    start=cycle.evaluate(initial)
    pulse=contact_pulse(cycle.phases,cycle.duty)
    desired=vertical_com(pulse,cycle.duration,float(start['com'][:,2].mean()))
    x=initial.copy()
    if args.vertical_mode=='contact':
        for _ in range(4):
            state=cycle.evaluate(x)
            # 0.87 is a warm-start gain only; evaluated COM includes every segment.
            delta=np.linalg.lstsq(cycle.basis,(desired-state['com'][:,2])/.87,rcond=None)[0]
            x[np.arange(2,3*cycle.controls,3)]+=delta/.1
    state=cycle.evaluate(x,need_hulls=True);cycle.refresh_support(state);state=cycle.evaluate(x)
    shape_error=float(abs((state['root_controls']-state['root_controls'].mean(axis=0))-(root-root.mean(axis=0))).max())
    if args.vertical_mode=='preserve' and shape_error>1e-12:
        raise RuntimeError('Profile transfer changed the retained root trajectory shape')
    priors['Jog'].update(root=state['root'].tolist(),torso=state['torso'].tolist(),sample_count=cycle.count)
    # Re-encode against the actual emitted seed, which changes the baseline.
    replay_author=motion.Author(rest,body,build.solve_leg,build.aim,build.world_rotate,seed_solutions=priors)
    replay_cycle=CoupledCycle(replay_author,'Jog',cycle.controls)
    replay=encode_controls(replay_cycle,state['root_controls'],state['torso_controls'],state['arm_controls'],
        state['pelvis_pitch_controls'],state['guide'],x[-5:])
    if before!={str(path):digest(path) for path in inputs}:raise RuntimeError('Seed inputs changed during preparation')
    output.mkdir(parents=True,exist_ok=True)
    validate_output_paths(inputs,outputs,output)
    atomic_write(outputs[0],priors)
    guess={'status':'warm_start_projection_only','parameter_layout':LAYOUT,'seed_sha256':digest(outputs[0]),
        'clip':'Jog','controls':cycle.controls,'parameters':replay.tolist(),
        'acceptance_scope':'contact-conditioned COM initial guess; current full-body solve and independent bake validation required'}
    if warm.get('slsqp_objective_scale') is not None:
        # This is conditioning lineage only. The new profile/objective is
        # reevaluated, and its own initial cost may require a larger scale.
        guess['slsqp_objective_scale']=slsqp_cost_scale(0.,warm['slsqp_objective_scale'])
    atomic_write(outputs[1],guess)
    report={'status':'unvalidated_initial_guess','source_inputs_sha256':before,'authoring_settings':settings,
        'vertical_initialization':args.vertical_mode,'swing_initialization':args.swing_mode,'retained_root_shape_error_m':shape_error,
        'source_sha256':{str(path.relative_to(ROOT)):digest(path) for path in [Path(__file__),ROOT/'tools/motion_authoring.py',ROOT/'tools/coupled_optimizer.py']},
        'desired_com_height_m':desired.tolist(),'model_normal_impulses_bw':pulse.tolist(),
        'maximum_com_height_fit_error_m':float(abs(state['com'][:,2]-desired).max()),
        'geometry_minimum_margins':{n:float(v.min()) for n,v in cycle.constraint_blocks(state,'geometry').items() if len(v)},
        'metrics':cycle.metrics(state),'measured_motion_used_for_generation':False,
        'limitations':['Authored pulse and approximate body mass model; not measured GRF.',
            'This stage fits vertical COM only. Geometry, horizontal force and angular momentum can remain invalid.']}
    atomic_write(outputs[2],report);print('CENTROIDAL_INITIAL_GUESS',json.dumps(report['metrics']),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();sys.stderr.flush();os._exit(0)
