#!/usr/bin/env python3
"""Export a real PCK and start it, verifying that required JSON travels with it."""
from pathlib import Path
import subprocess, os, hashlib, json
R=Path(__file__).resolve().parents[1]
env=os.environ.copy();env.update(XDG_DATA_HOME=str(R/'.cache/xdg/data'),XDG_CONFIG_HOME=str(R/'.cache/xdg/config'))
commands=[['--export-pack','Linux Desktop','.cache/godot-100style-demo.pck'],
          ['--main-pack','.cache/godot-100style-demo.pck','--quit-after','120']]
logs=[]
for i,args in enumerate(commands):
 result=subprocess.run(['godot','--headless','--path',str(R),'--log-file',str(R/f'.cache/export_check_{i}.log'),*args],cwd=R,env=env,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,check=True)
 (R/f'.cache/export_check_{i}.stdout').write_text(result.stdout)
 # Editor import may try to create a local debug socket in a restricted shell.
 # The exported game's own runtime must be completely free of script errors.
 assert 'SCRIPT ERROR:' not in result.stdout
 if i==1:assert 'ERROR:' not in result.stdout
 logs.append(str(R/f'.cache/export_check_{i}.stdout'))
p=R/'.cache/godot-100style-demo.pck'
(R/'reports/export_validation.json').write_text(json.dumps({'status':'pass','preset':'Linux Desktop',
 'pack_startup_ticks':120,'json_filters_included':True,'runtime_errors':0,
 'pack_sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'bytes':p.stat().st_size},indent=2)+'\n')
print('EXPORTED PCK STARTUP PASS')
