# unity-humanoid

UnityのHumanoidリターゲット＋Blend Treeで、Godot側と同一素材（Quaternius）のクリップを身長比の違う体へ流したとき、足滑りと転換の崩れが減るかを試す横比較実装。

## 構成

- 体: Quaternius Universal Base Characters StandardのSuperhero Female / Male（CC0、同梱）。身長比の違う条件として女性体の0.75倍スケール変種も計測する
- クリップ: Quaternius Universal Animation Library 1 StandardのUnity向けFBX（CC0、43クリップ）。in-place版とroot motion版の両方を使う。FBXは各約24MBのため同梱せず、[tools/fetch_assets.py](tools/fetch_assets.py)がitch.io公式配布から取得しSHA-256で検証する
- 制御: Animatorの状態機械＋1D Blend Tree（Idle / Walk / Jog、しきい値はクリップ自然速度）。駆動は速度駆動・root motion・速度駆動＋再生速度調整の3条件。加速度6.0、減速度8.0 m/s²、向きは角速度上限360度/秒で進行方向へ
- Foot IK: なし / Humanoid内蔵IK / Animation Rigging（TwoBoneIKConstraint）の3条件。いずれも位置のみの地形適応で、接地した足のXZ固定はしない。回転目標にルート回転を渡すと接地足のつま先が進行方向から137〜156度ずれて後方斜めを向くため、回転重みは0にしてアニメーションの向きを保つ
- 実行: 構築・取り込み・AnimatorController生成・シーン生成はEditorスクリプト（[Assets/Scripts/Editor/Build.cs](Assets/Scripts/Editor/Build.cs)）で、スタンドアロンプレイヤーをビルドして実行する。batchmodeのPlayModeはフレームが進まないため使わない。入力再生は固定60fps（Time.captureFramerate）、計測はフレーム単位CSVを吐き、[tools/aggregate.py](tools/aggregate.py)が共通定義で集計する
- 評価コース: [docs/evaluation.md](../docs/evaluation.md)のシナリオ（待機→歩行→走行→停止→90度転換→180度転換→坂・台・階段→ジャンプ→しゃがみ移動）。後退・横移動はUAL1にクリップが無く該当なし。坂・階段は解析的な地面高さ関数で、視覚メッシュもコード生成する

## プレビューと動作

![unity-humanoid 歩行](previews/unity-humanoid-walk-side.gif)

Quaterniusの女性体（代表体）にUAL1の歩行クリップをHumanoidリターゲットした歩行。男性体と女性0.75倍変種は計測のみで映像は無い。

![unity-humanoid コンタクトシート](previews/unity-humanoid-contact.png)

### 動作一覧

| 層 | 動作 | 状態 | 映像 |
|---|---|---|---|
| 第1層 | 待機・歩行・走行・方向転換・発進停止・坂・階段・ジャンプ落下着地・しゃがみ | 対応 | 代表カット（ジャンプ落下着地・しゃがみは代表カット外） |
| 第1層 | 後退・横移動 | 該当なし | — |
| 第2層 | 座る立つ・拾う・押す引く・ジェスチャ・話す待機 | クリップはあるが未実装 | — |
| 第2層 | 横になる起きる・運ぶ | 該当なし | — |
| 第3層 | 泳ぐ・踊る | クリップはあるが未実装 | — |
| 第3層 | 這う・登り・投げる・蹴る・転倒起き上がり | 該当なし | — |

方向転換と発進停止は専用クリップが無く、ヨー回転とBlend Tree＋加減速で対応する。押す引くは押すクリップ（Push_Loop）のみで、引くクリップは無い。ジェスチャはInteractクリップの内容が未確認である。ジャンプ落下着地としゃがみは評価コースで再生できるが、代表カットには含まれない。

### 映像

