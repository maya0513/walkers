# godot-100style

100STYLEの収録モーションを灰色マネキンで動かす、Godot 4.8の実装です。
制御は速度駆動のin-place方式で、Idle、Walk、Jogを実速度でブレンドします。
発進・停止・旋回クリップ、足IK、接地固定は使いません。

![デモ](previews/demo.png)

## 起動

Godot 4.8で `project.godot` を開いてF5を押すと、評価コース兼デモが
起動します。リポジトリ直下からは次のレシピも使えます。

```sh
just demo                   # デモ起動
just check-godot-100style   # 入力再生スモーク（計測要約を表示）
```

操作は、WASDまたは矢印キーでカメラ基準の自由方向移動、Shiftで走行、
右ドラッグで視点回転、ホイールで距離、数字キー1から5で各ゾーンへ
移動します。移動速度はクリップの自然速度に合わせています
（歩行0.912m/s、走行1.779m/s）。早回しはしていません。

## 構成

| 場所 | 内容 |
|---|---|
| `character/character.tscn` | キャラクター本体。`input_direction`（ワールド座標の移動方向）と `target_speed`（目標速度）を受け取る |
| `character/assets/` | 完成GLB、クレジット、ライセンス全文 |
| `demo/` | 評価コース（直線、旋回、坂、階段、落下）、プレイヤー入力、カメラ、入力再生、計測 |
| `source/` | 編集用Blenderデータ、切出し記録、元素材と台帳 |

キャラクターは入力とカメラを持ちません。ゲーム側でカメラ基準の方向を
計算して渡してください。

## 入力再生と録画

デモは、待機、歩行、走行、停止、方向転換、坂、階段、落下を
物理フレーム単位の区間表で再生できます。区間ごとに移動距離、応答遅延、
定常歩行・走行の足滑り中央値などを表示します。数値は補助であり、
動きの合否は録画の目視で判断します。

```sh
# ヘッドレスで再生し、計測要約を表示する
godot --headless --fixed-fps 60 --path . -- --replay

# 録画する（demo/output/replay.avi と replay.csv ができる）
godot --display-driver wayland --rendering-driver vulkan --path . --write-movie demo/output/replay.avi \
  --fixed-fps 60 --resolution 1280x720 -- --replay --record
```

## 対応する動作

| 動作 | 状態 |
|---|---|
| 待機、歩行、走行、発進・停止 | 対応 |
| 方向転換、後退、横移動 | 向きを進行方向へ寄せる方式で対応。ロックオン型の横移動は非対応 |
| 坂、階段、落下・着地 | 対応。階段は地形側のランプ衝突判定で登る |
| ジャンプ、しゃがみ、着席 | 素材にクリップが無いため該当なし |
| 第2層・第3層の日常動作と拡張動作 | 該当なし |

## ライセンス

コードはMIT、モデルの形状とウェイトはCC0、100STYLE由来のモーションは
CC BY 4.0です。完成GLBを使う場合はクレジットを残してください。
詳細は[THIRD_PARTY.md](THIRD_PARTY.md)と
[character/assets/CREDITS.md](character/assets/CREDITS.md)を参照してください。
