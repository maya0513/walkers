#!/usr/bin/env python3
"""Rebuild with pinned, existing tools. Normal runtime is fully offline."""
from pathlib import Path
import argparse,os,subprocess,sys,shutil
R=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--fetch',action='store_true');p.add_argument('--skip-tests',action='store_true')
p.add_argument('--blender',default='/opt/blender/5.2.2/blender');p.add_argument('--godot',default='/usr/local/bin/godot');a=p.parse_args()
env=os.environ.copy()
for key,folder in {'BLENDER_USER_RESOURCES':'.cache/blender','XDG_CACHE_HOME':'.cache/xdg/cache','XDG_DATA_HOME':'.cache/xdg/data','XDG_CONFIG_HOME':'.cache/xdg/config'}.items():
 q=R/folder;q.mkdir(parents=True,exist_ok=True);env[key]=str(q)
def run(args):
 print('RUN',*args,flush=True);subprocess.run(list(map(str,args)),cwd=R,env=env,check=True)
def blender(script):run([a.blender,'--background','--factory-startup','-noaudio','--python',script])
def godot(*opts):run([a.godot,'--headless','--path','.', '--log-file','.cache/rebuild_engine.log',*opts])
assert '5.2.2' in subprocess.check_output([a.blender,'--version'],env=env,text=True).splitlines()[0]
assert subprocess.check_output([a.godot,'--version'],env=env,text=True).startswith('4.7.2.')
if a.fetch:run([sys.executable,'tools/fetch_assets.py'])
blender('tools/build_body.py')
blender('tools/prepare_mocap.py')
shutil.copyfile(R/'source/third_party/quaternius/UAL1_Standard.glb',R/'source/retargeting/input/quaternius.glb')
godot('--editor','--import')
godot('--script','tools/configure_imports.gd')
godot('--editor','--import')
godot('--script','tools/bake_character.gd')
blender('tools/symmetrize_asset.py')
godot('--script','tools/ground_asset.gd')
blender('tools/enforce_symmetry.py')
godot('--script','tools/analyze_asset.gd')
run([sys.executable,'tools/finalize_asset.py'])
blender('tools/save_blender.py')
godot('--editor','--import')
if not a.skip_tests:
 run([sys.executable,'tools/check.py','--full','--blender',a.blender,'--godot',a.godot])
print('BUILT 15 captured motions, bilateral symmetry, native root motion',flush=True)
