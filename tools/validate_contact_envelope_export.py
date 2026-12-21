"""Reject unknown/corrupt envelope metadata without touching an export file."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[1]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--blender',default=os.environ.get('WALKERS_BLENDER_BIN') or shutil.which('blender'))
    parser.add_argument('--output',type=Path,default=ROOT/'reports/contact_envelope_export_contract.json')
    args=parser.parse_args()
    version=subprocess.check_output([args.blender,'--version'],text=True,timeout=15).splitlines()[0]
    if not version.startswith('Blender 5.2.2 '):raise ValueError('Expected Blender 5.2.2: '+version)
    checks=[]
    cases=[('unknown version',{'version':99,'softness_m':.00005,'clearance_m':.00035},'Unknown sole-envelope'),
           ('zero softness',{'version':1,'softness_m':0.,'clearance_m':.00035},'Invalid sole-envelope'),
           ('negative clearance',{'version':1,'softness_m':.00005,'clearance_m':-.001},'Invalid sole-envelope'),
           ('nonfinite softness',{'version':1,'softness_m':float('nan'),'clearance_m':.00035},'Invalid sole-envelope')]
    with tempfile.TemporaryDirectory(prefix='walkers-envelope-contract-') as folder:
        folder=Path(folder);metadata=folder/'input.json';output=folder/'existing.json'
        original=b'previous export must survive a rejected replacement\n'
        for label,envelope,error in cases:
            metadata.write_text(json.dumps({'sole_envelope':envelope}))
            output.write_bytes(original)
            result=subprocess.run([args.blender,'-b','--python',str(ROOT/'tools/export_contact_metadata.py'),'--',
                '--metadata',str(metadata),'--output',str(output)],capture_output=True,text=True,timeout=60)
            if result.returncode==0 or error not in result.stdout+result.stderr:
                raise AssertionError((label,result.returncode,result.stdout[-1000:],result.stderr[-1000:]))
            if output.read_bytes()!=original:raise AssertionError(label+' damaged a previous export')
            checks.append(label+' rejected before replacing the output')
    report={'status':'pass','scope':'export envelope format/error isolation; positive legacy/new roundtrips are separate',
        'blender_executable':str(Path(args.blender).resolve()),'blender_version':version,'checks':checks,
        'exporter_sha256':hashlib.sha256((ROOT/'tools/export_contact_metadata.py').read_bytes()).hexdigest()}
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(report,indent=2)+'\n')
    print('CONTACT_ENVELOPE_CONTRACT',len(checks),flush=True)


if __name__=='__main__':main()
