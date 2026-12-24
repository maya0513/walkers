# 導入とAPI

Godot 4.8、内蔵Jolt、物理60Hzを使います。
`addons/godot_100style/` をコピーし、`gray_humanoid.tscn` を
配置します。エディタープラグインやオートロードの設定は不要です。
地面は衝突レイヤー1、キャラクターは2が初期値です。

持ち込み先でも **Physics → Common → Physics Interpolation**
（`physics/common/physics_interpolation`）を有効にしてください。
身体、アニメーション、接地は物理更新で動きます。カメラの追従位置は
`actor.visual.global_position` を使うと、階段の表示補正が反映されます。

GLBの `.import` も一緒にコピーしてください。60fpsと、アニメーションの
キー最適化・圧縮を無効にする設定を含みます。

```gdscript
@onready var actor: Godot100StyleCharacter = $GrayHumanoid

func _physics_process(_delta: float) -> void:
    # ワールド座標の水平ベクトル。長さ0〜1。入力やAIから毎フレーム渡す。
    actor.set_move_input(world_direction, wants_jog)

func _ready() -> void:
    actor.state_changed.connect(func(state): print(state))
```

| API / 値 | 内容 |
|---|---|
| `set_move_input(direction_world, jogging=false) -> bool` | 水平成分を長さ1へ制限して受理する。非有限値はfalse |
| `teleport(position_world)` | 足元原点を移し、速度、移動要求、接地ロック、状態を初期化する。補間履歴もリセットする |
| `state_changed(state)` | 状態の変更を通知する |
| `state` / `dominant_clip` | 現在の状態 / 主に再生しているクリップ |
| `actual_velocity` / `grounded` | 衝突後の実速度 / 地面に支えられているか |
| `walk_speed` / `jog_speed` | GLBの前進量と周期から得た素材本来の速度 |
| `config.ik_enabled` | 地形への足合わせを実行中に切り替える |
| `config.playback_speed` | 動作とRoot Motionを一緒に速度変更する。標準は1.0 |

状態は `Idle`、`Move`、`StartWalkL/R`、`StopWalkL/R`、
`StartJogL/R`、`StopJogL/R`、`Turn90L/R`、`Turn180L/R` です。
ジャンプ、しゃがみ、着席、向き固定のAPIはありません。
入力とカメラは部品に含みません。

`teleport()` の後で向きも変えた場合は、変更後に
`actor.reset_physics_interpolation()` を呼びます。

## 移動と地形

モデルの正面は+Z、上は+Y、原点は足元です。標準AnimationTreeが
Rootの水平移動と旋回を取り出し、CharacterBody3Dを移動させます。
骨格のRoot移動をさらに手動で適用しないでください。

方向入力は横歩きの要求ではありません。待機から35度を超える
方向変更と、移動中に65度を超える方向変更は、前へ踏み出す旋回を
挟みます。90度旋回は1.6秒、180度旋回は1.4秒で、元の周期を
保ちます。旋回が終わると歩行へ直接つながります。旋回中に目標が
35度を超えて変わると、最新の方向を再評価します。入力を解除すると
待機へ戻ります。壁で進めない場合も待機に戻ります。

コリジョンは幅48cm、高さ1.78mの底が平らな箱です。最大段差25cm、
最大斜面35度です。段差移動はStairs Characterを継承し、原ファイルは
改変していません。

足は、接地曲線と地形に応じて標準TwoBoneIK3Dと
CopyTransformModifier3Dで合わせます。空中ではIKを解除します。

未指定の設定、コリジョン形状、AnimationLibraryは個体ごとに
作ります。明示的に同じ設定Resourceを渡した場合だけ、設定が
共有されます。

## GLBだけを使う場合

GLBはRoot Motion付きです。別エンジンではRootの移動と回転を
取り出し、衝突付き移動へ渡してください。状態遷移、地形IK、入力、
カメラはGLBに含みません。ループ指定と接地曲線は
`motion_data.json`、作者とライセンスは `CREDITS.md` にあります。
書き出し時にはアドオンのJSONも含めてください。同梱のLinux /
Windows用Export Presetはそのフィルターを設定済みです。
