# 検査

プロジェクトのルートで実行します。アセットの検査にはBlender 5.3.1が
必要です。Godot 4.8とPython 3を使い、ネット接続、MPFB、
表示ウィンドウは不要です。

```sh
python3 tools/check.py --code-only  # Python ASTとGodotパーサー
python3 tools/check.py --static     # 上記と完成GLB、Blenderデータ
python3 tools/check.py --full       # 上記とカメラ、入力、地形、持ち込み、PCK起動
```

`--blender` と `--godot` で実行ファイルを指定できます。失敗すると
終了コード1になります。結果は
[check_summary.json](../reports/check_summary.json)、詳細ログは
`.cache/checks/` に書きます。検査したコード、モデル、接地データ、
判定設定のSHA-256も記録します。配布ツールは、未検査の変更や
別版の結果を拒否します。

## カメラ

```sh
python3 tools/check_camera.py             # 30/60/75/120/144fps、ヘッドレス
python3 tools/check_camera.py --rendered  # 実際に描画する。表示環境が必要
```

物理更新は60Hzです。各周期で15項目を検査し、結果を
`reports/camera_<fps>_<headless|rendered>_validation.json` に
保存します。`--full` はヘッドレス側を含みます。配布前には描画側も
実行します。

平地の等速歩行とジョグで、描画補間された身体基準点をカメラ座標へ
変換し、連続3フレームの二階差分が1mm未満かを判定します。壁際の
視点回転、障害物から離れる際の距離復帰、ズーム上下限、リセット、
階段の上りも調べます。この数値は、足の滑りやモーションの自然さを
保証しません。

## 静的検査

| 対象 | 検出する問題 |
|---|---|
| Python / GDScript | 構文、型推論、名前解決のエラー |
| GLB再読込 | 15動作、53ボーン、寸法、材質、ウェイト、骨長とスケール、全ボーンの左右対称性 |
| ポーズ契約 | 過度な上体の傾き、支持中の足先の内向き、足の中心線への入り過ぎ、旋回Rootの踏み出し距離 |
| 旋回と停止のデータ | 全フレームの内股、交差、足順序、逆回転、発進停止の横ずれ、停止終端の移動、校正用腕上げの混入 |
| 編集データ | Actionの保存、Fake User、初期Idle、ライセンス、外部テクスチャ不要、全Actionの秒数とGLBの一致、5位相の全ボーン姿勢 |

判定線は[pose_limits.json](../tests/pose_limits.json)に明示します。
Idleの上体傾斜1度以下、Walk 5度以下、Jog 8度以下。支持中の足先は
外向きを正とし、最小-5度以上、平均0度以上、最大25度以下。踵は
骨盤の中心より片側2.5cm以上外とします。これらはこのモデルの
表現上の要件で、人間の正常歩行を診断する基準ではありません。
実測値は[pose_validation.json](../reports/pose_validation.json)に
記録します。

GLBと接地JSONのハッシュが台帳と一致すること、WalkとJogで左右
それぞれ4サンプル以上の支持データがあることも検査します。

## 実行時の再生

[interaction.gd](../tests/interaction.gd)は実際のデモとInputMapを
使います。W/A/S/Dの長押し、斜め4方向、反転、旋回中の押し直しと
解除、短い入力、Shiftの途中解除、相反するキー、カメラ回転、
フォーカス喪失、リセットを再生します。結果は
[interaction_validation.json](../reports/interaction_validation.json)に
記録します。

[regression.gd](../tests/regression.gd)はJoltで壁、段差、坂、階段を
再生し、支持中の滑りと足底頂点の貫通を測ります。空プロジェクトへの
コピーとPCKの起動も別に検査します。

[locomotion.gd](../tests/locomotion.gd)は歩行とジョグの入力解除、
左右の各角度の方向変更、停止途中の入力再開、発進途中の解除を
検査します。結果は
[locomotion_validation.json](../reports/locomotion_validation.json)に
記録します。

`tests/turn_stability.gd` は左右90度と180度の旋回をIKありと
なしで実行し、足、膝、腕の連続性、歩行への接続、停止を確認します。
`--full` に含まれます。

## 画像での確認

関節の見え方、腕振り、荷重感、発進停止の自然さは数値だけで
判定しません。[ギャラリー](../previews/index.html)と
[目視確認記録](../reports/VISUAL_REVIEW.md)を併用します。
GIFとパノラマの検査は `python3 tools/check_previews.py`、配布は
全検査と確認画像を揃えてから `python3 tools/package.py` を使います。
