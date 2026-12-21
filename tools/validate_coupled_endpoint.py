"""Check nonsingular IK endpoint continuation used only for NLP trials.

Run in Blender's Python. Valid coordinates must remain exact acos; unsafe
trials stay finite, C2, and visibly outside the raw reach acceptance bounds.
"""
import json
import os
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
from coupled_optimizer import endpoint_coordinates


def main():
    upper,lower=.45,.43
    low,high=np.cos(np.radians(115.)),np.cos(np.radians(12.))
    def coordinates(cosines):
        c=np.asarray(cosines,dtype=float)
        delta=np.zeros((*c.shape,3));delta[...,2]=-np.sqrt(upper**2+lower**2+2*upper*lower*c)
        return endpoint_coordinates(delta,upper,lower,12.)
    samples=np.linspace(low,high,1001)
    angles,raw=coordinates(samples)
    error=float(abs(angles[:,1]-np.arccos(samples)).max())
    assert error<1e-12
    jets=[]
    for boundary in [low,high]:
        h=1e-5
        x=np.array([boundary-h,boundary,boundary+h])
        y,_=coordinates(x);y=y[:,1]
        speed=(y[2]-y[0])/(2*h);acceleration=(y[2]-2*y[1]+y[0])/(h*h)
        expected_speed=-1/np.sqrt(1-boundary**2)
        expected_acceleration=-boundary/(1-boundary**2)**1.5
        assert abs(speed-expected_speed)<1e-6
        assert abs(acceleration-expected_acceleration)<.05
        jets.append({'cosine':float(boundary),'first_derivative_error':float(abs(speed-expected_speed)),
                     'second_derivative_error':float(abs(acceleration-expected_acceleration))})
    bad,raw_bad=endpoint_coordinates(np.array([[0.,0.,-1.1]]),upper,lower,12.)
    assert np.isfinite(bad).all() and raw_bad[0]>high
    assert bad[0,1]!=0.,'An unreachable trial must not silently look like a valid straight knee'
    rejected=False
    try:endpoint_coordinates([[0,0,float('nan')]],upper,lower,12.)
    except ValueError:rejected=True
    assert rejected
    result={'status':'pass','scope':'exact valid IK, C2 continuation and invalid-trial detection; not accepted motion or naturalness',
            'maximum_valid_angle_error_radians':error,'boundary_jets':jets,'unreachable_trial_raw_cosine':float(raw_bad[0]),
            'unreachable_trial_finite':True,'unreachable_trial_outside_acceptance':True,'nonfinite_rejected':rejected}
    path=ROOT/'reports/coupled_endpoint_contract.json';path.write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();sys.stderr.flush();os._exit(0)
