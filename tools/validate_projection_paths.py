"""Exercise projection CLI aliases on disposable copies, never real inputs."""
import argparse,hashlib,json,os,shutil,subprocess,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--blend',type=Path,required=True);p.add_argument('--seed',type=Path,required=True)
    p.add_argument('--warm-start',type=Path,required=True);p.add_argument('--blender',default='/opt/blender/5.2.2/blender')
    args=p.parse_args()
    env={**os.environ,'OPENBLAS_NUM_THREADS':'1','OMP_NUM_THREADS':'1'}
    version=subprocess.check_output([args.blender,'--version'],text=True,env=env).splitlines()[0]
    if not version.startswith('Blender 5.2.2 '):raise ValueError('Expected Blender5.2.2')
    cache=ROOT/'.cache/authoring_candidates';cache.mkdir(parents=True,exist_ok=True)
    sha=lambda path:hashlib.sha256(path.read_bytes()).hexdigest()
    cases=[]
    with tempfile.TemporaryDirectory(prefix='projection-contract-',dir=cache) as directory:
        base=Path(directory);candidate=base/'candidate';candidate.mkdir()
        blend=candidate/'rig.blend';seed=candidate/'seed.json';warm=candidate/'warm.json'
        for source,target in [(args.blend,blend),(args.seed,seed),(args.warm_start,warm)]:shutil.copy2(source,target)
        fingerprints={str(path):sha(path) for path in [blend,seed,warm]}
        controls=2*json.loads(warm.read_text())['controls']
        def run(output):
            return subprocess.run([args.blender,'-b',str(blend),'--python',str(ROOT/'tools/project_coupled_controls.py'),'--',
                '--seed',str(seed),'--warm-start',str(warm),'--controls',str(controls),'--output',str(output)],
                cwd=ROOT,env=env,capture_output=True,text=True,timeout=180)
        for name,target,kind in [(f'{path.stem}_{kind}',path,kind) for path in [seed,warm] for kind in ['direct','symlink','hardlink']]:
            output=target if kind=='direct' else candidate/'alias.json'
            if kind=='symlink':output.symlink_to(target)
            elif kind=='hardlink':os.link(target,output)
            result=run(output);log=result.stdout+result.stderr
            assert result.returncode!=0 and ('Output aliases' in log or 'Output leaves' in log),(name,log[-1000:])
            assert fingerprints=={str(path):sha(path) for path in [blend,seed,warm]},name
            cases.append({'case':name,'rejected':True,'inputs_unchanged':True})
            if kind!='direct':output.unlink()
        sentinel=base/'unrelated.json';sentinel.write_text('keep unrelated')
        output=candidate/'projected.json';os.link(sentinel,output)
        result=run(output)
        assert result.returncode==0,result.stderr[-1500:]
        projected=json.loads(output.read_text())
        assert sentinel.read_text()=='keep unrelated'
        assert fingerprints=={str(path):sha(path) for path in [blend,seed,warm]}
        assert max(projected['curve_errors'].values())<1e-8
        assert projected.get('slsqp_objective_scale')==json.loads(warm.read_text()).get('slsqp_objective_scale')
        positive={'unrelated_hardlink_preserved':True,'curve_errors':projected['curve_errors'],
            'slsqp_objective_scale':projected.get('slsqp_objective_scale')}
    report={'status':'pass','scope':'projection CLI input preservation and exact nested control projection, not motion acceptance',
        'producer_sha256':sha(ROOT/'tools/project_coupled_controls.py'),'blender':version,'negative_cases':cases,'positive':positive}
    (ROOT/'reports/projection_paths_contract.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report))


if __name__=='__main__':main()
