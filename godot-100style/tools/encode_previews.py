#!/usr/bin/env python3
"""Encode offline GIFs from Godot renders, record real timing, build the gallery."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import hashlib, json, os, shutil, subprocess

R = Path(__file__).resolve().parents[1]
P = R/'previews'
PINNED_FF = Path('/home/maya0513/.local/share/mise/installs/conda-ffmpeg/8.1.2/bin/ffmpeg')
FF = os.environ.get('FFMPEG') or (str(PINNED_FF) if PINNED_FF.exists() else shutil.which('ffmpeg'))
PROBE = str(Path(FF).with_name('ffprobe'))
inventory = json.loads((P/'inventory.json').read_text())
asset_hash = hashlib.sha256((R/'addons/godot_100style/assets/gray_humanoid.glb').read_bytes()).hexdigest()

def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def encode(job):
    clip, view, rate, spec, length, loop = job
    suffix = '_slow' if rate == .5 else ''
    relative = f'gifs/{clip}_{view}{suffix}.gif'
    target = P/relative
    hold = 0 if loop else .5
    filters = 'fps=25,' + (f'tpad=stop_mode=clone:stop_duration={hold},' if hold else '')
    filters += 'split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a'
    subprocess.run([FF, '-hide_banner', '-loglevel', 'error', '-y', '-threads', '1',
        '-filter_complex_threads', '1', '-framerate', str(spec['frames']/length*rate),
        '-i', str(R/spec['frame_dir']/'%04d.png'), '-filter_complex', filters,
        '-loop', '0', str(target)], check=True)
    probe = json.loads(subprocess.check_output([PROBE, '-v', 'error', '-count_frames',
        '-show_entries', 'format=duration:stream=nb_read_frames', '-of', 'json', str(target)], text=True))
    return {'file': relative, 'kind': 'gif', 'clip': clip, 'view': view,
        'cycle_s': length, 'playback_rate': rate, 'hold_s': hold,
        'actual_duration_s': float(probe['format']['duration']),
        'frames': int(probe['streams'][0]['nb_read_frames']),
        'asset_sha256': asset_hash, 'sha256': digest(target), 'bytes': target.stat().st_size}

jobs = []
for clip, c in inventory['clips'].items():
    for view, spec in c['views'].items():
        jobs.append((clip, view, 1., spec, c['duration'], c['loop']))
        if clip in ('Walk', 'Jog'):
            jobs.append((clip, view, .5, spec, c['duration'], c['loop']))
with ThreadPoolExecutor(max_workers=3) as pool:
    records = list(pool.map(encode, jobs))
for clip, c in inventory['clips'].items():
    for view, spec in c['views'].items():
        target = P/spec['sheet']
        records.append({'file': spec['sheet'], 'kind': 'panorama', 'clip': clip, 'view': view,
            'cycle_s': c['duration'], 'poses': 17, 'phase_percent': [i*100/16 for i in range(17)],
            'asset_sha256': asset_hash, 'sha256': digest(target), 'bytes': target.stat().st_size})
inventory['asset_sha256'] = asset_hash
inventory['files'] = records
inventory['timing_note'] = 'GIF timing is quantized to centiseconds. One-shot GIFs hold the final frame for 0.5 seconds before repeating.'
(P/'inventory.json').write_text(json.dumps(inventory, ensure_ascii=False, indent=2)+'\n')

html = '''<!doctype html>
<html lang="ja"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>godot-100style — 動作確認</title>
<style>
:root{font-family:system-ui,"Noto Sans CJK JP",sans-serif;color:#24313a;background:#f3f4f4;color-scheme:light}
body{max-width:1280px;margin:0 auto;padding:28px 24px 56px}a{color:#285e80}h1{font-size:27px;letter-spacing:.03em;margin:0 0 8px}p{line-height:1.8}header p{color:#52616a;margin:4px 0 20px}
nav{display:flex;flex-wrap:wrap;gap:10px;padding:14px;background:white;border:1px solid #d6dcde;border-radius:8px;position:sticky;top:0;z-index:2}
label{font-size:13px;display:flex;align-items:center;gap:7px}select,button{font:inherit;background:#fff;color:inherit;border:1px solid #b4c0c5;border-radius:4px;padding:7px 10px}button{cursor:pointer}button:hover{background:#e7edef}
.main{display:grid;grid-template-columns:minmax(260px,420px) 1fr;gap:28px;align-items:start;margin-top:24px}.motion{display:block;width:100%;max-width:400px;height:auto;border-radius:7px;background:#dfe3e3}
.meta{font-variant-numeric:tabular-nums;color:#50616b;font-size:14px}.links{display:flex;gap:14px;flex-wrap:wrap}.check{padding-left:22px;line-height:1.9}.sheetbox{background:#e2e6e6;border:1px solid #cdd6d8;border-radius:5px;overflow-x:auto;margin-bottom:18px}.sheetbox img{height:260px;width:auto;max-width:none;display:block}.sheetbox.fit img{height:auto;width:100%}h2{font-size:18px;margin:30px 0 12px}h3{font-size:14px;margin-bottom:8px;font-weight:600}.hint{font-size:13px;color:#596b74}code{font-size:12px;overflow-wrap:anywhere}.runtime{width:100%;max-width:960px;border-radius:6px}footer{margin-top:34px;border-top:1px solid #cdd6d8;padding-top:16px;font-size:13px;color:#52616a}
@media(max-width:650px){body{padding:18px 12px}.main{grid-template-columns:1fr}.motion{max-width:320px;margin:auto}nav{position:static}.sheetbox img{height:220px}}
</style>
<header><h1>godot-100style / 動作確認</h1><p>灰色の成人男性モデル · 15動作 · 3方向 · 17姿勢。ネット接続なしで閲覧できます。</p></header>
<nav><label>動作 <select id="clip"></select></label><label>視点 <select id="view"><option value="three_quarter">斜め</option><option value="front">正面</option><option value="side">側面</option></select></label><label>速度 <select id="rate"><option value="1">通常</option><option value="0.5">0.5倍（歩行・ジョグ）</option></select></label><button id="restart">先頭から</button><button id="fit">パノラマを全幅表示</button></nav>
<div class="main"><img class="motion" id="gif" alt="選択した動作のアニメーション"><div><h2 id="title" style="margin-top:4px"></h2><p class="meta" id="meta"></p><p>水平移動を取り除いて同じ場所で再生しています。旋回は向きの変化を残しています。移動速度と地形対応は下の実行時記録で確認できます。</p><ul class="check"><li>頭・胸・骨盤が無理なく積み重なっているか</li><li>腕と反対脚の連携、左右の均整</li><li>支持脚の膝、遊脚の回収、足裏の運び</li><li>繰り返し・発進・停止・旋回で引っ掛からないか</li></ul><p class="links"><a href="../docs/gait_reference.ja.md">見方と採用基準</a><a href="../reports/VALIDATION.md">検証結果</a><a href="inventory.json">ファイル一覧JSON</a></p><p class="hint">単発動作のGIFには末尾0.5秒の静止を追加しています。GIFの時間は1/100秒単位に丸められます。</p><code id="hash"></code></div></div>
<h2>17姿勢のパノラマ</h2><p class="hint">歩行・ジョグは左右二歩の全周期です。0%と100%は境界の確認用。画像をクリックすると原寸を開きます。横にスクロールできます。</p><div id="sheets"></div>
<h2>実行時：発進・切替・停止・旋回</h2><p>実際のGodot部品へ移動要求を送り、起動デモと同じ地形・カメラで記録しています。</p><p><a href="runtime.gif">短い実行時GIF</a> · <a href="../reports/runtime_demo.mp4">坂・階段を含む確認動画</a></p><img class="runtime" src="runtime.gif" alt="歩行からジョグ、停止、旋回の実行時GIF" loading="lazy">
<footer>Model: MakeHuman / MPFB (CC0) · Motion: <a href="https://www.ianxmason.com/100style/">The 100STYLE Dataset — Ian Mason, Sebastian Starke, Taku Komura</a> (CC BY 4.0), retargeted / mirrored / blended / baked · Relaxed fingers: Quaternius (CC0). <a href="../THIRD_PARTY.md">素材・加工・ライセンス一覧</a><p>このHTMLと画像はローカルファイルだけで動きます。Blender・MPFB・サーバーは不要です。</p></footer>
<script type="application/json" id="inventory">__DATA__</script>
<script>
const data=JSON.parse(document.getElementById('inventory').textContent), $=id=>document.getElementById(id);
const order=['Idle','Walk','Jog','StartWalkL','StartWalkR','StopWalkL','StopWalkR','StartJogL','StartJogR','StopJogL','StopJogR','Turn90L','Turn90R','Turn180L','Turn180R'];
const names={Idle:'直立待機',Walk:'歩行',Jog:'ジョギング',StartWalkL:'歩行の発進・左',StartWalkR:'歩行の発進・右',StopWalkL:'歩行の停止・左',StopWalkR:'歩行の停止・右',StartJogL:'ジョグの発進・左',StartJogR:'ジョグの発進・右',StopJogL:'ジョグの停止・左',StopJogR:'ジョグの停止・右',Turn90L:'90度旋回・左',Turn90R:'90度旋回・右',Turn180L:'180度旋回・左',Turn180R:'180度旋回・右'};
for(const n of order){const o=document.createElement('option');o.value=n;o.textContent=n+' / '+names[n];$('clip').append(o)}$('clip').value='Walk';
function update(){const clip=$('clip').value,view=$('view').value, c=data.clips[clip];const slow=clip==='Walk'||clip==='Jog';$('rate').options[1].disabled=!slow;if(!slow)$('rate').value='1';const rate=Number($('rate').value);const item=data.files.find(x=>x.kind==='gif'&&x.clip===clip&&x.view===view&&x.playback_rate===rate);$('gif').src=item.file;$('gif').alt=names[clip]+' '+view;$('title').textContent=clip+' / '+names[clip];$('meta').textContent=`元の長さ ${c.duration.toFixed(3)}秒 · GIF ${item.actual_duration_s.toFixed(2)}秒 · ${rate}倍 · ${item.frames}フレーム`;$('hash').textContent='GLB SHA-256: '+data.asset_sha256;$('sheets').replaceChildren();for(const v of ['front','side','three_quarter']){let h=document.createElement('h3');h.textContent={front:'正面',side:'側面',three_quarter:'斜め'}[v];let box=document.createElement('div');box.className='sheetbox'+(fit?' fit':'');let a=document.createElement('a');a.href=c.views[v].sheet;a.target='_blank';let im=document.createElement('img');im.src=a.href;im.alt=names[clip]+' / '+h.textContent+' / 17姿勢';a.append(im);box.append(a);$('sheets').append(h,box)}}
let fit=false;for(const id of ['clip','view','rate'])$(id).addEventListener('change',update);$('fit').onclick=()=>{fit=!fit;$('fit').textContent=fit?'パノラマを原寸に戻す':'パノラマを全幅表示';document.querySelectorAll('.sheetbox').forEach(e=>e.classList.toggle('fit',fit))};$('restart').onclick=()=>{const src=$('gif').getAttribute('src');$('gif').removeAttribute('src');requestAnimationFrame(()=>$('gif').src=src)};update();
</script><noscript><p>JavaScriptを有効にすると選択できます。画像ファイルは gifs/ と sheets/ にあります。</p></noscript></html>
'''
(P/'index.html').write_text(html.replace('__DATA__', json.dumps(inventory, ensure_ascii=False).replace('</', '<\\/')))
print(f'ENCODED {len(jobs)} GIFs / 45 panorama sheets / offline gallery')
