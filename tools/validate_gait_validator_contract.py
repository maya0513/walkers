"""Mutation regressions for gait validation, run with Blender --python."""
import json
import os
from pathlib import Path
import sys

sys.path.insert(0,str(Path(__file__).resolve().parent))
from validate_gait_support import check_contact_comparisons,check_dynamics,contact_flight_masks,nonfinite_paths,check_mean_pelvis_drop


def main():
    good={'duration_difference_seconds':0.,'landing_difference_seconds':0.,'release_difference_seconds':0.}
    stuck={'duration_difference_seconds':.5,'landing_difference_seconds':None,'release_difference_seconds':None}
    result=check_contact_comparisons({'physical_loads':good,'contact_states':stuck})
    assert len(result)==3 and all('contact_states' in s for s in result),'Stuck flags must fail even if loads match'
    result=check_contact_comparisons({'physical_loads':stuck,'contact_states':good})
    assert len(result)==3 and all('physical_loads' in s for s in result),'Unsupported loads must fail even if flags match'
    for value in (float('nan'),float('inf'),float('-inf')):
        assert check_dynamics({'Jog':{'force_residual_body_weights_max':value}}),'Nonfinite dynamics must fail'
        assert nonfinite_paths({'forces':[[[0.,value,0.]]]}),'Nonfinite input forces must fail'
    rows=[{'contact_states':[True,False],'loads_body_weights':[0.,0.],
        'feet':{'Left':{'minimum_skin_height_m':0.},'Right':{'minimum_skin_height_m':.1}}},
        {'contact_states':[False,False],'loads_body_weights':[0.,0.],
        'feet':{'Left':{'minimum_skin_height_m':.1},'Right':{'minimum_skin_height_m':.1}}}]
    declared,geometric=contact_flight_masks(rows)
    assert declared.tolist()==[False,True] and geometric.tolist()==[False,True],'Zero-load touching is distinct from flight'
    for height,should_fail in [(.934,False),(.902,True),(float('nan'),True)]:
        clip={'Jog':{'samples':[{'positions':{'Hips':[0.,0.,height]}}]*3}}
        errors=check_mean_pelvis_drop(clip,{'Jog':{}},.954)
        assert bool(errors)==should_fail,'Deep/nonfinite pelvis must fail independently of metadata'
    assert check_mean_pelvis_drop({}, {},float('nan')),'Nonfinite Idle reference must fail'
    print('GAIT_VALIDATOR_CONTRACT '+json.dumps({'status':'pass','checks':['stuck contact flags','unsupported planned loads','NaN/infinity dynamics','NaN/infinity input force','zero-load contact versus genuine flight','evaluated persistent pelvis drop','nonfinite Idle reference']}),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stderr.flush();os._exit(1)
    os._exit(0)
