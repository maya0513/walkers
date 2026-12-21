"""Descriptive departure ankle summaries from pinned independent datasets.

Raw CC BY signals stay in the ignored cache; no reference curve or statistics
are imported by authoring. Run reference_gait.py --fetch before this analysis.
"""
import hashlib
import json
import math
from pathlib import Path
import statistics

import reference_gait as ref

ROOT = Path(__file__).resolve().parents[1]


def observe(angles, forces, side, mass, running):
    angle_column = f'{side}ankleAngZ25' if running else f'{side}AnkleAngleZ'
    force_column = f'{side}grfY25' if running else f'{side}GRFY'
    # The dataset's sagittal ankle convention is dorsiflexion positive.
    plantar = [-float(row[angle_column]) for row in angles]
    support = [i for i in range(85) if math.isfinite(float(forces[i][force_column]))
               and float(forces[i][force_column]) > 20/mass]
    last = max(support)
    window = range(max(0, last-10), min(101, last+11))
    peak = max(window, key=plantar.__getitem__)
    return {'last_above_20N_normalized_sample_pct': last,
            'plantarflexion_at_last_support_degrees': plantar[last],
            'maximum_supported_plantarflexion_degrees': max(plantar[i] for i in support),
            'maximum_perideparture_plantarflexion_degrees': plantar[peak],
            'perideparture_maximum_relative_to_last_support_pct': peak-last}


def main():
    provenance, files, run_meta, run_data, trials, walk_data = ref.collect(
        ROOT/'.cache/gait_reference', False)
    run = {item['name']: ref.rows(data) for item, data in run_data}
    walk = {}
    for trial, suffix, _, data in walk_data:
        walk.setdefault(int(trial['Subject']), {})[suffix] = ref.rows(data)
    groups = {}
    running = []
    for ident in range(1, 29):
        rows = run[f'RBDS{ident:03d}processed.txt']
        paired = [observe(rows, rows, side, float(run_meta[ident]['Mass']), True)
                  for side in ('L', 'R')]
        running.append({key: statistics.mean(p[key] for p in paired) for key in paired[0]})
    walking = []
    for trial in trials:
        rows = walk[int(trial['Subject'])]
        paired = [observe(rows['ang'], rows['knt'], side, float(trial['Mass']), False)
                  for side in ('L', 'R')]
        walking.append({key: statistics.mean(p[key] for p in paired) for key in paired[0]})
    for key, values in (('running_2.5_mps', running), ('walking_nearest_1.4_mps', walking)):
        groups[key] = {'participants': len(values),
                       'statistics': {field: ref.distribution(p[field] for p in values) for field in values[0]}}
    report = {'status': 'descriptive_reference_not_motion_input', 'source_articles': provenance,
              'method': 'published 101-point averaged anatomical ankle angles, sign reversed to plantarflexion positive; last normalized sample above20N; departure window last-10..last+10 percent; paired leg means per participant',
              'limitations': ['Published anatomical Cardan angles differ from the character rest-calibrated deformation proxy.',
                             'Last threshold sample is not exact continuous toe-off; averaged-cycle timing differs from individual steps.',
                             'Cohort includes different strike patterns; pooled statistics do not prescribe this character or a correct technique.'],
              'groups': groups, 'source_files': files,
              'analysis_source_sha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest()}
    (ROOT/'reports/ankle_departure_reference.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(groups, indent=2))


if __name__ == '__main__':
    main()
