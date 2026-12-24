#!/usr/bin/env python3
"""Package the verified component, playable project and editable assets."""
from pathlib import Path
import hashlib,json,shutil,zipfile
R=Path(__file__).resolve().parents[1];D=R/'dist';D.mkdir(exist_ok=True)
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
asset=digest(R/'addons/godot_100style/assets/gray_humanoid.glb')
for name in ['pose','interaction','locomotion','turn_stability']:
 r=json.loads((R/f'reports/{name}_validation.json').read_text());assert r['status']=='pass',name
 assert r['asset_sha256']==asset,name
summary=json.loads((R/'reports/check_summary.json').read_text())
assert summary['status']=='pass' and summary['mode']=='full'
for name,sha in summary['hashes'].items():assert digest(R/name)==sha,('unchecked change',name)
for fps in [30,60,75,120,144]:
 for mode in ['headless','rendered']:
  report=json.loads((R/f'reports/camera_{fps}_{mode}_validation.json').read_text())
  assert report['status']=='pass',(fps,mode)
  assert report['asset_sha256']==asset and report['grounding_sha256']==digest(R/'addons/godot_100style/foot_targets.gd')
  for key,path in [('camera_sha256','demo/orbit_camera.gd'),('controller_sha256','addons/godot_100style/character.gd'),('test_sha256','tests/camera.gd'),('project_sha256','project.godot')]:
   assert report[key]==digest(R/path),('stale camera replay',fps,mode,path)
for name in ['runtime','blender','editable','portable','export','previews']:
 r=json.loads((R/f'reports/{name}_validation.json').read_text());assert r['status']=='pass',name
 if name in ['runtime','blender']:assert r['glb_sha256']==asset,name
 if name=='runtime':
  assert r['controller_sha256']==digest(R/'addons/godot_100style/character.gd')
  assert r['grounding_sha256']==digest(R/'addons/godot_100style/foot_targets.gd')
 if name=='previews':assert r['asset_sha256']==asset
 if name=='editable':assert r['blend_sha256']==digest(R/'source/character.blend')
 if name=='export':assert r['pack_sha256']==digest(R/'.cache/godot-100style-demo.pck')
gltf=json.loads((R/'reports/gltf_validation.json').read_text())
assert gltf['issues']['numErrors']==0 and gltf['godot_100style']['asset_sha256']==asset
media=json.loads((R/'reports/runtime_media.json').read_text());assert media['asset_sha256']==asset
assert json.loads((R/'reports/turn_stability_validation.json').read_text())['grounding_sha256']==digest(R/'addons/godot_100style/foot_targets.gd')
assert media['controller_sha256']==digest(R/'addons/godot_100style/character.gd')
assert media['grounding_sha256']==digest(R/'addons/godot_100style/foot_targets.gd')
for name in ['demo/orbit_camera.gd','demo/main.gd','project.godot']:
 assert media['presentation_hashes'][name]==digest(R/name),('stale runtime presentation',name)
for row in media['files']:assert digest(R/row['file'])==row['sha256']
for name in ['VALIDATION.md','SOURCE_COMPARISON.md','VISUAL_REVIEW.md']:
 assert (R/'reports'/name).is_file() and (R/'reports'/name).stat().st_size>300
assert asset in (R/'reports/VISUAL_REVIEW.md').read_text()
def files(folder):
 for p in sorted(folder.rglob('*')):
  if p.is_file() and not p.is_symlink() and '__pycache__' not in p.parts and p.suffix not in ['.pyc','.blend1']:
   yield p

with zipfile.ZipFile(D/'godot-100style-addon.zip','w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
 for p in files(R/'addons/godot_100style'):z.write(p,p.relative_to(R))
 for n in ['LICENSE','docs/integration.md']:
  z.write(R/n,n)
 z.writestr('README.ja.md','''# godot-100style Godot部品

Godot 4.8 / 内蔵Jolt / 物理60Hz。addons/godot_100style/全体をコピーし、gray_humanoid.tscnを配置してください。
入力・カメラはゲーム側から接続します。[APIと導入](docs/integration.md)を参照してください。
モデルCC0、全15動作CC BY 4.0、コードMIT。[素材クレジット](addons/godot_100style/assets/CREDITS.md)と同梱ライセンスをゲームに含めてください。
編集元・デモ・ギャラリー・再生成ツールは godot-100style-project.zip にあります。
''')
 z.writestr('README.md','Godot 4.8 / Jolt / 60 Hz. Copy addons/godot_100style/ and instantiate gray_humanoid.tscn. See docs/integration.md. Motion CC BY 4.0: include assets/CREDITS.md in your game credits.\n')

root_files=['README.md','README.ja.md','LICENSE','THIRD_PARTY.md','project.godot','export_presets.cfg','.gitignore']
with zipfile.ZipFile(D/'godot-100style-project.zip','w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
 for n in root_files:z.write(R/n,Path('godot-100style')/n)
 for n in ['addons','demo','source','docs','previews','reports','tools','tests']:
  for p in files(R/n):z.write(p,Path('godot-100style')/p.relative_to(R))

for target,source in {
 'gray_humanoid.glb':'addons/godot_100style/assets/gray_humanoid.glb',
 'character.blend':'source/character.blend',
 'motion_data.json':'addons/godot_100style/assets/motion_data.json',
 'asset_manifest.json':'addons/godot_100style/assets/asset_manifest.json',
 'CREDITS.md':'addons/godot_100style/assets/CREDITS.md',
 'godot-100style-demo.pck':'.cache/godot-100style-demo.pck'}.items():shutil.copyfile(R/source,D/target)
shutil.copytree(R/'addons/godot_100style/assets/licenses',D/'licenses',dirs_exist_ok=True)
(D/'README.md').write_text('''# godot-100style 完成部品

- godot-100style-addon.zip: 自分のGodotゲームへコピーする部品とAPI説明。
- godot-100style-project.zip: F5でそのままWASD操作できるプロジェクト、編集元、ギャラリー、資料、検証、再生成ツール。
- gray_humanoid.glb / character.blend: 53ボーン・15動作・60fpsの汎用モデル / 編集データ。
- godot-100style-demo.pck: Godot 4.8で `godot --main-pack godot-100style-demo.pck` と実行できるデモ。
- motion_data.json / asset_manifest.json: ループ・接地区間・速度・固定版・ハッシュ。

操作: WASD/矢印、Shiftでジョグ、右ドラッグで視点、ホイールで距離、Rでリセット、F1で説明とクレジット。
通常利用はオフライン。Blender・MPFBは不要です。コードMIT、モデルCC0、全15動作CC BY 4.0。CREDITS.md / licenses/ を同梱し、100STYLEの作者・URL・ライセンス・加工表示をゲームのクレジットへ残してください。
''')
records=[]
for p in files(D):
 if p.name!='SHA256SUMS.txt':records.append(f'{digest(p)}  {p.relative_to(D)}')
(D/'SHA256SUMS.txt').write_text('\n'.join(records)+'\n')
for name in ['godot-100style-addon.zip','godot-100style-project.zip']:
 with zipfile.ZipFile(D/name) as z:
  assert z.testzip() is None
  assert not any('/.cache/' in n or '/.godot/' in n or n.endswith('.blend1') for n in z.namelist())
 print(name,(D/name).stat().st_size,digest(D/name))
print('PACKAGED verified component / project / GLB / Blender / playable PCK')
