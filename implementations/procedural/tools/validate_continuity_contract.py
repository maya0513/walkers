"""Contract checks for authored-curve continuity at the generation source.

Positive controls: foot-roll joins resolve under the same one-sided stencil
and float32 quaternion rounding validate_author_curves applies; the swing
quintic interpolates its guides, matches contact jets, joins C2 and beats
the cubic-derivative quintic on integrated squared acceleration.
Negative controls: the former .97 final roll knot and a broken-acceleration
quintic must both be detected as failures.
Run in Blender like the other authoring contracts (mathutils import).
"""
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / ".cache/authoring"))
import numpy as np
from mathutils import Quaternion, Vector
from scipy.interpolate import BPoly, CubicSpline

import motion_authoring as ma


def lagrange_weights(order):
    weights = []
    for i in range(1, 6):
        poly = [1.]
        for j in range(1, 6):
            if i == j:
                continue
            result = [0.] * (len(poly) + 1)
            for k, value in enumerate(poly):
                result[k] -= j * value / (i - j)
                result[k + 1] += value / (i - j)
            poly = result
        weights.append(poly[order] * math.factorial(order))
    return weights


WEIGHTS = [lagrange_weights(k) for k in range(3)]


def roll_join_best(clip, phase):
    """Best one-sided roll velocity/acceleration limit difference, as in
    validate_author_curves, including float32 quaternion components."""
    duration = ma.DURATIONS[clip]

    def function(t):
        # Actual Blender float32 quaternion, as validate_author_curves sees.
        angle = ma.foot_roll_angles(clip, t)[0]
        rotation = Quaternion(Vector((1, 0, 0)), angle)
        return 2 * math.atan2(rotation.x, rotation.w)

    rows = []
    for step in [.002, .001, .0005, .00025, .000125, .0000625, .00003125]:
        sides = []
        for direction in (-1, 1):
            values = [function((phase + direction * step * i) % 1) for i in range(1, 6)]
            sides.append([sum(w * v for w, v in zip(weights, values))
                          / (direction * step * duration) ** order
                          for order, weights in enumerate(WEIGHTS)])
        rows.append([abs(a - b) for a, b in zip(*sides)])
    return [min(row[i] for row in rows) for i in range(3)]


def roll_joins(clip):
    duty = ma.DUTIES[clip]
    joins = {"cycle": 0., "heel_settle": ma.LANDING_SETTLE[clip],
             "push_start": duty - ma.PUSH_PHASE_WIDTHS[clip], "toe_off": duty}
    joins.update({"swing_roll_key_" + str(k): duty + u * (1 - duty)
                  for k, u in enumerate(ma.SWING_ROLL_KNOTS[1:-1])})
    return joins


def check_roll():
    for profile in ("baseline", "support_events"):
        ma.configure_profile(profile)
        for clip in ("Walk", "Jog"):
            for label, phase in roll_joins(clip).items():
                _, velocity, acceleration = roll_join_best(clip, phase)
                assert velocity < .01, (profile, clip, label, velocity)
                assert acceleration < 8., (profile, clip, label, acceleration)
    # Negative control: the former .97 final knot is C2 in exact arithmetic
    # but unresolvable through float32 components; the stencil must see it.
    ma.configure_profile("baseline")
    saved = ma.SWING_ROLL_KNOTS
    try:
        ma.SWING_ROLL_KNOTS = (0., .12, .45, .80, .97, 1.)
        failures = []
        for clip in ("Walk", "Jog"):
            for label, phase in roll_joins(clip).items():
                _, velocity, acceleration = roll_join_best(clip, phase)
                if velocity >= .01 or acceleration >= 8.:
                    failures.append((clip, label))
        assert failures, "former .97 roll knot was not detected"
    finally:
        ma.SWING_ROLL_KNOTS = saved


def integrated_squared_acceleration(curve):
    nodes, weights = np.polynomial.legendre.leggauss(4)
    total = 0.
    for a, b in zip(curve.x[:-1], curve.x[1:]):
        points = (a + b) / 2 + (b - a) * nodes / 2
        total += float(np.sum(curve(points, 2) ** 2 * weights[:, None]) * (b - a) / 2)
    return total


def join_differences(curve):
    worst = [0., 0., 0.]
    for i, t in enumerate(curve.x[1:-1], 1):
        left = BPoly(curve.c[:, i - 1:i], curve.x[i - 1:i + 1])
        right = BPoly(curve.c[:, i:i + 1], curve.x[i:i + 2])
        for order in range(3):
            worst[order] = max(worst[order],
                               float(np.max(np.abs(left(t, order) - right(t, order)))))
    return worst


def check_swing():
    rng = np.random.default_rng(20261222)
    for times in ([0., .24, .48, .73, .90, 1.], [0., .12, .27, .48, .68, .84, 1.]):
        times = np.array(times)
        for _ in range(10):
            values = rng.normal(size=(len(times), 3)) * .3
            jets = np.stack([[values[0], rng.normal(size=3), rng.normal(size=3)],
                             [values[-1], rng.normal(size=3), rng.normal(size=3)]])
            curve = ma.minimum_acceleration_swing(times, values, jets)
            assert np.max(np.abs(curve(times) - values)) < 1e-10
            for order in range(3):
                assert np.max(np.abs(curve([0., 1.], order) - jets[:, order])) < 1e-8
            assert max(join_differences(curve)) < 1e-8
            cubic = CubicSpline(times, values, bc_type=((1, jets[0, 1]), (1, jets[1, 1])))
            borrowed = [[v, cubic(t, 1), cubic(t, 2)] for t, v in zip(times, values)]
            borrowed[0], borrowed[-1] = jets[0], jets[1]
            previous = BPoly.from_derivatives(times, borrowed)
            assert integrated_squared_acceleration(curve) <= \
                integrated_squared_acceleration(previous) * (1 + 1e-9)
    # Negative control: an acceleration jump at a knot must be visible.
    # from_derivatives shares the knot jet, so break one segment directly.
    broken = BPoly.from_derivatives(
        [0., .5, 1.],
        [[[0., 0.], [0., 0.], [0., 0.]],
         [[.1, 0.], [0., 0.], [5., 0.]],
         [[.2, 0.], [0., 0.], [0., 0.]]])
    broken.c[3, 0] += .01
    assert join_differences(broken)[2] > 1e-3
    for mutate in (lambda: ma.minimum_acceleration_swing(
                       [0., .5], [[0.], [1.]],
                       [[[0.], [0.], [0.]], [[1.], [0.], [0.]]]),
                   lambda: ma.minimum_acceleration_swing(
                       [0., .5, 1.], [[0.], [float("nan")], [1.]],
                       [[[0.], [0.], [0.]], [[1.], [0.], [0.]]])):
        try:
            mutate()
        except ValueError:
            pass
        else:
            raise AssertionError("invalid swing input accepted")


def main():
    check_roll()
    check_swing()
    ma.configure_profile("baseline")
    print("CONTINUITY_CONTRACT pass", flush=True)


if __name__ == "__main__":
    main()
