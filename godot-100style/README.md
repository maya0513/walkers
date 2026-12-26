# godot-100style

100STYLEの収録モーションを灰色マネキンで動かす、Godot 4.8の実装です。
制御は速度駆動のin-place方式で、Idle、Walk、Jogを実速度でブレンドし、
発進・停止・旋回クリップ、足IK、接地固定は使いません。

## プレビューと動作

![godot-100style 歩行](previews/godot-100style-walk-side.gif)

![godot-100style コンタクトシート](previews/godot-100style-contact.png)

### 動作一覧

第1層の待機・歩行・走行・方向転換・後退・横移動・坂・階段・
落下・着地に対応します。

- クリップはあるが未実装: 発進停止（専用クリップはギャラリー単体再生のみで、発進・停止自体は速度ブレンドで行います）
- 該当なし: ジャンプ、しゃがみ、第2層の座る立つ・横になる起きる・拾う・運ぶ・押す引く・ジェスチャ・話す待機、第3層の這う・泳ぐ・登り・投げる・蹴る・踊る・転倒起き上がり

方向転換、後退、横移動は向きを進行方向へ寄せる方式で対応し、
ロックオン型の横移動は非対応です。階段は地形側のランプ衝突判定で
登ります。

### 映像

代表カット: [正面](previews/godot-100style-front-1x.mp4) [正面0.5倍速](previews/godot-100style-front-0.5x.mp4) [側面](previews/godot-100style-side-1x.mp4) [側面0.5倍速](previews/godot-100style-side-0.5x.mp4) [斜め](previews/godot-100style-diag-1x.mp4) [斜め0.5倍速](previews/godot-100style-diag-0.5x.mp4) / ギャラリー（29.4秒・15動作）: [ギャラリー](previews/godot-100style-gallery-diag-1x.mp4)

撮影距離は規約の0.7倍で、床・地形・背景は暗色です。

## 起動

Godot 4.8で `project.godot` を開いてF5を押すと、評価コース兼デモが
起動します。リポジトリ直下からは次のレシピも使えます。

```sh
just demo                   # デモ起動
just check-godot-100style   # 入力再生スモーク（計測要約を表示）
just measure-godot-100style # 共通定義による計測をreportsへ保存
just record-godot-100style  # 代表カットと動作ギャラリーを録画
```

操作は、WASDまたは矢印キーでカメラ基準の自由方向移動、Shiftで走行、
右ドラッグで視点回転、ホイールで距離、数字キー1から5で各ゾーンへ
移動します。移動速度はクリップの自然速度に合わせています。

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
物理フレーム単位の区間表で再生できます。計測は
[評価の共通定義](../docs/evaluation.md)に従い、結果は
[reports/summary.md](reports/summary.md)にあります。数値は補助であり、
動きの合否は録画の目視で判断します。

## ライセンス

コードはMIT、モデルの形状とウェイトはCC0、100STYLE由来のモーションは
CC BY 4.0です。完成GLBを使う場合はクレジットを残してください。
詳細は[THIRD_PARTY.md](THIRD_PARTY.md)と
[character/assets/CREDITS.md](character/assets/CREDITS.md)を参照してください。
