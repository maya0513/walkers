"""Independent departure statistics from the pinned running reference cache.

Run reference_gait.py --fetch first. Writes cohort/event summaries only; no
motion signals are consumed by the authoring pipeline or redistributed.
"""
import sys,json,hashlib,statistics
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
import reference_gait as ref
cache=ROOT/'.cache/gait_reference'
sources,prov=ref.load_sources(cache,False);source=sources[4543435]
info_file=next(f for f in reversed(source['files']) if f['name']=='RBDSinfo.txt')
info_bytes=ref.direct_file(cache,info_file,False)
info={int(row['Subject']):row for row in ref.rows(info_bytes)}
participants=[];provenance=[{'file':info_file['name'],'sha256':hashlib.sha256(info_bytes).hexdigest()}]
for ident in range(1,29):
    item=next(f for f in source['files'] if f['name']==f'RBDS{ident:03d}processed.txt')
    raw=ref.direct_file(cache,item,False);rows=ref.rows(raw);both=[]
    for side in ('L','R'):
        force=[float(r[f'{side}grfY25']) for r in rows]
        import math
        support=[i for i in range(85) if math.isfinite(force[i]) and force[i]>20/float(info[ident]['Mass'])]
        last=max(support);a=[float(r[f'{side}kneeAngZ25']) for r in rows]
        both.append({'normalized_support_last_pct':last,
            'knee_last_support_deg':a[last],
            'knee_change_next_3pct_deg':a[last+3]-a[last],
            'minimum_knee_phase_relative_to_last_support_pct':min(range(last-5,last+11),key=lambda i:a[i])-last})
    participants.append({key:statistics.mean(d[key] for d in both) for key in both[0]})
    provenance.append({'file':item['name'],'sha256':hashlib.sha256(raw).hexdigest()})
report={'status':'descriptive_reference_not_motion_input','reference':prov[0],
    'group':'28 original participants, running2.5m/s, paired leg means per participant',
    'method':'last normalized force sample above20N; knee angle change over next3% cycle; minimum from5% before to10% after',
    'caveats':['101-point normalized cycles; last above-threshold sample is not the exact continuous toe-off time.',
               'Anatomical Cardan flexion differs from character geometric 3D knee angle.',
               'Observed summaries are not copied trajectories or universal clinical requirements.'],
    'analysis_source_sha256':hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
    'statistics':{key:ref.distribution(p[key] for p in participants) for key in participants[0]},'files':provenance}
(ROOT/'reports/departure_reference_summary.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps({k:v for k,v in report.items() if k!='files'},indent=2))
