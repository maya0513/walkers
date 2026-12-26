# godot-rocketbox

Microsoft Rocketboxの完成体（服・髪込み、80骨）にMesh2Motionの
クリップをGodotのリターゲット（BoneMap / SkeletonProfileHumanoid）で
流す実装で、GIFと映像は代表体の成人女性（普段着）です。

## 軸の内訳

- 体: Rocketboxの成人女性（普段着）、成人男性（普段着）、
  医療職の女性（職業服）の3体。80骨で指5本×3節、顔骨、首、
  つま先があります。顔骨は表情に使わず静止のままです。
- モーション: Mesh2Motionのクリップ30件。Quaternius由来と
  モーションキャプチャ由来のタグが付いたものは除外しています。
  うちWalk_Femaleは静止画撮影用、Zombie_Riseは開始時点で体が
  地面に埋まるためギャラリーから外しており、デモで再生するのは
  移動クリップとギャラリー19件です。
- 制御: 速度駆動in-place。`CharacterBody3D` が移動し、速度と
  向き固定時の移動方向からクリップを選んで再生速度を合わせます。
  足IKはありません。

## プレビューと動作

![godot-rocketbox 歩行](previews/godot-rocketbox-walk-side.gif)

![godot-rocketbox コンタクトシート](previews/godot-rocketbox-contact.png)

### 動作一覧

第1層はしゃがみを除き対応します。

- クリップはあるが未実装: 座る立つ（床座り・座って書くはギャラリー再生、椅子への着座・起立なし）、横になる起きる（寝るはギャラリー再生、起き上がりは埋没のため除外）、拾う（ギャラリー再生のみ）、押す引く（綱引きのみギャラリー再生、押すは該当なし）、転倒起き上がり（倒れるはギャラリー再生、起き上がりは埋没のため除外）
- 該当なし: しゃがみ（膝立ちはギャラリー再生）、運ぶ、話す待機（聞く待機で代用）
- 対応（ギャラリー再生）: ジェスチャ、這う、泳ぐ、登り（はしごのみ、壁登りは該当なし）、投げる、蹴る（前蹴り）、踊る

座って書くには椅子と机、はしご登りにははしご、泳ぐには水面の
小道具を表示します。拾う・ドアを開ける・綱引きは小道具との
位置合わせをしておらず、クリップ再生のみです。

### 映像

[正面](previews/godot-rocketbox-front-1x.mp4) [正面0.5倍速](previews/godot-rocketbox-front-0.5x.mp4) [側面](previews/godot-rocketbox-side-1x.mp4) [側面0.5倍速](previews/godot-rocketbox-side-0.5x.mp4) [斜め](previews/godot-rocketbox-diag-1x.mp4) [斜め0.5倍速](previews/godot-rocketbox-diag-0.5x.mp4) [ギャラリー（57.0秒・19動作）](previews/godot-rocketbox-gallery-diag-1x.mp4) [代表カット（側面）](previews/godot-rocketbox-side.png)

代表カットのカメラは、体が画面高さの約5割になる距離です。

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

## 構成

- `character/` — キャラクター本体。入力とカメラは持ちません。
- `demo/` — 評価コース兼デモ。`--replay` で入力再生と計測、
  `--preview --camera=front|side|diag` で代表カット撮影、
  `--gallery` でギャラリー録画の撮影、
  `--shots` で体とギャラリーの静止画撮影をします。
- `assets/bodies/` — 変換済みの体GLBとBoneMap。
- `assets/animations/` — 変換済みクリップGLBとBoneMap。
- `tools/` — 素材の取得・変換スクリプトと選別表 `selection.json`。
- `reports/` — 計測結果（[summary.md](reports/summary.md)）。
- `previews/` — 映像と静止画。リンクは上の「映像」にあります。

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
