"""Authoring-only sparse nonlinear refinement of evaluated full-body support.

No recorded trajectory is used. Swing targets are frozen within each solve;
root/torso variables are local at the exact baked sampling phases. Refinement
results are not automatically written to Blender, GLB, cache or motion metadata.

Example:
  blender -b source/character.blend --python tools/refine_support.py -- \
    --clip Jog --max-nfev 12 --output /tmp/refine-jog.json
"""
from __future__ import annotations

import argparse
from collections import OrderedDict
import hashlib
import json
from pathlib import Path
import sys
import time

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / ".cache/authoring"))
sys.path.insert(0, str(ROOT / "tools"))
from scipy.optimize import least_squares
from scipy import sparse

from body_dynamics import GRAVITY, angular_momentum, center_of_mass, derivative
from periodic_support import periodic_curve, support_loads


def hull(points):
    points = sorted(set(map(tuple, np.asarray(points, dtype=float)[:, :2])))
    if len(points) <= 2:
        return np.asarray(points, dtype=float).reshape((-1, 2))
    def turn(a, b, c):
        return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    lower, upper = [], []
    for p in points:
        while len(lower) >= 2 and turn(lower[-2], lower[-1], p) <= 1e-12:
            lower.pop()
        lower.append(p)
    for p in reversed(points):
        while len(upper) >= 2 and turn(upper[-2], upper[-1], p) <= 1e-12:
            upper.pop()
        upper.append(p)
    return np.asarray(lower[:-1]+upper[:-1])


def outside_vector(point, polygon):
    """Vector from closest point on a convex support hull; zero inside."""
    point = np.asarray(point, dtype=float)
    if not len(polygon):
        return point.copy()
    if len(polygon) == 1:
        return point-polygon[0]
    a, b = polygon, np.roll(polygon, -1, axis=0)
    edge = b-a
    rel = point-a
    cross = edge[:, 0]*rel[:, 1]-edge[:, 1]*rel[:, 0]
    if len(polygon) >= 3 and cross.min() >= -1e-12:
        return np.zeros(2)
    t = np.clip((rel*edge).sum(axis=1)/np.maximum((edge*edge).sum(axis=1), 1e-20), 0, 1)
    delta = point-(a+t[:, None]*edge)
    return delta[np.argmin((delta*delta).sum(axis=1))]


def knee_ceiling(name, phase, duty):
    if name == "Walk":
        return np.interp(phase, [0, .08, .20, .36, .49, duty], [23, 25, 16, 16, 39.5, 40])
    return np.interp(phase, [0, .10, .20, .30, duty], [33, 45, 45, 34, 38])


def periodic_control_basis(phases, count):
    """Nonnegative periodic cubic B-splines; partition of unity, C2 at knots."""
    phases=np.asarray(phases,dtype=float)%1
    x=phases*count;index=np.floor(x).astype(int);u=x-index
    weights=np.array([(1-u)**3,3*u**3-6*u*u+4,-3*u**3+3*u*u+3*u+1,u**3]).T/6
    basis=np.zeros((len(phases),count))
    for j in range(4):basis[np.arange(len(phases)),(index+j-1)%count]+=weights[:,j]
    return basis


