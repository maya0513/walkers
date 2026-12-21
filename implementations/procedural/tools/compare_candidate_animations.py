"""Reject changes outside explicitly intended clips; never installs a candidate."""
import argparse
import copy
import hashlib
import json
import math
from pathlib import Path

from validate_assets import accessor,load_glb

ROOT=Path(__file__).resolve().parents[1]
METADATA_FLOAT_TOLERANCE=1e-10


def same_metadata(a,b):
    """Ignore float roundoff only; schemas, discrete labels and counts stay exact."""
    if type(a) is not type(b):return False
    if isinstance(a,dict):
        return a.keys()==b.keys() and all(same_metadata(a[k],b[k]) for k in a)
    if isinstance(a,list):
        return len(a)==len(b) and all(same_metadata(x,y) for x,y in zip(a,b))
    if isinstance(a,float):
        if not math.isfinite(a) or not math.isfinite(b):raise ValueError('Nonfinite motion metadata')
        return abs(a-b)<=METADATA_FLOAT_TOLERANCE
    return a==b


def streams(path):
    doc,blob=load_glb(path)
    result={}
    for clip in doc['animations']:
        tracks={}
        for channel in clip['channels']:
            sampler=clip['samplers'][channel['sampler']]
            key=(doc['nodes'][channel['target']['node']]['name'],channel['target']['path'])
            if key in tracks:raise ValueError('Duplicate animation target: '+str(key))
            tracks[key]={'times':accessor(doc,blob,sampler['input']),'values':accessor(doc,blob,sampler['output']),
                'interpolation':sampler.get('interpolation','LINEAR')}
        result[clip['name']]=tracks
    return result


def rig_signature(document,blob):
    """Rest hierarchy/scale and inverse binds can change every animated pose."""
    nodes=[{k:v for k,v in node.items() if k in ('name','children','translation','rotation','scale','matrix','mesh','skin','weights')}
           for node in document['nodes']]
    skins=[]
    for skin in document.get('skins',[]):
        data={k:v for k,v in skin.items() if k in ('name','skeleton','joints')}
        if 'inverseBindMatrices' in skin:data['inverse_bind_matrices']=accessor(document,blob,skin['inverseBindMatrices'])
        skins.append(data)
    scenes=[{'nodes':scene.get('nodes',[])} for scene in document.get('scenes',[])]
    return hashlib.sha256(json.dumps({'nodes':nodes,'skins':skins,'scenes':scenes,'default_scene':document.get('scene')},sort_keys=True,allow_nan=False).encode()).hexdigest()


