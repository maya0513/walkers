"""Affine body-coordinate reduction, bounds and continuous C2 reflection."""
import hashlib
import json
import os
from pathlib import Path
import sys
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT/'tools'), str(ROOT/'.cache/authoring')]
import numpy as np
from body_symmetry import BodyMirrorSpace, mirror_control_errors
from coupled_solution import PeriodicControls
from validate_gait_support import body_style_observations,check_body_style
import motion_authoring as motion
from scipy.interpolate import CubicSpline


def main():
    rng = np.random.default_rng(20261030)
    maximum_error = 0.
    dimensions = {}
    for controls, full_count in ((12, 121), (24, 231)):
        root0 = rng.normal(0., .01, (controls, 3))+[.02, -.01, .94]
        torso0 = rng.normal(0., .025, (controls, 3))
        space = BodyMirrorSpace(controls, root0, torso0, full_count)
        dimensions[str(controls)] = [full_count, space.reduced_count]
        full = 10.+rng.normal(0., .4, full_count)
        projected = space.expand(space.pack(full))
        assert np.allclose(space.expand(space.pack(projected)), projected, atol=1e-12)
        untouched = np.r_[np.arange(6*controls, 8*controls), np.arange(9*controls, full_count)]
        assert np.array_equal(projected[untouched], full[untouched])
        lower, upper = np.full(full_count, 6.), np.full(full_count, 14.)
        lo, hi = space.bounds(lower, upper)
        for _ in range(20):
            reduced = rng.uniform(lo, hi)
            expanded = space.expand(reduced)
            assert np.all(expanded >= lower-1e-12) and np.all(expanded <= upper+1e-12)
            assert np.allclose(space.pack(expanded), reduced, atol=1e-12)
        delta = projected-10.
        root = root0+.1*delta[:3*controls].reshape((controls, 3))
        torso = torso0+.1*delta[3*controls:6*controls].reshape((controls, 3))
        pitch = .1*delta[8*controls:9*controls]
        assert abs(mirror_control_errors(root, torso, pitch)).max() < 1e-12
        phases = np.linspace(0., 1., 501)
        for values, signs in ((root, [-1., 1., 1.]), (torso, [1., -1., -1.]), (pitch, 1.)):
            curve = PeriodicControls(values)
            for derivative in range(3):
                error = float(abs(curve(phases+.5, derivative)-curve(phases, derivative)*signs).max())
                maximum_error = max(maximum_error, error)
                assert error < 1e-9, (controls, derivative, error)
        # Bound intersection must account for the partner and its negative
        # sign; checking only the chosen independent half is insufficient.
        parent, child, sign, bias = space.pairs[0]
        changed_lower, changed_upper = lower.copy(), upper.copy()
        changed_lower[child], changed_upper[child] = 10., 10.1
        a, b = space.bounds(changed_lower, changed_upper)
        for theta in (a, b, (a+b)*.5):
            expanded = space.expand(theta)
            assert 10.-1e-12 <= expanded[child] <= 10.1+1e-12
        changed_lower[child], changed_upper[child] = 100., 101.
        try:
            space.bounds(changed_lower, changed_upper)
        except ValueError:
            pass
        else:
            raise AssertionError('Impossible partner bounds accepted')
        # A valid reflected trajectory is not proof of physical naturalness.
        # This contract establishes its kinematic symmetry and representation.
    rejected = 0
    for controls, count in ((7, 100), (11, 121), (12, 100)):
        try:
            BodyMirrorSpace(controls, np.zeros((controls, 3)), np.zeros((controls, 3)), count)
        except ValueError:
            rejected += 1
    assert rejected == 3
    def body_rows(angles, offset=0.):
        result=[]
        for angle in np.radians(angles):
            hips=np.array([offset,0.,.94])
            neck=hips+np.array([0.,-.6*np.sin(angle),.6*np.cos(angle)])
            result.append({'positions':{'Hips':hips.tolist(),'Neck':neck.tolist(),
                'LeftFoot':[.02,0.,.08],'RightFoot':[-.02,0.,.08]},'torso_parameter':0.})
        return result
    relaxed=body_style_observations(body_rows([3.]*20))
    assert not check_body_style('Jog',relaxed)
    rocking=body_style_observations(body_rows(3.+8.*np.sin(np.arange(40)*2*np.pi/40)))
    assert any('rocks excessively' in error for error in check_body_style('Jog',rocking))
    biased=body_style_observations(body_rows([3.]*20,.05))
    assert any('biased' in error for error in check_body_style('Jog',biased))
    translated=body_rows([3.]*20)
    for row in translated:
        for point in row['positions'].values():point[0]+=4.
    assert abs(body_style_observations(translated)['mean_hips_offset_from_paired_ankle_lane_m'])<1e-12
    # Fixed pelvis/chest yaw also participates. Reducing only free controls
    # would leave the asymmetric authored timing underneath those controls.
    yaw=CubicSpline([0.,.2,.6,.8,1.],[-.04,.01,.05,-.03,-.04],bc_type='periodic')
    dummy=SimpleNamespace(load_difference_curves={},body_tracks={('Jog','yaw'):yaw})
    phases=np.arange(256)/256
    motion.configure_profile('balanced_recovery')
    first=motion.Author.body_phase_data(dummy,'Jog',phases)
    second=motion.Author.body_phase_data(dummy,'Jog',(phases+.5)%1)
    assert max(float(abs(a+b).max()) for a,b in zip(first,second))<1e-12
    motion.configure_profile('loaded_recovery')
    legacy=motion.Author.body_phase_data(dummy,'Jog',phases)
    assert np.array_equal(legacy[0],yaw(phases))
    assert np.array_equal(legacy[2],-.8*yaw((phases-.025)%1))
    motion.configure_profile('baseline')
    report = {'status': 'pass', 'scope': 'reduced affine body coordinates, not motion acceptance',
              'full_and_reduced_dimensions': dimensions, 'maximum_continuous_c2_reflection_error': maximum_error,
              'unpaired_arm_swing_and_foot_parameters_unchanged': True,
              'both_partner_bounds_respected': True, 'infeasible_partner_bounds_rejected': True,
              'invalid_layouts_rejected': rejected,
              'independent_actual_pose_rejects_rocking_and_lane_bias':True,
              'body_lane_measurement_translation_invariant':True,
              'fixed_yaw_roll_chest_tracks_share_the_same_reflection':True,
              'legacy_fixed_body_tracks_unchanged':True,
              'source_sha256': hashlib.sha256((ROOT/'tools/body_symmetry.py').read_bytes()).hexdigest()}
    (ROOT/'reports/body_symmetry_contract.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report), flush=True)


if __name__ == '__main__':
    try:
        main()
    except BaseException:
        import traceback
        traceback.print_exc(); sys.stdout.flush(); sys.stderr.flush(); os._exit(1)
    sys.stdout.flush(); os._exit(0)
