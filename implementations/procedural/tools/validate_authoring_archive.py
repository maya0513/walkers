"""Reject same-seed alternate solves and unfinished builds when archiving."""
import argparse,hashlib,json,shutil,tempfile
from pathlib import Path
from archive_authoring_inputs import archive,ROOT


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--candidate-root',type=Path,required=True)
    parser.add_argument('--seed',type=Path,required=True)
    parser.add_argument('--walk',type=Path,required=True)
    parser.add_argument('--jog',type=Path,required=True)
    parser.add_argument('--alternate-jog',type=Path,required=True)
    args=parser.parse_args()
    parent=ROOT/'.cache/authoring_candidates/archive_contract';parent.mkdir(exist_ok=True)
    negatives=[]
    with tempfile.TemporaryDirectory(dir=parent) as temp:
        test=Path(temp);(test/'source').mkdir();(test/'reports').mkdir()
        shutil.copy2(args.candidate_root/'source/character.blend',test/'source/character.blend')
        build=(args.candidate_root/'reports/character_build.json').read_bytes()
        (test/'reports/character_build.json').write_bytes(build)
        before={p:hashlib.sha256(p.read_bytes()).hexdigest() for p in (args.seed,args.walk,args.jog,args.alternate_jog)}
        for label,control,state in [('alternate same-seed solve',args.alternate_jog,None),
                ('building candidate',args.jog,'building'),('failed candidate',args.jog,'failed')]:
            document=json.loads(build)
            if state is not None:document['status']=state
            (test/'reports/character_build.json').write_text(json.dumps(document))
            try:archive(test,args.seed,[args.walk,control])
            except ValueError:negatives.append(label)
            else:raise AssertionError('Mismatched archive accepted: '+label)
            assert not (test/'source/authoring').exists()
        (test/'reports/character_build.json').write_bytes(build)
        report=archive(test,args.seed,[args.walk,args.jog])
        assert all(hashlib.sha256(p.read_bytes()).hexdigest()==digest for p,digest in before.items())
        assert report['candidate_build_report_sha256']==hashlib.sha256(build).hexdigest()
        for name,data in report['files'].items():
            assert hashlib.sha256((test/'source/authoring'/name).read_bytes()).hexdigest()==data['sha256']
    output={'status':'pass','scope':'archive bound to exact generated-build inputs; not motion acceptance',
        'source_sha256':hashlib.sha256((ROOT/'tools/archive_authoring_inputs.py').read_bytes()).hexdigest(),
        'negative_cases':negatives,'positive_original_inputs_byte_identical':True,'all_inputs_unchanged':True}
    (ROOT/'reports/authoring_archive_contract.json').write_text(json.dumps(output,indent=2)+'\n');print(json.dumps(output,indent=2))


if __name__=='__main__':main()
