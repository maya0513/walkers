# godot-rocketbox

Microsoft Rocketboxの完成体（服・髪込み、80骨）に、Mesh2Motionの
クリップをGodotのリターゲット（BoneMap / SkeletonProfileHumanoid）で
流す実装です。完成体そのものの見た目と、別素材のモーションを
組み合わせたときの破綻の有無を見ます。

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

Rocketbox完成体3体（成人女性・成人男性・医療職の女性）に
Mesh2Motionクリップをリターゲットした実装です。GIFと映像は
代表体の成人女性（普段着）です。

![godot-rocketbox コンタクトシート](previews/godot-rocketbox-contact.png)

### 動作一覧

| 層 | 動作 | 状態 | 映像 |
|---|---|---|---|
| 第1層 | 待機 | 対応 | 代表カット |
| 第1層 | 歩行 | 対応（自然速度0.75 m/s） | 代表カット |
| 第1層 | 走行 | 対応（自然速度2.7 m/s） | 代表カット |
| 第1層 | 方向転換 | 対応（制御側の回転、専用クリップなし） | 代表カット |
| 第1層 | 発進停止 | 対応（速度駆動） | 代表カット |
| 第1層 | 後退 | 対応 | 代表カット |
| 第1層 | 横移動 | 対応 | 代表カット |
| 第1層 | 坂 | 対応（歩行クリップ流用、専用クリップなし、足IKなし） | 代表カット |
| 第1層 | 階段 | 対応（歩行クリップ流用、専用クリップなし、足IKなし） | 代表カット |
| 第1層 | ジャンプ落下着地 | 対応 | 代表カット |
| 第1層 | しゃがみ | 該当なし（しゃがみ歩行なし。膝立ちはギャラリーにあります） | ギャラリー |
| 第2層 | 座る立つ | クリップはあるが未実装（床座りと座って書くはギャラリー再生。椅子への着座・起立の遷移なし） | ギャラリー |
| 第2層 | 横になる起きる | クリップはあるが未実装（寝るはギャラリー再生。起き上がりは埋没のため除外） | ギャラリー |
| 第2層 | 拾う | クリップはあるが未実装（ギャラリー再生のみ、小道具との位置合わせなし） | ギャラリー |
| 第2層 | 運ぶ | 該当なし（運搬歩行なし） | 該当なし |
| 第2層 | 押す引く | クリップはあるが未実装（引く綱引きのみギャラリー再生、押すは該当なし、位置合わせなし） | ギャラリー |
| 第2層 | ジェスチャ | 対応（ギャラリー再生。挨拶、拍手、うなずき、ノック、ドアを開ける） | ギャラリー |
| 第2層 | 話す待機 | 該当なし（聞く待機で代用） | ギャラリー |
| 第3層 | 這う | 対応（ギャラリー再生） | ギャラリー |
| 第3層 | 泳ぐ | 対応（ギャラリー再生、水面の小道具を表示） | ギャラリー |
| 第3層 | 登り | 対応（ギャラリー再生、はしごのみで壁登りは該当なし。はしごの小道具を表示） | ギャラリー |
| 第3層 | 投げる | 対応（ギャラリー再生） | ギャラリー |
| 第3層 | 蹴る | 対応（ギャラリー再生、前蹴り） | ギャラリー |
| 第3層 | 踊る | 対応（ギャラリー再生） | ギャラリー |
| 第3層 | 転倒起き上がり | クリップはあるが未実装（倒れるはギャラリー再生。起き上がりは埋没のため除外） | ギャラリー |

座って書くには椅子と机、はしご登りにははしご、泳ぐには水面の
小道具を表示します。拾う・ドアを開ける・綱引きは小道具との
位置合わせをしておらず、クリップ再生のみです。

### 映像

| 種類 | リンク |
|---|---|
| 代表カット | [正面](previews/godot-rocketbox-front-1x.mp4) [正面0.5倍速](previews/godot-rocketbox-front-0.5x.mp4) [側面](previews/godot-rocketbox-side-1x.mp4) [側面0.5倍速](previews/godot-rocketbox-side-0.5x.mp4) [斜め](previews/godot-rocketbox-diag-1x.mp4) [斜め0.5倍速](previews/godot-rocketbox-diag-0.5x.mp4) |
| ギャラリー | [57.0秒・19動作](previews/godot-rocketbox-gallery-diag-1x.mp4) |
| 静止画 | [代表カット（側面）](previews/godot-rocketbox-side.png) |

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
- `reports/` — 計測結果。
- `previews/` — 代表カット、ギャラリー録画、歩行GIF、
  コンタクトシート、側面静止画。リンクは上の映像表にあります。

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
