#!/usr/bin/env python3
"""Summarize measured evidence; aesthetic observations are authored separately."""
from pathlib import Path
import math,json,hashlib
R=Path(__file__).resolve().parents[1]
def read(p):return json.loads((R/p).read_text())
def digest(p):return hashlib.sha256((R/p).read_bytes()).hexdigest()
motion=read('addons/godot_100style/assets/motion_data.json')
selection=read('source/mocap_selection.json')
build=read('source/retargeting/symmetry_build.json')
source=read('reports/source_motion_samples.json')
retarget=read('reports/retargeting.json')
runtime=read('reports/runtime_validation.json')
blender=read('reports/blender_validation.json')
editable=read('reports/editable_validation.json')
portable=read('reports/portable_validation.json')
preview=read('reports/previews_validation.json')
export=read('reports/export_validation.json')
gltf=read('reports/gltf_validation.json')
pose=read('reports/pose_validation.json')
interaction=read('reports/interaction_validation.json')
locomotion=read('reports/locomotion_validation.json')
turn_stability=read('reports/turn_stability_validation.json')
assert turn_stability['status']=='pass' and turn_stability['grounding_sha256']==digest('addons/godot_100style/foot_targets.gd')
summary=read('reports/check_summary.json')
camera=[read(f'reports/camera_{fps}_headless_validation.json') for fps in [30,60,75,120,144]]
assert all(c['status']=='pass' and c['camera_sha256']==digest('demo/orbit_camera.gd') for c in camera)
asset=digest('addons/godot_100style/assets/gray_humanoid.glb')
assert all(x['status']=='pass' for x in [runtime,blender,editable,portable,preview,export])
assert all(x['status']=='pass' for x in [pose,interaction,locomotion,summary])
assert pose['asset_sha256']==interaction['asset_sha256']==asset
assert runtime['glb_sha256']==blender['glb_sha256']==preview['asset_sha256']==asset
assert editable['blend_sha256']==digest('source/character.blend')

def supports(clip, weights):
    start={};max_slip=0.;count=0
    for i,row in enumerate(clip):
        for side in ('Left','Right'):
            if weights[side][i]<.5:
                start.pop(side,None);continue
            count+=1
            marker=min(('heel','toe'),key=lambda m:row[side][m][1])
            point=row[side][marker]
            if side in start and start[side][0]==marker:
                a=start[side][1];max_slip=max(max_slip,math.hypot(point[0]-a[0],point[2]-a[2]))
            else:start[side]=(marker,point)
    return {'max_marker_slip_m':max_slip,'support_samples':count}

comparison={}
for name,spec in selection.items():
    before=source['clips'][name]['samples'];after=motion['clips'][name]['samples'];n=len(before)-1
    raw=[];source_weights={s:[] for s in ('Left','Right')}
    component_end=len(after)-1
    for i,row in enumerate(before):
        root=spec['root_samples_m_rad'][i];yaw=root[3];c=math.cos(yaw);s=math.sin(yaw)
        entry={}
        for side in ('Left','Right'):
            src_side=('Right' if side=='Left' else 'Left') if spec.get('mirror_input') else side
            entry[side]={}
            for marker in ('heel','toe'):
                p=row[src_side][marker][:]
                if spec.get('mirror_input'):p[0]*=-1
                x,z=p[0],p[2]
                entry[side][marker]=[c*x+s*z+root[0]*build['source_to_target_scale'],p[1],-s*x+c*z+root[2]*build['source_to_target_scale']]
        raw.append(entry)
        final_index=round(i*component_end/n)
        for side in source_weights:source_weights[side].append(motion['clips'][name]['contacts'][side][final_index])
    final=[{side:{m:row[side]['world_'+m] for m in ('heel','toe')} for side in ('Left','Right')} for row in after]
    comparison[name]={'source':spec['file'],'frames_0_based':[spec['first_frame_0_based'],spec['last_frame_0_based']],
        'retarget_before_floor_minima_m':retarget['clips'][name]['raw_sole_minima_m'],
        'retargeted_min_envelope_m':min(r[s]['height'] for r in before for s in ('Left','Right')),
        'final_min_envelope_m':min(r[s]['height'] for r in after for s in ('Left','Right')),
        'comparison_scope':'Source vs final; contact samples mapped by normalized duration',
        'retargeted_support':supports(raw,source_weights),
        'final_support_before_runtime_ik':supports(final,motion['clips'][name]['contacts'])}
