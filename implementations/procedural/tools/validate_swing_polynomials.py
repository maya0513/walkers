"""Negative controls for exact between-frame swing extrema verification."""
from pathlib import Path
import copy,hashlib,json,sys,tempfile
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
import analyze_swing_polynomials as analyzer
from analyze_swing_polynomials import analyze,extremum
import numpy as np
from scipy.interpolate import BPoly,PPoly


def fixture(curve):
    raw={'x':curve.x.tolist(),'c':np.repeat(curve.c[:,:,None],2,axis=2).tolist()}
    return {'status':'unvalidated_candidate','clip':'Jog','duration':.7,'duty':.35,
            'swing_coordinates':{'Left':raw,'Right':copy.deepcopy(raw)}}


def main():
    radians=np.radians
    curve=BPoly.from_derivatives([0.,.4,1.],[[radians(20),radians(10),0.],
        [radians(24),radians(10),0.],[radians(30),radians(10),0.]])
    assert analyze(fixture(curve))['status']=='pass'
    # A narrow C2 flexion interval entirely between samples on the solver's
    # 97-point grid. Its exact peak speed is1010deg/s, but every grid speed0.
    a,b=.502,.505;seconds=.455
    increase=radians(1010.)*seconds*(b-a)/1.875
    hidden=BPoly.from_derivatives([0.,a,b,1.],[[radians(20),0.,0.],[radians(20),0.,0.],
        [radians(20)+increase,0.,0.],[radians(20)+increase,0.,0.]])
    grid_max=float(np.degrees(abs(hidden(np.linspace(0,1,97),1))).max()/seconds)
    assert grid_max<1000.
    negative=analyze(fixture(hidden));exact=negative['feet']['Left']['speed_degrees_per_second']['absolute_maximum']
    assert negative['status']=='fail' and abs(exact-1010.)<1e-6
    assert all('speed exceeds' in s for s in negative['failures'])
    broken=BPoly(curve.c.copy(),curve.x);broken.c[:,1]+=radians(.1)
    assert any('C2 join' in s for s in analyze(fixture(broken))['failures'])
    # Jerk can jump while C2 holds; the larger left-hand value at a knot must
    # not disappear when the default right-hand polynomial is evaluated.
    discontinuous=PPoly(np.array([[10.,1.],[0.,0.]]),[0.,.5,1.])
    assert extremum(discontinuous)['maximum']==5.
    invalid=0
    for mutate in (lambda d:d.update(duration=0.),lambda d:d.update(duty=float('nan')),
                   lambda d:d['swing_coordinates'].pop('Right'),
                   lambda d:d['swing_coordinates']['Left']['c'][0][0].__setitem__(1,float('nan')),
                   lambda d:d['swing_coordinates']['Left']['x'].__setitem__(1,0.)):
        bad=fixture(curve);mutate(bad)
        try:analyze(bad)
        except ValueError:invalid+=1
        else:raise AssertionError('Invalid polynomial input accepted')
    cli_cases=[]
    with tempfile.TemporaryDirectory(prefix='walkers-polynomial-input-',dir='/tmp') as temp:
        folder=Path(temp);source=folder/'input.json';target=folder/'report.json'
        cases=[('list',[]),('null',None),('string','bad'),('number',5),('boolean',True)]
        overflowing=fixture(curve);overflowing['duration']=10**309
        cases.append(('duration overflow',overflowing))
        argv=sys.argv
        try:
            for label,document in cases:
                source.write_text(json.dumps(document));target.write_text('{"status":"pass","stale":true}')
                sys.argv=['polynomial_contract',str(source),'--output',str(target)]
                assert analyzer.main()==1
                recorded=json.loads(target.read_text())
                assert recorded['status']=='fail' and 'stale' not in recorded
                cli_cases.append(label)
            source.unlink();target.write_text('{"status":"pass","stale":true}')
            assert analyzer.main()==1 and json.loads(target.read_text())['status']=='fail'
            cli_cases.append('missing input')
        finally:sys.argv=argv
    report={'status':'pass','scope':'exact scalar swing polynomial extrema; not animation acceptance',
        'source_sha256':hashlib.sha256((ROOT/'tools/analyze_swing_polynomials.py').read_bytes()).hexdigest(),
        'grid_false_negative':{'97_sample_peak_speed_degrees_per_second':grid_max,'exact_peak_speed_degrees_per_second':exact,'rejected':True},
        'c2_discontinuity_rejected':True,'one_sided_span_endpoint_retained':True,'invalid_inputs_rejected':invalid,'cli_stale_pass_replaced_for':cli_cases}
    (ROOT/'reports/swing_polynomial_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2))


if __name__=='__main__':
    if 'bpy' in sys.modules:
        import os,traceback
        try:main()
        except BaseException:
            traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
        sys.stdout.flush();sys.stderr.flush();os._exit(0)
    else:main()
