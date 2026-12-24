# web-threejs

three.js で同じ素材・同じ入力を素朴に再生する対照実験です。
天井確認ではなく切り分けが目的で、足滑りや転換の崩れが
Godot 実装と同じように出るなら素材・制御の問題、出ないなら
Godot 側の取り込み・補正の問題と分けるための実装です。
足IKは入れていません。

## 軸の内訳

| 軸 | 内容 |
|---|---|
| 体 | Mesh2Motion のマネキン（66骨、指あり、身長約1.83m） |
| モーション | Mesh2Motion のクリップ9件を選別（Idle_Subtle、Walk_Female、Run_Female、Walk_Backwards、Strafe_left、Strafe_right、Jump_2、Crouch_Idle、Crouch_Walk）。原本GLBを加工せず同梱し、`EXT_meshopt_compression` は MeshoptDecoder で解凍します |
| 制御 | 速度駆動 in-place。歩行と走行は位相同期した速度ブレンド、向きは角速度上限360度/秒で進行方向へ回します。加速8.0、減速10.0 m/s² |
| エンジン | three.js 0.188.0（MIT）。状態機械と Blend Tree は自前です |

目標速度は歩行0.98、走行2.74、後退1.02、横移動0.8、しゃがみ0.56 m/s で、
godot-mesh2motion と同じ値に揃えています。素材の体は +Z 向きのため、
実行時に180度回して -Z 向きにしています。

## 起動方法

Node は mise で固定しています（[mise.toml](mise.toml)）。
依存は package.json と package-lock.json で固定し、CDN は使いません。

```sh
just setup-web-threejs    # npm ci で依存を取得する
just demo-web-threejs     # 静的サーバを起動する（http://127.0.0.1:8765/）
just check-web-threejs    # Node で入力再生と計測を行う
just measure-web-threejs  # reports/replay.json へ計測結果を保存する
just record-web-threejs   # 代表カットを録画する
```

デモは WASD 移動、Shift 走行、Space 跳躍、C しゃがみです。
`?preview&camera=front|side|diag` で代表カットの初期状態を表示します。

計測は Node 上で描画なしに固定60fpsで回し、ブラウザ表示と
同一のシミュレーション・コア（[src/sim.js](src/sim.js)）を使います。
録画はヘッドレスChrome（システム導入、環境変数 `CHROME` で差し替え可）で
固定ステップを1フレームずつ進めて撮影し、ffmpeg で mp4 にします。
画面ロック中でも撮れます。

素材の再取得は `python3 tools/fetch_assets.py` です。
固定コミットから取得し、SHA-256 を検証します。

## 対応する動作の範囲

| 層 | 対応 | 該当なし |
|---|---|---|
| 第1層（必須） | 待機、歩行、走行、方向転換、発進・停止、後退、横移動、坂、階段、ジャンプ・落下・着地、しゃがみ、しゃがみ移動 | 方向転換・発進停止の専用クリップ、坂・階段の専用クリップ |
| 第2層（日常動作） | なし | 座る・立つ、横になる・起きる、拾う、運ぶ、押す・引く、ジェスチャ、話す待機 |
| 第3層（拡張） | なし | 這う、泳ぐ、はしご・壁登り、投げる、蹴る、踊る、転倒・起き上がり |

坂と階段は解析的な高さ関数でルートを吸着させるだけです。
衝突判定と足IKがないため、階段では足が踏面に正確には合わず、
坂では足裏角度が斜面に追従しません。

## 計測結果と切り分け

計測要約は [reports/summary.md](reports/summary.md)、
生の数値は [reports/replay.json](reports/replay.json) と
[reports/diagnostic.json](reports/diagnostic.json) にあります。

歩行の足滑り中央値は0.185 m/s、走行は0.631 m/s で、
godot-mesh2motion の既知数値（歩行0.190、走行0.579 m/s）と
同じ水準です。応答・停止は制御定数を揃えたためほぼ一致します。
単体クリップ診断でも、目標速度での足滑りは歩行0.187、走行0.543 m/s で、
素材そのものの接地速度の不均一が足滑りの主因であり、
Godot の取り込みが主犯ではないことが分かりました。

## プレビュー

`previews/` に代表カット（正面・側面・斜め×通常速度と0.5倍速）と
側面静止画があります。代表カットは待機、歩行、走行、停止、
90度方向転換、坂、階段の約18.7秒です。日常・拡張動作の
ギャラリー録画はありません。

## ライセンス

コードはMITです。素材はCC0 1.0、three.js はMIT、
playwright-core はApache-2.0です。詳細は
[THIRD_PARTY.md](THIRD_PARTY.md) を参照してください。
