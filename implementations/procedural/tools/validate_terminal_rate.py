"""A terminal boundary peak that the former97-point solver guard missed."""
import hashlib
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT/'tools'), str(ROOT/'.cache/authoring')]
import numpy as np
from scipy.interpolate import BPoly
from recovery_order import terminal_rate_margins
from analyze_swing_polynomials import analyze


def main():
    results = {}
    for name, duration, duty, limit in (('Walk', 1., .58, 400.), ('Jog', .7, .35, 650.)):
        seconds = duration*(1-duty)
        target_peak = limit+.5
        change = np.radians(target_peak*seconds*.24/1.875)
        scalar = BPoly.from_derivatives([0., .73, .97, 1.],
            [[np.radians(80.), 0., 0.], [np.radians(80.), 0., 0.],
             [np.radians(80.)-change, 0., 0.], [np.radians(80.)-change, 0., 0.]])
        curve = BPoly(np.stack((np.zeros_like(scalar.c), scalar.c), axis=2), scalar.x)
        grid = np.linspace(0, 1, 97)
        sampled = float(np.degrees(abs(scalar(grid[grid > .85], 1))).max()/seconds)
        assert sampled < limit, (name, sampled)
        margins = terminal_rate_margins({'Left': curve, 'Right': curve}, duration, duty, limit)
        assert np.all(margins < 0)
        exact = (1.-margins[0])*limit
        assert abs(exact-target_peak) < 1e-7
        raw = {'x': curve.x.tolist(), 'c': curve.c.tolist()}
        candidate = {'status': 'unvalidated_candidate', 'clip': name, 'duration': duration, 'duty': duty,
                     'authoring_profile': 'loaded_recovery', 'swing_coordinates': {'Left': raw, 'Right': raw}}
        checked = analyze(candidate)
        assert checked['failures'] and all('terminal knee speed' in s for s in checked['failures']), checked['failures']
        # A nearby slower curve passes both the solver helper and independent
        # saved-polynomial validator, without changing the interval definition.
        safe = BPoly(curve.c*.98, curve.x)
        assert np.all(terminal_rate_margins({'Left': safe, 'Right': safe}, duration, duty, limit) > 0)
        safe_raw = {'x': safe.x.tolist(), 'c': safe.c.tolist()}
        candidate['swing_coordinates'] = {'Left': safe_raw, 'Right': safe_raw}
        assert analyze(candidate)['status'] == 'pass'
        results[name] = {'old_sampled_terminal_peak_deg_s': sampled,
                         'exact_terminal_peak_deg_s': float(exact),
                         'interval_boundary_included': True, 'negative_control_rejected': True}
    rejected = 0
    for duration, duty, limit in ((0., .35, 650.), (.7, 1., 650.), (.7, .35, float('nan'))):
        try:
            terminal_rate_margins({'Left': curve, 'Right': curve}, duration, duty, limit)
        except ValueError:
            rejected += 1
    assert rejected == 3
    report = {'status': 'pass', 'scope': 'exact terminal knee speed, not character acceptance',
              'clips': results, 'invalid_settings_rejected': rejected,
              'source_sha256': {n: hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest()
                                for n in ('recovery_order.py', 'coupled_optimizer.py')}}
    (ROOT/'reports/terminal_rate_contract.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report), flush=True)


if __name__ == '__main__':
    try:
        main()
    except BaseException:
        import traceback
        traceback.print_exc(); sys.stdout.flush(); sys.stderr.flush(); os._exit(1)
    sys.stdout.flush(); os._exit(0)
