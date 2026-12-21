"""Contact-set export: keep zero-load support, do not invent air forces."""
import copy
import hashlib
import json
import os
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(ROOT/'tools'),str(ROOT/'.cache/authoring')]
import numpy as np
import motion_authoring as motion
from coupled_solution import validated_contact_plan
from body_dynamics import contact_forces,GRAVITY


def main():
    motion.configure_profile('balanced_recovery')
    states=[[i<=14,21<=i<=35] for i in range(42)]
    doc={'sample_count':42,'contact_plan':{'phase_space':'unit_cycle','states':states}}
    assert validated_contact_plan(doc,'Jog')==states
    assert states[0]==[True,False] and states[15]==[False,False]
    assert states[21]==[False,True] and states[36]==[False,False]
    invalid=0
    for mutate in (lambda d:d['contact_plan']['states'][15].__setitem__(0,True),
                   lambda d:d['contact_plan']['states'][0].__setitem__(0,1),
                   lambda d:d['contact_plan']['states'].pop(),
                   lambda d:d.update(sample_count=41),lambda d:d.update(contact_plan=[])):
        bad=copy.deepcopy(doc);mutate(bad)
        try:validated_contact_plan(bad,'Jog')
        except ValueError:invalid+=1
        else:raise AssertionError('Invalid or drifting contact set accepted')
    assert invalid==5
    pose={'Hips':[0,0,.9],'Neck':[0,0,1.5],'Head':[0,0,1.65]}
    for side,sign in (('Left',1),('Right',-1)):
        for bone,value in {'UpperLeg':[sign*.1,0,.9],'LowerLeg':[sign*.1,0,.5],
            'Foot':[sign*.1,0,.08],'Toes':[sign*.1,-.15,.04],
            'UpperArm':[sign*.2,0,1.4],'LowerArm':[sign*.2,0,1.1],
            'Hand':[sign*.2,0,.85],'MiddleProximal':[sign*.2,0,.8]}.items():pose[side+bone]=value
    poses=[copy.deepcopy(pose) for _ in range(42)]
    points=np.tile([[.1,0.,0.],[-.1,0.,0.]],(42,1,1))
    forces,linear,_=contact_forces(poses,points,np.zeros((42,2)),.7,states)
    assert forces[0,0,2]>.99,'Zero instantaneous load must not erase a declared contact'
    assert np.array_equal(forces[15],np.zeros((2,3)))
    assert np.array_equal(forces[36],np.zeros((2,3)))
    assert abs(linear[15,2]-GRAVITY)<1e-12,'An unsupported static body must retain its physical residual'
    motion.configure_profile('baseline')
    assert not motion.profile_settings().get('export_solver_contact_plan',False)
    report={'status':'pass','scope':'contact declaration and inverse-force export; no gait acceptance',
        'declared_Jog_contact_samples_per_foot':[sum(row[j] for row in states) for j in range(2)],
        'invalid_contact_plans_rejected':invalid,'zero_load_declared_contact_preserved':True,
        'declared_air_has_no_fallback_force':True,'unsupported_body_residual_not_hidden':True,
        'baseline_semantics_preserved':True,
        'source_sha256':{n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest() for n in
            ('coupled_solution.py','build_character.py','body_dynamics.py')}}
    (ROOT/'reports/solver_contact_plan_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();os._exit(0)
