# 再生成手順

通常のゲーム利用に制作ツールは不要です。固定版はGodot 4.8、
Blender 5.3.1、MPFB 2.0.18です。MPFBコア素材のCC0と、制作ソフトの
GPLを区別します。

```sh
python3 tools/rebuild.py --fetch \
  --blender /opt/blender/5.3.1/blender --godot /usr/local/bin/godot
```

原本がある場合は `--fetch` を省略できます。ダウンロードした原本は
SHA-256で照合し、不一致なら処理を止めます。版、作者、URL、
ライセンスは `source/third_party/manifest.json` に記録します。

## 再生成の内容

1. MPFBの公開APIで男性成人・中間筋量と体重の人体を作り、公式
   GameEngineリグとウェイトを付けます。胸筋減少ターゲットを25%
   適用し、BlenderのMirrorとArmature Symmetrizeで左右を揃え、
   身長1.78m、灰色材質、最大4影響へ整理します。
2. Blender標準BVHインポーターで100STYLEの固定フレームを
   切り出します。選んだフレーム、位相、速度、基準姿勢補正は
   `source/mocap_selection.json` に記録します。
3. Godot標準BoneMap、SkeletonProfileHumanoid、RestFixerでモデルと
   素材を揃え、60Hzでベイクします。指はQuaterniusの静的
   リラックス姿勢を使います。完成GLBの `.import` は60fps、
   アニメーションのキー最適化と圧縮を無効にします。
4. BlenderのCopy/Paste Pose FlippedとQuaternionの標準補間で、
   収録動作と半周期鏡像を平均します。左右アクションは片側の
   鏡像です。静止姿勢は対称な一姿勢で固定します。
5. 標準TwoBoneIK3Dで平地の足高をベイクし、もう一度鏡像貼り付けで
   半周期と左右対を揃えます。足首の持ち上げ量と骨盤の補正は
   `reports/ground_bake.json` に記録します。
6. 旋回では足の目標と膝のポールを保存し、標準TwoBoneIK3Dと
   CopyTransformで足の目標を保ってベイクします。最終GLBから
   足裏、Root、足先の軌跡を採り、接地重みを固定します。接地重みは
   幾何と速度からの注釈で、床反力の実測ではありません。
7. 作者、加工、ライセンスをGLBへ埋め込み、GLBをBlenderへ
   再読込して全15 ActionをFake User付きで保存します。初期表示は
   Idleです。

## 検証と確認資料

```sh
python3 tools/check.py --full       # 一括検査
python3 tools/check.py --static     # コードとアセットの静的検査
python3 tools/check.py --code-only  # 構文のみ
```

検査の範囲は[検査](validation.md)にあります。

プレビュー、実行時動画、配布物は次の順序で作ります。描画を伴う
ものは表示環境が必要です。Wayland環境では
`--display-driver wayland` を付けます。

```sh
# 最終GLBから全画像を再描画し、GIFとギャラリーを作る
godot --path . --rendering-method gl_compatibility --audio-driver Dummy \
  --script tools/render_previews.gd
python3 tools/encode_previews.py

# 描画周期を変えたカメラ検査
python3 tools/check_camera.py --rendered

# 実行時動画と起動時画像
godot --path . --rendering-method gl_compatibility --audio-driver Dummy \
  --fixed-fps 30 --write-movie .cache/runtime.avi --script tools/record_demo.gd
godot --path . --rendering-method gl_compatibility --audio-driver Dummy \
  --script tools/capture_startup.gd
python3 tools/encode_runtime.py

# glTF検証、書き出し確認、プレビュー検査、レポート、配布
npm install --prefix .cache/validator gltf-validator@2.0.0-dev.3.10
node tools/validate_gltf.cjs
python3 tools/verify_export.py
python3 tools/check_previews.py
python3 tools/build_reports.py
python3 tools/package.py
```

GIFと動画の符号化にはFFmpeg、ギャラリーの構文検査とglTF検証には
Node.jsを使います。`FFMPEG` 環境変数で実体へのパスを指定できます。
ゲーム実行にこれらは不要です。

オフラインのリターゲット、床補正、計測、プレビューでは
`SceneTree.set_physics_interpolation_enabled(false)` を明示します。
ゲーム実行側の表示補間は有効のままです。
