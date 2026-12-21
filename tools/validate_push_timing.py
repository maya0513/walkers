"""Regression for the authored heel-rise timing and contact/swing C2 joins.

These are production curve contracts, not clinical ankle-speed limits.
"""
import hashlib
import json
import os
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'));sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
import motion_authoring as motion
from swing_foot import recovery_curves,default_pitches


def main():
    results={}
    motion.configure_profile('baseline')
    baseline=motion.profile_settings()
    for profile in ('baseline','rocker_recovery'):
      motion.configure_profile(profile)
      for name in ['Walk','Jog']:
          duty=motion.DUTIES[name];width=motion.PUSH_PHASE_WIDTHS[name]
          u=np.linspace(0,1,2001)
          angles=np.degrees([motion.Author.foot_angles(None,name,duty-width+float(t)*width)[0] for t in u])
          goal=motion.PUSH_ANGLES[name]
          assert np.isfinite(angles).all() and np.diff(angles).min()>=-1e-8
          assert .3*goal<=angles[1000]<=.6*goal,'Heel rise may not wait until the end of push-off'
          assert abs(angles[-1]-goal)<1e-10
          # Keep the reported failure as a negative control. A smooth C2 curve
          # alone did not prevent the old late burst and near-stationary heel.
          previous_half_angle=float(np.degrees(motion.quintic(.5,0.,np.radians(goal),
              v1=np.radians(450. if name=='Walk' else 550.)*width)))
          assert previous_half_angle<.3*goal,'The original delayed heel-rise must fail this gate'
          recovery=recovery_curves(name,default_pitches(name),.35)
          h=1e-5
          # Right-hand recovery derivatives are analytic. Estimate the stance
          # derivatives entirely on the stance side of the same contact boundary.
          values=np.asarray([motion.Author.foot_angles(None,name,duty-i*h) for i in range(6)])
          fit=np.polynomial.polynomial.polyfit(-np.arange(6),values,4)
          expected=[fit[0],fit[1]/h,2*fit[2]/h**2]
          errors=[]
          for order in range(3):
              incoming=np.array([c(0.,order) for c in recovery])/(1-duty)**order
              errors.append(float(abs(incoming-expected[order]).max()))
          assert errors[0]<1e-7 and errors[1]<1e-5 and errors[2]<.01,errors
          middle_errors=None
          monotone_margin=None
          if profile=='rocker_recovery':
              midpoint=duty-width*.5
              jets=[]
              for direction in (-1.,1.):
                  offsets=direction*np.arange(6)
                  observations=[motion.Author.foot_angles(None,name,midpoint+float(i)*h) for i in offsets]
                  coefficients=np.polynomial.polynomial.polyfit(offsets,observations,4)
                  jets.append(np.stack([coefficients[0],coefficients[1]/h,2*coefficients[2]/h**2]))
              middle_errors=np.max(abs(jets[1]-jets[0]),axis=1).tolist()
              assert middle_errors[0]<1e-7 and middle_errors[1]<1e-5 and middle_errors[2]<.01,middle_errors
              margins=[]
              for a,b in ((0.,.5),(.5,1.)):
                  nodes=np.linspace(0.,1.,6)
                  values=[motion.push_rotation(name,float(a+(b-a)*u)) for u in nodes]
                  poly=np.polynomial.Polynomial.fit(nodes,values,5).convert()
                  rate=poly.deriv();roots=rate.deriv().roots()
                  real=[float(v.real) for v in roots if abs(v.imag)<1e-10 and 0.<v.real<1.]
                  margins.append(float(min(rate(v) for v in [0.,1.,*real])))
              monotone_margin=min(margins)
              assert monotone_margin>=-1e-9,'Two-stage rocker reverses between samples'
          results[profile+'/'+name]={'quarter_interval_angles_degrees':[float(angles[i]) for i in [0,500,1000,1500,2000]],
                         'rejected_previous_half_interval_angle_degrees':previous_half_angle,
                         'minimum_angle_degrees':float(angles.min()),'end_rate_degrees_per_second':motion.PUSH_RATES[name]/motion.DURATIONS[name],
                         'contact_to_swing_jet_errors_radians_per_phase_order':errors,
                         'two_stage_midpoint_jet_errors':middle_errors,'exact_span_monotonicity_margin':monotone_margin}
    motion.configure_profile('baseline')
    assert motion.profile_settings()==baseline,'Experimental rocker settings leaked into baseline'
    report={'status':'pass','scope':'heel-rise progression and C2 departure; not whole-body dynamics or motion acceptance',
            'source_sha256':{n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest() for n in ['motion_authoring.py','swing_foot.py']},'clips':results,'profile_reset_preserved':True}
    (ROOT/'reports/push_timing_contract.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();sys.stderr.flush();os._exit(0)
