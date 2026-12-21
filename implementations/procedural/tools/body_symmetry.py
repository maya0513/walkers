"""Reduced offline coordinates for a bilateral full-body gait.

Serialized parameters retain the existing full layout. Only the optimizer's
coordinates shrink: root XYZ, trunk XYZ and pelvis pitch obey a half-cycle
reflection together. Arms already share one curve sampled half a cycle apart.
This does not copy a reference motion or project only the visible pelvis.
"""
import numpy as np


def mirror_control_errors(root, torso, pitch):
    root, torso, pitch = [np.asarray(v, dtype=float) for v in (root, torso, pitch)]
    if (root.ndim != 2 or root.shape[1] != 3 or len(root) < 8 or len(root) % 2
            or torso.shape != root.shape or pitch.shape != (len(root),)
            or not all(np.isfinite(v).all() for v in (root, torso, pitch))):
        raise ValueError('Invalid paired body controls')
    half = len(root)//2
    return np.r_[(root[half:]-root[:half]*[-1., 1., 1.]).ravel(),
                 (torso[half:]-torso[:half]*[1., -1., -1.]).ravel(),
                 pitch[half:]-pitch[:half]]


class BodyMirrorSpace:
    version = 'half_cycle_body_affine_v1'

    def __init__(self, controls, root0, torso0, full_count):
        if (not isinstance(controls, (int, np.integer)) or isinstance(controls, bool)
                or controls < 8 or controls % 2 or not isinstance(full_count, (int, np.integer))
                or full_count < 9*controls+5):
            raise ValueError('Even full-cycle body controls and the full parameter layout required')
        root0, torso0 = np.asarray(root0, dtype=float), np.asarray(torso0, dtype=float)
        if (root0.shape != (controls, 3) or torso0.shape != root0.shape
                or not np.isfinite(root0).all() or not np.isfinite(torso0).all()):
            raise ValueError('Finite root/trunk baseline controls required')
        self.full_count = full_count
        self.pairs = []
        half = controls//2
        for start, baseline, signs in ((0, root0, (-1., 1., 1.)),
                                       (3*controls, torso0, (1., -1., -1.))):
            for row in range(half):
                for axis, sign in enumerate(signs):
                    parent, child = start+3*row+axis, start+3*(row+half)+axis
                    # C = baseline + .1*(parameter-10). Reflect the physical
                    # control C, including an asymmetric baseline's offset.
                    bias = 10*(1-sign)+(sign*baseline[row, axis]-baseline[row+half, axis])/.1
                    self.pairs.append((parent, child, sign, bias))
        for row in range(half):
            self.pairs.append((8*controls+row, 8*controls+row+half, 1., 0.))
        children = {child for _, child, _, _ in self.pairs}
        self.free = np.array([i for i in range(full_count) if i not in children], dtype=int)
        self.reduced_count = len(self.free)
        columns = {int(index): column for column, index in enumerate(self.free)}
        self.matrix = np.zeros((full_count, self.reduced_count))
        self.bias = np.zeros(full_count)
        self.matrix[self.free, np.arange(self.reduced_count)] = 1.
        self.pair_columns = []
        for parent, child, sign, bias in self.pairs:
            column = columns[parent]
            self.matrix[child, column] = sign
            self.bias[child] = bias
            self.pair_columns.append(column)

    def pack(self, full):
        """Orthogonal projection of an initial guess, never an accepted pose."""
        full = np.asarray(full, dtype=float)
        if full.shape != (self.full_count,) or not np.isfinite(full).all():
            raise ValueError('Invalid full body parameter vector')
        reduced = full[self.free].copy()
        for (parent, child, sign, bias), column in zip(self.pairs, self.pair_columns):
            reduced[column] = .5*(full[parent]+sign*(full[child]-bias))
        return reduced

    def expand(self, reduced):
        reduced = np.asarray(reduced, dtype=float)
        if reduced.shape != (self.reduced_count,) or not np.isfinite(reduced).all():
            raise ValueError('Invalid reduced body parameter vector')
        return self.matrix@reduced+self.bias

    def bounds(self, lower, upper):
        """Intersect both partners' original bounds, rather than loosening one."""
        lower, upper = np.asarray(lower, dtype=float), np.asarray(upper, dtype=float)
        if (lower.shape != (self.full_count,) or upper.shape != lower.shape
                or not np.isfinite(lower).all() or not np.isfinite(upper).all()
                or np.any(lower >= upper)):
            raise ValueError('Finite ordered full body bounds required')
        lo, hi = lower[self.free].copy(), upper[self.free].copy()
        for (_, child, sign, bias), column in zip(self.pairs, self.pair_columns):
            a, b = ((lower[child]-bias, upper[child]-bias) if sign > 0 else
                    (bias-upper[child], bias-lower[child]))
            lo[column], hi[column] = max(lo[column], a), min(hi[column], b)
        if np.any(lo >= hi):
            raise ValueError('Body symmetry and parameter bounds have no free feasible interval')
        return lo, hi
