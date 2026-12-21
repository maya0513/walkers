"""Negative contracts for the final-FK swing temporal gate (standard Python)."""
import copy
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile
from analyze_swing_timing import analyze

ROOT=Path(__file__).resolve().parents[1]


def fixture():
    clips={}
    for name,count in (('Walk',60),('Jog',42)):
        duration=count/60;rows=[]
        for i in range(count+1):
            phase=i/count;theta=math.radians(45-25*math.cos(2*math.pi*phase))
            positions={}
            for side,sign in (('Left',1),('Right',-1)):
                positions[side+'UpperLeg']=[sign*.1,0.,1.]
                positions[side+'LowerLeg']=[sign*.1,0.,.55]
                positions[side+'Foot']=[sign*.1,.45*math.sin(theta),.55-.45*math.cos(theta)]
            rows.append({'phase':phase,'time_seconds':phase*duration,'positions':positions,'contact_states':[True,True]})
        clips[name]={'duration_seconds':duration,'samples':rows}
    return {'sampled_clips':clips,'measurement_source':{'kind':'synthetic contract fixture, not character acceptance'}}


def main():
    base=fixture();assert not analyze(base)[1]
    cases={}
    def reject(name,change):
        document=copy.deepcopy(base);change(document)
        try:analyze(document)
        except (ValueError,TypeError,KeyError,AttributeError):cases[name]='rejected';return
        raise AssertionError(name+' incorrectly passed')
    reject('empty clips',lambda d:d.update(sampled_clips={}))
    reject('missing Jog',lambda d:d['sampled_clips'].pop('Jog'))
    for value in (0.,-1.,float('nan'),float('inf')):
        reject('invalid duration '+str(value),lambda d,v=value:d['sampled_clips']['Jog'].update(duration_seconds=v))
    reject('NaN joint',lambda d:d['sampled_clips']['Jog']['samples'][4]['positions']['LeftFoot'].__setitem__(2,float('nan')))
    reject('overflowing bone length',lambda d:d['sampled_clips']['Jog']['samples'][4]['positions'].update(LeftFoot=[1.7e308,1.7e308,1.7e308]))
    reject('duplicate phase',lambda d:d['sampled_clips']['Jog']['samples'][4].update(phase=0.))
    reject('inconsistent time',lambda d:d['sampled_clips']['Jog']['samples'][4].update(time_seconds=.5))
    reject('numeric contact flag',lambda d:d['sampled_clips']['Jog']['samples'][4].update(contact_states=[1,False]))
    reject('insufficient samples',lambda d:d['sampled_clips']['Jog'].update(samples=d['sampled_clips']['Jog']['samples'][:5]))
    reject('collapsed leg',lambda d:d['sampled_clips']['Jog']['samples'][4]['positions'].update(LeftFoot=d['sampled_clips']['Jog']['samples'][4]['positions']['LeftLowerLeg']))
    with tempfile.TemporaryDirectory(prefix='walkers-temporal-contract-',dir='/tmp') as folder:
        source=Path(folder)/'invalid.json';output=Path(folder)/'result.json'
        source.write_text(json.dumps({'sampled_clips':{}}));output.write_text(json.dumps({'status':'pass','prior_result':True}))
        result=subprocess.run([sys.executable,str(ROOT/'tools/analyze_swing_timing.py'),str(source),'--output',str(output),'--enforce'],capture_output=True,text=True)
        assert result.returncode==1,result.stdout+result.stderr
        recorded=json.loads(output.read_text())['reports'][str(source)]
        assert recorded['status']=='fail' and 'invalid input' in recorded['failures'][0]
        cases['CLI nonzero and previous pass overwritten']='rejected'
    report={'status':'pass','scope':'standalone temporal gate input integrity, not naturalness',
        'tested_source_sha256':hashlib.sha256((ROOT/'tools/analyze_swing_timing.py').read_bytes()).hexdigest(),
        'valid_synthetic_input':'accepted','negative_cases':cases}
    (ROOT/'reports/swing_timing_guard_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2))


if __name__=='__main__':main()
