# 制作・再生成

通常のゲーム利用では以下の制作ツールは不要です。固定版はGodot 4.7.2、Blender 5.2.2 LTS、MPFB 2.0.18です。MPFBコア素材のCC0と、制作ソフトのGPLを区別します。

```sh
/usr/bin/python3 tools/rebuild.py --fetch \
  --blender /opt/blender/5.2.2/blender --godot /usr/local/bin/godot
```

原本がある場合は `--fetch` を省略できます。ダウンロードした原本はSHA-256で照合し、不一致なら処理を止めます。版、作者、URL、ライセンスは `source/third_party/manifest.json` に記録します。作業キャッシュと旧版は配布物に含めません。

## 再生成されるもの

1. MPFBの公開APIで男性成人・中間筋量/体重の人体を作り、公式GameEngineリグとウェイトを付けます。胸筋減少ターゲットを25%適用し、BlenderのMirror・Armature Symmetrizeで左右を揃え、身長1.78m、灰色材質、最大4影響へ整理します。4影響制限で中央線に片側だけ残る微小ウェイトは除去して再正規化します。
2. Blender標準BVHインポーターで100STYLEの固定フレームを切り出します。歩行・ジョグのRootは水平進行と骨盤の周期成分へ分け、旋回では記録された見出し角をRootへ移します。選んだフレーム、位相、速度、基準姿勢補正は `source/mocap_selection.json` に残ります。
3. Godot標準BoneMap・SkeletonProfileHumanoid・RestFixerでモデルと素材を揃え、入力のインポートも60fpsに設定して60Hzでベイクします。指だけはQuaterniusの静的リラックス姿勢を使います。完成GLBの `.import` は60fps、アニメーションのキー最適化・圧縮を無効にし、部品と一緒にコピーします。
4. BlenderのCopy/Paste Pose FlippedとQuaternionの標準補間で、元動作と半周期鏡像を平均します。後半は前半の鏡像、左右アクションは片側の鏡像です。静止姿勢は対称な一姿勢で固定し、収録の開始・終端を短い姿勢ブレンドで接続します。
   鏡像処理の前に、固定の基準姿勢補正（足先の外向き、股関節外転、ジョグのSpine）を適用します。値は `source/retargeting/symmetry_build.json` と完成アセット台帳に残します。旋回Rootは収録された水平移動と回転を保持します。
   発進停止のRootは前進軸へ投影します。ジョグ停止はNeutral_FRの前進減速を使用し、校正用の腕上げが始まる前に上半身だけ既存Idleへブレンドします。旋回はNeutral_FWの6128〜6224フレーム（鏡像）の開く踏み替えを採用。180度には同じBVHの7588〜7672フレームを独立して使います。足先22度・股関節外転3度の基準補正を行い、双方とも元収録の60Hzを維持します（90度1.6秒、180度1.4秒）。足首位置はBlender標準BVHインポーターで元収録から評価して台帳へ保存します。その変位をモデルの縮尺に合わせ、直立時の位置から適用し、90度のみ初期正面方向の変位を2倍にします。180度は元の曲がる軌跡を保持し、足幅の基準補正を各足の収録上の向きとともに回します。胴体は最初の16フレームを既存Idle、次の16フレームで収録姿勢へブレンドします。両旋回の肩・腕・手は既存Walkの位相0.45〜1.45の1周期を使い、最初の16フレームをIdleからブレンドします。支持する先行足へRoot終端を合わせ、最後の16フレームでRootと足を同時に歩行位相0.45へつなぎます。右旋回は鏡像の位相0.95です。位相を `exit_walk_phase` として接地の注釈と実行時の標準TimeSeekに共有します。目標と足の基準回転補正は `source/retargeting/turn_foot_targets.json` に残します。
5. 接続後にも標準TwoBoneIK3Dで平地の足高をベイクします。足首の持ち上げ量と骨盤の一定補正は `reports/ground_bake.json` に記録します。その後もう一度Blenderの鏡像貼り付けで半周期・左右対を揃え、ソルバーの丸めや評価順の左右差を最終出力へ残しません。関節角を独自ソルバーで作りません。
   待機はリターゲット時に標準TwoBoneIK3Dで足首を10cm前へ、骨盤を5mm上へ置き、足裏の傾きとSpine 2.5度を補正します。共通Idleと各アクションの直立端点へ適用します。
