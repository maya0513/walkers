"""Production constraints on swing recovery order, not sampled motion data.

They keep a later folded-leg keypose from being optimized below the earlier
recovery pose. Root, arms, contact and dynamics still have to be solved jointly.
"""
import numpy as np


def recovery_order_margins(knees,fractions,*,minimum_middle_knee_degrees=85.,middle_fraction=.5,
        early_fraction_end=.4,minimum_middle_lead_degrees=5.,late_extension_start=.58):
    knees=np.asarray(knees,dtype=float);fractions=np.asarray(fractions,dtype=float)
    if knees.ndim!=2 or knees.shape[1]!=len(fractions) or knees.shape[0]!=2:
        raise ValueError('Expected both swing knee curves on the same phase grid')
    if fractions.ndim!=1 or len(fractions)<8 or not np.isfinite(knees).all() or not np.isfinite(fractions).all():
        raise ValueError('Missing or nonfinite recovery observations')
    if not (np.diff(fractions)>0).all() or fractions[0]>0. or fractions[-1]<1.:
        raise ValueError('Recovery phase grid must cover the ordered full swing')
    if not np.isfinite([minimum_middle_knee_degrees,middle_fraction,early_fraction_end,
            minimum_middle_lead_degrees,late_extension_start]).all():
        raise ValueError('Nonfinite recovery production limits')
    if not (0.<minimum_middle_knee_degrees<115. and 0.<early_fraction_end<middle_fraction<=late_extension_start<.9
            and 0.<minimum_middle_lead_degrees<30.):
        raise ValueError('Invalid recovery production limits')
    middle=np.array([np.interp(middle_fraction,fractions,row) for row in knees])
    early=knees[:,fractions<=early_fraction_end]
    return {'middle_recovery_knee':middle-np.radians(minimum_middle_knee_degrees),
        'recovery_peak_order':(middle[:,None]-early-np.radians(minimum_middle_lead_degrees)).ravel()}


def departure_margins(knees,fractions,initial_speed,*,duration,duty,
        maximum_extension_degrees_per_second=100.,maximum_early_loss_degrees=2.5,early_cycle_fraction=.03):
    """Limit an extension/recoil reversal immediately after toe-off.

    These are character production criteria. They allow a small continuing
    extension; they do not require every runner's knee to flex at toe-off.
    Speeds are radians/second and fractions refer to the swing interval.
    """
    knees=np.asarray(knees,dtype=float);fractions=np.asarray(fractions,dtype=float)
    initial_speed=np.asarray(initial_speed,dtype=float)
    settings=np.asarray([duration,duty,maximum_extension_degrees_per_second,
                         maximum_early_loss_degrees,early_cycle_fraction])
    if (fractions.ndim!=1 or len(fractions)<8 or knees.shape!=(2,len(fractions)) or initial_speed.shape!=(2,)
            or not np.isfinite(knees).all() or not np.isfinite(fractions).all() or not np.isfinite(initial_speed).all()
            or not np.isfinite(settings).all() or not (np.diff(fractions)>0).all()
            or fractions[0]!=0. or fractions[-1]!=1. or duration<=0. or not 0.<duty<1.
            or not 0.<maximum_extension_degrees_per_second<500. or not 0.<maximum_early_loss_degrees<10.
            or not 0.<early_cycle_fraction<min(.1,1.-duty)):
        raise ValueError('Invalid departure observations or production limits')
    end=early_cycle_fraction/(1.-duty)
    early=np.concatenate((knees[:,fractions<=end],
        np.array([np.interp(end,fractions,row) for row in knees])[:,None]),axis=1)
    return {'departure_extension_speed':initial_speed+np.radians(maximum_extension_degrees_per_second),
        'departure_knee_loss':(early-knees[:,0,None]+np.radians(maximum_early_loss_degrees)).ravel()}


