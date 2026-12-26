# godot-motion-matching

ACCAD Female1の移動クリップ群をデータベースとする、古典的モーションマッチング
（データベース検索方式）の最小試行です。同じ骨格・同じクリップ・同じ入力で
状態機械版も用意し、選択器だけを差し替えて比べます。

日常動作は対象外で、移動に限定します。拾う・座る・運ぶ等は状態機械と
専用クリップとIKで賄う前提で、この実装では扱いません。

## 軸の内訳

| 軸 | 内容 |
|---|---|
| 体 | ACCADの22骨に一致するカプセル型マネキン（指なし、首・つま先あり） |
| モーション | ACCAD Female1の移動系40クリップと左右反転版、計80クリップ |
| 制御 | モーションマッチング（10Hz検索、慣性化、root motion同期）と、対照用の状態機械 |

## プレビューと動作

![godot-motion-matching 歩行](previews/godot-motion-matching-walk-side.gif)

カプセル型マネキン（指なし）に、ACCAD Female1の移動クリップ群を
データベース検索で選んで再生します。日常動作は対象外で、移動専用です。

![godot-motion-matching コンタクトシート](previews/godot-motion-matching-contact.png)

### 動作一覧

| 層 | 動作 | 状態 | 映像 |
|---|---|---|---|
| 第1層 | 待機・歩行・走行・方向転換・発進停止・後退・横移動・坂・階段 | 対応 | 代表カット |
| 第1層 | ジャンプ落下着地・しゃがみ | 該当なし | 該当なし |
| 第2層 | 座る立つ・横になる起きる・拾う・運ぶ・押す引く・ジェスチャ・話す待機 | 該当なし | 該当なし |
| 第3層 | 這う・泳ぐ・登り・投げる・蹴る・踊る・転倒起き上がり | 該当なし | 該当なし |

坂と階段は地形の高さに合わせてキャラクターを持ち上げるだけで、
足IKはありません。足裏角度は地形に追従しません。

### 映像

| 種類 | リンク |
|---|---|
| 代表カット | [正面](previews/godot-motion-matching-front-1x.mp4) [正面0.5倍速](previews/godot-motion-matching-front-0.5x.mp4) [側面](previews/godot-motion-matching-side-1x.mp4) [側面0.5倍速](previews/godot-motion-matching-side-0.5x.mp4) [斜め](previews/godot-motion-matching-diag-1x.mp4) [斜め0.5倍速](previews/godot-motion-matching-diag-0.5x.mp4) |
| ギャラリー | 該当なし（移動専用のため日常動作ギャラリーなし） |

## 方式

- データベース: BVHを座標変換し、仮想root（HipsのXZと向きを平滑化した
  地面上の点）を正規化した姿勢列。左右反転版を含め16,214フレーム
  （30fps、約9分）。候補は2フレーム間引きで7,530件
- 特徴量: root速度と角速度、左右足のroot相対位置と速度、
  未来軌跡（0.17/0.33/0.5秒先の位置と向き）
- 検索: 総当たりを8スレッドに分割。継続ボーナスで切替の暴れを抑える
- 慣性化: 切替時に姿勢とroot速度の差を指数減衰で消す
- カプセル同期: クリップのroot変位でキャラクターを駆動する
- 状態機械: 待機・発進・歩行・走行・停止・転換・後退・横移動の状態と
  専用クリップ。姿勢サンプラ、慣性化、カプセル同期は共通

既製のGodot向けモーションマッチング実装
（GuilhermeGSousa/godot-motion-matching、MIT）は土台候補として調査しましたが、
採用していません。評価に必要な内部ログ（選択クリップ、切替、検索時間）の
取得と特徴量の調整を自分で持てる自前実装の方が、判定基準に対する
検証を進めやすいためです。コードとデモ資産は取り込んでいません。

## 起動

```sh
just demo-godot-motion-matching     # デモ（WASD移動、Shift走行、Tabで方式切替）
just check-godot-motion-matching    # 入力再生（両方式の計測要約を表示）
just measure-godot-motion-matching  # 計測をreports/replay.jsonへ保存
just record-godot-motion-matching   # 代表カット録画
```

素材の再取得と変換は次で行います。変換済みデータベースは同梱しています。

```sh
python3 godot-motion-matching/tools/fetch_assets.py
python3 godot-motion-matching/tools/convert.py
```

## 判定

判定基準と結果は [reports/summary.md](reports/summary.md) にあります。
代表カットは `previews/` にあります。録画カメラは評価規約のオフセット全体に
0.65を掛けて寄せた局所逸脱です（FOV 50・対象点・方向と仰角は規約どおりで、
距離だけが0.65倍。体が画面高さの約5割になります）。他実装と画面占有率が
揃わないため、ピクセル上の動きの大きさは実装間で直接比べられません。
区間開始時刻は [reports/summary.md](reports/summary.md) に記録しています。

## ライセンス

コードはMITです。モーションはACCAD Open Motion Project
（Ohio State University）のCC BY 3.0で、帰属表示が必要です。
詳細は [THIRD_PARTY.md](THIRD_PARTY.md) を参照してください。
