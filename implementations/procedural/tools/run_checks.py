#!/usr/bin/env python3
"""Offline validation. Leaves concise reports plus full diagnostic logs."""
import concurrent.futures
import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from godot_validation_support import classify_errors
from package_release import validation_inputs

ROOT=Path(__file__).resolve().parents[1]
REPORTS=ROOT/"reports"

def posture_report(summary):
    rows=[]
    for rate in [30,60,120]:
        for case in summary["runtime"][str(rate)]["cases"]:
            if case["name"] in ["walk","jog"]:
                supports=case["support_kinematics"]
                knee=max(value['knee_max_degrees'] for value in supports.values())
                head_pass=max(value['head_alignment']['knee_flex_degrees'] for value in supports.values())
                hip_pass=max(value['hip_alignment']['knee_flex_degrees'] for value in supports.values())
                rows.append(f"| {rate} | {case['name']} | {case['head_height']['peak_to_peak_m']*100:.2f} | {knee:.2f} | {head_pass:.2f} / {hip_pass:.2f} | {case['body_height_after_settle']['range_m']*1000:.3f} |")
    return """## 頭の上下動と支持姿勢

| 描画fps | モーション | 頭部基準点の上下幅 cm | 幾何接触中の膝屈曲 最大° | 頭／股関節の支持点最接近時 膝屈曲° | 衝突主体の上下幅 mm |
|---|---|---|---|---|---|
"""+"\n".join(rows)+"""

平地の定速区間を同時刻の最終骨姿勢で計測しています。頭部の値は頭骨の基準点であり、頭頂や全身重心の変位とは異なります。支持は足裏検査頂点の地面との実距離2mm以内から判定し、固定された周期位相を支持期の代用にしません。最接近はGodotの離散サンプルによる値であり、下記のBlender独立検証の補間交差時刻とは区別します。

左右それぞれ8点以上の支持点ずれ計測と支持姿勢サンプルがあることを検査し、対象区間が空のために合格することを防いでいます。頭部の上下幅を6cmへ固定する判定は行いません。制作前の姿勢とGodot補正後の支持膝・骨盤・つま先・胴体の差をarticulation.jsonに記録します。衝突主体の上下幅は、平地で偽の段差処理や沈み込みが発生していないことの確認です。

頭・体幹・重心の違いと参考文献は[人間向けの解説](../docs/gait_reference.ja.md)を参照してください。膝角は三次元の股関節・膝・足首位置から求めた幾何角です。文献の解剖学的角度と同じ計測方式ではなく、回帰基準は万人の歩き方の医学的な推奨値でもありません。

"""

