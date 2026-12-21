"""Certify scalar swing extrema between samples of an isolated candidate.

This checks the saved quintic coefficients, not just baked frames or a dense
phase grid. Passing this production guard is not evidence of naturalness.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
from scipy.interpolate import BPoly,PPoly


def extremum(polynomial,order=0,lower=None,upper=None):
    """Every span endpoint/real stationary point, including one-sided limits."""
    derivative=polynomial.derivative(order)
    lower=polynomial.x[0] if lower is None else lower
    upper=polynomial.x[-1] if upper is None else upper
    phases=[];values=[]
    for i,(a,b) in enumerate(zip(polynomial.x[:-1],polynomial.x[1:])):
        lo=max(a,lower);hi=min(b,upper)
        if hi<lo:continue
        coefficients=derivative.c[:,i]
        stationary=np.roots(np.trim_zeros(np.polyder(coefficients),'f'))
        real=stationary.real[abs(stationary.imag)<1e-10]
        local=np.r_[lo-a,hi-a,real[(real>=lo-a)&(real<=hi-a)]]
        phases.extend(a+local);values.extend(np.polyval(coefficients,local))
    phases=np.asarray(phases);values=np.asarray(values)
    lo,hi=int(np.argmin(values)),int(np.argmax(values))
    absolute=int(np.argmax(abs(values)))
    return {'minimum':float(values[lo]),'minimum_fraction':float(phases[lo]),
            'maximum':float(values[hi]),'maximum_fraction':float(phases[hi]),
            'absolute_maximum':float(abs(values[absolute])),
            'absolute_maximum_fraction':float(phases[absolute])}


def analyze(document):
    if not isinstance(document,dict):raise ValueError('Expected a candidate object')
    if document.get('status')!='unvalidated_candidate':
        raise ValueError('A completed isolated numerical candidate is required')
    name=document['clip'];duration=float(document['duration']);duty=float(document['duty'])
    if name not in ('Walk','Jog') or not np.isfinite([duration,duty]).all() or duration<=0 or not 0<duty<1:
        raise ValueError('Invalid clip duration or duty')
    if set(document['swing_coordinates'])!={'Left','Right'}:
        raise ValueError('Both saved swing curves are required')
    limits={'minimum_knee_degrees':8. if name=='Walk' else 12.,'maximum_knee_degrees':115.,
            'maximum_knee_speed_degrees_per_second':650. if name=='Walk' else 1000.,
            'maximum_terminal_knee_speed_degrees_per_second':400. if name=='Walk' else 650.,
            'terminal_fraction_start':.85,'maximum_c2_join_error':1e-7}
    if name=='Jog':
        limits.update(maximum_departure_extension_degrees_per_second=100.,maximum_early_loss_degrees=2.5,early_cycle_fraction=.03)
        if document.get('authoring_profile') in ('coherent_recovery','loaded_recovery','balanced_recovery'):
            limits.update(maximum_knee_speed_degrees_per_second=750.,
                maximum_knee_acceleration_degrees_per_second_squared=20000.,early_interval_seconds=.08,
                maximum_early_speed_degrees_per_second=650.,maximum_early_acceleration_degrees_per_second_squared=16000.)
    seconds=(1-duty)*duration;feet={};failures=[]
    for side,raw in document['swing_coordinates'].items():
        x=np.asarray(raw['x'],dtype=float);c=np.asarray(raw['c'],dtype=float)
        if (x.ndim!=1 or len(x)<2 or not np.isfinite(x).all() or x[0]!=0 or x[-1]!=1
                or not (np.diff(x)>0).all() or c.shape!=(6,len(x)-1,2) or not np.isfinite(c).all()):
            raise ValueError('Invalid saved quintic swing coefficients: '+side)
        knee=PPoly.from_bernstein_basis(BPoly(c[:,:,1],x,extrapolate=False))
        rows={}
        for order,label in enumerate(('angle_degrees','speed_degrees_per_second',
                                      'acceleration_degrees_per_second_squared','jerk_degrees_per_second_cubed')):
            result=extremum(knee,order)
            for key in ('minimum','maximum','absolute_maximum'):
                result[key]=float(np.degrees(result[key])/seconds**order)
            rows[label]=result
        # Restrict the polynomial exactly at the terminal-swing boundary. A
        # derivative extremum just before this boundary must not count here.
        terminal_speed=float(np.degrees(extremum(knee,1,lower=limits['terminal_fraction_start'])['absolute_maximum'])/seconds)
        joins=[]
        for order in range(3):
            derivative=knee.derivative(order)
            for i in range(1,len(x)-1):
                left=np.polyval(derivative.c[:,i-1],x[i]-x[i-1])
                right=derivative.c[-1,i]
                joins.append(float(abs(left-right)))
        join_error=max(joins,default=0.)
        rows['maximum_c2_join_error_radians_per_fraction_order']=join_error
        rows['maximum_terminal_knee_speed_degrees_per_second']=terminal_speed
        rows['peak_knee_contact_relative_cycle_phase']=duty+(1-duty)*rows['angle_degrees']['maximum_fraction']
        if rows['angle_degrees']['minimum']<limits['minimum_knee_degrees']-1e-7:failures.append(side+': knee below range')
        if rows['angle_degrees']['maximum']>limits['maximum_knee_degrees']+1e-7:failures.append(side+': knee above range')
        if rows['speed_degrees_per_second']['absolute_maximum']>limits['maximum_knee_speed_degrees_per_second']+1e-6:
            failures.append(side+': knee speed exceeds limit between samples')
        if terminal_speed>limits['maximum_terminal_knee_speed_degrees_per_second']+1e-6:
            failures.append(side+': terminal knee speed exceeds limit')
        if join_error>limits['maximum_c2_join_error']:failures.append(side+': C2 join discontinuity')
        if name=='Jog':
            departure_speed=float(np.degrees(knee(0.,1))/seconds)
            early=extremum(knee,lower=0.,upper=limits['early_cycle_fraction']/(1-duty))
            early_loss=float(np.degrees(knee(0.)-early['minimum']))
            rows['departure_knee_speed_degrees_per_second']=departure_speed
            rows['maximum_early_knee_extension_degrees']=early_loss
            if departure_speed < -limits['maximum_departure_extension_degrees_per_second']-1e-6:
                failures.append(side+': excessive knee extension at departure')
            if early_loss>limits['maximum_early_loss_degrees']+1e-7:
                failures.append(side+': excessive knee extension after departure')
            if 'early_interval_seconds' in limits:
                interval=limits['early_interval_seconds']/seconds
                early_speed=float(np.degrees(extremum(knee,1,upper=interval)['absolute_maximum'])/seconds)
                early_acceleration=float(np.degrees(extremum(knee,2,upper=interval)['absolute_maximum'])/seconds**2)
                rows['early_80ms_maximum_speed_degrees_per_second']=early_speed
                rows['early_80ms_maximum_acceleration_degrees_per_second_squared']=early_acceleration
                if rows['acceleration_degrees_per_second_squared']['absolute_maximum']>limits['maximum_knee_acceleration_degrees_per_second_squared']+1e-5:
                    failures.append(side+': excessive swing knee acceleration')
                if early_speed>limits['maximum_early_speed_degrees_per_second']+1e-6:
                    failures.append(side+': excessive early recovery speed')
                if early_acceleration>limits['maximum_early_acceleration_degrees_per_second_squared']+1e-5:
                    failures.append(side+': excessive early recovery acceleration')
        feet[side]=rows
    return {'status':'fail' if failures else 'pass','scope':'saved swing polynomial extrema and C2 joins; not mesh, physical or naturalness acceptance',
            'method':'real roots of scalar polynomial derivatives plus span endpoints; no phase-grid approximation',
            'clip':name,'duration_seconds':duration,'duty':duty,'limits':limits,'feet':feet,'failures':failures}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('candidate',type=Path)
    parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else None)
    output=args.output.parent.resolve()/args.output.name
    source=args.candidate.resolve()
    if (output.is_symlink() or output.resolve()==source
            or (output.exists() and source.exists() and os.path.samefile(output,source))):
        raise ValueError('Report output aliases its candidate input or is a symlink')
    try:
        raw=args.candidate.read_bytes();report=analyze(json.loads(raw))
        report['candidate_sha256']=hashlib.sha256(raw).hexdigest()
        report['candidate_path']=str(args.candidate)
        # Reject numerical overflow before replacing any previous report.
        json.dumps(report,allow_nan=False)
    except Exception as error:
        # CLI validation fails closed for input I/O and analysis errors too.
        # Keep a diagnostic and a nonzero exit; never leave a stale pass.
        report={'status':'fail','error_type':type(error).__name__,
                'failures':['analysis failed: '+str(error)]}
    output.parent.mkdir(parents=True,exist_ok=True)
    temporary=None
    try:
        with tempfile.NamedTemporaryFile(mode='w',dir=output.parent,delete=False) as file:
            temporary=Path(file.name);file.write(json.dumps(report,indent=2,allow_nan=False)+'\n')
        if output.is_symlink():raise ValueError('Report output became a symlink')
        os.replace(temporary,output)
    finally:
        if temporary is not None:temporary.unlink(missing_ok=True)
    print(json.dumps(report,indent=2))
    return 0 if report['status']=='pass' else 1


if __name__=='__main__':sys.exit(main())