| 種類 | リンク |
|---|---|
| 代表カット | [正面・通常速度](previews/unity-humanoid-front-1x.mp4) [正面・0.5倍速](previews/unity-humanoid-front-0.5x.mp4) [側面・通常速度](previews/unity-humanoid-side-1x.mp4) [側面・0.5倍速](previews/unity-humanoid-side-0.5x.mp4) [斜め・通常速度](previews/unity-humanoid-diag-1x.mp4) [斜め・0.5倍速](previews/unity-humanoid-diag-0.5x.mp4) |
| ギャラリー | 該当なし（日常動作未状態化） |

代表カット録画は女性体・速度駆動・Humanoid内蔵IK（位置のみ）で撮影する。カメラ距離は評価規約の0.7倍（局所逸脱。体が画面高さの約5割になるよう寄せた。FOV 50、注視点は体+1.1m、剛体追従は規約どおり）。坂・台・階段の視覚メッシュは段鼻ストリップ付きで、坂区間は階段下りまで映る長さにしてある。

## 使い方

Unity Editor 6000.6.4f1とUnity Personalライセンスが必要。第三者が再現する場合は各自のUnity IDとPersonal資格が要る。

```sh
just setup-unity-humanoid    # 素材取得＋プレイヤービルド
just measure-unity-humanoid  # 入力再生計測（描画なし）＋集計
just record-unity-humanoid   # 代表カット録画（3カメラ×通常/0.5倍速）
just check-unity-humanoid    # 計測スモーク
```

生成物（Library、Assets/Generated、プレイヤー、CSV、連番画像）は `.cache/` 等に入りGitには入らない。

## 計測結果（要約）

詳細は[reports/summary.md](reports/summary.md)と[reports/replay.json](reports/replay.json)。歩行足滑り中央値（共通定義、m/s）:

| 条件 | 女性 | 男性 | 女性0.75倍 |
|---|---|---|---|
| 速度駆動 | 0.069 | 0.049 | 0.277 |
| root motion | 0.058 | 0.073 | 実速度が0.725に縮み目標速度と不一致 |
| 速度駆動＋再生速度調整 | 0.069 | 0.055 | 0.280 |

- 走行（Jog自然速度5.314 m/s）は接地サンプルが取れず共通定義では計測不能。クリップの接地が短く、足首高さが待機校正値+0.03m以下になるフレームが定常区間に無い
- 転換完了は90度0.233秒、180度0.483秒（角速度上限360度/秒の設計値どおりで、全条件同一）
- Foot IKは平地歩行では改善しない（Humanoid内蔵0.090、なし0.069）。Animation Riggingは目標を前フレーム足位置から更新する実装のため接地足がほぼ固定され中央値0.001になるが、これは足固定の効果であり地形適応の評価にはならない
- 応答は歩行t90 0.150秒、走行t90 0.650秒、停止0.667秒/1.721m（走行速度5.314 m/sからの停止）

## 欠落・制約

- 後退・横移動クリップは無く、方向転換専用・発進停止専用クリップも無い（転換はヨー回転、足裏はその場で回る）
- 座る立つ・拾う・押す・話す待機・泳ぐ・踊るはクリップがUAL1にあるが、この試行では状態化していない。横になる・運ぶ・這う・登り・投げる・蹴る・転倒起き上がりはクリップ自体が無い
- 体2体の身長・脚長比の差は小さく、骨格比率の違う体での検証にはなっていない。0.75倍変種は均一スケールで、速度駆動では足滑りが増え、root motionでは実速度自体が縮む
- 待機・停止後の構えはIdleクリップ由来で非対称（左足は進行方向から約7度、右足は約44度外向き）。歩行に入ると両足とも進行方向に揃う（つま先方向のずれ絶対値中央値1.6〜1.9度）
- 表情・視線・揺れ物は未着手。マテリアルは単色で、テクスチャは取り込んでいない
- 階段は斜面状の地面高さ関数への追従で、踏面への足配置ではない

## 素材

[THIRD_PARTY.md](THIRD_PARTY.md)を参照。素材はすべてCC0範囲で、有料アセットとAsset Store素材は使っていない。
