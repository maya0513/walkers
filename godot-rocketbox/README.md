# godot-rocketbox

Microsoft Rocketboxの完成体（服・髪込み、80骨）に、Mesh2Motionの
クリップをGodotのリターゲット（BoneMap / SkeletonProfileHumanoid）で
流す実装です。完成体そのものの見た目と、別素材のモーションを
組み合わせたときの破綻の有無を見ます。

![代表カット（側面）](previews/godot-rocketbox-side.png)

## 軸の内訳

- 体: Rocketboxの成人女性（普段着）、成人男性（普段着）、
  医療職の女性（職業服）の3体。80骨で指5本×3節、顔骨、首、
  つま先があります。顔骨は表情に使わず静止のままです。
- モーション: Mesh2Motionのクリップ30件。Quaternius由来と
  モーションキャプチャ由来のタグが付いたものは除外しています。
- 制御: 速度駆動in-place。`CharacterBody3D` が移動し、速度と
  向き固定時の移動方向からクリップを選んで再生速度を合わせます。
  足IKはありません。

## 起動

リポジトリ直下で次を実行します。

```sh
just demo-godot-rocketbox     # デモ起動
just check-godot-rocketbox    # 入力再生スモーク
just measure-godot-rocketbox  # 計測してreports/replay.jsonへ保存
just record-godot-rocketbox   # 代表カットとギャラリー録画
```

デモの操作はWASD移動、Shiftで走る、Spaceで跳ぶ、Fで向き固定、
Q/Eでカメラ、1/2/3で体の切り替え、Gで日常・拡張動作の
ギャラリー再生、Escでギャラリー停止です。

## 対応する動作

- 移動: 待機、歩行（自然速度0.75 m/s）、走行（2.7 m/s）、
  後退、横移動、跳躍・落下・着地、坂、階段。
  ターンは制御側の回転でまかないます。
- ギャラリー: 聞く待機、拾う、ドアを開ける、綱引き、挨拶、拍手、
  うなずき、膝立ち、床座り、座って書く、寝る、ノック、投げる、
  這う、泳ぐ、はしご登り、前蹴り、ダンス、倒れる。
  座って書く・はしご登り・泳ぐには椅子と机・はしご・水面の
  小道具を表示します。Zombie_Riseは開始時点で体が地面に埋まるため
  ギャラリーから外しています。
- 該当なし（N/A）: 椅子への着座・起立、しゃがみ歩行、運搬歩行、
  押す動作、専用ターンクリップ、坂・階段専用クリップ。
  会話中アイドルは聞く待機（Idle_Listening）で代用します。
  拾う・ドア・綱引きは小道具との位置合わせをしておらず、
  クリップ再生のみです。

## 構成

- `character/` — キャラクター本体。入力とカメラは持ちません。
- `demo/` — 評価コース兼デモ。`--replay` で入力再生と計測、
  `--preview --camera=front|side|diag` で代表カット撮影、
  `--gallery` でギャラリー録画の撮影、
  `--shots` で体とギャラリーの静止画撮影をします。
- `assets/bodies/` — 変換済みの体GLBとBoneMap。
- `assets/animations/` — 変換済みクリップGLBとBoneMap。
- `tools/` — 素材の取得・変換スクリプトと選別表 `selection.json`。
- `reports/` — 計測結果。
- `previews/` — 代表カット（front・side・diag、各通常速度と
  0.5倍速。体が画面高さの約5割になるカメラ距離）、
  日常・拡張動作19件のギャラリー録画
  `godot-rocketbox-gallery-diag-1x.mp4`、側面静止画
  `godot-rocketbox-side.png`。

素材の再取得と再変換は次の順です。取得物は `cache/` に入り、
リポジトリには含めません。

```sh
python3 tools/fetch_assets.py
blender -b --python tools/convert_bodies.py
mise install && mise exec -- npm install
mise exec -- node tools/convert_clips.mjs
godot --headless --import --path .
python3 tools/adjust_imports.py
godot --headless --import --path .
```

素材の出所とライセンスは [THIRD_PARTY.md](THIRD_PARTY.md) にあります。