6. 旋回では足の目標・膝のポールを保存し、身体のRoot向きを両足の向きの間へ合わせます。Root曲線の小さな逆戻りだけを除き、標準TwoBoneIK3D/CopyTransformで元の足の目標を保ってベイクします。最終GLBから足裏・Root・足先の軌跡を採り、接地重みと最大Root角速度を固定します。左右の曲線にも半周期または鏡像対応を適用します。これは幾何と速度からの注釈で、床反力や荷重の実測ではありません。
7. 作者・加工・ライセンスをGLBへ埋め込み、そのGLBをBlenderへ再読込して全15 ActionをFake User付きで保存します。初期表示はIdleです。

## 検証と確認資料

一括検査は `python3 tools/check.py --full`、コードとアセットの静的検査だけなら `python3 tools/check.py --static` です。Blenderなしで構文だけを見る `--code-only` もあります。[検査範囲と失敗の読み方](validation.md)を参照してください。

```sh
# 最終GLBの独立した左右対称性・寸法・材質・ウェイト確認
BLENDER_USER_RESOURCES="$PWD/.cache/blender" \
  /opt/blender/5.2.2/blender --background --factory-startup -noaudio \
  --python tests/validate_blender.py

# 実際の部品をJoltで動かす
XDG_DATA_HOME="$PWD/.cache/xdg/data" XDG_CONFIG_HOME="$PWD/.cache/xdg/config" \
  godot --headless --path . --fixed-fps 60 --log-file .cache/check.log \
  --script tests/regression.gd

/usr/bin/python3 tools/verify_portable.py
```

`tools/render_previews.gd`は最終GLBから正投影の3方向を描画します。`tools/encode_previews.py`でGIFへ符号化し、17姿勢のPNGとギャラリーを作ります。GPU描画は通常のGodotウィンドウ環境で行います。歩行・ジョグの全周期は同じ足に戻るまでの二歩で、シートは両端を含み、GIFは終端の重複を含みません。

`tools/record_demo.gd`は冒頭12秒を実InputMap、地形部分を外部APIで操作して動画を記録します。パッケージは `tools/package.py` で作ります。生成物のハッシュをギャラリー・検証・配布物で照合し、別版の確認結果を混ぜません。

```sh
# 通常のGodotウィンドウ環境で、最終GLBから全画像を再描画
godot --path . --rendering-method gl_compatibility --audio-driver Dummy \
  --script tools/render_previews.gd
/usr/bin/python3 tools/encode_previews.py

# 標準リターゲット段階の比較シートと計測
godot --path . --rendering-method gl_compatibility --audio-driver Dummy \
  --script tools/render_previews.gd -- source
godot --headless --path . --script tools/analyze_asset.gd -- source

# 描画周期を変えたカメラ検査（表示環境が必要）
/usr/bin/python3 tools/check_camera.py --rendered

# 実際の部品を記録（45.2秒 / 30fps）
godot --path . --rendering-method gl_compatibility --audio-driver Dummy \
  --fixed-fps 30 --write-movie .cache/runtime.avi --script tools/record_demo.gd
godot --path . --rendering-method gl_compatibility --audio-driver Dummy \
  --script tools/capture_startup.gd
/usr/bin/python3 tools/encode_runtime.py

# Khronosの既存検証器を固定版で使う（初回のインストールのみネット接続）
npm install --prefix .cache/validator gltf-validator@2.0.0-dev.3.10
node tools/validate_gltf.cjs
/usr/bin/python3 tools/verify_export.py
/usr/bin/python3 tools/check_previews.py
/usr/bin/python3 tools/build_reports.py
/usr/bin/python3 tools/package.py
```

GIF/動画の符号化にはFFmpeg、ギャラリーの構文検査とglTF検証にはNode.jsを使います。`FFMPEG`環境変数で実体へのパスを指定できます。ゲーム実行にこれらは不要です。目視確認は `reports/VISUAL_REVIEW.md` に対象アセットと観察内容を記録します。

オフラインのリターゲット・床補正・計測・プレビューでは `SceneTree.set_physics_interpolation_enabled(false)` を明示します。ゲームの表示補間が手動seekへ混ざり、前サンプルや前クリップが焼き付くことを防ぎます。ゲーム実行側の表示補間は有効のままです。旋回の標準TwoBoneIK3Dは、脚が伸びたときの微小な膝の差分ではなく、足先の方向へ置いたポール目標を使います。