out={'asset_sha256':asset,'retargeted_sha256':digest('source/retargeting/retargeted.glb'),
     'method':'60 Hz; canonical nine captures, fixed delivered contact weights >= 0.5, lowest heel/toe marker; switches end a marker interval. Source root trajectory reconstructed at target scale. These geometric markers are not force measurements.',
     'right_actions':'Mirrors of the corresponding left capture; independently checked against the delivered left actions at 120 Hz.',
     'clips':comparison}
(R/'reports/source_comparison.json').write_text(json.dumps(out,indent=2)+'\n')

lines=['# 元素材と最終動作の比較','',
 '元BVHの区間をGodot標準Humanoidで本モデルへ移した段階と、左右対称化・接続・足高調整をした最終GLBを、同じ縮尺・床・照明で比較できます。元の人物の写真ではなく、同じ男性モデルへ移した姿の比較です。原本は9区間で、左右対は鏡像です。180度は90度とは独立した収録区間を使い、両旋回とも元の再生時間を保持します。画像の時刻・長さも確認できます。', '',
 '標準リターゲット直後の骨対応・足高補正は [retargeting.json](retargeting.json)、元フレーム・位相・基準姿勢補正は [切出し記録](../source/mocap_selection.json)、数値は [source_comparison.json](source_comparison.json)にあります。', '',
 '比較元にも、切出し・基準姿勢合わせ・リターゲット時の平地校正は適用済みです。未加工のBVHそのものとの比較ではありません。画像は原収録の左右・旋回方向を示し、最終版の `mirror_input` が有効な区間とは向きが逆になる場合があります。数値比較ではその鏡像対応とRoot軌跡を揃えています。[比較画像の一覧とハッシュ](source_inventory.json)を同梱しています。', '',
 '| 動作 | 元BVH / 0始まり区間 | 元を人体へ移した姿 | 最終 |','|---|---|---|---|']
for name,c in comparison.items():
    links=lambda base:' / '.join(f'[{label}]({base}/{name}_{view}.png)' for view,label in [('front','正面'),('side','側面'),('three_quarter','斜め')])
    lines.append(f"| {name} | {c['source']} / {c['frames_0_based'][0]}–{c['frames_0_based'][1]} | {links('source_sheets')} | {links('../previews/sheets')} |")
lines+=['','## 読み方','',
 '元動作の左右差は、鏡像半周期との平均で取り除いています。発進・停止・旋回の両端は、共通のIdleや歩行・ジョグの位相へ短く接続しました。右側アクションは左側の鏡像です。形・周期・前進量は既存収録から採り、歩幅や関節角を独自に生成していません。', '',
 '固定ポーズ補正（足先の外向き、股関節外転、ジョグの上体）は [symmetry_build.json](../source/retargeting/symmetry_build.json) に記録しています。発進・停止のRootは前進軸へ投影しました。旋回は回る側の足が前へ出て反対足が歩行へ続く区間を採用。Blender標準BVH評価で元の足首軌跡を採り、回転のみのリターゲットで生じた後退を除き、直立からの足の変位と歩行終端を整え、標準IKで足の目標を保って身体を両足の向きの間へ揃えています。180度は独立した連続旋回の収録を使い、ジョグ停止の上半身は校正用の腕上げが始まる前にIdleへブレンドしています。比較元にはこれらを適用していません。', '',
 '歩行はProud_FWの候補からNeutral_FWへ変更しています。腕を構えたProudより、腕を長く下げたNeutralを採用しました。頭頸部の一定の基準姿勢補正も切出し記録へ明示しています。最終的な見た目の点検は [VISUAL_REVIEW.md](VISUAL_REVIEW.md)です。','',
 '## 元・最終GLB・実行時の接地を分ける','',
 '次の値は静的な平面に対する足裏外接面の最小高です。マイナスは平面より下です。実行時の変形済み404頂点/足の貫通とは別の計測です。原素材は最終版と同じ接地重みで比較しており、原人物の床反力を再判定した値ではありません。', '',
 '| 動作 | 標準リターゲット後の最小高 cm | 最終GLBの最小高 cm | 最終GLBの支持マーカー移動 cm（IK前） |','|---|---:|---:|---:|']
