"""Synthetic angle/invariance checks; no gait-angle acceptance threshold."""
import json
import os
from pathlib import Path
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools'))
from ankle_articulation import plantarflexion_degrees


def rotation(axis, angle):
    result = np.eye(3)
    a, b = ((1, 2), (2, 0), (0, 1))[axis]
    c, s = np.cos(angle), np.sin(angle)
    result[a, a] = result[b, b] = c
    result[a, b], result[b, a] = -s, s
    return result


def main():
    angles = np.array([-25., 0., 12., 40.])
    shanks = np.array([rotation(0, np.radians(30.))] * len(angles))
    feet = shanks @ np.array([rotation(0, np.radians(a)) for a in angles])
    measured = plantarflexion_degrees(shanks, feet)
    assert np.allclose(measured, angles, atol=1e-12)
    whole_body = rotation(2, .7) @ rotation(1, -.2) @ rotation(0, .4)
    assert np.allclose(plantarflexion_degrees(whole_body @ shanks,
                                            whole_body @ feet), angles, atol=1e-12)
    # A visibly pitched foot is not necessarily an extended ankle.
    assert abs(float(plantarflexion_degrees(rotation(0, .7), rotation(0, .7)))) < 1e-12
    rejected = 0
    for a, b in ((np.eye(2), np.eye(2)), (np.eye(3), np.zeros((2, 3, 3))),
                 (np.eye(3), np.full((3, 3), np.nan))):
        try:
            plantarflexion_degrees(a, b)
        except ValueError:
            rejected += 1
    assert rejected == 3
    report = {'status': 'pass', 'scope': 'synthetic rest-calibrated sagittal ankle proxy; no gait acceptance',
              'test_angles_degrees': angles.tolist(), 'measured_degrees': measured.tolist(),
              'global_motion_invariance': True, 'equal_foot_shank_rotation_is_zero': True,
              'invalid_inputs_rejected': rejected}
    (ROOT / 'reports/ankle_articulation_contract.json').write_text(
        json.dumps(report, indent=2) + '\n')
    print(json.dumps(report), flush=True)


if __name__ == '__main__':
    try:
        main()
    except BaseException:
        import traceback
        traceback.print_exc()
        if 'bpy' in sys.modules:
            sys.stdout.flush(); sys.stderr.flush(); os._exit(1)
        raise
    if 'bpy' in sys.modules:
        sys.stdout.flush(); os._exit(0)
