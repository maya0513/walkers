"""Synthetic checks for the authoring-only swing conic fit.

Run using Blender's bundled Python with the documented authoring packages.
This does not validate character animation quality or full-body dynamics.
"""
from pathlib import Path
import json
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'.cache/authoring'))
import numpy as np
from scipy.interpolate import BPoly
from swing_trajectory import optimize_swing_trajectory, SwingTrajectoryError


def main():
    hip = lambda u: np.broadcast_to([0., 0., .9], np.shape(u)+(3,))
    floor = lambda u: np.zeros(np.shape(u))+.08
    guides = {
        'ordinary_swing': BPoly.from_derivatives([0, .5, 1], [
            [[0, .2, .08], [0, 0, 0], [0, 0, 0]],
            [[0, 0, .25], [0, -.5, 0], [0, 0, -1]],
            [[0, -.2, .08], [0, 0, 0], [0, 0, 0]]]),
        'unreachable_interior_guide': BPoly.from_derivatives([0, .3, .7, 1], [
            [[0, .2, .08], [0, 0, 0], [0, 0, 0]],
            [[0, .85, .10], [0, 0, 1], [0, 0, 0]],
            [[0, -.6, .3], [0, -1, -1], [0, 0, 0]],
            [[0, -.2, .08], [0, 0, 0], [0, 0, 0]]]),
    }
    cases, failures = {}, []
    for name, guide in guides.items():
        curve, report = optimize_swing_trajectory(guide, hip,
            upper_leg_length=.45, lower_leg_length=.45,
            floor_curve=floor, duration=.45, maximum_guide_deviation_m=None)
        # Independently sample far more densely than the fitter's own check.
        u = np.linspace(0, 1, 10001)
        # These endpoints are more flexed than the requested 12 degrees;
        # there must be no unnecessary straight-leg relaxation near them.
        theta = np.full_like(u, np.radians(12))
        radius = np.sqrt(2*.45**2*(1+np.cos(theta)))
        positions = curve(u)
        reach = float(np.max(np.linalg.norm(positions-hip(u), axis=1)-radius))
        penetration = float(np.max(floor(u)-positions[:, 2]))
        height = float(np.max(positions[:, 2]-hip(u)[:, 2]+.10))
        jets = max(float(np.linalg.norm(curve(t, order)-guide(t, order)))
                   for t in (0., 1.) for order in range(3))
        cases[name] = {'status': report['status'], 'independent_samples': len(u),
                       'reach_excess_m': reach, 'floor_penetration_m': penetration,
                       'hip_relative_height_excess_m': height,
                       'maximum_endpoint_jet_error_normalized_u': jets}
        if reach > 1e-5 or penetration > 1e-5 or height > 1e-5 or jets > 1e-8:
            failures.append(name+': independent geometry/endpoint check')
    impossible = {
        'unreachable_endpoint': BPoly.from_derivatives([0, 1], [
            [[0, .8, 0], [0, 0, 0], [0, 0, 0]],
            [[0, -.2, .08], [0, 0, 0], [0, 0, 0]]]),
        'departure_points_into_floor': BPoly.from_derivatives([0, 1], [
            [[0, .2, .08], [0, 0, -1], [0, 0, 0]],
            [[0, -.2, .08], [0, 0, 0], [0, 0, 0]]]),
    }
    for name, guide in impossible.items():
        try:
            optimize_swing_trajectory(guide, hip, upper_leg_length=.45,
                lower_leg_length=.45, floor_curve=floor, duration=.4)
        except SwingTrajectoryError as error:
            cases[name] = {'status': 'correctly_rejected', 'reason': error.report['status']}
        else:
            failures.append(name+': silently accepted an infeasible input')
    try:
        optimize_swing_trajectory(guides['unreachable_interior_guide'], hip,
            upper_leg_length=.45, lower_leg_length=.45,
            floor_curve=floor, duration=.45)
    except SwingTrajectoryError as error:
        cases['large_guide_change'] = {'status': 'correctly_rejected', 'reason': error.report['status']}
        if error.report['status'] != 'quality_rejected':
            failures.append('Large guide change did not reach the expected quality guard')
    else:
        failures.append('Large guide change silently accepted by production guard')
    result = {'status': 'fail' if failures else 'pass',
              'scope': 'synthetic conic-fit geometry and endpoint checks; not animation quality',
              'cases': cases, 'failures': failures}
    print(json.dumps(result, indent=2))
    return bool(failures)


if __name__ == '__main__':
    raise SystemExit(main())
