"""Prove validation cannot overwrite an input, including filesystem aliases."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT=Path(__file__).resolve().parents[1]


def main():
    checks=[]
    with tempfile.TemporaryDirectory(prefix='walkers-export-paths-') as folder:
        folder=Path(folder);metadata=folder/'motions.json';blend=folder/'character.blend'
        metadata.write_bytes(b'{"clips":{},"sentinel":"preserve original metadata"}\n')
        blend.write_bytes(b'BLENDER input sentinel; must never be opened for writing\n')
        original={p:hashlib.sha256(p.read_bytes()).hexdigest() for p in (metadata,blend)}
        for kind in ('direct','symlink','hardlink'):
            for source in (metadata,blend):
                output=source
                if kind!='direct':
                    output=folder/(kind+'_'+source.name)
                    if kind=='symlink':output.symlink_to(source)
                    else:os.link(source,output)
                result=subprocess.run([sys.executable,str(ROOT/'tools/validate_contact_export.py'),
                    '--blend',str(blend),'--metadata',str(metadata),'--output',str(output),
                    '--blender','/this/binary/must/not/be/invoked'],capture_output=True,text=True,timeout=15)
                assert result.returncode!=0 and 'report aliases an input' in result.stderr,(kind,source,result.stderr)
                assert all(hashlib.sha256(p.read_bytes()).hexdigest()==sha for p,sha in original.items())
                checks.append(kind+' '+source.name+' rejected before any write or Blender invocation')
    report={'status':'pass','scope':'six input/report alias mutations; input bytes preserved','checks':checks}
    (ROOT/'reports/contact_export_paths_contract.json').write_text(json.dumps(report,indent=2)+'\n')
    print('CONTACT_EXPORT_PATH_CONTRACT',len(checks),flush=True)


if __name__=='__main__':main()