def support_report(summary):
    report=summary["gait_support"]
    rows=[]
    for name,clip in report["clips"].items():
        for side,foot in clip["feet"].items():
            comparison=foot["metadata_contact_comparison"].get("physical_loads", foot["metadata_contact_comparison"].get("contact_states", {}))
            event=max(abs(comparison[key]) for key in ("landing_difference_seconds", "release_difference_seconds") if comparison.get(key) is not None)
            rows.append(f"| {name} | {side} | {clip['duration_seconds']:.4f} | {foot['geometric_contact_duration_seconds']:.4f} | {foot['support_knee_flexion_max_degrees']:.2f} | {foot['head_support_point_passage']['knee_flexion_degrees']:.2f} / {foot['hip_support_point_passage']['knee_flexion_degrees']:.2f} | {event*1000:.2f} |")
    dynamics=[]
    def number(value,scale=1):
        return "—" if value is None else f"{value*scale:.4f}"
    for name,values in report["dynamics"].items():
        low,high=values["center_of_mass_height_range_m"]
        dynamics.append(f"| {name} | {(high-low)*100:.2f} | {number(values.get('force_residual_body_weights_rms'))} / {number(values.get('force_residual_body_weights_max'))} | {number(values.get('geometric_flight_ballistic_residual_body_weights_rms'))} | {number(values.get('centroidal_moment_residual_body_weight_heights_rms'))} | {number(values.get('required_cop_distance_to_actual_support_polygon_max_m'),100)} |")
    return """## 独立した支持・全身重心の検証

| モーション | 足 | 周期 s | 幾何接触時間 s | 支持膝 最大° | 頭／股関節の支持点通過時 膝屈曲° | 離着地の最大時刻差 ms |
|---|---|---|---|---|---|---|
"""+"\n".join(rows)+"""

全足部の評価済み変形メッシュと骨姿勢を開き直し、実支持点と頭・股関節の前後方向の交差をサンプル間で補間しています。支持点は最低面から0.5mm以内の頂点平均であり、実測された足圧中心ではありません。荷重が0.02体重単位を超える期間と、床から2mm以内の幾何接触は区別します。各離着地時刻の差は60Hzの1フレーム以内、開始と終了を合算した接触時間差は2フレーム以内で検査します。足裏距離1mm・3mmでの感度と実測基準の版・ハッシュもJSONに記録しています。

| モーション | 推定全身重心の上下幅 cm | 接触力と重心加速度の残差 RMS / 最大 BW | 幾何滞空中の放物運動残差 RMS BW | 重心まわりモーメント残差 RMS BW×身長 | 必要COPと実支持領域の最大距離 cm |
|---|---|---|---|---|---|
"""+"\n".join(dynamics)+"""

生成側の目標重心ではなく、評価済み全身骨姿勢と身体部分の質量近似から重心・角運動量を独立に再計算しています。接触力の非負性、滞空中の反力ゼロ、未支持の足へ反力が残る期間も検査します。COP欄は並進とロール・ピッチのモーメントから求めた必要位置と、荷重比で合成した実足裏接触領域との距離です。力や圧力を人間から測定した値ではなく、軸回り慣性・軟部組織・筋活動まで再現する完全な人体力学モデルでもありません。

詳細と判定基準はgait_support.json、独立した実測資料の統計・出典はgait_reference_metrics.jsonに記録しています。実測曲線を生成モーションへ取り込んではいません。

"""

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--allow-editor-socket-errors",action="store_true",help="Record a sandbox's blocked optional editor TCP services separately; project errors still fail")
    options=parser.parse_args()
    inputs_before=validation_inputs()
    limitations={}
    REPORTS.mkdir(exist_ok=True)
    godot=shutil.which("godot") or shutil.which("godot4")
    assert godot,"Godot executable not found"
    blender=os.environ.get('WALKERS_BLENDER_BIN') or shutil.which("blender")
    assert blender,"Blender executable not found"
    blender_version=subprocess.check_output([blender,'--version'],text=True).splitlines()[0]
    godot_version=subprocess.check_output([godot,'--version'],text=True).strip()
    if blender_version!='Blender 5.3.1' and not blender_version.startswith('Blender 5.3.1 '):
        raise RuntimeError('This release requires Blender 5.3.1; set WALKERS_BLENDER_BIN to its executable (found '+blender_version+')')
    if not godot_version.startswith('4.8.'):
        raise RuntimeError('This release requires Godot 4.8 (found '+godot_version+')')
    with tempfile.TemporaryDirectory(prefix="walkers-checks-") as profile:
        env=os.environ.copy()
        for key,folder in [("XDG_CONFIG_HOME","config"),("XDG_CACHE_HOME","cache"),("XDG_DATA_HOME","data")]:
            env[key]=str(Path(profile)/folder)
        def run(name,args,cwd=ROOT):
            result=subprocess.run(args,cwd=cwd,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=240)
            (REPORTS/(name+".log")).write_text(result.stdout)
            errors,network_limitations=classify_errors(result.stdout,options.allow_editor_socket_errors and name=="import")
            if network_limitations:limitations[name]=network_limitations
            if result.returncode or errors:
                print(result.stdout[-5000:])
                raise RuntimeError(f"{name} failed: exit={result.returncode}, errors={errors[:3]}")
            print("PASS",name,flush=True)
        run("import",[godot,"--headless","--editor","--path",str(ROOT),"--import"])
        for name in ['pose_search', 'foot_inertia', 'animation_phase', 'collision_layers', 'stride_warp_math', 'contact_clock']:
            run(name+'_contract',[godot,'--headless','--path',str(ROOT),'--fixed-fps','60',
                                  '--script','tests/'+name+'_test.gd'])
        run("gait_support",[blender,"--background","source/character.blend","-noaudio","--python-exit-code","1","--python","tools/validate_gait_support.py"])
        run('swing_timing',[sys.executable,'tools/analyze_swing_timing.py','reports/gait_support.json','--enforce'])
        run('swing_timing_guard_contract',[sys.executable,'tools/validate_swing_timing_guard.py'])
        run('metadata_scope_contract',[sys.executable,'tools/validate_metadata_scope.py'])
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
            futures=[pool.submit(run,f"runtime_{rate}",[godot,"--headless","--path",str(ROOT),"--fixed-fps",str(rate),"--script","tests/runtime_test.gd","--","--rate=60",f"--render-rate={rate}"]) for rate in [30,60,120]]
            for future in futures:future.result()
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
            futures=[pool.submit(run,f'pose_search_transitions_{rate}',
                     [godot,'--headless','--path',str(ROOT),'--fixed-fps',str(rate),
                      '--script','tests/pose_search_transition_test.gd','--',f'--render-rate={rate}'])
                     for rate in [30,60,120]]
            for future in futures:future.result()
        for enabled in ['on','off']:
            run('stride_warp_'+enabled,[godot,'--headless','--path',str(ROOT),'--fixed-fps','60',
                '--script','tests/stride_warp_test.gd','--','--warp='+enabled])
        run("controls",[godot,"--headless","--path",str(ROOT),"--fixed-fps","60","--script","tests/controls.gd"])
        run("presentation",[godot,"--headless","--path",str(ROOT),"--fixed-fps","120","--script","tests/presentation_test.gd"])
        run("articulation",[godot,"--headless","--path",str(ROOT),"--fixed-fps","120","--script","tests/articulation_test.gd"])
        run("hull_envelope",[godot,"--headless","--path",str(ROOT),"--fixed-fps","120","--script","tests/hull_envelope_test.gd"])
        run("extensibility",[godot,"--headless","--path",str(ROOT),"--fixed-fps","60","--script","tests/extensibility.gd"])
        run("blender_source",[blender,"--background","source/character.blend","-noaudio","--python-exit-code","1","--python","tools/validate_blender.py"])
        run("contact_mechanics",[blender,"--background","source/character.blend","-noaudio","--python-exit-code","1","--python","tools/validate_contact_mechanics.py"])
        run("contact_force_sampling",[blender,"--background","-noaudio","--python-exit-code","1","--python","tools/validate_contact_force_sampling.py"])
        run("gait_validator_contract",[blender,"--background","-noaudio","--python-exit-code","1","--python","tools/validate_gait_validator_contract.py"])
        run('physics_gate_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_physics_gate.py'])
        run('body_model_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_body_model.py'])
        run('ankle_articulation_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_ankle_articulation.py'])
        run('generation_scene_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_generation_scene.py'])
        run('contact_wrench_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_contact_wrench.py'])
        run('joint_swing_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_joint_swing.py'])
        run('coupled_endpoint_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_coupled_endpoint.py'])
        run('coupled_barrier_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_coupled_barrier.py'])
        run('solver_restart_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_solver_restart.py'])
        run('push_timing_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_push_timing.py'])
        run('centroidal_seed_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_centroidal_seed.py'])
        run('support_posture_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_support_posture.py'])
        run('support_loading_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_support_loading.py'])
        run('body_symmetry_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_body_symmetry.py'])
        run('solver_contact_plan_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_solver_contact_plan.py'])
        run('recovery_order_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_recovery_order.py'])
        run('terminal_rate_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_terminal_rate.py'])
        run('minimum_jerk_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_minimum_jerk.py'])
        run('swing_polynomial_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_swing_polynomials.py'])
        run('candidate_output_paths_contract',[blender,'--background','source/character.blend','-noaudio','--python-exit-code','1','--python','tools/validate_candidate_paths.py'])
        run('swing_foot_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_swing_foot.py'])
        run('continuity_contract',[blender,'--background','-noaudio','--python-exit-code','1','--python','tools/validate_continuity_contract.py'])
        run("contact_export",[sys.executable,"tools/validate_contact_export.py","--blender",blender])
        run("contact_export_paths_contract",[sys.executable,"tools/validate_contact_export_paths.py"])
        run("contact_envelope_export_contract",[sys.executable,"tools/validate_contact_envelope_export.py","--blender",blender])
        run("assets",[sys.executable,"tools/validate_assets.py"])
        run("previews",[sys.executable,"tools/validate_previews.py"])
        run("comparison",[sys.executable,"tools/validate_motion_comparison.py"])
        pack=Path(profile)/"Walkers.pck"
        run("pack_export",[godot,"--headless","--path",str(ROOT),"--export-pack","Linux Desktop",str(pack)])
        run("pack_runtime",[godot,"--headless","--main-pack",str(pack),"--fixed-fps","60","--quit-after","120"],cwd=profile)
    if validation_inputs()!=inputs_before:
        raise RuntimeError('Project assets or implementation changed during validation; results cannot be published')
    summary={"status":"pass","validated_inputs":inputs_before,"godot":"4.8","blender":"5.3.1","render_rates":[30,60,120],"physics_rate":60,
             "assets":json.loads((REPORTS/"asset_validation.json").read_text()),
             "previews":json.loads((REPORTS/"preview_validation.json").read_text()),
             "extensibility":json.loads((REPORTS/"extensibility.json").read_text()),"runtime":{}}
    summary["controls"]=json.loads((REPORTS/"controls.json").read_text())
    summary["environment_limitations"]=limitations
    summary["presentation"]=json.loads((REPORTS/"presentation.json").read_text())
    summary["articulation"]=json.loads((REPORTS/"articulation.json").read_text())
    summary["comparison"]=json.loads((REPORTS/"comparison_validation.json").read_text()) if (REPORTS/"comparison_validation.json").exists() else {}
    summary["contact_mechanics"]=json.loads((REPORTS/"contact_mechanics.json").read_text())
    summary["contact_mechanics"].pop("sampled_clips", None)
    summary["blender_source"]=json.loads((REPORTS/"blender_validation.json").read_text())
    summary["contact_export"]=json.loads((REPORTS/"contact_export_validation.json").read_text())
    summary["gait_support"]=json.loads((REPORTS/"gait_support.json").read_text())
    summary["gait_support"].pop("sampled_clips",None)
    for dynamics in summary["gait_support"]["dynamics"].values():
        dynamics.pop("samples",None)
    summary["gait_reference"]=json.loads((REPORTS/"gait_reference_metrics.json").read_text())
    summary["exported_pack"]={"export":"pass","standalone_start":"pass","original_project_directory_used":False}
    table=[]
    for rate in [30,60,120]:
        report=json.loads((REPORTS/f"runtime_p60_r{rate}.json").read_text())
        summary["runtime"][str(rate)]={"failures":report["failures"],"cases":[{k:v for k,v in case.items() if k not in ["samples","worst","full_mesh_worst"]} for case in report["results"]]}
        for case in report["results"]:
            if case["name"] in ["walk","jog"]:
                table.append(f"| {rate} | {case['name']} | {case['mean_speed_after_settle']:.4f} | {case['support_drift_max_m']*100:.5f} | {case['full_mesh_penetration_m']*100:.4f} |")
    (REPORTS/"validation_summary.json").write_text(json.dumps(summary,indent=2,ensure_ascii=False)+"\n")
    report_text="""# 検証結果

Godot 4.8 / Blender 5.3.1。物理60Hz、描画30・60・120fpsで検証。

## 定速・接地

| 描画fps | モーション | 実速度 m/s | 支持点ずれ 最大cm | 足部メッシュ貫通 最大cm |
|---|---|---|---|---|
"""+"\n".join(table)+"""

支持点ずれは、前フレームの支持位置に対応する同じ皮膚上の材質点を、骨ウェイトで前後の最終姿勢に変形させ、その水平変位を全面接地区間で積算した値です。つま先が曲がるため、足首に固定した剛体点では代用しません。支持領域やアンカー移動で区間をリセットしません。旧メタデータに材質点の情報がない場合は従来の足首基準点で計測します。貫通はGLBから独立に読み出した足部の全検証頂点を8物理フレームごとにスキニングし、地面への垂直貫通と壁への水平貫通を検査。接地補正用サンプルについては毎物理フレームでも検査しています。姿勢とワールド変換は同じSkeleton評価時点で取得しています。

## シナリオ

待機、歩行、ジョギング、歩行→ジョギング→停止、180度反転、90度転換、発進中断、壁、25度斜面の上り下り、15cm段差の上り下り、40cm段差の通行止め、階段両側面の擦り付け・角からの離脱・入力解放・反転を実行しました。全描画fpsで全シナリオ合格です。斜面の足固定精度は平地の2cm基準とは分けて生値を記録しています。

カメラの右ドラッグと移動の同時操作、360度旋回、俯仰角・ズーム制限、フォーカス喪失、カメラ衝突、無入力待機、Space無反応、入力変更への応答はcontrols.jsonに記録しています。

## アセットと拡張

GLBの15モーション、変化するチャンネルの60fpsベイク、周期境界、男性体型用公式CC0ターゲットを含む同梱原本12ファイルのSHA-256を検証しました。追加歩容Resourceと公開APIによる4.2m/s移動、接地イベント、無効入力の停止も確認しました。追加歩容テストはJogを複製した試験専用動作であり、製品用ダッシュモーションの品質検証ではありません。

Blenderソースも開き直し、15 Action、実寸、非変形の編集用コントロール、FK/IKの足位置・回転・膝位置の一致を検査しています。Idleの全ベイクフレーム・全骨の姿勢不変と、歩行・ジョギングの上体の傾き、上腕の外転、実際の足軌道幅、足の交差、膝の前向き、足首角度変化を計測しています。骨盤・頭部の上下幅、速度、隣接フレーム変位と周期境界の速度差は実測値として記録し、表示の不連続を別に検査しています。固定された周期区間の膝角や頭の上下幅だけで、荷重・支持を合格とは判定しません。独立した支持・全身重心の検証と分けた詳細はblender_validation.jsonに記録しています。

Linux Export PresetからPCKを生成し、元プロジェクトと異なる空の作業ディレクトリで起動しました。モデル・アニメーション・JSONを含む書き出し後のデータ読み込みにも成功しています。

## 足部と胴体の幾何検証

Blenderの評価済み変形メッシュで、踵・前足部・つま先の固定材質点パッチを毎60Hzフレーム追跡しました。接触順序・支持期間・踵が上がり前足部が残る時間、足首とつま先の相対角、荷重後の膝伸展と離地後の回収、骨盤三軸と背骨・胸郭の相対運動を検査しています。接地ラベルやIK重みから接触したと推定せず、床との実距離2mm以内を接触判定に用います。周期の接地開始・支持期間は足部全体の評価済み下側皮膚から求め、踵・前足部・つま先の固定パッチの接触時刻と区別します。固定パッチ間にある関節付近の接触が抜けても、支持期間が途中で切れないようにしています。床反力・筋力・推進力は計測していません。詳細と全サンプルはcontact_mechanics.json、変更前の測定はcontact_mechanics_before.jsonを参照してください。

## 画像

各33ポーズの横長PNG45枚、各視点に分離した全モーションGIF45本、実動作GIF、スローGIFをデコードし、サイズ、空白、周期境界、周期全体の等位相サンプルと25fpsの再生時間、全GIFフレームを検査しました。非周期GIFは320msの無地リセット区間を含みます。個別フレームは生成・検証用の一時データであり、納品には含めません。

表示補間は最終IK姿勢を含む前後の物理スナップショットで検査し、描画中にIKや接地イベントが再実行されないことを確認しました。参考値との比較では、元モーションの足・膝・手・骨盤の周期内速度変化、骨盤の山谷、胸郭基準の腕振り、肘屈曲変化、区分曲線の接続を検査しました。実測の変化はmotion_curve_comparison.jsonに記録しています。

つま先と胴体の局所姿勢、支持膝と骨盤を、接地補正前のアニメーションと最終IK姿勢で比較しました。足首の傾斜補正や表示補間によって制作した動きが消えないこと、平地の足裏誤差によって全身がさらに沈まないことを検査しています。明示的な接触状態は補正重みと分離し、荷重が1体重単位を超える値も保持します。旧形式では重みのヒステリシスを維持し、どちらの形式でも同じ接触中にイベントが繰り返されないことを確認しました。詳細はarticulation.jsonを参照してください。

詳細と計測値はvalidation_summary.json、runtime_p60_r*.json、presentation.json、blender_validation.json、asset_validation.json、preview_validation.jsonを参照してください。
"""
    report_text=report_text.replace("## シナリオ\n",posture_report(summary)+support_report(summary)+"## シナリオ\n")
    (REPORTS/"VALIDATION.md").write_text(report_text)
    print("ALL_CHECKS_PASSED",flush=True)

if __name__=="__main__":main()

