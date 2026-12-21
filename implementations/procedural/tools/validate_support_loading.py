"""Loading rhythm regression: a support/flight force-consistent counterexample.

Run with Blender. No recorded human signals or generated character are needed.
"""
import hashlib
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT/'tools'), str(ROOT/'.cache/authoring')]
import numpy as np

from body_dynamics import GRAVITY, derivative
from periodic_support import vertical_com
from support_loading import loading_margins
from validate_gait_support import support_body_rhythm, check_dynamics
import motion_authoring as motion
from analyze_swing_polynomials import analyze
from scipy.interpolate import BPoly


def main():
    count, duration, duty = 240, .7, .35
    phase = np.arange(count)/count
    loads = np.stack([np.maximum(0., np.sin(np.pi*((phase+offset) % 1)/duty)) *
                      (((phase+offset) % 1) <= duty) for offset in (0., .5)], axis=1)
    loads /= loads.sum(axis=1).mean()
    height = vertical_com(loads, duration, 1.)
    com = np.c_[np.zeros((count, 2)), height]
    force = derivative(com, duration/count, 2)+[0., 0., GRAVITY]
    good = loading_margins(com, force, phase, duty, duration)
    assert min(v.min() for v in good.values()) >= 0, {k:v.min() for k,v in good.items()}
    # Add an interior bounce with compact support. It leaves flight and the
    # cycle boundary exactly unchanged. F = COM''+g still holds by construction,
    # so force matching alone cannot reject this unnatural support rhythm.
    bad_com = com.copy()
    for offset in (0., .5):
        u = (((phase+offset) % 1)/duty-.08)/.72
        bump = np.where((u > 0) & (u < 1), .04*64*u**3*(1-u)**3, 0.)
        bad_com[:, 2] += bump
    bad_force = derivative(bad_com, duration/count, 2)+[0., 0., GRAVITY]
    bad = loading_margins(bad_com, bad_force, phase, duty, duration)
    assert bad['compression_velocity'].min() < 0
    assert bad['central_support_load'].min() < 0
    contact = np.stack([((phase+offset) % 1) <= duty for offset in (0., .5)], axis=1)
    flight = ~contact.any(axis=1)
    assert np.array_equal(bad_com[flight], com[flight])
    rows = [{'feet': {side: {'minimum_skin_height_m': .0005 if contact[i,j] else .1}
                     for j,side in enumerate(('Left','Right'))}} for i in range(count)]
    observed_good = support_body_rhythm(rows, com, duration/count)
    observed_bad = support_body_rhythm(rows, bad_com, duration/count)
    assert all(v['maximum_loading_upward_velocity_mps'] < .05 for v in observed_good.values())
    assert all(v['maximum_loading_upward_velocity_mps'] > .05 for v in observed_bad.values())
    for value in (None, {}, {'Left': observed_good['Left']}, {'Left': {}, 'Right': {}}):
        errors = check_dynamics({'Jog': {'support_body_rhythm': value}})
        assert any('support-body' in error for error in errors), errors
    # A rigid height offset or forward translation must not change loading.
    shifted = loading_margins(com+[0., -4., .2], force, phase, duty, duration)
    assert max(abs(shifted[k]-v).max() for k,v in good.items()) < 1e-10
    motion.configure_profile('coherent_recovery')
    coherent = motion.profile_settings()
    motion.configure_profile('loaded_recovery')
    loaded = motion.profile_settings()
    inherited = {k:v for k,v in loaded.items() if k not in ('name','support_loading')}
    assert inherited == {k:v for k,v in coherent.items() if k != 'name'}
    curve = BPoly.from_derivatives([0., .4, 1.],
        [[np.radians(20), np.radians(10), 0.], [np.radians(24), np.radians(10), 0.],
         [np.radians(30), np.radians(10), 0.]])
    raw = {'x': curve.x.tolist(), 'c': np.repeat(curve.c[:, :, None], 2, axis=2).tolist()}
    candidate = {'status': 'unvalidated_candidate', 'clip': 'Jog', 'duration': .7, 'duty': .35,
                 'swing_coordinates': {'Left': raw, 'Right': raw}}
    candidate['authoring_profile'] = 'coherent_recovery'
    coherent_limits = analyze(candidate)['limits']
    candidate['authoring_profile'] = 'loaded_recovery'
    assert analyze(candidate)['limits'] == coherent_limits
    motion.configure_profile('baseline')
    assert 'support_loading' not in motion.profile_settings()
    invalid = 0
    for bad_phase, bad_duty in ((phase, .6), (phase[::-1], duty), (np.array(1.), duty)):
        try:
            loading_margins(com, force, bad_phase, bad_duty, duration)
        except ValueError:
            invalid += 1
    assert invalid == 3
    report = {'status': 'pass', 'scope': 'authored support-body rhythm contracts; not character naturalness acceptance',
              'consistent_spring_support_minimum_margins': {k:float(v.min()) for k,v in good.items()},
              'interior_bounce_negative_control_margins': {k:float(v.min()) for k,v in bad.items()},
              'flight_positions_unchanged_in_counterexample': True,
              'independent_saved_pose_observer_rejects_bounce': True,
              'height_and_forward_translation_invariance': True,
              'loaded_profile_inherits_all_coherent_guards': True,
              'profile_reset_preserved': True, 'invalid_inputs_rejected': invalid,
              'source_sha256': {n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest()
                                for n in ('support_loading.py','motion_authoring.py','validate_gait_support.py')}}
    (ROOT/'reports/support_loading_contract.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report), flush=True)


if __name__ == '__main__':
    try:
        main()
    except BaseException:
        import traceback
        traceback.print_exc(); sys.stdout.flush(); sys.stderr.flush(); os._exit(1)
    sys.stdout.flush(); os._exit(0)
