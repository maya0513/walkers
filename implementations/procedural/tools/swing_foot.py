"""C2 foot/toe recovery controls for the simultaneous whole-body solve.

Stance remains authored by the sole rocker. Interior swing pitches and the
toe-release time are independent variables; contact endpoint jets stay exact.
These are original authoring curves, not captured or measured trajectories.
"""
import numpy as np
from scipy.interpolate import BPoly, CubicSpline


def default_pitches(name):
    return np.radians([60., 0., 0., 12.] if name == 'Jog' else [55., 0., 0., -22.])


def recovery_curves(name, pitches=None, toe_release=.35):
    from motion_authoring import (DUTIES, PUSH_ANGLES, PUSH_RATES,
                                  LANDING_ANGLES, LANDING_RATES, SWING_ROLL_KNOTS)
    pitches = default_pitches(name) if pitches is None else np.asarray(pitches, dtype=float)
    if pitches.shape != (4,) or not np.isfinite(pitches).all():
        raise ValueError('Four finite swing-foot pitch controls are required')
    if not np.isfinite(toe_release) or not .15-1e-10 <= toe_release <= .40+1e-10:
        raise ValueError('Toe release must lie inside the recovering swing')
    toe_release=float(np.clip(toe_release,.15,.40))
    width = 1 - DUTIES[name]
    push, landing = np.radians([PUSH_ANGLES[name], LANDING_ANGLES[name]])
    initial_rate, final_rate = np.radians([PUSH_RATES[name], LANDING_RATES[name]]) * width
    values = np.r_[push, pitches, landing]
    times = np.asarray(SWING_ROLL_KNOTS)
    guide = CubicSpline(times, values, bc_type=((1, initial_rate), (1, final_rate)))
    jets = [[value, guide(t, 1), guide(t, 2)] for t, value in zip(times, values)]
    jets[0] = [push, initial_rate, 0.]
    jets[-1] = [landing, final_rate, 0.]
    roll = BPoly.from_derivatives(times, jets)
    # Include a constant final interval, so no clamping/extrapolation changes
    # the toe jet when the release time moves during optimisation.
    toe = BPoly.from_derivatives([0., toe_release, 1.],
        [[.85 * push, .85 * initial_rate, 0.], [0., 0., 0.], [0., 0., 0.]])
    return roll, toe