class Evaluator:
    def __init__(self, author, name, solution, *, floor_tolerance=.002, control_count=None):
        from motion_authoring import DURATIONS, DUTIES
        self.author, self.name = author, name
        self.duration, self.duty = DURATIONS[name], DUTIES[name]
        self.root0 = np.asarray(solution["root"], dtype=float)
        self.count = len(self.root0)
        self.torso0 = np.asarray(solution.get("torso", np.zeros_like(self.root0)), dtype=float)
        self.phases = np.arange(self.count)/self.count
        self.control_count=self.count if control_count is None else int(control_count)
        if not 4<=self.control_count<=self.count:raise ValueError('control_count must be between 4 and phase count')
        self.basis=np.eye(self.count) if control_count is None else periodic_control_basis(self.phases,self.control_count)
        self.dt = self.duration/self.count
        self.floor_tolerance = floor_tolerance
        self.input_fingerprints = {
            "solution_sha256": hashlib.sha256(json.dumps(solution, sort_keys=True, default=lambda value: np.asarray(value).tolist()).encode()).hexdigest(),
            "loaded_mesh_sha256": author.mesh_fingerprint.hex(),
            "loaded_rest_sha256": hashlib.sha256(str([(n, [list(row) for row in author.rest[n]]) for n in sorted(author.rest)]).encode()).hexdigest(),
            "disk_authoring_sources_sha256_at_start": {name: hashlib.sha256((ROOT/"tools"/name).read_bytes()).hexdigest()
                for name in ("refine_support.py", "motion_authoring.py", "periodic_support.py", "body_dynamics.py", "swing_trajectory.py")},
        }
        nominal = support_loads(name, self.phases, self.duty)
        self.ratios = nominal/np.maximum(nominal.sum(axis=1, keepdims=True), 1e-12)
        self.contact = (self.phases[:, None]+np.array([0., .5])) % 1 < self.duty
        self.flight = ~self.contact.any(axis=1)
        zero_contact=(nominal.sum(axis=1)<1e-8)&self.contact.any(axis=1)
        self.ratios[zero_contact]=self.contact[zero_contact]/self.contact[zero_contact].sum(axis=1,keepdims=True)
        self.t = (self.phases[:, None]+np.array([0., .5])) % 1
        # This production transition asks the recovering leg to stop lengthening
        # around toe-off. It is not a universal criterion for human running.
        self.toe_off_window = (self.t >= self.duty-.03) & (self.t <= self.duty+.02)
        self.apply(self.root0, self.torso0)
        # The only permitted refresh: throughout least_squares these targets
        # remain unchanged, preserving phase-local pose dependency.
        if "frozen_swing_curves" in solution:
            for side in ("Left", "Right"):
                author.swing_curves[name, side] = deserialize_swing_curve(solution["frozen_swing_curves"][side])
            if solution.get("constrained_swing", False):
                author.constrained_swings.add(name)
            else:
                author.constrained_swings.discard(name)
        else:
            author.prepare_swing(name, constrained=name in author.constrained_swings)
        self.targets = np.asarray([[list(author.foot(name, side, self.t[i, j])[0])
                                    for j, side in enumerate(("Left", "Right"))]
                                   for i in range(self.count)])
        self.caches = [OrderedDict() for _ in self.phases]
        # A 2mm threshold can exchange distant vertices under a float32 FK
        # perturbation. During one local solve transport the initial material
        # patch continuously; final diagnostics always rebuild the actual
        # floor-near hull, so this approximation cannot manufacture a pass.
        self.patch_indices = [None for _ in self.phases]
        self.pose_evaluations = 0
        self.calls = 0
        self.started = time.monotonic()

    def apply(self, root, torso):
        self.author.root_curves[self.name] = periodic_curve(root)
        self.author.torso_curves[self.name] = periodic_curve(torso)

    def decode(self, x):
        # A positive shifted coordinate makes scipy's relative finite-difference
        # step useful with Blender's float32 matrices, including zero torso keys.
        # diff_step=5e-4 => ~0.5mm root and ~0.001rad torso perturbations.
        delta = (np.asarray(x)-10).reshape((2, self.control_count, 3))
        return self.root0+.1*(self.basis@delta[0]), self.torso0+.2*(self.basis@delta[1])

    def state(self, i, root, torso):
        key = tuple(root)+tuple(torso)
        cache = self.caches[i]
        if key in cache:
            return cache[key]
        p = self.author.pose(self.name, float(self.phases[i]), skin_correct=True)[0]
        positions = {n: np.asarray(m.translation, dtype=float) for n, m in p.items()}
        minima, polygons, actual_polygons, knees, reach, goal_lengths = [], [], [], [], [], []
        if self.patch_indices[i] is None:
            self.patch_indices[i] = []
            for side in ("Left", "Right"):
                points = self.author.skin_contact(p, side)[0]
                mask = points[:, 2] <= self.floor_tolerance
                if not mask.any():
                    mask = points[:, 2] <= points[:, 2].min()+self.floor_tolerance
                self.patch_indices[i].append(np.flatnonzero(mask))
        for j, side in enumerate(("Left", "Right")):
            points = self.author.skin_contact(p, side)[0]
            low = float(points[:, 2].min())
            near = points[points[:, 2] <= self.floor_tolerance]
            # Fallback permits a meaningful COP gradient for an unsupported foot;
            # its positive floor gap remains an explicit separate violation.
            if not len(near):
                near = points[points[:, 2] <= low+self.floor_tolerance]
            minima.append(low)
            actual_polygons.append(hull(near))
            polygons.append(hull(points[self.patch_indices[i][j]]))
            h, k, a = [positions[side+n] for n in ("UpperLeg", "LowerLeg", "Foot")]
            first, second = k-h, a-k
            cosine = np.dot(first, second)/max(np.linalg.norm(first)*np.linalg.norm(second), 1e-12)
            knees.append(np.arccos(np.clip(cosine, -1, 1)))
            reach.append(a-self.targets[i, j])
            goal_lengths.append(float(np.linalg.norm(self.targets[i, j]-h)))
        value = {"positions": positions, "minima": np.asarray(minima), "polygons": polygons,
                 "actual_polygons": actual_polygons,
                 "knees": np.asarray(knees), "reach": np.asarray(reach),
                 "goal_lengths": np.asarray(goal_lengths)}
        cache[key] = value
        if len(cache) > 24:
            cache.popitem(last=False)
        self.pose_evaluations += 1
        return value

    def evaluate(self, x, *, actual_contact=True):
        root, torso = self.decode(x)
        self.apply(root, torso)
        states = [self.state(i, root[i], torso[i]) for i in range(self.count)]
        positions = [s["positions"] for s in states]
        com = np.array([center_of_mass(p) for p in positions])
        acceleration = derivative(com, self.dt, 2)
        force = acceleration+np.array([0., 0., GRAVITY])
        momentum = angular_momentum(positions, self.dt)
        rate = derivative(momentum, self.dt)
        goal_lengths = np.asarray([s["goal_lengths"] for s in states])
        goal_length_velocity = derivative(goal_lengths, self.dt)
        deviations, cops, missing = [], [], []
        for i, s in enumerate(states):
            if self.flight[i]:
                cops.append(np.zeros(2));deviations.append(np.zeros(2));missing.append(0)
                continue
            fz = max(float(force[i, 2]), .02*GRAVITY)
            cop = com[i, :2]+np.array([-rate[i, 1]-com[i, 2]*force[i, 0],
                                       rate[i, 0]-com[i, 2]*force[i, 1]])/fz
            weighted = []
            polygons = s["actual_polygons"] if actual_contact else s["polygons"]
            for j in range(2):
                if self.ratios[i, j] > 1e-8:
                    weighted.append(polygons[j]*self.ratios[i, j])
            polygon = weighted[0] if weighted else np.empty((0, 2))
            if len(weighted) == 2:
                polygon = hull((weighted[0][:, None, :]+weighted[1][None, :, :]).reshape((-1, 2)))
            deviations.append(outside_vector(cop, polygon));cops.append(cop)
            missing.append(sum(s["minima"][j] > self.floor_tolerance and self.ratios[i, j] > .02 for j in range(2)))
        return {"root": root, "torso": torso, "states": states, "com": com, "force": force,
                "momentum_rate": rate, "cop": np.asarray(cops), "cop_deviation": np.asarray(deviations),
                "unsupported_loaded_feet": np.asarray(missing),
                "goal_length_velocity": goal_length_velocity}

    def residual(self, x):
        e = self.evaluate(x, actual_contact=False)
        root, torso, force = e["root"], e["torso"], e["force"]
        jerk = derivative(derivative(root, self.dt, 2), self.dt)
        torso_a = derivative(torso, self.dt, 2)
        rows = []
        for i, s in enumerate(e["states"]):
            flight = self.flight[i]
            support = not flight
            fz = force[i, 2]/GRAVITY
            maximum = 1.8 if self.name == "Walk" else 2.8
            minimum = .55 if self.name == "Walk" else 0.
            knee_hi = np.radians([knee_ceiling(self.name, t, self.duty) for t in self.t[i]])
            knee_low = np.radians(np.where(self.contact[i], 4 if self.name == "Walk" else 12, 12))
            rows.append(np.concatenate((
                force[i]/GRAVITY/.035 if flight else np.zeros(3),
                e["momentum_rate"][i]/(GRAVITY*.05) if flight else np.zeros(3),
                e["cop_deviation"][i]*max(fz, .02)/.008 if support else np.zeros(2),
                [max(minimum-fz, 0)/.04 if support else 0., max(fz-maximum, 0)/.04 if support else 0.],
                [max(np.linalg.norm(force[i, :2])/GRAVITY-.8*fz, 0)/.04 if support else 0.],
                np.maximum(s["knees"]-knee_hi, 0)*self.contact[i]/.10,
                np.maximum(knee_low-s["knees"], 0)/.10,
                np.maximum(e["goal_length_velocity"][i]-.03, 0)*self.toe_off_window[i]/.05,
                (s["reach"]/.003).ravel(),
                np.maximum(-s["minima"]-.001, 0)/.002,
                np.maximum(s["minima"]-.002, 0)*self.contact[i]/.003,
                jerk[i]/100*.02,
                torso_a[i]/200*.02,
                (root[i]-self.root0[i])/.05*.05,
                (torso[i]-self.torso0[i])/.10*.02,
            )))
        self.calls += 1
        result = np.asarray(rows).ravel()
        if not np.isfinite(result).all():
            raise ValueError("Non-finite evaluated support residual")
        return result

    def metrics(self, e):
        loaded = ~self.flight & (e["force"][:, 2] > .02*GRAVITY)
        distances = np.linalg.norm(e["cop_deviation"], axis=1)
        flight_a = np.linalg.norm(e["force"][self.flight], axis=1)/GRAVITY
        flight_h = np.linalg.norm(e["momentum_rate"][self.flight], axis=1)/GRAVITY
        reach = np.asarray([s["reach"] for s in e["states"]])
        knees = np.degrees([s["knees"] for s in e["states"]])
        knee_velocity = derivative(knees, self.dt)
        normal = e["force"][:, 2]/GRAVITY
        friction = np.linalg.norm(e["force"][:, :2], axis=1)/np.maximum(e["force"][:, 2], .02*GRAVITY)
        return {"maximum_required_cop_outside_actual_hull_m": float(distances[loaded].max()) if loaded.any() else None,
                "rms_required_cop_outside_actual_hull_m": float(np.sqrt(np.mean(distances[loaded]**2))) if loaded.any() else None,
                "flight_acceleration_residual_bw_rms": float(np.sqrt(np.mean(flight_a**2))) if len(flight_a) else None,
                "flight_acceleration_residual_bw_max": float(flight_a.max()) if len(flight_a) else None,
                "flight_angular_rate_residual_bw_m_rms": float(np.sqrt(np.mean(flight_h**2))) if len(flight_h) else None,
                "flight_angular_rate_residual_bw_m_max": float(flight_h.max()) if len(flight_h) else None,
                "support_normal_force_bw_min": float(normal[~self.flight].min()),
                "support_normal_force_bw_max": float(normal[~self.flight].max()),
                "support_friction_coefficient_max": float(friction[loaded].max()) if loaded.any() else None,
                "maximum_ik_target_to_evaluated_ankle_difference_m": float(np.linalg.norm(reach, axis=2).max()),
                "maximum_skin_penetration_m": max(0., -min(float(s["minima"].min()) for s in e["states"])),
                "unsupported_loaded_foot_samples": int(e["unsupported_loaded_feet"].sum()),
                "support_knee_flexion_max_deg": float(knees[self.contact].max()),
                "swing_knee_flexion_min_deg": float(knees[~self.contact].min()),
                "maximum_knee_angular_speed_degps": float(np.abs(knee_velocity).max()),
                "maximum_adjacent_knee_angular_velocity_change_degps": float(np.abs(np.roll(knee_velocity, -1, axis=0)-knee_velocity).max()),
                "toe_off_goal_leg_lengthening_velocity_max_mps": float(e["goal_length_velocity"][self.toe_off_window].max()),
                "root_span_m": np.ptp(e["root"], axis=0).tolist(),
                "root_change_from_snapshot_max_m": abs(e["root"]-self.root0).max(axis=0).tolist(),
                "torso_change_from_snapshot_max_deg": np.degrees(abs(e["torso"]-self.torso0).max(axis=0)).tolist(),
                "torso_absolute_max_deg": np.degrees(abs(e["torso"]).max(axis=0)).tolist()}


