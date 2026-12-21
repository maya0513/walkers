"""Contact-conditioned posture and smooth skin-proxy regression contracts."""
from pathlib import Path
import hashlib,json,sys
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
import numpy as np
from support_posture import support_posture_margins,smooth_support_centres


def main():
    count=4;idle=.954
    p={n:np.tile([0.,0.,.934 if n=='Hips' else 1.7 if n=='Head' else .93],(count,1))
       for n in ['Hips','Head','LeftUpperLeg','RightUpperLeg']}
    skin=[np.tile(np.array([[-.02,-.02,0.],[.02,.02,0.],[0.,.15,.05]])[None,:,:],(count,1,1)) for _ in range(2)]
    knee=np.radians(np.full((count,2),25.));contact=np.ones((count,2),dtype=bool)
    margin=support_posture_margins(p,skin,knee,contact,idle)
    assert all((v>0).all() for v in margin.values())
    deep=support_posture_margins(p,skin,np.radians(np.full((count,2),44.)),contact,idle)
    assert all(v.max()<0. for n,v in deep.items() if 'passage_knee' in n),'Old deep supported passage must be rejected'
    remote={n:v.copy() for n,v in p.items()}
    for n in ['Head','LeftUpperLeg','RightUpperLeg']:remote[n][:,1]=.3
    far=support_posture_margins(remote,skin,np.radians(np.full((count,2),44.)),contact,idle)
    assert all((v>0).all() for v in far.values()),'Do not globally straighten the loading knee'
    later={n:v.copy() for n,v in p.items()};later['Head'][:,1]=-.15
    compressed=support_posture_margins(later,skin,np.radians(np.full((count,2),39.)),contact,idle,hip_passage_cap_degrees=40.)
    assert all((v>0).all() for v in compressed.values()),'Permit later load absorption after the head has passed'
    beneath_head=support_posture_margins(p,skin,np.radians(np.full((count,2),39.)),contact,idle,hip_passage_cap_degrees=40.)
    assert beneath_head['Left_head_passage_knee'].max()<0.,'Hip compression allowance must not weaken the head-passage guard'
    air=support_posture_margins(p,skin,np.radians(np.full((count,2),100.)),np.zeros_like(contact),idle)
    assert all(len(v)==0 for n,v in air.items() if 'passage_knee' in n)
    low={n:v.copy() for n,v in p.items()};low['Hips'][:,2]=idle-.08
    assert support_posture_margins(low,skin,knee,contact,idle)['mean_pelvis_drop'][0]<0.
    boundary={n:v.copy() for n,v in p.items()};boundary['Hips'][:,2]=idle-.035
    assert support_posture_margins(boundary,skin,knee,contact,idle)['mean_pelvis_drop'][0]<0.,'Reserve roundoff margin before saving poses'
    # The identity of the lowest vertex changes at zero; its representative
    # position must still have matching first and second derivatives.
    def centre(t):return smooth_support_centres(np.array([[[0.,-.08,t],[0.,.08,-t]]]))[0,1]
    h=1e-8;left=(centre(0)-centre(-h))/h;right=(centre(h)-centre(0))/h
    assert abs(left-right)<1e-6
    values=np.linspace(-.001,.001,101)
    analytic_error=max(abs(centre(t)-.08*np.tanh(t/.001)) for t in values)
    assert analytic_error<1e-14
    def second_jump(step):
        left=(centre(0)-2*centre(-step)+centre(-2*step))/step**2
        right=(centre(2*step)-2*centre(step)+centre(0))/step**2
        return abs(left-right)
    larger=second_jump(6e-6);smaller=second_jump(3e-6)
    assert smaller<.55*larger,'One-sided second derivatives must converge at a lowest-vertex switch'
    rejected=0
    for invalid in [np.array([]),np.full((count,2,3),np.nan),np.zeros((count,0,3))]:
        try:smooth_support_centres(invalid)
        except ValueError:rejected+=1
        else:raise AssertionError('Missing/nonfinite skin accepted')
    report={'status':'pass','scope':'authored support posture constraints; not a medical gait criterion or motion acceptance',
        'source_sha256':hashlib.sha256((ROOT/'tools/support_posture.py').read_bytes()).hexdigest(),
        'old_deep_passage_rejected':True,'remote_flexion_allowed':True,'swing_flexion_ignored':True,
        'persistent_pelvis_drop_rejected':True,'lowest_vertex_switch_first_derivative_error':abs(left-right),
        'later_load_compression_allowed_without_weakening_head_passage':True,
        'lowest_vertex_switch_analytic_error_m':analytic_error,
        'lowest_vertex_switch_second_derivative_convergence_ratio':smaller/larger,'invalid_inputs_rejected':rejected}
    (ROOT/'reports/support_posture_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print('SUPPORT_POSTURE_CONTRACT',json.dumps(report))


if __name__=='__main__':
    if 'bpy' in sys.modules:
        import os,traceback
        try:main()
        except BaseException:
            traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
        sys.stdout.flush();sys.stderr.flush();os._exit(0)
    else:main()
