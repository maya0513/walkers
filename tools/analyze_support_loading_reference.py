"""Independent support-relative force summaries, never motion input.

The published normalized running forces are N/kg. Their source files stay in
the ignored CC BY reference cache; only attributed participant summaries leave
it. This does not recover COM from lower-limb markers or reconstruct muscles.
"""
import hashlib
import json
import math
from pathlib import Path
import statistics

import reference_gait as ref

ROOT = Path(__file__).resolve().parents[1]


def main():
    cache = ROOT/'.cache/gait_reference'
    sources, provenance = ref.load_sources(cache, False)
    source = sources[4543435]
    item = next(f for f in reversed(source['files']) if f['name'] == 'RBDSinfo.txt')
    raw = ref.direct_file(cache, item, False)
    info = {int(row['Subject']): row for row in ref.rows(raw)}
    files = [{'file': item['name'], 'sha256': ref.sha(raw)}]
    participants = []
    for ident in range(1, 29):
        item = next(f for f in source['files'] if f['name'] == f'RBDS{ident:03d}processed.txt')
        raw = ref.direct_file(cache, item, False)
        rows = ref.rows(raw)
        assert [float(row['PercGcycle']) for row in rows] == list(range(101))
        paired = []
        for side in ('L', 'R'):
            values = [float(row[f'{side}grfY25']) for row in rows]
            supported = [i for i in range(85) if math.isfinite(values[i])
                         and values[i] > 20/float(info[ident]['Mass'])]
            first, last = min(supported), max(supported)
            central = [i for i in supported if .25 <= (i-first)/(last-first) <= .70]
            peak = max(supported, key=values.__getitem__)
            paired.append({'minimum_central_normal_load_BW': min(values[i] for i in central)/9.81,
                           'maximum_supported_normal_load_BW': values[peak]/9.81,
                           'maximum_load_contact_relative_fraction': (peak-first)/(last-first)})
        participants.append({key: statistics.mean(p[key] for p in paired) for key in paired[0]})
        files.append({'file': item['name'], 'sha256': ref.sha(raw)})
    report = {'status': 'descriptive_reference_not_motion_input', 'source_article': provenance[0],
              'group': 'original28participants,2.5m/s,paired-leg means per participant',
              'method': 'published101-point averaged normalized vertical force in N/kg; divide9.81 for BW; first/last force samples above20N define contact-relative interval; central25..70% interval minimum',
              'limitations': ['Different strike patterns are pooled; an early impact peak is not necessarily the later active-load peak.',
                             'Normalized averaged forces and threshold samples are not exact per-stride continuous event timing.',
                             'This does not measure this character or prescribe a universally correct loading pattern.',
                             'No source force curve is copied into the authoring pipeline.'],
              'statistics': {key: ref.distribution(p[key] for p in participants) for key in participants[0]},
              'files': files, 'analysis_source_sha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest()}
    (ROOT/'reports/support_loading_reference.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report['statistics'], indent=2))


if __name__ == '__main__':
    main()
