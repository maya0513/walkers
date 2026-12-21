"""Archive exact CC0 numerical inputs beside an isolated editable character.

Copying inputs does not accept a motion candidate. The archived files permit
regeneration without the original ignored cache paths; provenance is retained.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile

ROOT=Path(__file__).resolve().parents[1]


def archive(candidate,seed,solutions):
    candidate=candidate.resolve()
    if not candidate.is_relative_to(ROOT/'.cache/authoring_candidates'):
        raise ValueError('Archive only into an isolated candidate')
    source=(candidate/'source').resolve();target=source/'authoring'
    if not source.is_relative_to(candidate) or target.exists() or target.is_symlink():
        raise ValueError('Archive destination already exists or leaves the candidate')
    if not (source/'character.blend').is_file():raise ValueError('Generate the candidate first')
    build_path=candidate/'reports/character_build.json'
    build_bytes=build_path.read_bytes();build=json.loads(build_bytes)
    if not isinstance(build,dict) or build.get('status')!='generated_unvalidated':
        raise ValueError('Archive requires a completed candidate build')
    recorded=build.get('authoring_inputs_sha256',{})
    expected=[]
    for path in build.get('coupled_solutions',[]):
        path=Path(path)
        absolute=(path if path.is_absolute() else ROOT/path).resolve()
        key=str(absolute.relative_to(ROOT)) if absolute.is_relative_to(ROOT) else str(absolute)
        if key not in recorded:raise ValueError('Build omitted a coupled input hash')
        expected.append(recorded[key])
    if len(expected)!=2 or len(set(expected))!=2:raise ValueError('Build must record both distinct coupled inputs')
    raw_seed=seed.read_bytes();seed_sha=hashlib.sha256(raw_seed).hexdigest()
    if seed_sha not in recorded.values() or seed_sha in expected:
        raise ValueError('Seed differs from the original candidate build')
    items={'seed.json':raw_seed};origins={'seed.json':str(seed)}
    for path in solutions:
        raw=path.read_bytes();document=json.loads(raw);clip=document['clip']
        if clip not in ('Walk','Jog') or clip+'.json' in items:
            raise ValueError('Duplicate or unknown clip')
        if document.get('status')!='unvalidated_candidate' or document.get('seed_sha256')!=seed_sha:
            raise ValueError('Archive requires completed controls for exactly this seed')
        items[clip+'.json']=raw;origins[clip+'.json']=str(path)
    if set(items)!={'seed.json','Walk.json','Jog.json'}:raise ValueError('Both clip controls are required')
    if sorted(hashlib.sha256(items[clip+'.json']).hexdigest() for clip in ('Walk','Jog'))!=sorted(expected):
        raise ValueError('Controls differ from the original candidate build')
    manifest={'status':'archived_inputs_not_motion_acceptance','scope':'exact original authoring seed and full-body controls; not measured motion',
        'candidate_build_report_sha256':hashlib.sha256(build_bytes).hexdigest(),
        'candidate_blend_sha256':hashlib.sha256((source/'character.blend').read_bytes()).hexdigest(),
        'files':{name:{'sha256':hashlib.sha256(raw).hexdigest(),'original_path':origins[name]} for name,raw in items.items()},
        'regeneration':'tools/build_character.py --seed-solutions PATH/source/authoring/seed.json --coupled-solution PATH/source/authoring/Walk.json --coupled-solution PATH/source/authoring/Jog.json --authoring-profile '+json.loads(items['Jog.json'])['authoring_profile']+' --output-root NEW_CANDIDATE',
        'source_version_note':'Use the recorded authoring source hashes. A source-code change requires numerical reevaluation, not bypassing the hash check.'}
    with tempfile.TemporaryDirectory(prefix='.authoring-',dir=source) as temp:
        folder=Path(temp)
        for name,raw in items.items():(folder/name).write_bytes(raw)
        (folder/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
        for name,row in manifest['files'].items():
            if hashlib.sha256((folder/name).read_bytes()).hexdigest()!=row['sha256']:
                raise RuntimeError('Archive copy mismatch')
        if target.exists() or target.is_symlink():raise ValueError('Archive destination changed')
        os.rename(folder,target)
    return manifest


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--candidate-root',type=Path,required=True)
    parser.add_argument('--seed',type=Path,required=True)
    parser.add_argument('--solution',type=Path,action='append',required=True)
    args=parser.parse_args()
    print(json.dumps(archive(args.candidate_root,args.seed,args.solution),indent=2))


if __name__=='__main__':main()
