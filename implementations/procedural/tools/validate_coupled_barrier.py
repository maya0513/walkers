"""Barrier-penalty and support_events_42 profile contracts.

Run inside Blender (motion_authoring imports mathutils):
  blender -b source/character.blend -noaudio --python tools/validate_coupled_barrier.py
This checks penalty math and profile isolation only; it is not a motion
acceptance test.
"""
import hashlib,json,math,os,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'));sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
import motion_authoring as motion
from coupled_optimizer import (barrier_residuals,select_blocks,DEFAULT_BARRIER_PREFIXES,
    CONTACT_BARRIER_PREFIXES)


def main():
    blocks={'posture_Left_head_passage_knee':np.array([math.radians(-2.),math.radians(5.)]),
        'posture_mean_pelvis_drop':np.array([-.4]),
        'loading_central_support_load':np.array([-.14,.2]),
        'support_knee':np.array([math.radians(-4.)]),
        'knee_at_30pct':np.array([math.radians(1.)]),
        'contact_wrench':np.array([-.01]),
        'skin_floor':np.array([-1.])}
    values=barrier_residuals(blocks,DEFAULT_BARRIER_PREFIXES,10.)
    # Angle margins normalise by 2 degrees; satisfied margins are exactly
    # zero (no reward for exceeding a posture limit); unselected blocks
    # (contact_wrench here, skin_floor) are excluded.
    expected=[[-10.,0.],[-16.],[-5.6,0.],[-20.],[0.]]
    assert len(values)==len(expected) and all(np.allclose(v,e) for v,e in zip(values,expected))
    contact=barrier_residuals(blocks,DEFAULT_BARRIER_PREFIXES+CONTACT_BARRIER_PREFIXES,10.)
    assert np.allclose(contact[-1],[-.1])
    assert all((v==0.).all() for v in barrier_residuals(blocks,DEFAULT_BARRIER_PREFIXES,0.))
    for bad in (-1.,float('nan'),float('inf')):
        try:barrier_residuals(blocks,DEFAULT_BARRIER_PREFIXES,bad)
        except ValueError:pass
        else:raise AssertionError('Invalid barrier weight accepted')
    assert set(select_blocks(blocks,('posture_','support_knee')))=={
        'posture_Left_head_passage_knee','posture_mean_pelvis_drop','support_knee'}
    assert select_blocks(blocks,()) is blocks
    baseline=motion.configure_profile('baseline')
    settings=motion.configure_profile('support_events_42')
    assert motion.DURATIONS['Jog']==42/60 and motion.DUTIES['Jog']==.35
    assert [list(row) for row in settings['stance_knee_guides']['Jog']]==[
        [0,22],[.12,32],[.22,26],[.29,19],[.35,21]]
    jog=settings['support_posture']['Jog']
    assert jog['passage_cap_degrees']==35. and jog['maximum_mean_drop']==.035
    assert jog['knee_at_30pct_cap_degrees']==34.
    assert settings['support_loading']['Jog']['minimum_central_load']==.75
    assert settings['actual_trunk_pose']['Jog']['maximum_range_degrees']==4.5
    assert settings['swing_recovery']['Jog']['minimum_middle_knee_degrees']==85.
    assert settings['body_symmetry']=={'Walk':True,'Jog':True}
    motion.configure_profile('support_events')
    assert 'support_posture' not in motion.profile_settings()
    assert motion.DURATIONS['Jog']==44/60
    assert motion.configure_profile('baseline')==baseline,(
        'Profile selection leaked experimental cadence/settings')
    report={'status':'pass',
        'scope':'barrier penalty math and profile isolation; not whole-body motion acceptance',
        'source_sha256':{n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest() for n in
            ['coupled_optimizer.py','motion_authoring.py','validate_coupled_barrier.py']},
        'baseline_settings_restored':True}
    (ROOT/'reports/coupled_barrier_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print('COUPLED_BARRIER_CONTRACT',json.dumps(report),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();sys.stderr.flush();os._exit(0)
