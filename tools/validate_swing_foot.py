"""Endpoint, deformation-envelope and control-isolation regression tests.

Run in Blender; these numerical contracts do not accept a gait as natural.
"""
import hashlib
import json
import os
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'));sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
from swing_foot import recovery_curves,default_pitches
from motion_authoring import SoleRocker,DUTIES,PUSH_ANGLES,PUSH_RATES,LANDING_ANGLES,LANDING_RATES
from foot_geometry import SOLE_SOFTNESS,SOLE_CLEARANCE,MAX_AUTHORED_CONTACT_GAP
from coupled_optimizer import LAYOUT,LEGACY_LAYOUT,warm_parameters
from coupled_solution import CoupledAuthor
from motion_authoring import Author


def main():
    results={}
    for name in ('Walk','Jog'):
        width=1-DUTIES[name]
        angles=np.radians([PUSH_ANGLES[name],LANDING_ANGLES[name]])
        rates=np.radians([PUSH_RATES[name],LANDING_RATES[name]])*width
        jet_error=0.;join_error=0.
        for release in (.15,.28,.40):
            # Exercise moved pitch controls, not only the default curve.
            roll,toe=recovery_curves(name,default_pitches(name)+np.radians([-20,8,-5,3]),release)
            for endpoint in (0,1):
                expected=(angles[endpoint],rates[endpoint],0.)
                jet_error=max(jet_error,max(abs(roll(endpoint,order)-expected[order]) for order in range(3)))
            assert abs(toe(0)-.85*angles[0])<1e-12
            assert abs(toe(0,1)-.85*rates[0])<1e-10
            assert abs(toe(0,2))<1e-7
            for curve in (roll,toe):
                for knot in curve.x[1:-1]:
                    for order in range(3):
                        left=curve(np.nextafter(knot,-np.inf),order)
                        right=curve(np.nextafter(knot,np.inf),order)
                        join_error=max(join_error,abs(left-right))
            assert max(abs(toe(np.linspace(release,1,100))))<1e-12
        assert jet_error<1e-6 and join_error<1e-6,(name,jet_error,join_error)
        baseline=recovery_curves(name)[0](.12)
        changed=recovery_curves(name,default_pitches(name)+np.radians([10,0,0,0]))[0](.12)
        assert abs(changed-baseline-np.radians(10))<1e-12
        results[name]={'endpoint_jet_error_max':jet_error,'C2_join_error_max':join_error}
        # Replay and the numerical curve agree; moving recovery controls must
        # never rewrite the stance rocker or its exact endpoint jets.
        replay=CoupledAuthor.__new__(CoupledAuthor)
        replay.swing_foot_curves={name:recovery_curves(name,default_pitches(name)+np.radians([-20,8,-5,3]),.28)}
        for t in np.linspace(0,DUTIES[name],41):
            assert np.allclose(replay.foot_angles(name,t),Author.foot_angles(replay,name,t),atol=1e-12)
        for u in np.linspace(.0001,1.,41):
            assert np.allclose(replay.foot_angles(name,DUTIES[name]+u*width),
                [curve(u) for curve in replay.swing_foot_curves[name]],atol=1e-12)
    # Worst-case many coplanar vertices. The old envelope exceeds 3 mm;
    # the new one has sub-millimetre guaranteed actual-skin clearance.
    points=np.zeros((1111,3));rocker=SoleRocker(points,np.zeros(1111),np.zeros(3))
    height,_,_,weights=rocker.contact(0.,0.)
    expected=SOLE_CLEARANCE+SOLE_SOFTNESS*np.log(1111)
    assert abs(height-expected)<1e-12 and height<MAX_AUTHORED_CONTACT_GAP and abs(weights.sum()-1)<1e-12
    invalid=0
    for pitches,release in (([1,2],.35),([0,0,float('nan'),0],.35),(None,.1),(None,.45),(None,float('nan'))):
        try:recovery_curves('Jog',pitches,release)
        except ValueError:invalid+=1
    assert invalid==5
    old={'parameter_layout':LEGACY_LAYOUT,'parameters':[11.,12.,13.]}
    migrated=warm_parameters(old,8)
    assert np.array_equal(migrated,np.r_[old['parameters'],np.full(5,10.)])
    assert np.array_equal(warm_parameters({'parameter_layout':LAYOUT,'parameters':migrated.tolist()},8),migrated)
    rejected_layouts=0
    for document,count in ((old,7),({'parameter_layout':'unknown','parameters':[10.]},1),
                           ({'parameter_layout':LAYOUT,'parameters':[float('nan')]},1)):
        try:warm_parameters(document,count)
        except ValueError:rejected_layouts+=1
    assert rejected_layouts==3
    report={'status':'pass','scope':'C2 recovery and sole envelope contracts; not gait acceptance',
        'clips':results,'coplanar_1111_vertices_skin_gap_m':height,'invalid_inputs_rejected':invalid,
        'stance_and_swing_replay_isolation':'pass','warm_start_v1_to_v2_initial_guess_only':'pass',
        'invalid_layouts_rejected':rejected_layouts,
        'source_sha256':{n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest() for n in ('swing_foot.py','foot_geometry.py')}}
    (ROOT/'reports/swing_foot_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    os._exit(0)
