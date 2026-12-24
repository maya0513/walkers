#!/usr/bin/env python3
"""Compress the single deterministic Godot recording and its short GIF excerpt."""
from pathlib import Path
import os, shutil, subprocess, hashlib, json, re
R=Path(__file__).resolve().parents[1]
pinned=Path('/home/maya0513/.local/share/mise/installs/conda-ffmpeg/8.1.2/bin/ffmpeg')
ff=os.environ.get('FFMPEG') or (str(pinned) if pinned.exists() else shutil.which('ffmpeg'))
probe=str(Path(ff).with_name('ffprobe'))
def run(args):subprocess.run([ff,'-hide_banner','-loglevel','error','-y',*map(str,args)],check=True)
run(['-i',R/'.cache/runtime.avi','-an','-c:v','libx264','-crf','21','-preset','medium','-pix_fmt','yuv420p','-movflags','+faststart',R/'reports/runtime_demo.mp4'])
run(['-ss','0.2','-t','12','-i',R/'.cache/runtime.avi','-filter_complex_threads','1','-filter_complex',
     'fps=15,scale=640:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a','-loop','0',R/'previews/runtime.gif'])
records=[]
for name in ['reports/runtime_demo.mp4','previews/runtime.gif','previews/demo.png']:
 p=R/name
 info=json.loads(subprocess.check_output([probe,'-v','error','-show_entries','format=duration:stream=width,height,r_frame_rate','-of','json',str(p)],text=True))
 records.append({'file':name,'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'media':info})
(R/'reports/runtime_media.json').write_text(json.dumps({'asset_sha256':hashlib.sha256((R/'addons/godot_100style/assets/gray_humanoid.glb').read_bytes()).hexdigest(),'controller_sha256':hashlib.sha256((R/'addons/godot_100style/character.gd').read_bytes()).hexdigest(),'grounding_sha256':hashlib.sha256((R/'addons/godot_100style/foot_targets.gd').read_bytes()).hexdigest(),
 'presentation_hashes':{name:hashlib.sha256((R/name).read_bytes()).hexdigest() for name in ['demo/orbit_camera.gd','demo/main.gd','project.godot']},'files':records},indent=2)+'\n')
inv_path=R/'previews/inventory.json'
if inv_path.exists():
 inv=json.loads(inv_path.read_text())
 inv['runtime']={'video':'../reports/runtime_demo.mp4','gif':'runtime.gif','screenshot':'demo.png','files':records}
 inv_path.write_text(json.dumps(inv,ensure_ascii=False,indent=2)+'\n')
 html_path=R/'previews/index.html'
 html=html_path.read_text();payload=json.dumps(inv,ensure_ascii=False).replace('</','<\\/')
 html=re.sub(r'(<script type="application/json" id="inventory">).*?(</script>)',lambda m:m[1]+payload+m[2],html,flags=re.S)
 html_path.write_text(html)
print('ENCODED runtime video / 12-second GIF / screenshot')
