"""Contact-relative whole-body loading guards for a light authored jog.

These are selected production constraints, not measured GRF, muscle simulation
or a claim that every human runner follows one curve. Joint motion is not
prescribed here: the optimizer must coordinate the whole body to satisfy them.
"""
import numpy as np

from body_dynamics import GRAVITY, derivative


def loading_margins(com, force, phases, duty, duration, *, velocity_tolerance=.03,
                    minimum_central_load=.8, minimum_compression=.005):
    com, force, phases = [np.asarray(v, dtype=float) for v in (com, force, phases)]
    if phases.ndim != 1:
        raise ValueError('One-dimensional cycle phases required')
    count = len(phases)
    if (com.shape != (count, 3) or force.shape != com.shape
            or count < 20 or not all(np.isfinite(v).all() for v in (com, force, phases))):
        raise ValueError('Finite whole-cycle COM, force and phase observations required')
    if not (0 < duty < .5 and duration > 0 and velocity_tolerance >= 0
            and minimum_central_load > 0 and minimum_compression > 0):
        raise ValueError('Invalid authored single-support loading settings')
    if (not np.isfinite([duty, duration, velocity_tolerance, minimum_central_load,
                         minimum_compression]).all()
            or not np.allclose(phases, np.arange(count)/count, atol=1e-12, rtol=0)):
        raise ValueError('Uniform endpoint-exclusive cycle phases required')
    velocity = derivative(com, duration/count)[:, 2]
    normal = force[:, 2]/GRAVITY
    compression, rebound, load, depth = [], [], [], []
    cyclic_phase = np.r_[phases, 1.]
    cyclic_height = np.r_[com[:, 2], com[0, 2]]
    for offset in (0., .5):
        local = ((phases+offset) % 1)/duty
        accepting = (local >= .12) & (local <= .45)
        departing = (local >= .62) & (local <= .93)
        central = (local >= .25) & (local <= .70)
        if not all(mask.any() for mask in (accepting, departing, central)):
            raise ValueError('Insufficient samples in support-relative windows')
        compression.extend((velocity_tolerance-velocity[accepting])/.1)
        rebound.extend((velocity_tolerance+velocity[departing])/.1)
        load.extend(normal[central]-minimum_central_load)
        start, middle, end = np.interp(
            (np.array([0., duty*.5, duty])-offset) % 1, cyclic_phase, cyclic_height)
        depth.extend(((start-middle-minimum_compression)/.01,
                      (end-middle-minimum_compression)/.01))
    return {'compression_velocity': np.asarray(compression),
            'rebound_velocity': np.asarray(rebound),
            'central_support_load': np.asarray(load),
            'compression_depth': np.asarray(depth)}
