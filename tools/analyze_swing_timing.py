"""Detect terminal-swing knee rebounds in independently evaluated final poses.

Input: reports from validate_gait_support.py, not an author's IK targets.
The terminal duplicate is excluded. Thresholds are production regression
guards; they do not define medical normality or establish overall quality.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]


def knee(p,side):
    h,k,a=[p[side+n] for n in ('UpperLeg','LowerLeg','Foot')]
    u=[k[i]-h[i] for i in range(3)];v=[a[i]-k[i] for i in range(3)]
    l1,l2=math.hypot(*u),math.hypot(*v)
    if not all(math.isfinite(v) for v in (l1,l2)) or min(l1,l2)<1e-8:
        raise ValueError('Collapsed or non-finite leg segment: '+side)
    cosine=sum((a/l1)*(b/l2) for a,b in zip(u,v))
    return math.degrees(math.acos(max(-1.,min(1.,cosine))))


def runs(mask):
    if all(mask):return [list(range(len(mask)))]
    if not any(mask):return []
    start=next(i for i,value in enumerate(mask) if not value)
    result=[];current=[]
    for k in range(1,len(mask)+1):
        i=(start+k)%len(mask)
        if mask[i]:current.append(i)
        elif current:result.append(current);current=[]
    if current:result.append(current)
    return result


def rebound(values):
    """Largest re-flexion after the principal recovery peak, in degrees."""
    if len(values)<3:return 0.
    first=values.index(max(values));low=values[first];maximum=0.
    for value in values[first+1:]:
        low=min(low,value);maximum=max(maximum,value-low)
    return maximum


def validate_samples(document):
    def finite(value):
        if not isinstance(value,(int,float)) or isinstance(value,bool):return False
        try:return math.isfinite(value)
        except OverflowError:return False
    clips=document.get('sampled_clips')
    if not isinstance(clips,dict) or not {'Walk','Jog'}<=clips.keys():
        raise ValueError('Both evaluated Walk and Jog are required')
    for name in ('Walk','Jog'):
        clip=clips[name]
        duration=clip.get('duration_seconds')
        if not finite(duration) or duration<=0:raise ValueError(name+': duration must be finite and positive')
        rows=clip.get('samples')
        if not isinstance(rows,list) or len(rows)<17:raise ValueError(name+': insufficient full-cycle samples')
        count=len(rows)-1
        for i,row in enumerate(rows):
            phase=row.get('phase');time=row.get('time_seconds')
            if not finite(phase) or abs(phase-i/count)>1e-7:
                raise ValueError(name+': phases must span 0..1 in increasing equal intervals')
            if not finite(time) or abs(time-duration*i/count)>1e-6:
                raise ValueError(name+': times must match positive duration and equal phase intervals')
            states=row.get('contact_states')
            if not isinstance(states,list) or len(states)!=2 or not all(isinstance(v,bool) for v in states):
                raise ValueError(name+': contact_states must contain two booleans')
            positions=row.get('positions')
            required={side+n for side in ('Left','Right') for n in ('UpperLeg','LowerLeg','Foot')}
            if not isinstance(positions,dict) or not required<=positions.keys():
                raise ValueError(name+': leg joint positions are missing')
            if any(not isinstance(p,(list,tuple)) or len(p)!=3 or not all(finite(v) for v in p) for p in positions.values()):
                raise ValueError(name+': every joint position must have three finite coordinates')


def analyze(document):
    validate_samples(document)
    result={};failures=[]
    for name in ('Walk','Jog'):
        clip=document['sampled_clips'][name]
        rows=[row for row in clip['samples'] if row['phase']<1-1e-9]
        dt=clip['duration_seconds']/len(rows)
        feet={}
        for j,side in enumerate(('Left','Right')):
            angles=[knee(row['positions'],side) for row in rows]
            velocity=[(angles[(i+1)%len(rows)]-angle)/dt for i,angle in enumerate(angles)]
            if not all(math.isfinite(v) for v in velocity):raise ValueError(name+': non-finite derived knee velocity')
            swings=runs([not row['contact_states'][j] for row in rows])
            rebounds=[rebound([angles[i] for i in run]) for run in swings]
            maximum_rebound=max(rebounds,default=0.)
            maximum_speed=max(map(abs,velocity))
            feet[side]={'maximum_post_recovery_peak_rebound_degrees':maximum_rebound,
                'maximum_adjacent_knee_speed_degrees_per_second':maximum_speed,
                'near_extension_frames_under_5_degrees':[i for i,value in enumerate(angles) if value<5.],
                'angles_degrees':angles,'air_runs_frames':swings}
            if maximum_rebound>3.:failures.append(f'{name} {side}: terminal swing knee rebounds {maximum_rebound:.3f} degrees')
            if maximum_speed>(650. if name=='Walk' else 1000.):
                failures.append(f'{name} {side}: adjacent knee speed {maximum_speed:.3f} degrees/s')
        result[name]={'sample_interval_seconds':dt,'feet':feet}
    return result,failures


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('reports',type=Path,nargs='+')
    p.add_argument('--output',type=Path,default=ROOT/'reports/swing_timing_comparison.json')
    p.add_argument('--enforce',action='store_true',help='Return nonzero when any input fails temporal guards')
    args=p.parse_args()
    reports={}
    for path in args.reports:
        try:
            raw=path.read_bytes();document=json.loads(raw);clips,failures=analyze(document)
            reports[str(path)]={'status':'fail' if failures else 'pass',
                'input_sha256':hashlib.sha256(raw).hexdigest(),
                'evaluated_asset':document.get('measurement_source'),'clips':clips,'failures':failures}
        except (ValueError,TypeError,KeyError,AttributeError,OSError,ArithmeticError) as error:
            reports[str(path)]={'status':'fail','clips':{},'failures':['invalid input: '+str(error)]}
    report={'scope':'60Hz final FK temporal regression only; not continuous-curve or overall naturalness acceptance',
        'thresholds':{'maximum_post_recovery_rebound_degrees':3.,'maximum_adjacent_knee_speed_degrees_per_second':{'Walk':650.,'Jog':1000.}},
        'near_extension_frames':'descriptive only; small knee angle alone cannot establish an IK clamp or pathological gait',
        'reports':reports}
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({path:{'status':r['status'],'failures':r['failures']} for path,r in reports.items()},indent=2))
    if args.enforce and any(r['failures'] for r in reports.values()):raise SystemExit(1)


if __name__=='__main__':main()