def serialize_swing_curve(curve):
    """Keep the exact frozen mathematical curve for reproducible refinement."""
    from scipy.interpolate import BPoly, BSpline
    if isinstance(curve, BPoly):
        return {"type": "BPoly", "x": curve.x.tolist(), "c": curve.c.tolist(),
                "extrapolate": curve.extrapolate}
    if isinstance(curve, BSpline):
        return {"type": "BSpline", "t": curve.t.tolist(), "c": curve.c.tolist(),
                "k": int(curve.k), "axis": int(curve.axis), "extrapolate": curve.extrapolate}
    raise TypeError(f"Unsupported frozen swing curve: {type(curve).__name__}")


def deserialize_swing_curve(data):
    from scipy.interpolate import BPoly, BSpline
    if data["type"] == "BPoly":
        return BPoly(np.asarray(data["c"]), np.asarray(data["x"]), extrapolate=data.get("extrapolate", True))
    if data["type"] == "BSpline":
        return BSpline(np.asarray(data["t"]), np.asarray(data["c"]), data["k"],
                       axis=data.get("axis", 0), extrapolate=data.get("extrapolate", True))
    raise ValueError(f"Unknown frozen swing curve type: {data['type']}")


def refine_cycle(author, name, solution=None, *, max_nfev=40, verbose=1, dense=False, diff_step=5e-4, control_count=None):
    """Return root/torso/actual-COM-derived loads plus honest before/after data.

    The caller decides whether to accept a result. No best-effort result is
    automatically cached or declared physically valid by this routine.
    """
    source = author.solutions[name] if solution is None else solution
    if "arm_parameters" in source:
        author.arm_parameters[name] = np.asarray(source["arm_parameters"], dtype=float)
    evaluator = Evaluator(author, name, source,control_count=control_count)
    n = evaluator.count
    k=evaluator.control_count
    initial = np.full(6*k, 10.)
    baseline = evaluator.evaluate(initial)
    before = evaluator.metrics(baseline)
    print("REFINE_BEFORE", name, json.dumps(before), flush=True)
    residual_rows = len(evaluator.residual(initial))//n
    pattern = sparse.lil_matrix((n*residual_rows, k*6), dtype=int)
    for i in range(n):
        for j in ((i+d) % n for d in (-2, -1, 0, 1, 2)):
            for control in np.flatnonzero(evaluator.basis[j]):
                for offset in (0, 3*k):
                    pattern[i*residual_rows:(i+1)*residual_rows, offset+3*control:offset+3*control+3] = 1
    # Keep all shifted variables positive so relative diff_step does not vanish.
    root_bound = np.tile([1.5, 1.5, 1.2], k)
    if control_count is None:
        absolute_torso_bound = np.tile(np.radians([12., 8., 14.]), n)
        torso0 = evaluator.torso0.ravel()
        torso_low=(-absolute_torso_bound-torso0)/.2;torso_high=(absolute_torso_bound-torso0)/.2
    else:
        # Nonnegative partition of unity preserves these conservative absolute
        # bounds for every phase, including between the control points.
        remaining=np.radians([12.,8.,14.])-np.max(abs(evaluator.torso0),axis=0)
        if np.min(remaining)<=0:raise ValueError('Initial torso already exceeds production bounds')
        torso_high=np.tile(remaining/.2,k);torso_low=-torso_high
    lower = np.concatenate((10-root_bound, 10+torso_low))
    upper = np.concatenate((10+root_bound, 10+torso_high))
    start = time.monotonic()
    options = {"tr_solver": "exact"} if dense else {"jac_sparsity": pattern.tocsr(), "tr_solver": "lsmr",
        "tr_options": {"regularize": False, "atol": 1e-10, "btol": 1e-10, "maxiter": 4000}}
    callback_iterations = 0
    def progress(intermediate_result):
        nonlocal callback_iterations
        callback_iterations += 1
        if verbose and callback_iterations % 5 == 0:
            print("REFINE_ITER", name, callback_iterations,
                  "nfev", intermediate_result.nfev,
                  "cost", round(float(intermediate_result.cost), 6), flush=True)
    fit = least_squares(evaluator.residual, initial, bounds=(lower, upper),
                        method="trf", jac="3-point", diff_step=diff_step, x_scale=1.,
                        max_nfev=max_nfev, ftol=1e-8, xtol=None, gtol=1e-5, verbose=verbose,
                        callback=progress, **options)
    final = evaluator.evaluate(fit.x)
    after = evaluator.metrics(final)
    after_surrogate = evaluator.metrics(evaluator.evaluate(fit.x, actual_contact=False))
    actual_total = final["force"][:, 2]/GRAVITY
    report = {"status": "unvalidated_candidate", "method": "sparse_evaluated_full_body_least_squares", "clip": name,
              "acceptance_scope": "optimizer termination and descriptive measurements only; independent geometry/dynamics and visual validation remain required",
              "sample_count": n, "duration": evaluator.duration, "duty": evaluator.duty,
              "control_count":k,"correction_parameterization":"per-phase" if control_count is None else "periodic_C2_nonnegative_cubic_BSpline; physics residuals still evaluated at every phase",
              "swing_targets_frozen_within_solve": True, "measured_motion_used_for_generation": False,
              "constrained_swing": name in author.constrained_swings,
              "optimizer_success": bool(fit.success), "optimizer_status": int(fit.status), "optimizer_message": str(fit.message),
              "nfev": int(fit.nfev), "njev": int(fit.njev or 0), "residual_calls": evaluator.calls,
              "linear_subproblem": "dense_exact_diagnostic" if dense else "sparse_lsmr",
              "finite_difference_relative_step": diff_step,
              "finite_difference_scheme": "central_3point",
              "optimization_contact_patch": "initial floor-near material vertices transported continuously within one local solve; final metrics rebuild actual floor-near hull",
              "inputs": evaluator.input_fingerprints,
              "initial_finite_difference_root_step_m": diff_step,
              "initial_finite_difference_torso_step_rad": 2*diff_step,
              "pose_evaluations": evaluator.pose_evaluations, "elapsed_seconds": time.monotonic()-start,
              "cost": float(fit.cost), "optimality": float(fit.optimality), "before": before, "after": after,
              "after_local_material_patch_surrogate": after_surrogate,
              "bounds": {"root_change_from_snapshot_m": [.15, .15, .12], "torso_absolute_degrees": [12., 8., 14.],
                         "swing_minimum_knee_flexion_degrees": 12., "coefficient_of_friction": .8,
                         "toe_off_goal_leg_lengthening_velocity_max_mps": .03,
                         "toe_off_goal_leg_length_window_phase": [-.03, .02],
                         "support_total_normal_force_bw": [.55, 1.8] if name == "Walk" else [0., 2.8]},
              "root": final["root"].tolist(), "torso": final["torso"].tolist(),
              "arm_parameters": np.asarray(author.arm_parameters[name]).tolist(),
              "frozen_swing_curves": {side: serialize_swing_curve(author.swing_curves[name, side]) for side in ("Left", "Right")},
              "loads": (evaluator.ratios*actual_total[:, None]).tolist(),
              "forces": (evaluator.ratios[:, :, None]*final["force"][:, None, :]/GRAVITY).tolist(),
              "force_space": "blender_world_body_weights",
              "limitations": ["Forces inferred from the approximate body model; no measured force or muscle simulation.",
                  "Final cached swing targets must be retained to reproduce this result; an outer solve may refresh and refine again.",
                  "Model axial-twist inertia remains unobserved. Finite-difference steps are explicit because Blender FK uses float32.",
                  "Hull fallback on unsupported feet is not treated as a valid contact: floor gap and unsupported counts remain explicit.",
                  "The local material-patch hull is an optimization surrogate; reported COP errors use the recomputed actual floor-near hull.",
                  "least_squares success is an optimization termination status, not an assertion that acceptance criteria passed."]}
    print("REFINE_AFTER", name, json.dumps(after), flush=True)
    return report


