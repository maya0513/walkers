# unity-humanoid

UnityのHumanoidリターゲット＋Blend Treeで、Godot側と同一素材（Quaternius）のクリップを身長比の違う体へ流したとき、足滑りと転換の崩れが減るかを試す横比較実装。

## 構成

- 体: Quaternius Universal Base Characters StandardのSuperhero Female / Male（CC0、同梱）。身長比の違う条件として女性体の0.75倍スケール変種も計測する
- クリップ: Quaternius Universal Animation Library 1 StandardのUnity向けFBX（CC0、43クリップ）。in-place版とroot motion版の両方を使う。FBXは各約24MBのため同梱せず、[tools/fetch_assets.py](tools/fetch_assets.py)がitch.io公式配布から取得しSHA-256で検証する
- 制御: Animatorの状態機械＋1D Blend Tree（Idle / Walk / Jog、しきい値はクリップ自然速度）。駆動は速度駆動・root motion・速度駆動＋再生速度調整の3条件。加速度6.0、減速度8.0 m/s²、向きは角速度上限360度/秒で進行方向へ
- Foot IK: なし / Humanoid内蔵IK / Animation Rigging（TwoBoneIKConstraint）の3条件。いずれも位置のみの地形適応で、接地した足のXZ固定はしない。回転重みは0にする
- 実行: 構築・取り込み・AnimatorController生成・シーン生成はEditorスクリプト（[Assets/Scripts/Editor/Build.cs](Assets/Scripts/Editor/Build.cs)）で、スタンドアロンプレイヤーをビルドして実行する。batchmodeのPlayModeはフレームが進まないため使わない。入力再生は固定60fps（Time.captureFramerate）、計測はフレーム単位CSVを吐き、[tools/aggregate.py](tools/aggregate.py)が共通定義で集計する
- 評価コース: [docs/evaluation.md](../docs/evaluation.md)のシナリオ（待機→歩行→走行→停止→90度転換→180度転換→坂・台・階段→ジャンプ→しゃがみ移動）

## プレビューと動作

![unity-humanoid 歩行](previews/unity-humanoid-walk-side.gif)

![unity-humanoid コンタクトシート](previews/unity-humanoid-contact.png)

### 動作一覧

待機・歩行・走行・方向転換・発進停止・坂・階段・ジャンプ落下着地・しゃがみに対応する。方向転換と発進停止は専用クリップが無くヨー回転とBlend Tree＋加減速で対応し、ジャンプ落下着地としゃがみは代表カットに含まれない。

- クリップはあるが未実装: 座る立つ・拾う・押す引く（押すクリップPush_Loopのみ）・ジェスチャ（Interactクリップの内容は未確認）・話す待機・泳ぐ・踊る
- 該当なし: 後退・横移動・横になる起きる・運ぶ・這う・登り・投げる・蹴る・転倒起き上がり

### 映像

[正面・通常速度](previews/unity-humanoid-front-1x.mp4) [正面・0.5倍速](previews/unity-humanoid-front-0.5x.mp4) [側面・通常速度](previews/unity-humanoid-side-1x.mp4) [側面・0.5倍速](previews/unity-humanoid-side-0.5x.mp4) [斜め・通常速度](previews/unity-humanoid-diag-1x.mp4) [斜め・0.5倍速](previews/unity-humanoid-diag-0.5x.mp4)。ギャラリーは該当なし（日常動作未状態化）。

代表カットは女性体・速度駆動・Humanoid内蔵IK（位置のみ）で、カメラ距離は評価規約の0.7倍。

## 使い方

Unity Editor 6000.6.4f1とUnity Personalライセンスが必要。第三者が再現する場合は各自のUnity IDとPersonal資格が要る。

```sh
just setup-unity-humanoid    # 素材取得＋プレイヤービルド
just measure-unity-humanoid  # 入力再生計測（描画なし）＋集計
just record-unity-humanoid   # 代表カット録画（3カメラ×通常/0.5倍速）
just check-unity-humanoid    # 計測スモーク
```

生成物（Library、Assets/Generated、プレイヤー、CSV、連番画像）は `.cache/` 等に入りGitには入らない。

## 計測結果

詳細は[reports/summary.md](reports/summary.md)と[reports/replay.json](reports/replay.json)。クリップ自然速度に移動速度を一致させれば歩行足滑りは小さいが、0.75倍体では増え、Foot IKは平地歩行では改善しない。

## 欠落・制約

- 体2体の身長・脚長比の差は小さく、骨格比率の違う体での検証にはなっていない。0.75倍変種は均一スケールで、骨格比率の差ではない
- 待機・停止後の構えはIdleクリップ由来で非対称で、歩行に入ると両足とも進行方向に揃う
- 表情・視線・揺れ物は未着手。マテリアルは単色で、テクスチャは取り込んでいない
- 階段は斜面状の地面高さ関数への追従で、踏面への足配置ではない

## 素材

[THIRD_PARTY.md](THIRD_PARTY.md)を参照。