for name,c in comparison.items():
    lines.append(f"| {name} | {c['retargeted_min_envelope_m']*100:.3f} | {c['final_min_envelope_m']*100:.3f} | {c['final_support_before_runtime_ik']['max_marker_slip_m']*100:.3f} |")
lines+=['','地形IK後の実行時結果は [VALIDATION.md](VALIDATION.md)を参照してください。元動作にある足の運びと、ゲーム側の接地補正を分けて扱っています。','']
(R/'reports/SOURCE_COMPARISON.md').write_text('\n'.join(lines))

pos=max(c['position_max_m'] for c in blender['symmetry'].values());rot=max(c['rotation_max_degrees'] for c in blender['symmetry'].values())
checks=sum('pass' in c for c in runtime['scenarios'].values())
lines=['# 検証結果','',f'最終GLB SHA-256: `{asset}`','',
 'Godot 4.8 stable / 内蔵Jolt / 物理60Hz、Blender 5.3.1で検証しました。通常利用はオフラインです。', '',
 '## モデル・動作','',
 f"- 身長（レスト形状）: **{blender['rest_height_m']:.6f}m**。標準的な成人男性、胸筋減少25%、灰色単一材質、画像テクスチャなし。",
 f"- **15動作 / 53ボーン / 60fps**。最大{blender['max_weight_influences']}影響。メッシュ左右差最大{blender['mesh_symmetry_max_m']*1000:.6f}mm、ウェイト左右差{blender['weight_symmetry_max']:.6f}。",
 f'- 全53ボーンを120Hzで鏡像比較。最大位置差 **{pos*1000:.6f}mm**、最大回転差 **{rot:.6f}度**。判定線1mm・0.1度を全組で満たしました。Rootの進行量を除き、関節位置とレスト基準の変形回転を比較しています。',
 f"- 全動作の骨長の最大相対変化は{blender['bone_length_max_relative_change']:.8f}、ボーンスケールの最大偏差は{blender['pose_scale_max_deviation']:.8f}。Godot取り込み後のWalk左足回転は{runtime['scenarios']['runtime_import_60fps']['details']}キーで、60fpsの密度を保持しています。",
 '- Idleは固定姿勢で、衝突原点との水平ずれも検査しています。Blender保存データを再度開き、15 ActionのFake User、60fps、ライセンス埋込み、外部テクスチャ不要を確認しました。',
 '- [GLB再読込・左右対称性JSON](blender_validation.json) / [編集データ再読込JSON](editable_validation.json)。自然さの点検は [目視確認記録](VISUAL_REVIEW.md)を併読してください。','',
 '## 静的な姿勢検査と入力の再現','',
 f"`tools/check.py --static` で構文・完成アセットを検査し、`--full` で入力・地形・持ち込みまで再生します。[検査手順と範囲](../docs/validation.md)、[一括結果](check_summary.json)、[今回の不具合と修正](BUG_FIXES.md)を参照してください。入力の追加検査は **{len(interaction['checks'])}項目**が通りました。A/Dの長押し、旋回の中断・押し直し、フォーカス喪失、Shiftの途中解除、カメラとリセットを含みます。",'',
 '| 静的な実測 | Walk | Jog |','|---|---:|---:|',
 f"| 上体の最大傾斜 度 | {pose['metrics']['Walk']['trunk_max_degrees']:.3f} | {pose['metrics']['Jog']['trunk_max_degrees']:.3f} |",
 f"| 支持中の平均足先角 度（外が正） | {pose['metrics']['Walk']['support_foot_outward_mean_degrees']:.3f} | {pose['metrics']['Jog']['support_foot_outward_mean_degrees']:.3f} |",
 f"| 支持中の踵と骨盤中心の最小左右距離 cm | {pose['metrics']['Walk']['support_heel_lateral_min_m']*100:.3f} | {pose['metrics']['Jog']['support_heel_lateral_min_m']*100:.3f} |",'',
 '判定線は今回の見た目の要件であり、医学的な正常値ではありません。左右対称性だけで前傾や内股を合格にしません。[pose_validation.json](pose_validation.json)に最小・最大も記録しています。', '',
 f"旋回は全フレームで足先が外向き、回る側の足が先・反対足が後の順序を確認しています。アセットは元収録と同じ90度1.6秒、180度1.4秒です。実行時の旋回専用早回しはなく、通常設定では1倍を超えず、歩行へ直接接続します。実測応答は下記JSONに記録します。[静的ポーズの{len(pose['checks'])}判定](pose_validation.json)、[停止位相・旋回角度・IK後の{len(locomotion['checks'])}判定](locomotion_validation.json)が通過しています。",'',
 '## カメラの揺れ','',
 f"旋回の震えには、静止画間の姿勢比較に加えて全60Hzフレームの膝・足首位置の差分、胸に対する手の速度を検査します。左右90/180度、IKあり・なし、歩行接続・停止までの **{len(turn_stability['checks'])}判定**が通過しました。膝のポール目標を安定した足先方向へ置き、接地固定を連続的に解除し、腕には既存Walkの周期を使います。[旋回の連続性](turn_stability_validation.json)、[今回の修正](BUG_FIXES.md)。",'',
 '物理補間を有効にし、身体・追従・標準SpringArm・カメラ位置を同じ物理更新で順番に処理します。階段では段差平滑化後のVisualを追い、壁から離れるときだけ距離を滑らかに戻します。リセット時は補間履歴を消します。[原因・修正前後の数値](CAMERA_STABILITY.md)を参照してください。','',
 '30/60/75/120/144fpsの各15判定を追加しました。等速歩行・ジョグ、壁への接近と離脱、壁際の回転、ズーム上下限、リセット、実階段を検査します。描画後の同じ検査も別途実行し、配布前に双方の版を照合します。GPU負荷や全モーションの見た目まで合格とする指標ではありません。','',
 '## 操作と地形','',
 f'実際の起動デモのInputMapを押す検査と、公開APIから動かす**{checks}項目の判定**が通っています。起動直後のWASD、矢印、短い入力、発進停止の繰返し、歩行とジョグの切替、斜め入力、90/180度反転、壁、20度の坂の上下、20cm段高・30cm踏面の階段の上下、15cm段差、45cm障害物、階段側面、崖の落下、個体間の設定・形状の独立性を含みます。', '',
 '大きな方向変更では短い減速→踏み出す旋回→歩行へつなぎます。旋回後の待機・発進の待ち時間を取り除いています。右発進の後は標準TimeSeekで半周期を合わせます。小さな方向変更は進行方向へ向きを寄せます。', '',
 '貫通は接地中の**全フレーム**で、変形後の足底404頂点/足を独立にスキニングして地面と比較します。発進・停止・旋回・待機も測定対象です。滑りは接地重み0.5以上の固定区間で、踵またはつま先の支持マーカーの水平変位を測ります。マーカーの切替・地面がない場合に区間を終了します。これは幾何注釈で、床反力の実測ではありません。', '',
 '| シナリオ | 最大貫通 cm | 最大支持マーカー滑り cm | 支持サンプル数 |','|---|---:|---:|---:|']