def compare_streams(baseline,candidate,intended):
    observations={};unexpected=[]
    for name in sorted(baseline.keys()|candidate.keys()):
        changed=[];position_error=angle_error=scale_error=0.
        if name not in baseline or name not in candidate:changed.append('added or removed clip')
        else:
            old,new=baseline[name],candidate[name]
            for key in sorted(old.keys()|new.keys()):
                label='/'.join(key)
                if key not in old or key not in new:changed.append(label+': track added or removed');continue
                a,b=old[key],new[key]
                if not all(math.isfinite(row[0]) for row in (*a['times'],*b['times'])):raise ValueError('Nonfinite animation time')
                if a['interpolation']!=b['interpolation'] or len(a['times'])!=len(b['times']) or any(abs(x[0]-y[0])>1e-6 for x,y in zip(a['times'],b['times'])):
                    changed.append(label+': timing or interpolation changed');continue
                if len(a['values'])!=len(b['values']):changed.append(label+': value count changed');continue
                error=0.
                for x,y in zip(a['values'],b['values']):
                    if not all(math.isfinite(v) for v in (*x,*y)):raise ValueError('Nonfinite animation input')
                    if key[1]=='rotation':
                        norm=math.sqrt(sum(v*v for v in x)*sum(v*v for v in y))
                        if norm<1e-12:raise ValueError('Invalid zero rotation quaternion')
                        distance=math.degrees(2*math.acos(min(1.,abs(sum(v*w for v,w in zip(x,y)))/norm)))
                    else:distance=math.dist(x,y)
                    error=max(error,distance)
                if key[1]=='rotation':angle_error=max(angle_error,error);limit=.01
                elif key[1]=='translation':position_error=max(position_error,error);limit=1e-5
                else:scale_error=max(scale_error,error);limit=1e-5
                if error>limit:changed.append(label)
        observations[name]={'changed':bool(changed),'intended_change':name in intended,'changed_tracks':changed,
            'local_translation_max_m':position_error,'local_rotation_max_degrees':angle_error,'local_scale_max':scale_error}
        if changed and name not in intended:unexpected.append(name)
    return observations,unexpected


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--candidate-root',type=Path,required=True)
    p.add_argument('--baseline-root',type=Path,default=ROOT)
    p.add_argument('--expect-changed',default='',help='Comma-separated intended clip changes; all other clips must remain unchanged')
    p.add_argument('--output',type=Path,default=ROOT/'reports/candidate_animation_comparison.json')
    p.add_argument('--self-test',action='store_true')
    p.add_argument('--allow-global-metadata-change',action='store_true')
    p.add_argument('--expect-global-metadata-change',default='',help='Comma-separated permitted top-level metadata fields; other global changes still fail')
    p.add_argument('--allow-rig-change',action='store_true',help='Explicitly declare a global rig/rest/hierarchy change; it affects all clips')
    args=p.parse_args()
    build_report=args.candidate_root/'reports/character_build.json'
    build_state=json.loads(build_report.read_text()) if build_report.exists() else None
    if build_state is not None and build_state.get('status')!='generated_unvalidated':
        report={'status':'fail','scope':'candidate generation state, before animation comparison',
            'unexpected_changes':['candidate generation did not finish: '+str(build_state.get('status'))],
            'candidate_build_state':build_state}
        args.output.parent.mkdir(parents=True,exist_ok=True)
        args.output.write_text(json.dumps(report,indent=2)+'\n')
        print(json.dumps(report));raise SystemExit(1)
    old=args.baseline_root/'addons/walkers/assets/humanoid.glb';new=args.candidate_root/'addons/walkers/assets/humanoid.glb'
    expected=set(filter(None,args.expect_changed.split(',')))
    a,b=streams(old),streams(new)
    old_doc,old_blob=load_glb(old);new_doc,new_blob=load_glb(new)
    old_rig=rig_signature(old_doc,old_blob);new_rig=rig_signature(new_doc,new_blob)
    unknown=expected-(a.keys()|b.keys())
    if unknown:raise ValueError('Unknown intended clip names: '+', '.join(sorted(unknown)))
    observations,unexpected=compare_streams(a,b,expected)
    if old_rig!=new_rig and not args.allow_rig_change:unexpected.append('global rig/rest/hierarchy')
    if args.self_test:
        assert same_metadata({'loads':[[.5,0.]]},{'loads':[[.5+1e-13,0.]]})
        assert not same_metadata({'loads':[[.5,0.]]},{'loads':[[.501,0.]]})
        assert not same_metadata({'contact':[True]},{'contact':[1]})
        assert not same_metadata({'frames':60},{'frames':61})
        assert not same_metadata({'loads':[0.,1.]},{'loads':[0.]})
        for value in (float('nan'),float('inf')):
            try:same_metadata(value,value)
            except ValueError:pass
            else:raise AssertionError('Nonfinite metadata accepted')
        altered=copy.deepcopy(a)
        key=next(k for k in altered['Jog'] if k[1]=='translation')
        altered['Jog'][key]['values'][0]=tuple(v+.01 if i==0 else v for i,v in enumerate(altered['Jog'][key]['values'][0]))
        assert 'Jog' in compare_streams(a,altered,{'Walk'})[1],'Unintended changes must fail'
        flipped=copy.deepcopy(a);key=next(k for k in flipped['Jog'] if k[1]=='rotation')
        flipped['Jog'][key]['values']=[tuple(-v for v in row) for row in flipped['Jog'][key]['values']]
        assert not compare_streams(a,flipped,set())[1],'Quaternion sign alone is not a pose change'
        scaled=copy.deepcopy(old_doc)
        scaled['nodes'][0]['scale']=[2*v for v in scaled['nodes'][0].get('scale',[1.,1.,1.])]
        assert rig_signature(scaled,old_blob)!=old_rig,'Global model scale must not bypass the clip regression guard'
    old_meta=json.loads((args.baseline_root/'addons/walkers/assets/motions.json').read_text())
    new_meta=json.loads((args.candidate_root/'addons/walkers/assets/motions.json').read_text())
    same_metadata(old_meta,old_meta);same_metadata(new_meta,new_meta)
    metadata_changes=[];metadata_roundoff_only=[]
    for name in sorted(old_meta['clips'].keys()|new_meta['clips'].keys()):
        before,after=old_meta['clips'].get(name),new_meta['clips'].get(name)
        if name not in old_meta['clips'] or name not in new_meta['clips'] or not same_metadata(before,after):
            metadata_changes.append(name)
            if name not in expected:unexpected.append(name+': metadata')
        elif before!=after:metadata_roundoff_only.append(name)
    global_changes=[k for k in sorted(old_meta.keys()|new_meta.keys()) if k!='clips' and
                    (k not in old_meta or k not in new_meta or not same_metadata(old_meta[k],new_meta[k]))]
    permitted_global=set(filter(None,args.expect_global_metadata_change.split(',')))
    if not args.allow_global_metadata_change:unexpected.extend('global metadata: '+k for k in global_changes if k not in permitted_global)
    report={'status':'fail' if unexpected else 'pass','scope':'60fps local animation tracks, global rig/rest/inverse binds and metadata; not mesh/terrain or naturalness validation',
        'baseline_glb_sha256':hashlib.sha256(old.read_bytes()).hexdigest(),'candidate_glb_sha256':hashlib.sha256(new.read_bytes()).hexdigest(),
        'intended_clip_changes':sorted(expected),'unexpected_changes':unexpected,'metadata_changed_clips':metadata_changes,'global_metadata_changed_fields':global_changes,'clips':observations,
        'metadata_absolute_float_roundoff_tolerance':METADATA_FLOAT_TOLERANCE,'metadata_roundoff_only_clips':metadata_roundoff_only,
        'intended_global_metadata_changes':sorted(permitted_global),
        'baseline_rig_sha256':old_rig,'candidate_rig_sha256':new_rig,'global_rig_changed':old_rig!=new_rig,
        'candidate_generation_status':build_state.get('status') if build_state else 'no_build_report; comparison_only',
        'self_test':'unintended Jog mutation rejected; quaternion sign-equivalent track accepted; global scale mutation detected' if args.self_test else None}
    args.output.parent.mkdir(parents=True,exist_ok=True);args.output.write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({'status':report['status'],'unexpected_changes':unexpected,'report':str(args.output)}))
    raise SystemExit(bool(unexpected))


if __name__=='__main__':main()
