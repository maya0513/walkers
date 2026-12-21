"""Verify candidate/report writers cannot overwrite their source inputs."""
import hashlib,json,os,sys,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
import coupled_optimizer as optimizer
import analyze_swing_polynomials as analyzer


def main():
    checks=[]
    with tempfile.TemporaryDirectory(prefix='walkers-output-contract-',dir='/tmp') as temp:
        folder=Path(temp);seed=folder/'seed.json';warm=folder/'warm.json'
        seed.write_text('{"original":"seed"}\n');warm.write_text('{"original":"warm"}\n')
        before={p:p.read_bytes() for p in (seed,warm)}
        argv=sys.argv
        try:
            for source in (seed,warm):
                for alias in ('direct','symlink','hardlink'):
                    output=source if alias=='direct' else folder/f'{source.stem}_{alias}.json'
                    if alias=='symlink':output.symlink_to(source)
                    if alias=='hardlink':os.link(source,output)
                    sys.argv=['path_contract','--','--seed',str(seed),'--warm-start',str(warm),'--output',str(output)]
                    try:optimizer.main()
                    except ValueError as error:
                        assert 'aliases' in str(error) or 'symlink' in str(error),str(error)
                    else:raise AssertionError('Actual solver entry accepted input alias')
                    assert all(p.read_bytes()==data for p,data in before.items())
                    checks.append('solver '+source.stem+' '+alias)
            for alias in ('direct','symlink','hardlink'):
                output=seed if alias=='direct' else folder/f'report_{alias}.json'
                if alias=='symlink':output.symlink_to(seed)
                if alias=='hardlink':os.link(seed,output)
                sys.argv=['report_contract',str(seed),'--output',str(output)]
                try:analyzer.main()
                except ValueError as error:assert 'aliases' in str(error)
                else:raise AssertionError('Report entry accepted input alias')
                assert seed.read_bytes()==before[seed]
                checks.append('report '+alias)
        finally:sys.argv=argv
        sentinel=folder/'unrelated.txt';sentinel.write_text('preserve unrelated inode')
        output=folder/'candidate.json';os.link(sentinel,output)
        optimizer.write_candidate(output,{'status':'probe'},[seed,warm])
        assert sentinel.read_text()=='preserve unrelated inode'
        assert json.loads(output.read_text())['status']=='probe'
        assert not list(folder.glob('tmp*'))
    report={'status':'pass','scope':'actual solver/report entry alias rejection and atomic output replacement; not motion acceptance',
        'source_sha256':{p:hashlib.sha256((ROOT/'tools'/p).read_bytes()).hexdigest() for p in ('coupled_optimizer.py','analyze_swing_polynomials.py')},
        'negative_entry_cases':checks,'all_input_bytes_unchanged':True,'unrelated_hardlink_inode_preserved':True}
    (ROOT/'reports/candidate_output_paths_contract.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();os._exit(0)
