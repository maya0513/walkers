#!/usr/bin/env python3
from pathlib import Path
import os
import shutil
import subprocess
import json

root=Path(__file__).resolve().parents[1]
project=root/'.cache/portable_project'
if project.exists():
    shutil.rmtree(project)
project.mkdir(parents=True,exist_ok=True)
shutil.copytree(root/'addons/godot_100style',project/'addons/godot_100style',dirs_exist_ok=True)
shutil.copyfile(root/'tests/portable.gd',project/'portable.gd')
(project/'project.godot').write_text('''config_version=5
[application]
config/name="godot-100style portable check"
config/features=PackedStringArray("4.8", "GL Compatibility")
[physics]
common/physics_interpolation=true
3d/physics_engine="Jolt Physics"
[rendering]
renderer/rendering_method="gl_compatibility"
''')
env=os.environ.copy()
env.update(XDG_DATA_HOME=str(root/'.cache/xdg/data'),XDG_CONFIG_HOME=str(root/'.cache/xdg/config'))
for options in [('--editor','--import'),('--fixed-fps','60','--script','portable.gd')]:
    subprocess.run(['godot','--headless','--path',str(project),'--log-file',str(root/'.cache/portable.log'),*options],
                   check=True,env=env,cwd=root)
report=json.loads((project/'portable_result.json').read_text())
(root/'reports/portable_validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print('Portable project: PASS')
