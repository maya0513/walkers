"""Rest-calibrated ankle observation, independent of authored foot targets.

The sagittal projection of the foot's rest-up axis into the shank deformation
frame is a geometric proxy. It is not a clinical joint-coordinate/Cardan angle.
Both arguments are proper rest-to-pose deformation rotations in the same frame.
Positive means plantarflexion for this rig (X left, -Y forward, Z up).
"""
import numpy as np


def plantarflexion_degrees(shank, foot):
    shank, foot = np.asarray(shank, dtype=float), np.asarray(foot, dtype=float)
    if shank.shape != foot.shape or shank.shape[-2:] != (3, 3):
        raise ValueError('Matching (...,3,3) deformation rotations required')
    if not np.isfinite(shank).all() or not np.isfinite(foot).all():
        raise ValueError('Nonfinite ankle observation')
    relative = np.swapaxes(shank, -1, -2) @ foot
    # atan2(-up.y, up.z) is sagittal tilt of the rest-up axis. Unlike a
    # Foot->Toes vector, this removes the skeleton's downward rest-foot slope.
    return np.degrees(np.arctan2(-relative[..., 1, 2], relative[..., 2, 2]))
