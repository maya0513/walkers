"""Regression for the excessive first step after a warm SLSQP restart."""
import argparse,hashlib,json,os,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from coupled_optimizer import slsqp_cost_scale

def probe_initial_snapshot(seed,warm_path):
    import coupled_optimizer as optimizer
    warm=json.loads(warm_path.read_text())
    output=ROOT/'.cache/authoring_candidates/solver_restart_contract/initial_snapshot.json'
    refreshed=output.with_name('geometry_refresh.json')
    for target in [output,refreshed]:
        if any(target.resolve()==p.resolve() or (target.exists() and os.path.samefile(target,p)) for p in [seed,warm_path]):
            raise ValueError('Probe output aliases its input')
    original_solver=optimizer.minimize;original_argv=sys.argv
    observed={}
    # A genuine solver switch must preserve the conditioning lineage too;
    # checking only a direct SLSQP -> SLSQP restart missed this regression.
    sys.argv=['restart_contract','--','--clip',warm['clip'],'--seed',str(seed),'--warm-start',str(warm_path),
        '--control-count',str(warm['controls']),'--solver','feasibility','--max-nfev','1','--output',str(refreshed)]
    try:optimizer.main()
    finally:sys.argv=original_argv
    fresh=json.loads(refreshed.read_text())
    assert fresh['slsqp_objective_scale']==warm['slsqp_objective_scale']
    assert fresh['slsqp_scale_applied_to_current_solve'] is False
    assert max(abs(a-b) for a,b in zip(fresh['parameters'],warm['parameters']))<1e-7
    observed['geometry_refresh_preserved_scale']=fresh['slsqp_objective_scale']
    warm_path=refreshed
    class SnapshotCaptured(Exception):pass
    def stop_before_solver(fun,x,**kwargs):
        snapshot=json.loads(output.read_text())
        assert snapshot['status']=='optimizing'
        assert snapshot['slsqp_scale_applied_to_current_solve'] is True
        scale=snapshot['slsqp_objective_scale']
        raw_cost=fun(x)*scale
        expected=slsqp_cost_scale(raw_cost,warm['slsqp_objective_scale'])
        assert scale==expected
        assert slsqp_cost_scale(raw_cost,scale)==scale
        observed.update(initial_snapshot_scale=scale,raw_cost=raw_cost,gradient_amplification_on_resume=1.)
        raise SnapshotCaptured
    optimizer.minimize=stop_before_solver
    sys.argv=['restart_contract','--','--clip',warm['clip'],'--seed',str(seed),'--warm-start',str(warm_path),
        '--control-count',str(warm['controls']),'--solver','slsqp','--max-nfev','1','--output',str(output)]
    try:
        try:optimizer.main()
        except SnapshotCaptured:pass
        else:raise AssertionError('Did not exercise the actual solver entry')
    finally:
        optimizer.minimize=original_solver;sys.argv=original_argv
    return observed

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed',type=Path)
    parser.add_argument('--warm-start',type=Path)
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    if bool(args.seed)!=bool(args.warm_start):raise ValueError('Both seed and warm-start are required for entry probing')
    original=346811.619877928;reduced=922.3786527957934
    scale=slsqp_cost_scale(reduced,original)
    assert scale==original
    assert slsqp_cost_scale(original)==original
    assert slsqp_cost_scale(2*original,original)==2*original
    assert slsqp_cost_scale(0.)==1.
    rejected=0
    for initial,prior in [(-1.,None),(float('nan'),None),(float('inf'),None),
                          (1.,0.),(1.,-1.),(1.,float('nan')),(1.,float('inf'))]:
        try:slsqp_cost_scale(initial,prior)
        except ValueError:rejected+=1
        else:raise AssertionError('Invalid cost normalization accepted')
    report={'status':'pass','scope':'SLSQP restart normalization; no convergence or motion-quality claim',
        'source_sha256':hashlib.sha256((ROOT/'tools/coupled_optimizer.py').read_bytes()).hexdigest(),
        'previous_scale':original,'reduced_cost':reduced,'continued_scale':scale,
        'rejected_previous_gradient_amplification':original/reduced,'invalid_inputs_rejected':rejected}
    if args.seed:report['actual_initial_snapshot_probe']=probe_initial_snapshot(args.seed,args.warm_start)
    (ROOT/'reports/solver_restart_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print('SOLVER_RESTART_CONTRACT',json.dumps(report),flush=True)

if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();sys.stderr.flush();os._exit(0)
