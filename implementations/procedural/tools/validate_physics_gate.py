"""Negative contracts for independent contact-wrench/friction/flight gates."""
import copy
import json
import os
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent))
from validate_gait_support import dynamics_observations,check_dynamics


def main():
    p={'Hips':[0,0,.9],'Neck':[0,0,1.5],'Head':[0,0,1.65]}
    feet={}
    for side,sign in (('Left',1),('Right',-1)):
        for name,value in {'UpperLeg':[sign*.1,0,.9],'LowerLeg':[sign*.1,0,.5],
            'Foot':[sign*.1,0,.08],'Toes':[sign*.1,-.15,.04],
            'UpperArm':[sign*.2,0,1.4],'LowerArm':[sign*.2,0,1.1],
            'Hand':[sign*.2,0,.85],'MiddleProximal':[sign*.2,0,.8]}.items():p[side+name]=value
        feet[side]={'minimum_skin_height_m':0.,'support_point_m':[sign*.1,0,0],
            'geometric_contact_polygon_xy_m':[[sign*.1-.04,-.12],[sign*.1+.04,-.12],[sign*.1+.04,.1],[sign*.1-.04,.1]]}
    row={'positions':p,'feet':feet,'contact_states':[True,True],
         'forces_blender_world_body_weights':[[0,0,.5],[0,0,.5]],'loads_body_weights':[.5,.5]}
    samples=[copy.deepcopy(row) for _ in range(9)]
    observation=dynamics_observations({'Walk':{'samples':samples,'duration_seconds':1.}},1.78)
    assert not check_dynamics(observation),check_dynamics(observation)
    checks=[]
    assert check_dynamics({});checks.append('empty dynamics rejected')
    bad=copy.deepcopy(observation);bad['Walk'].pop('force_residual_body_weights_max')
    assert any('missing independent force observation' in s for s in check_dynamics(bad));checks.append('missing force observations rejected')
    bad=copy.deepcopy(observation)
    bad['Walk']['contact_wrench_feasibility_error_body_weight_heights_rms']=.1
    assert any('wrench' in s for s in check_dynamics(bad));checks.append('impossible wrench rejected')
    shifted=copy.deepcopy(samples)
    for item in shifted:
        for foot in item['feet'].values():
            foot['geometric_contact_polygon_xy_m']=[[x+1,y] for x,y in foot['geometric_contact_polygon_xy_m']]
    assert any('wrench' in s for s in check_dynamics(dynamics_observations({'Walk':{'samples':shifted,'duration_seconds':1.}},1.78)))
    checks.append('actual contact polygon mutation rejected')
    bad={'Jog':copy.deepcopy(observation['Walk'])};bad['Jog']['total_normal_load_body_weights_range']=[0.,3.]
    assert any('production maximum' in s for s in check_dynamics(bad));checks.append('excessive jogging normal force rejected')
    bad=copy.deepcopy(observation);bad['Walk']['maximum_friction_excess_body_weights']=.1
    assert any('friction' in s for s in check_dynamics(bad));checks.append('friction cone violation rejected')
    for definition in ('flight','geometric_flight'):
        bad=copy.deepcopy(observation);bad['Walk'][definition+'_samples']=1
        bad['Walk'][definition+'_angular_momentum_rate_body_weight_heights_rms']=.1
        assert any('angular momentum' in s for s in check_dynamics(bad))
        checks.append(definition+' angular-momentum mutation rejected')
    bad=copy.deepcopy(observation);bad['Walk'].pop('contact_wrench_feasibility_error_body_weight_heights_rms')
    assert any('missing independent contact-wrench' in s for s in check_dynamics(bad));checks.append('missing mechanics measurement rejected')
    benign=copy.deepcopy(observation)
    benign['Walk']['required_cop_distance_to_actual_support_polygon_max_m']=1000.
    benign['Walk']['maximum_required_friction_coefficient_when_loaded']=1000.
    assert not check_dynamics(benign),'Small-force COP and force ratios are descriptive; gates use finite moment/force excess'
    checks.append('raw near-zero-force ratios are not acceptance metrics')
    report={'status':'pass','scope':'independent model-mechanics gate integrity, not character quality','checks':checks}
    (Path(__file__).resolve().parents[1]/'reports/physics_gate_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    os._exit(0)
