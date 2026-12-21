"""Independent rate summaries; no reference curves enter motion generation."""
from pathlib import Path
import hashlib,json,math,statistics
import reference_gait as ref

ROOT=Path(__file__).resolve().parents[1]

def main():
    cache=ROOT/'.cache/gait_reference';sources,provenance=ref.load_sources(cache,False);source=sources[4543435]
    item=next(f for f in reversed(source['files']) if f['name']=='RBDSinfo.txt')
    raw_info=ref.direct_file(cache,item,False);info={int(row['Subject']):row for row in ref.rows(raw_info)}
    files=[{'file':item['name'],'sha256':ref.sha(raw_info)}];participants=[]
    for ident in range(1,29):
        records={}
        for kind,name in [('angles',f'RBDS{ident:03d}processed.txt'),('forces',f'RBDS{ident:03d}runT25forces.txt')]:
            item=next(f for f in source['files'] if f['name']==name)
            data=ref.direct_file(cache,item,False);records[kind]=ref.rows(data)
            files.append({'file':name,'sha256':ref.sha(data)})
        mass=float(info[ident]['Mass']);period=ref.temporal_metrics(records['forces'],True,mass)['cycle_duration_s']
        angle_rows=records['angles'];assert [int(float(r['PercGcycle'])) for r in angle_rows]==list(range(101))
        dt=period/100;paired=[]
        for side in ('L','R'):
            angles=[float(r[f'{side}kneeAngZ25']) for r in angle_rows]
            velocity={i:(angles[i+1]-angles[i-1])/(2*dt) for i in range(1,100)}
            acceleration={i:(angles[i+1]-2*angles[i]+angles[i-1])/dt**2 for i in range(1,100)}
            grf=[float(r[f'{side}grfY25']) for r in angle_rows]
            support=[i for i in range(85) if math.isfinite(grf[i]) and grf[i]>20/mass];departure=max(support)
            early=[departure+i for i in range(0,round(.08/period*100)+1)]
            assert all(i in velocity for i in early)
            paired.append({'maximum_knee_speed_deg_s':max(map(abs,velocity.values())),
                'maximum_knee_acceleration_deg_s2':max(map(abs,acceleration.values())),
                'early_80ms_maximum_knee_speed_deg_s':max(abs(velocity[i]) for i in early),
                'early_80ms_maximum_knee_acceleration_deg_s2':max(abs(acceleration[i]) for i in early),
                'averaged_cycle_endpoint_knee_mismatch_degrees':abs(angles[100]-angles[0])})
        participants.append({key:statistics.mean(row[key] for row in paired) for key in paired[0]})
    result={'status':'descriptive_reference_not_motion_input','reference':provenance[0],
        'group':'original28participants,2.5m/s,paired-leg mean per participant',
        'method':'101-point published averaged anatomical knee flexion; central differences only at points1..99 with both original neighbours; no artificial periodic wrap; raw20N-threshold median cycle duration per person',
        'limitations':['Published kinematic data were low-pass filtered at10Hz; these derivatives are summaries, not unfiltered instantaneous maxima.',
            'Anatomical/Cardan flexion and continuous character geometric3D knee angle differ.',
            'Normalized average cycle and median period approximate time; per-stride timing variation is not reconstructed.',
            'Descriptive values do not prescribe a universally correct running technique or directly accept an animation.'],
        'statistics':{key:ref.distribution(p[key] for p in participants) for key in participants[0]},
        'files':files,'analysis_source_sha256':hashlib.sha256(Path(__file__).read_bytes()).hexdigest()}
    (ROOT/'reports/gait_rate_reference.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result['statistics'],indent=2))

if __name__=='__main__':main()