names={'walk':'歩行・発進','jog':'ジョグ・発進','walk_stop':'歩行から停止','switch_turn_stop':'切替・90/180度旋回・停止','redirect_turn':'旋回途中の押し直し・停止','cancel_turn':'旋回途中の入力解除','slope_up':'坂を上る','slope_down':'坂を下る','stairs_up':'階段を上る','stairs_down':'階段を下る','small_step':'15cm段差'}
for name,label in names.items():
    c=runtime['scenarios'][name+'_contact'];lines.append(f"| {label} | {c['max_penetration_m']*100:.3f} | {c['max_support_slip_m']*100:.3f} | {c['support_samples']} |")
lines+=['','平地の貫通1cm以下、坂・階段2cm以下、支持中の滑り5cm以下の判定を満たしています。対象は同梱コースと記録した入力列です。任意の地形・動く床・足より細い足場までの保証ではありません。', '',
 '[実行時検証JSON](runtime_validation.json) / [元・補正後・実行時の比較](SOURCE_COMPARISON.md) / [45秒の実行時動画](runtime_demo.mp4) / [短いGIF](../previews/runtime.gif)。', '',
 '## 持ち込み・配布・確認画像','',
 f"- 空のGodotプロジェクトへ `addons/godot_100style/`だけをコピー。歩行{portable['walk_distance_m']:.3f}m、ジョグ{portable['jog_distance_m']:.3f}m、停止・接地・15動作を確認。[portable_validation.json](portable_validation.json)。",
 '- JSONを含めた実際のPCKを書き出し、120フレーム起動してスクリプトエラーなし。[export_validation.json](export_validation.json)。Linux / WindowsのExport Presetを同梱。Windows実機の実行は未検証です。',
 f"- Khronos glTF Validator: **エラー{gltf['issues']['numErrors']}、警告{gltf['issues']['numWarnings']}**。警告はスキン付きメッシュが親ノード配下にあることです。親の変換は恒等で、Godot / Blender再読込を確認しています。情報通知は未使用UVと空ノードです。[gltf_validation.json](gltf_validation.json)。",
 f"- **51 GIF / 45パノラマ**。全{preview['gif_frames_decoded']} GIFフレームを復号し、全視点にモデルが写ること、17姿勢・寸法、SHA-256、ローカルリンク、JavaScript構文、埋込みJSONの一致を検査。[previews_validation.json](previews_validation.json)。",
 '- 歩行・ジョグの低速GIFは60Hzで描画した元フレームから25fpsへ符号化。GIFの実時間は1/100秒へ丸め、単発動作のみ末尾0.5秒を保持します。実際の再生時間は一覧JSONへ記録しています。',
 '- ブラウザーのURL安全ポリシーがローカルHTMLを開く操作を拒否したため、ブラウザー表示・ボタン操作の自動確認は未実施です。上記のファイル・画像・構文検査と、目視した姿勢列を確認記録とします。', '',
 '数値検査だけで自然さを合格扱いにはしていません。[歩行・ジョグの見方と実装対応](../docs/gait_reference.ja.md)、[目視確認記録](VISUAL_REVIEW.md)、[オフラインギャラリー](../previews/index.html)から形と流れを確認できます。','']
(R/'reports/VALIDATION.md').write_text('\n'.join(lines))
(R/'reports/README.md').write_text('# 確認記録\n\n[検証結果](VALIDATION.md) / [今回の修正](BUG_FIXES.md) / [検査手順](../docs/validation.md) / [目視確認](VISUAL_REVIEW.md) / [元素材との比較](SOURCE_COMPARISON.md) / [確認動画](runtime_demo.mp4) / [ギャラリー](../previews/index.html)\n')
print('REPORTS BUILT / measured evidence, source comparisons, validation summary')
