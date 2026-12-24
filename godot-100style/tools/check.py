#!/usr/bin/env python3
"""Offline code/asset checks, plus deterministic headless input/physics replay."""
from pathlib import Path
import argparse,ast,hashlib,json,os,subprocess,sys,time
R=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__)
mode=p.add_mutually_exclusive_group()
mode.add_argument('--static',action='store_true',help='Parse code and evaluate delivered assets without running gameplay')
mode.add_argument('--code-only',action='store_true',help='Parse Python/GDScript only; Blender is unnecessary')
mode.add_argument('--full',action='store_true',help='Also replay InputMap, terrain physics, portable copy and PCK startup (default)')
p.add_argument('--blender',default='/opt/blender/5.3.1/blender')
p.add_argument('--godot',default='/usr/local/bin/godot')
a=p.parse_args();env=os.environ.copy()
for key,folder in {'BLENDER_USER_RESOURCES':'.cache/blender','XDG_CACHE_HOME':'.cache/xdg/cache','XDG_DATA_HOME':'.cache/xdg/data','XDG_CONFIG_HOME':'.cache/xdg/config'}.items():
 q=R/folder;q.mkdir(parents=True,exist_ok=True);env[key]=str(q)
logs=R/'.cache/checks';logs.mkdir(parents=True,exist_ok=True)
results=[]
def run(name,args):
 start=time.monotonic()
 result=subprocess.run(list(map(str,args)),cwd=R,env=env,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
 (logs/(name+'.stdout')).write_text(result.stdout)
 passed=result.returncode==0 and 'SCRIPT ERROR:' not in result.stdout
 results.append({'name':name,'pass':passed,'exit_code':result.returncode,'seconds':round(time.monotonic()-start,3),'log':str((logs/(name+'.stdout')).relative_to(R))})
 print(('PASS ' if passed else 'FAIL ')+name,flush=True)
 if not passed:print(result.stdout[-1800:],flush=True)
def godot(name,*args):run(name,[a.godot,'--headless','--path','.', '--log-file',logs/(name+'.log'),*args])
def blender(name,script):run(name,[a.blender,'--background','--factory-startup','-noaudio','--python',script])
sources=sorted(f for base in ['addons','demo','tools','tests'] for f in (R/base).rglob('*') if f.suffix in ['.py','.gd'] and '__pycache__' not in f.parts)
try:
 for path in sources:
  if path.suffix=='.py':ast.parse(path.read_text(),filename=str(path.relative_to(R)))
 results.append({'name':'python_syntax','pass':True})
except SyntaxError as error:
 results.append({'name':'python_syntax','pass':False,'error':str(error)})
print('PASS Python syntax' if results[-1]['pass'] else 'FAIL Python syntax',flush=True)
# Import is needed to register class_name declarations in a fresh project.
godot('import','--editor','--import')
for path in sources:
 if path.suffix=='.gd':godot('parse_'+path.relative_to(R).as_posix().replace('/','_'),'--check-only','--script',path.relative_to(R))
if not a.code_only:
 blender('pose_contract','tests/pose_contract.py')
 blender('bilateral_asset','tests/validate_blender.py')
 blender('editable_asset','tests/check_editable.py')
if not a.static and not a.code_only:
 for fps in [30,60,75,120,144]:
  godot('camera_'+str(fps),'--fixed-fps',str(fps),'--script','tests/camera.gd','--',str(fps))
 godot('interaction','--fixed-fps','60','--script','tests/interaction.gd')
 godot('locomotion','--fixed-fps','60','--script','tests/locomotion.gd')
 godot('turn_stability','--fixed-fps','60','--script','tests/turn_stability.gd')
 godot('terrain','--fixed-fps','60','--script','tests/regression.gd')
 run('portable',[sys.executable,'tools/verify_portable.py'])
 run('export',[sys.executable,'tools/verify_export.py'])
hashes={str(f.relative_to(R)):hashlib.sha256(f.read_bytes()).hexdigest() for f in sources}
for name in ['addons/godot_100style/assets/gray_humanoid.glb','addons/godot_100style/assets/motion_data.json','tests/pose_limits.json','project.godot']:
 hashes[name]=hashlib.sha256((R/name).read_bytes()).hexdigest()
report={'status':'pass' if all(r['pass'] for r in results) else 'fail','mode':'code-only' if a.code_only else 'static' if a.static else 'full','checks':results,'hashes':hashes,
 'scope':'Static: Python AST, Godot parser, Blender evaluation of fixed animation data. Full additionally executes real InputMap and Jolt physics without rendering. Neither establishes aesthetic quality.'}
(R/'reports/check_summary.json').write_text(json.dumps(report,indent=2)+'\n')
print('CHECKS',report['status'],len(results),flush=True)
sys.exit(0 if report['status']=='pass' else 1)
