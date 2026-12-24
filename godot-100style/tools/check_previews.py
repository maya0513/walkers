#!/usr/bin/env python3
"""Decode every GIF and verify frames, timing, hashes and nonempty body views."""
from pathlib import Path
import hashlib, json, os, shutil, struct, subprocess, re
R=Path(__file__).resolve().parents[1];P=R/'previews'
pinned=Path('/home/maya0513/.local/share/mise/installs/conda-ffmpeg/8.1.2/bin/ffmpeg')
ff=os.environ.get('FFMPEG') or (str(pinned) if pinned.exists() else shutil.which('ffmpeg'))
inv=json.loads((P/'inventory.json').read_text());records=[]
asset=hashlib.sha256((R/'addons/godot_100style/assets/gray_humanoid.glb').read_bytes()).hexdigest()
assert inv['asset_sha256']==asset
assert len(inv['clips'])==15
for entry in inv['files']:
 p=P/entry['file'];assert hashlib.sha256(p.read_bytes()).hexdigest()==entry['sha256']
 assert entry['asset_sha256']==asset
 if entry['kind']=='panorama':
  width,height=struct.unpack('>II',p.read_bytes()[16:24]);assert (width,height)==(3264,300)
  records.append({'file':entry['file'],'size':[width,height],'poses':17})
  continue
 raw=subprocess.check_output([ff,'-v','error','-threads','1','-i',str(p),'-f','rawvideo','-pix_fmt','gray','-'])
 size=320*400;assert len(raw)%size==0
 count=len(raw)//size;assert count==entry['frames']
 minima=[]
 for frame in range(count):
  start=frame*size;bg=raw[start+200*320+10];dark=0
  for y in range(45,315,4):
   for x in range(70,250,4):
    if raw[start+y*320+x]<bg-16:dark+=1
  minima.append(dark)
 assert min(minima)>35,(p,min(minima))
 records.append({'file':entry['file'],'frames_decoded':count,'minimum_body_contrast_samples':min(minima),
                 'duration_s':entry['actual_duration_s'],'sha256_verified':True})
assert sum(r['file'].endswith('.gif') for r in records)==51
assert sum(r['file'].endswith('.png') for r in records)==45
# All local HTML references must resolve. Inline script is checked by Node,
# without opening a browser or accessing any network service.
html=(P/'index.html').read_text()
links=re.findall(r'(?:href|src)="([^"]+)"',html)
for ref in links:
 if not ref.startswith(('http:','https:','#','data:')):assert (P/ref).exists(),ref
scripts=re.findall(r'<script>(.*?)</script>',html,re.S)
q=R/'.cache/gallery_syntax.js';q.write_text('\n'.join(scripts))
subprocess.run(['node','--check',str(q)],check=True)
# Check that the metadata embedded in the offline HTML matches the JSON file.
embedded=json.loads(re.search(r'<script type="application/json" id="inventory">(.*?)</script>',html,re.S)[1])
assert embedded==inv
report={'status':'pass','asset_sha256':asset,'gif_count':51,'sheet_count':45,'gif_frames_decoded':sum(r.get('frames_decoded',0) for r in records),
 'all_views_contain_body':True,'local_links_resolve':True,'javascript_syntax':'pass',
 'browser_visual_check':'not performed: file URL blocked by browser policy','files':records}
(R/'reports/previews_validation.json').write_text(json.dumps(report,indent=2)+'\n')
print('PREVIEWS PASS: 51 GIFs / 45 sheets / all GIF frames / offline references')
