"""Contact impulse, ballistic COM and authoring-profile isolation contracts."""
import hashlib,json,os,sys,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'));sys.path.insert(0,str(ROOT/'.cache/authoring'))
import numpy as np
import motion_authoring as motion
from seed_centroidal_controls import contact_pulse,validate_output_paths,atomic_write
from periodic_support import vertical_com
from body_dynamics import derivative,GRAVITY


def main():
    baseline=motion.configure_profile('baseline')
    motion.configure_profile('centroidal_jog')
    assert motion.DURATIONS['Jog']==40/60 and motion.DUTIES['Jog']==.35
    motion.configure_profile('recovery_jog')
    assert motion.DURATIONS['Jog']==42/60 and motion.SWING_GUIDES['Jog'][2][2]==95
    assert motion.profile_settings()['swing_recovery']['Jog']['late_extension_start']==.58
    motion.configure_profile('centroidal_jog')
    assert motion.DURATIONS['Jog']==40/60 and motion.SWING_GUIDES['Jog'][2][2]==90
    assert 'swing_recovery' not in motion.profile_settings()
    motion.configure_profile('support_events')
    assert motion.DURATIONS['Jog']==44/60 and motion.DUTIES['Jog']==.35
    assert motion.configure_profile('baseline')==baseline,'Profile selection leaked experimental cadence/settings'
    phases=np.arange(40)/40;duty=.35;duration=40/60
    pulse=contact_pulse(phases,duty)
    contact=(phases[:,None]+np.array([0.,.5]))%1<duty
    assert (pulse>=0).all() and (pulse[~contact]==0).all()
    assert abs(pulse.mean(axis=0)-.5).max()<1e-14
    assert abs(pulse[:,0]-np.roll(pulse[:,1],20)).max()<1e-13
    z=vertical_com(pulse,duration,1.)
    force=derivative(z,duration/len(phases),2)/GRAVITY+1.
    error=float(abs(force-pulse.sum(axis=1)).max())
    assert error<1e-10
    flight=~contact.any(axis=1)
    assert flight.sum()>0 and abs(force[flight]).max()<1e-10
    rejected=0
    for sample,d,r in [(phases,0.,.15),(phases,.5,.15),(phases,.35,0.),(phases,.35,.6),
                       (np.array([]),.35,.15),(np.array([float('nan')]*40),.35,.15)]:
        try:contact_pulse(sample,d,r)
        except ValueError:rejected+=1
        else:raise AssertionError('Invalid impulse initial guess was accepted')
    rejected_paths=0
    with tempfile.TemporaryDirectory(prefix='centroidal-paths-') as directory:
        base=Path(directory);candidate=base/'candidate';candidate.mkdir()
        source=base/'input';source.write_text('keep input')
        sentinel=base/'unrelated';sentinel.write_text('keep unrelated')
        output=candidate/'seed.json';second=candidate/'warm.json'
        for mode in ['symlink_input','symlink_unrelated','hardlink_input','output_pair']:
            if mode.startswith('symlink'):output.symlink_to(source if mode=='symlink_input' else sentinel)
            elif mode=='hardlink_input':os.link(source,output)
            else:output.write_text('{}');os.link(output,second)
            try:validate_output_paths([source],[output,second],candidate)
            except ValueError:rejected_paths+=1
            else:raise AssertionError('Aliased output accepted: '+mode)
            output.unlink(missing_ok=True);second.unlink(missing_ok=True)
            assert source.read_text()=='keep input' and sentinel.read_text()=='keep unrelated'
        os.link(sentinel,output)
        atomic_write(output,{'candidate':True})
        assert sentinel.read_text()=='keep unrelated','Atomic candidate write modified external hardlink'
    report={'status':'pass','scope':'initial-guess math and profile isolation; not whole-body motion acceptance',
        'source_sha256':{n:hashlib.sha256((ROOT/'tools'/n).read_bytes()).hexdigest() for n in
            ['seed_centroidal_controls.py','motion_authoring.py','periodic_support.py']},
        'maximum_normal_force_reconstruction_error_bw':error,'flight_samples':int(flight.sum()),
        'mean_normal_impulse_each_foot':pulse.mean(axis=0).tolist(),'invalid_inputs_rejected':rejected,
        'aliased_output_cases_rejected':rejected_paths,'unrelated_hardlink_preserved':True,
        'baseline_settings_restored':True}
    (ROOT/'reports/centroidal_seed_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print('CENTROIDAL_SEED_CONTRACT',json.dumps(report),flush=True)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
    sys.stdout.flush();sys.stderr.flush();os._exit(0)
