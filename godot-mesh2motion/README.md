# godot-mesh2motion

Mesh2Motionのマネキンと手付けクリップを使い、Godot 4.8で日常動作を
中心に試す実装です。体は身長約1.83m、66骨（指あり）のマネキンです。

## プレビューと動作

![godot-mesh2motion 歩行](previews/godot-mesh2motion-walk-side.gif)

![godot-mesh2motion コンタクトシート](previews/godot-mesh2motion-contact.png)

### 動作一覧

第1〜3層にほぼ対応します。方向転換と発進停止は専用クリップなしに、
向き補間・combined方式と速度ブレンドで賄います。

- クリップはあるが未実装: 引く、ドアを開ける（どちらもTabでクリップ再生のみ）
- 対応（ギャラリー再生）: しゃがみ（しゃがみ移動を含む）、
  座る立つ（椅子に座る・立つ・座って話す）、拾う、運ぶ（運搬歩行、置く）、
  押す、話す待機

床に座る、座って書く、話を聞く待機はTabの単発再生のみです。
手の位置合わせは椅子・台・木箱のアンカーと箱の固定表示までで、
指の把持や小道具の物理は含みません。運搬の箱は胸の前に固定表示し、
手ごとの位置合わせはしません。椅子は着座時にカプセルと重なるため
見た目だけで、当たり判定はありません。転倒と起き上がりは対の
クリップではありません。

### 映像

[代表カット正面](previews/godot-mesh2motion-front-1x.mp4)（[0.5倍速](previews/godot-mesh2motion-front-0.5x.mp4)） [側面](previews/godot-mesh2motion-side-1x.mp4)（[0.5倍速](previews/godot-mesh2motion-side-0.5x.mp4)） [斜め](previews/godot-mesh2motion-diag-1x.mp4)（[0.5倍速](previews/godot-mesh2motion-diag-0.5x.mp4)） [ギャラリー 33.5秒・9動作](previews/godot-mesh2motion-gallery-diag-1x.mp4)

## 起動

Godot 4.8で `project.godot` を開いてF5を押すと評価コース兼デモが
起動します。リポジトリ直下からは `just demo-godot-mesh2motion` でも
起動できます。

| 入力 | 操作 |
|---|---|
| WASD / 矢印 | カメラ基準で移動 |
| Shift | 走行 |
| Space | ジャンプ |
| F | 向き固定モードの切替（後退・横移動用） |
| C | しゃがみの切替 |
| E | 近くの椅子に座る・立つ、台の箱を拾う・置く、木箱を押す・離れる |
| Tab | 日常・拡張動作を順に再生 |
| I | 足IKの切替（full → off → position） |
| U | 階段の足IKの地面の切替（踏面 → 斜面） |
| T | 方向転換方式の切替（combined → off → phase → decouple → lock → step） |
| 右ドラッグ / ホイール | 視点回転 / 距離 |
| R | 初期位置へ戻る |

入力再生は `just check-godot-mesh2motion`、共通定義による計測は
`just measure-godot-mesh2motion`（結果は `reports/replay.json`、
要約は [reports/summary.md](reports/summary.md)）、代表カットと
ギャラリー録画は `just record-godot-mesh2motion` です。

撮影距離は規約の0.7倍です。

## 方式

- 体: Mesh2Motionのマネキン（`assets/model.glb`）
- モーション: Mesh2Motionの人間クリップ250件から69件を選別して
  同梱しています（`tools/selection.json`）。うち16件はQuaternius由来
  で、原典のUniversal Animation Library 1・2無料Standard版に
  含まれることを対応表で確認したものだけです
  （`tools/quaternius_mapping.json`、86件確認・1件未確認で除外）。
  モーションキャプチャ由来は同梱していません。詳細は
  [THIRD_PARTY.md](THIRD_PARTY.md) にあります
- 制御: CharacterBody3Dと速度ブレンド。状態は移動（向き追従）、
  移動（向き固定）、空中、単発動作に加え、日常動作の姿勢状態
  （しゃがみ、運搬、押す、着座）を持ちます。しゃがみは速度上限と
  衝突カプセルの縮小、運搬は拾う遷移と箱の表示、押すは前進のみで
  木箱を同じだけ進める、着座は椅子のアンカーへ位置と向きを寄せて
  座る・立つ遷移と座って話す変種を持ちます。その他の日常・拡張
  動作は単発再生で見せます
- 速度: 歩行0.98m/s、走行2.74m/s、後退1.02m/s、横移動0.8m/s、
  しゃがみ移動0.56m/s、運搬歩行0.63m/s、押す0.20m/s。
  クリップの自然速度推定に合わせています（[reports/metrics.md](reports/metrics.md)）
- 足IK: Godot標準のTwoBoneIK3Dと自作の角度合わせで、接地した足の
  高さと足裏角度を地面へ合わせます（既定full、Iキーと
  `--foot-ik=off|position|full` で切替）。水平位置は変えず、傾いた
  面でのみ効くため平地のクリップは変わりません。空中、単発動作、
  着座、押す動作中は無効です。階段の当たり判定は斜面状のままですが、
  足IKの地面は見た目の段と同じ定義から生成した踏面形状（レイ専用
  レイヤー）から取り、接地開始時に踏面高さを固定して足裏を平地と
  同じ向きへ寄せます（既定、Uキーと
  `--stair-foot-surface=ramp|tread` で切替）。水平位置は変えないため、
  足が段鼻や蹴上げの位置に来ること自体は解消しません
- 方向転換: 専用クリップがないため、方式を切り替えて比べられます
  （既定combined、Tキーと
  `--turn=off|phase|decouple|lock|step|combined` で切替）。offは
  向き補間のみ、phaseは回転速度を歩行周期で変調、decoupleは体の
  向きの追従を遅らせて横・後ろ歩きでつなぐ、lockは接地足を部分的
  にワールド固定、stepは静止・低速の大角度転換で踏み替える方式で、
  combinedはその組み合わせです。lockとstepは足IKがoffのときは
  効きません。比較結果は
  [reports/summary.md](reports/summary.md) にあります

アニメーションGLBはEXT_meshopt_compressionで圧縮されておりGodotへ
直接取り込めないため、glTF-Transformで解凍して同梱しています。
素材の再構築は次の順序です。

```sh
python3 tools/fetch_assets.py   # 固定コミットから素材だけ取得
npm --prefix tools ci           # 変換ツールの依存（Nodeはmise.tomlで固定）
python3 tools/build_assets.py   # 選別クリップを変換してassets/へ
godot --headless --import --path .
python3 tools/fix_imports.py    # animation/fpsを24に固定
godot --headless --import --path .
python3 tools/make_report.py    # 計測要約をreports/へ
```

## 構成

| 場所 | 内容 |
|---|---|
| `character/` | キャラクター本体。入力とカメラを持たない |
| `demo/` | 評価コース兼デモ、入力再生、録画用シナリオ |
| `assets/` | モデル、選別クリップ、ライセンス、素材メタデータ |
| `tools/` | 取得、変換、計測、選別表 |
| `reports/` | 計測要約 |
| `previews/` | 代表カットとギャラリーの録画、歩行GIF、コンタクトシート、静止画 |
