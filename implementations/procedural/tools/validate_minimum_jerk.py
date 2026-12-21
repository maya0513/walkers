"""Verify C4 interpolation, exact contact jets and variational jerk reduction."""
import hashlib,json,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'));sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
from scipy.interpolate import CubicSpline,BPoly
from joint_swing import minimum_jerk_coordinates
from recovery_order import recovery_rate_margins


def integrated_jerk(curve):
    q,w=np.polynomial.legendre.leggauss(3)
    return sum(float(np.sum(curve(a+(q+1)*(b-a)/2,3)**2*w[:,None])*(b-a)/2)
               for a,b in zip(curve.x[:-1],curve.x[1:]))


def main():
    times=np.array([0.,.12,.27,.48,.68,.84,1.]);rng=np.random.default_rng(31029)
    ratios=[];maximum_join_error=0.
    for _ in range(20):
        values=rng.normal(size=(len(times),2))*.3
        end=np.stack([[values[0],rng.normal(size=2),rng.normal(size=2)],
                      [values[-1],rng.normal(size=2),rng.normal(size=2)]])
        curve=minimum_jerk_coordinates(times,values,end)
        cubic=CubicSpline(times,values,bc_type=((1,end[0,1]),(1,end[1,1])))
        jets=[[value,cubic(t,1),cubic(t,2)] for t,value in zip(times,values)]
        jets[0],jets[-1]=end
        previous=BPoly.from_derivatives(times,jets)
        assert abs(curve(times)-values).max()<1e-10
        for derivative in range(3):assert abs(curve([0.,1.],derivative)-end[:,derivative]).max()<1e-8
        for i,t in enumerate(times[1:-1],1):
            for derivative in range(5):
                a=BPoly(curve.c[:,i-1:i],times[i-1:i+1])(t,derivative)
                b=BPoly(curve.c[:,i:i+1],times[i:i+2])(t,derivative)
                relative=float(np.max(abs(a-b)/np.maximum(1.,np.maximum(abs(a),abs(b)))))
                maximum_join_error=max(maximum_join_error,relative);assert relative<1e-8
        ratio=integrated_jerk(curve)/integrated_jerk(previous);assert ratio<=1.+1e-9;ratios.append(ratio)
    # A moving linear trajectory must stay moving through the internal keys.
    values=np.stack((.3+.4*times,.5+.2*times),axis=1)
    endpoints=np.array([[values[0],[.4,.2],[0.,0.]],[values[-1],[.4,.2],[0.,0.]]])
    linear=minimum_jerk_coordinates(times,values,endpoints)
    assert abs(linear(np.linspace(0,1,100),1)-[.4,.2]).max()<1e-10
    margins=recovery_rate_margins({'Left':linear,'Right':linear},.7,.35)
    assert all((v>0).all() for v in margins.values())
    # The new gate rejects a fast C2 curve even when its angles remain modest.
    pulse=BPoly.from_derivatives([0.,.5,.503,1.],[[[.3,.5],[0,0],[0,0]],[[.3,.5],[0,0],[0,0]],
        [[.3,.52],[0,0],[0,0]],[[.3,.52],[0,0],[0,0]]])
    bad=recovery_rate_margins({'Left':pulse,'Right':pulse},.7,.35)
    assert (bad['recovery_continuous_speed']<0).all() and (bad['recovery_continuous_acceleration']<0).all()
    invalid=0
    for x,y,j in [(times[::-1],values,endpoints),(times,values[:2],endpoints),(times,values,np.full((2,3,2),np.nan))]:
        try:minimum_jerk_coordinates(x,y,j)
        except ValueError:invalid+=1
        else:raise AssertionError('Invalid contact interpolation accepted')
    report={'status':'pass','scope':'quintic variational interpolation and continuous rate constraints; no gait acceptance',
        'source_sha256':{n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest() for n in ('joint_swing.py','recovery_order.py')},
        'random_trajectories':len(ratios),'largest_integrated_jerk_ratio':max(ratios),
        'maximum_c4_relative_join_error':maximum_join_error,'linear_motion_does_not_stop_at_keys':True,
        'hidden_rate_peak_rejected':True,'invalid_inputs_rejected':invalid}
    (ROOT/'reports/minimum_jerk_contract.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report))


if __name__=='__main__':
    if 'bpy' in sys.modules:
        import os,traceback
        try:main()
        except BaseException:
            traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
        sys.stdout.flush();sys.stderr.flush();os._exit(0)
    else:main()
