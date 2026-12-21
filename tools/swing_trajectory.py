"""Convex minimum-jerk swing fitting with fixed contact-endpoint C2 jets.

All curves use swing-normalized u in [0,1], world-space metres. This optimizer
does not move the pelvis or contact endpoints. Its reference is the author's
own foot guide, never measured motion. The foot orientation/sole model supplies
floor_curve(u), the minimum acceptable *ankle* world Z at that orientation.
"""
from pathlib import Path
import math
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'.cache/authoring'))
import clarabel
from scipy import sparse
from scipy.interpolate import BSpline


class SwingTrajectoryError(RuntimeError):
    def __init__(self, message, report):
        super().__init__(message)
        self.report = report


def _samples(curve, values, dimensions):
    values = np.asarray(values, dtype=float)
    try:
        sampled = np.asarray(curve(values), dtype=float)
        if sampled.shape == ((len(values), dimensions) if dimensions > 1 else (len(values),)):
            return sampled
    except (TypeError, ValueError, AttributeError):
        pass
    return np.asarray([curve(float(t)) for t in values], dtype=float).reshape((len(values), dimensions) if dimensions > 1 else (len(values),))


def _smooth(values):
    t = np.clip(values, 0., 1.)
    return t*t*t*(10+t*(-15+6*t))


def _quadrature(knots, points):
    nodes, weights = np.polynomial.legendre.leggauss(points)
    times, scales = [], []
    for a, b in zip(knots[:-1], knots[1:]):
        if b-a > 1e-12:
            times.extend((a+b)/2+(b-a)*nodes/2)
            scales.extend((b-a)*weights/2)
    return np.asarray(times), np.asarray(scales)