def recovery_rate_margins(curves,duration,duty,*,maximum_speed_degrees_per_second=750.,
        maximum_acceleration_degrees_per_second_squared=20000.,early_interval_seconds=.08,
        maximum_early_speed_degrees_per_second=650.,maximum_early_acceleration_degrees_per_second_squared=16000.):
    """Continuous production limits, distinct from filtered reference statistics."""
    from scipy.interpolate import BPoly,PPoly
    from analyze_swing_polynomials import extremum
    settings=np.asarray([duration,duty,maximum_speed_degrees_per_second,
        maximum_acceleration_degrees_per_second_squared,early_interval_seconds,
        maximum_early_speed_degrees_per_second,maximum_early_acceleration_degrees_per_second_squared])
    if (not np.isfinite(settings).all() or duration<=0. or not 0.<duty<1.
            or min(settings[2:])<=0. or early_interval_seconds>duration*(1.-duty)
            or set(curves)!={'Left','Right'}):
        raise ValueError('Invalid continuous recovery-rate settings')
    seconds=duration*(1.-duty);speeds=[];accelerations=[];early_speeds=[];early_accelerations=[]
    for side in ('Left','Right'):
        curve=curves[side]
        if (curve.c.ndim!=3 or curve.c.shape[0]!=6 or curve.c.shape[2]!=2
                or curve.x[0]!=0. or curve.x[-1]!=1. or not (np.diff(curve.x)>0.).all()
                or not np.isfinite(curve.c).all()):raise ValueError('Invalid recovery polynomial')
        knee=PPoly.from_bernstein_basis(BPoly(curve.c[:,:,1],curve.x))
        speeds.append(np.degrees(extremum(knee,1)['absolute_maximum'])/seconds)
        accelerations.append(np.degrees(extremum(knee,2)['absolute_maximum'])/seconds**2)
        early_speeds.append(np.degrees(extremum(knee,1,upper=early_interval_seconds/seconds)['absolute_maximum'])/seconds)
        early_accelerations.append(np.degrees(extremum(knee,2,upper=early_interval_seconds/seconds)['absolute_maximum'])/seconds**2)
    return {'recovery_continuous_speed':1.-np.asarray(speeds)/maximum_speed_degrees_per_second,
        'recovery_continuous_acceleration':1.-np.asarray(accelerations)/maximum_acceleration_degrees_per_second_squared,
        'recovery_early_speed':1.-np.asarray(early_speeds)/maximum_early_speed_degrees_per_second,
        'recovery_early_acceleration':1.-np.asarray(early_accelerations)/maximum_early_acceleration_degrees_per_second_squared}


def terminal_rate_margins(curves, duration, duty, maximum_speed_degrees_per_second,
                         terminal_fraction=.85):
    """Certify terminal swing including its boundary and between-grid peaks."""
    from scipy.interpolate import BPoly, PPoly
    from analyze_swing_polynomials import extremum
    if (not np.isfinite([duration, duty, maximum_speed_degrees_per_second, terminal_fraction]).all()
            or duration <= 0 or not 0 < duty < 1 or maximum_speed_degrees_per_second <= 0
            or not 0 < terminal_fraction < 1 or set(curves) != {'Left', 'Right'}):
        raise ValueError('Invalid terminal-rate settings')
    seconds = duration*(1-duty)
    speeds = []
    for side in ('Left', 'Right'):
        curve = curves[side]
        if (curve.c.ndim != 3 or curve.c.shape != (6, len(curve.x)-1, 2)
                or curve.x[0] != 0 or curve.x[-1] != 1 or not (np.diff(curve.x) > 0).all()
                or not np.isfinite(curve.c).all() or not np.isfinite(curve.x).all()):
            raise ValueError('Invalid terminal-rate polynomial')
        knee = PPoly.from_bernstein_basis(BPoly(curve.c[:, :, 1], curve.x))
        speeds.append(np.degrees(extremum(knee, 1, lower=terminal_fraction)['absolute_maximum'])/seconds)
    return 1.-np.asarray(speeds)/maximum_speed_degrees_per_second
