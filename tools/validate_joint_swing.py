"""Numerical contracts for contact-connected leg-coordinate swing.

Use Blender's bundled Python (NumPy) with the authoring dependencies installed.
This tests reach and endpoint derivatives, not the appearance of an animation.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'.cache/authoring'))
sys.path.insert(0,str(ROOT/'tools'))
import numpy as np
from joint_swing import JointSwing,leg_coordinates,ankle_from_leg


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path,default=ROOT/'reports/joint_swing_contract.json')
    cli=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else ([] if 'bpy' in sys.modules else None)
    args=parser.parse_args(cli)
    upper,lower=.45,.43
    def hip(u):
        return np.array([.07,.02*np.sin(2*np.pi*u),.91+.035*np.sin(2*np.pi*u)])
    times=[0.,.2,.5,.8,1.]
    keys=np.array([[-.35,.5],[-.65,1.1],[-.2,1.6],[.3,.85],[.4,.45]])
    jets=[[keys[0],np.array([-.3,.2]),np.array([.5,.1])],
          [keys[-1],np.array([.1,-.3]),np.array([-.2,.4])]]
    curve=JointSwing(times,keys,jets,hip,.02,upper,lower)
    maximum_reach=0.;roundtrip=0.;minimum_knee=180.
    for u in np.linspace(0,1,2001):
        ankle=curve(u)
        measured=leg_coordinates(ankle,hip(u),upper,lower)
        maximum_reach=max(maximum_reach,np.linalg.norm(ankle-hip(u)))
        roundtrip=max(roundtrip,float(abs(measured-curve.coordinates(u)).max()))
        minimum_knee=min(minimum_knee,float(np.degrees(measured[1])))
    assert maximum_reach<upper+lower
    assert minimum_knee>=curve.knee_bound_degrees-1e-7
    assert roundtrip<1e-10
    jet_error=max(float(abs(curve.coordinates(u,order)-jets[i][order]).max())
                  for i,u in enumerate((0.,1.)) for order in range(3))
    assert jet_error<1e-6
    # Translating a moving hip and the lateral plane must transport the whole
    # trajectory, without changing the leg's joint motion or endpoint timing.
    shift=np.array([.3,-1.7,.5])
    transported=JointSwing(times,keys,jets,lambda u:hip(u)+shift,.02+shift[0],upper,lower)
    translation_error=max(float(abs(transported(u)-curve(u)-shift).max()) for u in np.linspace(0,1,101))
    assert translation_error<1e-10
    nearby_keys=keys.copy();nearby_keys[-1,1]+=.0001
    nearby_jets=[[v.copy() for v in row] for row in jets]
    nearby_jets[-1][0]=nearby_keys[-1]
    nearby=JointSwing(times,nearby_keys,nearby_jets,hip,.02,upper,lower)
    assert len(nearby.coordinates.c)==len(curve.coordinates.c)==48
    perturbation=max(float(abs(nearby.coordinates(u)-curve.coordinates(u)).max()) for u in np.linspace(0,1,1001))
    assert perturbation<.002,'Small boundary changes must not switch topology or jump the whole trajectory'
    from swing_trajectory import _quadrature
    integrals=[]
    for order in (3,8):
        nodes,weights=_quadrature(np.unique(curve.coordinates.t),order)
        integrals.append((weights[:,None]*curve.coordinates(nodes,3)**2).sum(axis=0))
    integral_error=float(abs(integrals[0]/integrals[1]-1).max())
    assert integral_error<1e-10,'Per-span Gauss3 must integrate squared quintic jerk exactly'
    from analyze_swing_timing import rebound
    assert rebound([25.,60.,90.,65.,40.,20.])==0.
    assert rebound([25.,60.,90.,65.,33.,43.,12.])==10.
    rejected=False
    try:leg_coordinates([0,0,0],[0,0,1.1],upper,lower)
    except ValueError:rejected=True
    assert rejected,'Unreachable contact may not silently clamp knee to zero'
    bad_jets=[[np.array([0.,.2]),np.array([0.,-1e8]),np.zeros(2)],jets[-1]]
    rejected_jets=False
    try:JointSwing(times,keys,bad_jets,hip,.02,upper,lower)
    except ValueError:rejected_jets=True
    assert rejected_jets,'Invalid inherited contact jets may not be hidden by per-frame clipping'
    report={'status':'pass','scope':'mathematical reach, C2 contact jets and translation invariance; no naturalness acceptance',
        'source_sha256':hashlib.sha256((ROOT/'tools/joint_swing.py').read_bytes()).hexdigest(),
        'samples':2001,'maximum_hip_ankle_distance_m':maximum_reach,'total_leg_length_m':upper+lower,
        'minimum_knee_degrees':minimum_knee,'guaranteed_bound_degrees':curve.knee_bound_degrees,
        'maximum_coordinate_roundtrip_error_radians':roundtrip,'maximum_endpoint_jet_error':jet_error,
        'maximum_transport_error_m':translation_error,'unreachable_contact_rejected':rejected,
        'fixed_control_count':len(curve.coordinates.c),'maximum_small_boundary_perturbation_radians':perturbation,
        'per_span_jerk_quadrature_relative_error':integral_error,'secondary_knee_peak_detected':True,
        'impossible_contact_jets_rejected':rejected_jets}
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2))


if __name__=='__main__':
    if 'bpy' in sys.modules:
        import os
        try:main()
        except BaseException:
            import traceback
            traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
        sys.stdout.flush();os._exit(0)
    else:main()
