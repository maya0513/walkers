"""Reject early/shallow recovery while allowing a moving folded swing leg."""
from pathlib import Path
import hashlib,json,sys
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
import numpy as np
from recovery_order import recovery_order_margins,departure_margins


def main():
    u=np.linspace(0.,1.,97)
    good=25.+70.*np.exp(-((u-.5)/.2)**2)
    margins=recovery_order_margins(np.radians(np.stack([good,good])),u)
    assert all((v>=0).all() for v in margins.values())
    early=25.+53.*np.exp(-((u-.27)/.18)**2)
    bad=recovery_order_margins(np.radians(np.stack([early,early])),u)
    assert bad['middle_recovery_knee'].max()<0. and bad['recovery_peak_order'].min()<0.
    # A high but earlier peak is still wrong; amplitude alone must not pass.
    high_early=good+60.*np.exp(-((u-.27)/.08)**2)
    bad_order=recovery_order_margins(np.radians(np.stack([high_early,high_early])),u)
    assert bad_order['middle_recovery_knee'].min()>0. and bad_order['recovery_peak_order'].min()<0.
    rejected=0
    for values,phases in [(np.zeros((2,0)),np.array([])),(np.full((2,97),np.nan),u),
                          (np.zeros((2,97)),u[::-1]),(np.zeros((1,97)),u)]:
        try:recovery_order_margins(values,phases)
        except ValueError:rejected+=1
        else:raise AssertionError('Invalid recovery data accepted')
    folded=np.radians(np.stack([good,good]))
    passing=departure_margins(folded,u,np.radians([0.,0.]),duration=.7,duty=.35)
    assert all((value>=0.).all() for value in passing.values())
    excessive_speed=departure_margins(folded,u,np.radians([-570.,-570.]),duration=.7,duty=.35)
    assert (excessive_speed['departure_extension_speed']<0.).all()
    # A small initial derivative alone does not prohibit a hidden extension
    # trough. Both the jet and the early trajectory have to pass.
    early_dip=folded.copy();early_dip[:,1:5]-=np.radians(8.)
    dip=departure_margins(early_dip,u,np.radians([0.,0.]),duration=.7,duty=.35)
    assert (dip['departure_extension_speed']>=0.).all() and dip['departure_knee_loss'].min()<0.
    for bad_kwargs in ({'duration':0.},{'duty':float('nan')},{'maximum_early_loss_degrees':-1.}):
        kwargs=dict(duration=.7,duty=.35);kwargs.update(bad_kwargs)
        try:departure_margins(folded,u,np.zeros(2),**kwargs)
        except ValueError:rejected+=1
        else:raise AssertionError('Invalid departure settings accepted')
    report={'status':'pass','scope':'authored recovery pose order, not clinical normal ranges or whole-body acceptance',
        'source_sha256':hashlib.sha256((ROOT/'tools/recovery_order.py').read_bytes()).hexdigest(),
        'early_shallow_peak_rejected':True,'high_early_peak_rejected':True,'moving_later_folded_leg_allowed':True,
        'departure_rapid_extension_rejected':True,'departure_hidden_trough_rejected':True,
        'invalid_inputs_rejected':rejected}
    (ROOT/'reports/recovery_order_contract.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report))


if __name__=='__main__':
    if 'bpy' in sys.modules:
        import os,traceback
        try:main()
        except BaseException:
            traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
        sys.stdout.flush();sys.stderr.flush();os._exit(0)
    else:main()