def main():
    import bpy
    import build_character as build
    from motion_authoring import Author
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--clip", choices=["Walk", "Jog"], default="Jog")
    p.add_argument("--snapshot", type=Path, help="Optional exported solution JSON; default is this Author instance's solution")
    p.add_argument("--seed-dir", type=Path, help="Explicit Walk.json/Jog.json authoring seed; skips unrelated source solving and cache writes")
    p.add_argument("--constrained-swing", action="store_true", help="Fit anatomical-reach/floor-constrained swing before the local solve")
    p.add_argument("--max-nfev", type=int, default=12)
    p.add_argument("--dense", action="store_true", help="Dense exact-subproblem diagnostic; default uses sparse coloring")
    p.add_argument("--diff-step", type=float, default=5e-4)
    p.add_argument("--control-count",type=int,help="Optional periodic cubic control basis for root/torso correction; all physics samples remain active")
    p.add_argument("--output", type=Path, default=Path("/tmp/walkers-refined-support.json"))
    args = p.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    rig, body = bpy.data.objects["Humanoid"], bpy.data.objects["Humanoid_CC0"]
    names = set(build.NAMES.values())
    rest = {b.name: b.matrix_local.copy() for b in rig.data.bones if b.name in names}
    build.DESC = {b.name: [c.name for c in b.children_recursive if c.name in rest] for b in rig.data.bones}
    seeds = {name: json.loads((args.seed_dir/(name+".json")).read_text()) for name in ("Walk", "Jog")} if args.seed_dir else None
    author = Author(rest, body, build.solve_leg, build.aim, build.world_rotate, seed_solutions=seeds)
    if args.snapshot:
        document = json.loads(args.snapshot.read_text())
        snapshot = document[args.clip] if args.clip in document else document
    else:
        snapshot = author.solutions[args.clip]
    if "arm_parameters" in snapshot:
        author.arm_parameters[args.clip] = np.asarray(snapshot["arm_parameters"])
    from swing_trajectory import SwingTrajectoryError
    try:
        if args.constrained_swing:
            author.root_curves[args.clip] = periodic_curve(snapshot["root"])
            author.torso_curves[args.clip] = periodic_curve(snapshot.get("torso", np.zeros_like(snapshot["root"])))
            author.prepare_swing(args.clip, constrained=True)
        result = refine_cycle(author, args.clip, snapshot, max_nfev=args.max_nfev, verbose=2, dense=args.dense, diff_step=args.diff_step,control_count=args.control_count)
    except SwingTrajectoryError as error:
        args.output.write_text(json.dumps({"status": "infeasible_swing_before_refinement", "clip": args.clip,
                                          "error": str(error), "swing_diagnostic": error.report}, indent=2)+"\n")
        raise
    args.output.write_text(json.dumps(result, indent=2)+"\n")
    # Blender audio shutdown hangs on this host; the standalone QA process has
    # no unsaved user data. Match existing batch authoring process behavior.
    import os
    sys.stdout.flush();sys.stderr.flush();os._exit(0)


if __name__ == "__main__":
    main()