def optimize_swing_trajectory(guide, hip_curve, *, upper_leg_length,
                              lower_leg_length, floor_curve, duration,
                              minimum_knee_degrees=12., knee_fade_fraction=.10,
                              control_count=20, sample_count=65,
                              dense_count=513, max_refinements=5,
                              guide_weight=1., jerk_weight=3e-7,
                              feasibility_tolerance_m=1e-5,
                              locked_axes=(0,),
                              maximum_foot_height_relative_to_hip_m=-.10,
                              maximum_guide_deviation_m=.10,
                              knot_spacing='uniform'):
    """Return ``(degree-5 BSpline, report)`` or raise SwingTrajectoryError.

    guide(u,nu) supplies its exact 0th/1st/2nd endpoint derivatives with
    respect to u. hip_curve(u)->XYZ is the fixed candidate hip path.
    floor_curve(u)->Z includes the oriented sole and desired swing clearance.
    The knee-angle lower bound becomes a maximum hip-to-ankle reach cone.
    The bound remains at the requested minimum when the fixed endpoint knee
    permits it. Only more extended endpoints receive a C2 transition from
    their own angle (with .25 degree numerical margin), never a gratuitous
    relaxation to a straight leg. Endpoint jets are not projected.
    locked_axes preserves constant guide coordinates (default: lateral X),
    so a caller cannot accidentally discard a lateral reach correction later.
    The foot stays below the hip by the production height allowance. Large
    departures from the authored guide are rejected separately from geometry.
    """
    if control_count < 8 or sample_count < 9 or dense_count < sample_count or max_refinements < 0:
        raise ValueError('Insufficient control/collocation/dense samples')
    if duration <= 0 or min(upper_leg_length, lower_leg_length) <= 0:
        raise ValueError('Duration and leg lengths must be positive')
    if not (0 <= minimum_knee_degrees < 150 and 0 < knee_fade_fraction <= .5):
        raise ValueError('Invalid knee bound or endpoint fade')
    locked_axes = tuple(locked_axes)
    if len(set(locked_axes)) != len(locked_axes) or any(axis not in (0, 1, 2) for axis in locked_axes):
        raise ValueError('locked_axes must contain unique axis indices 0, 1, 2')
    if maximum_foot_height_relative_to_hip_m is not None and not np.isfinite(maximum_foot_height_relative_to_hip_m):
        raise ValueError('Maximum foot height must be finite or None')
    if maximum_guide_deviation_m is not None and (not np.isfinite(maximum_guide_deviation_m) or maximum_guide_deviation_m < 0):
        raise ValueError('Maximum guide deviation must be nonnegative and finite or None')
    if knot_spacing not in ('uniform', 'cosine'):
        raise ValueError('knot_spacing must be uniform or cosine')
    degree = 5
    nodes = np.linspace(0., 1., control_count-degree+1)
    if knot_spacing == 'cosine':
        nodes = .5-.5*np.cos(np.pi*nodes)
    interior = nodes[1:-1]
    knots = np.concatenate((np.zeros(degree+1), interior, np.ones(degree+1)))
    basis = BSpline(knots, np.eye(control_count), degree)
    jets = np.asarray([[guide(t, order) for order in range(3)] for t in (0., 1.)], dtype=float)
    if jets.shape != (2, 3, 3) or not np.isfinite(jets).all():
        raise ValueError('guide must return finite XYZ for guide(u,nu), nu=0,1,2')
    report = {'method': 'degree5_BSpline_minimum_jerk_SOC_reach_floor_C2_end_jets',
              'acceptance_scope': 'sampled reach/floor constraints and fixed C2 endpoint jets only; not a naturalness or full-body dynamics verdict',
              'duration_seconds': float(duration), 'control_points': control_count,
              'knot_spacing': knot_spacing,
              'minimum_air_knee_degrees': minimum_knee_degrees,
              'knee_endpoint_fade_fraction': knee_fade_fraction,
              'guide_weight': guide_weight, 'jerk_weight_normalized_u': jerk_weight,
              'locked_constant_axes': list(locked_axes),
              'maximum_foot_height_relative_to_hip_m': maximum_foot_height_relative_to_hip_m,
              'maximum_guide_deviation_m': maximum_guide_deviation_m,
              'quality_limits_are': 'character-production guardrails, not universal human gait criteria',
              'endpoint_position_policy': 'fixed; infeasible contact endpoints require author/pelvis repair',
              'refinement_history': []}
    length1, length2 = float(upper_leg_length), float(lower_leg_length)
    end_hips = _samples(hip_curve, [0., 1.], 3)
    end_floor = _samples(floor_curve, [0., 1.], 1)
    endpoint_distances = np.linalg.norm(jets[:, 0]-end_hips, axis=1)
    endpoint_cosine = np.clip((endpoint_distances**2-length1**2-length2**2)/(2*length1*length2), -1., 1.)
    endpoint_knees = np.degrees(np.arccos(endpoint_cosine))
    endpoint_bounds = np.where(endpoint_knees >= minimum_knee_degrees,
        minimum_knee_degrees, np.maximum(0., endpoint_knees-.25))
    report['endpoint_minimum_knee_degrees'] = endpoint_bounds.tolist()

    def radius(u):
        u = np.asarray(u, dtype=float)
        theta_degrees = minimum_knee_degrees-(minimum_knee_degrees-endpoint_bounds[0])*(1-_smooth(u/knee_fade_fraction))
        theta_degrees -= (minimum_knee_degrees-endpoint_bounds[1])*(1-_smooth((1-u)/knee_fade_fraction))
        theta = np.radians(theta_degrees)
        return np.sqrt(length1*length1+length2*length2+2*length1*length2*np.cos(theta))

    endpoint_errors = []
    for j, t in enumerate((0., 1.)):
        relative = jets[j, 0]-end_hips[j]
        distance = float(np.linalg.norm(relative))
        reach = float(distance-radius(t))
        full_extension_margin = length1+length2-distance
        floor = float(end_floor[j]-jets[j, 0, 2])
        ceiling = None if maximum_foot_height_relative_to_hip_m is None else float(jets[j, 0, 2]-end_hips[j, 2]-maximum_foot_height_relative_to_hip_m)
        # A feasible point can still leave the reach sphere almost instantly.
        # Expose that inherited endpoint problem rather than treating a fitted
        # curve's geometric feasibility as evidence of a natural push-off.
        step = 1e-4
        offsets = np.arange(5)*step*(1 if t == 0 else -1)
        hip_fit = np.polynomial.polynomial.polyfit(offsets,
            _samples(hip_curve, t+offsets, 3), 4)
        relative_velocity = (jets[j, 1]-hip_fit[1])/duration
        radial_speed = float(np.dot(relative, relative_velocity)/max(distance, 1e-12))
        cosine = np.clip((distance**2-length1**2-length2**2)/(2*length1*length2), -1., 1.)
        endpoint_errors.append({'u': t, 'reach_excess_m': reach,
                                'floor_penetration_m': floor,
                                'foot_height_above_allowed_hip_relative_maximum_m': ceiling,
                                'geometric_knee_degrees': float(np.degrees(np.arccos(cosine))),
                                'relative_leg_length_speed_mps': radial_speed,
                                'linear_time_to_full_extension_seconds': max(0., full_extension_margin)/radial_speed if radial_speed > 1e-8 else None,
                                'position_m': jets[j, 0].tolist(),
                                'hip_m': end_hips[j].tolist()})
    report['endpoints'] = endpoint_errors
    if any(max(e['reach_excess_m'], e['floor_penetration_m'], e['foot_height_above_allowed_hip_relative_maximum_m'] if e['foot_height_above_allowed_hip_relative_maximum_m'] is not None else -np.inf) > feasibility_tolerance_m for e in endpoint_errors):
        report['status'] = 'infeasible_endpoint'
        raise SwingTrajectoryError('Swing contact endpoint is outside the fixed hip/sole feasible region', report)

    # Integrate squared third derivatives exactly on every spline knot span.
    spans = np.unique(knots)
    tj, wj = _quadrature(spans, 3)
    d3 = basis(tj, 3)
    guide_breaks = getattr(guide, 'x', spans)
    merged = np.unique(np.concatenate((spans, np.clip(np.asarray(guide_breaks), 0, 1))))
    tg, wg = _quadrature(merged, 6)
    bg = basis(tg)
    reference = _samples(guide, tg, 3)
    for axis in locked_axes:
        if np.max(np.abs(reference[:, axis]-jets[0, 0, axis])) > 1e-8 or np.max(np.abs(jets[:, 1:, axis])) > 1e-8:
            raise ValueError('A locked axis must be constant in the guide and endpoint jets')
    q_one = guide_weight*(bg.T@(wg[:, None]*bg))+jerk_weight*(d3.T@(wj[:, None]*d3))+1e-10*np.eye(control_count)
    p = sparse.block_diag([2*q_one]*3, format='csc')
    q = np.concatenate([-2*guide_weight*(bg.T@(wg*reference[:, axis])) for axis in range(3)])
    equality, target = [], []
    for axis in range(3):
        for endpoint, t in enumerate((0., 1.)):
            for order in range(3):
                coefficients = basis(t, order)
                scale = max(1., float(np.linalg.norm(coefficients)))
                row = np.zeros(3*control_count)
                row[axis*control_count:(axis+1)*control_count] = coefficients/scale
                equality.append(row)
                target.append(jets[endpoint, order, axis]/scale)
    for axis in locked_axes:
        # Endpoint control triplets are already determined by exact jets.
        # Lock the remaining controls to the constant coordinate; tiny input
        # jet roundoff does not introduce contradictory equalities.
        for control in range(3, control_count-3):
            row = np.zeros(3*control_count)
            row[axis*control_count+control] = 1.
            equality.append(row)
            target.append(jets[0, 0, axis])
    equality, target = np.asarray(equality), np.asarray(target)
    times = np.linspace(0, 1, sample_count)
    dense_times = np.linspace(0, 1, dense_count)
    dense_hips = _samples(hip_curve, dense_times, 3)
    dense_floor = _samples(floor_curve, dense_times, 1)
    dense_radius = radius(dense_times)
    settings = clarabel.DefaultSettings()
    settings.verbose = False
    settings.max_iter = 200
    settings.tol_gap_abs = settings.tol_gap_rel = settings.tol_feas = 1e-9
    solution_curve = None
    for refinement in range(max_refinements+1):
        b = basis(times)
        hips = _samples(hip_curve, times, 3)
        floors = _samples(floor_curve, times, 1)
        radii = radius(times)
        floor_rows = np.zeros((len(times), 3*control_count))
        floor_rows[:, 2*control_count:] = -b
        matrices = [equality, floor_rows]
        right = [target, -floors]
        if maximum_foot_height_relative_to_hip_m is not None:
            matrices.append(-floor_rows)
            right.append(hips[:, 2]+maximum_foot_height_relative_to_hip_m)
        cones = [clarabel.ZeroConeT(len(target)), clarabel.NonnegativeConeT(len(times)*(1 if maximum_foot_height_relative_to_hip_m is None else 2))]
        for i in range(len(times)):
            matrix = np.zeros((4, 3*control_count))
            for axis in range(3):
                matrix[axis+1, axis*control_count:(axis+1)*control_count] = b[i]
            matrices.append(matrix)
            right.append(np.concatenate(([radii[i]], hips[i])))
            cones.append(clarabel.SecondOrderConeT(4))
        solver = clarabel.DefaultSolver(sparse.triu(p, format='csc'), q,
                                       sparse.csc_matrix(np.vstack(matrices)),
                                       np.concatenate(right), cones, settings)
        solution = solver.solve()
        state = str(solution.status)
        if state not in ('Solved', 'AlmostSolved'):
            report.update({'status': state, 'failed_refinement': refinement,
                           'collocation_samples': len(times),
                           'solver_iterations': int(solution.iterations)})
            raise SwingTrajectoryError('Swing SOC/floor/endpoint-jet constraints are '+state, report)
        coefficients = np.asarray(solution.x).reshape(3, control_count).T
        # Restore the prescribed endpoint control triplets exactly. Constraint
        # row scaling helps the solve; this removes its harmless jet roundoff.
        for axis in range(3):
            for endpoint, indices in ((0, [0, 1, 2]), (1, [control_count-3, control_count-2, control_count-1])):
                t = float(endpoint)
                local = np.stack([basis(t, order)[indices] for order in range(3)])
                coefficients[indices, axis] = np.linalg.solve(local, jets[endpoint, :, axis])
        solution_curve = BSpline(knots, coefficients, degree)
        positions = solution_curve(dense_times)
        distances = np.linalg.norm(positions-dense_hips, axis=1)
        reach_error = distances-dense_radius
        floor_error = dense_floor-positions[:, 2]
        height_error = np.full_like(floor_error, -np.inf) if maximum_foot_height_relative_to_hip_m is None else positions[:, 2]-dense_hips[:, 2]-maximum_foot_height_relative_to_hip_m
        violation = np.maximum(np.maximum(reach_error, floor_error), height_error)
        maximum = float(violation.max())
        report['refinement_history'].append({'iteration': refinement, 'solver_status': state,
                                             'solver_iterations': int(solution.iterations),
                                             'constraint_samples': len(times),
                                             'dense_reach_excess_m': float(reach_error.max()),
                                             'dense_foot_height_excess_m': None if maximum_foot_height_relative_to_hip_m is None else float(height_error.max()),
                                             'dense_floor_penetration_m': float(floor_error.max())})
        if maximum <= feasibility_tolerance_m:
            break
        ranked = np.argsort(violation)[::-1]
        additions = dense_times[ranked[:24]][violation[ranked[:24]] > feasibility_tolerance_m]
        times = np.unique(np.concatenate((times, additions)))
    else:
        report['status'] = 'dense_check_failed'
        raise SwingTrajectoryError('Swing path violates reach/floor between constraint samples', report)
    reference_dense = _samples(guide, dense_times, 3)
    deviation = np.linalg.norm(positions-reference_dense, axis=1)
    cosine = np.clip((distances**2-length1**2-length2**2)/(2*length1*length2), -1., 1.)
    knee_degrees = np.degrees(np.arccos(cosine))
    knee_speed = np.gradient(knee_degrees, duration/(dense_count-1))
    report.update({'status': 'pass', 'dense_samples': dense_count,
                   'maximum_locked_axis_deviation_m': float(max((np.max(np.abs(positions[:, axis]-jets[0, 0, axis])) for axis in locked_axes), default=0.)),
                   'maximum_dense_reach_excess_m': float(reach_error.max()),
                   'maximum_dense_floor_penetration_m': float(floor_error.max()),
                   'maximum_dense_foot_height_excess_m': None if maximum_foot_height_relative_to_hip_m is None else float(height_error.max()),
                   'guide_deviation_rms_m': float(np.sqrt(np.mean(deviation**2))),
                   'guide_deviation_max_m': float(deviation.max()),
                   'maximum_ankle_jerk_mps3': float(np.linalg.norm(solution_curve(dense_times, 3), axis=1).max()/duration**3),
                   'minimum_geometric_knee_degrees': float(knee_degrees.min()),
                   'maximum_geometric_knee_angular_speed_degps': float(np.abs(knee_speed).max()),
                   'endpoint_jet_error_normalized_u': [[float(np.linalg.norm(solution_curve(t, order)-jets[j, order])) for order in range(3)] for j, t in enumerate((0., 1.))]})
    if maximum_guide_deviation_m is not None and float(deviation.max()) > maximum_guide_deviation_m:
        report['status'] = 'quality_rejected'
        raise SwingTrajectoryError('Swing fit departs too far from the authored guide; repair the contact endpoints or whole-body motion', report)
    return solution_curve, report
