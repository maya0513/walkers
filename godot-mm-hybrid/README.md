# godot-mm-hybrid

モーションマッチング（以下MM）と日常動作の接続試行で、移動は
ACCAD Female1の移動クリップ群をデータベースとするMM、日常動作は
状態機械と専用クリップとIKが担当し、体はRocketbox成人女性1体です。

## 軸の内訳

| 軸 | 内容 |
|---|---|
| 体 | Rocketbox成人女性（服・髪込み、80骨、指・顔骨あり） |
| モーション（移動） | ACCAD Female1の移動系40クリップと左右反転版、計80クリップのデータベース |
| モーション（日常） | Mesh2Motion系クリップ12件（Quaternius由来を含む）をBoneMapでリターゲット |
| 制御 | 移動はMM（10Hz検索、慣性化、root同期）、日常動作は姿勢状態（しゃがみ、着座、押す、運搬）と手IK・足IK |

## プレビューと動作

![godot-mm-hybrid 歩行](previews/godot-mm-hybrid-walk-side.gif)

![godot-mm-hybrid コンタクトシート](previews/godot-mm-hybrid-contact.png)

### 動作一覧

第1層はほぼ対応し、第2層は一部対応します（後退・横移動は入力再生のみ）。

- 該当なし: ジャンプ落下着地、横になる起きる、引く、ジェスチャ、話す待機、這う、泳ぐ、登り、投げる、蹴る、踊る、転倒起き上がり
- 対応（ギャラリー再生）: しゃがみ（移動含む）、座る立つ（座って話す含む）、拾う（台から）、運ぶ、押す

### 映像

代表カット: [正面](previews/godot-mm-hybrid-front-1x.mp4) [正面0.5倍速](previews/godot-mm-hybrid-front-0.5x.mp4) [側面](previews/godot-mm-hybrid-side-1x.mp4) [側面0.5倍速](previews/godot-mm-hybrid-side-0.5x.mp4) [斜め](previews/godot-mm-hybrid-diag-1x.mp4) [斜め0.5倍速](previews/godot-mm-hybrid-diag-0.5x.mp4)　ギャラリー: [47.0秒・10動作](previews/godot-mm-hybrid-gallery-diag-1x.mp4)

撮影距離は規約の0.65倍です。

## 方式

- 骨格接続: ACCADの22骨の姿勢を、静止姿勢を基準にした
  全体回転の差分としてRocketbox骨格へ移します（実行時
  リターゲット）。ACCAD（-Z向き・左-X）とRocketbox骨格
  （+Z向き・左+X）はY軸180度回転の関係にあるため、回転は
  その共役で骨格空間へ移します。鏡映で移すと回転の向きが
  反転し、肘・膝が逆向きに曲がります。日常動作クリップはGodotのBoneMap
  リターゲットで同じ骨格へ入ります。不足骨（指・顔）は
  移動中は静止姿勢、日常動作中はクリップが引き継ぎます
- 姿勢の所有者は常に1つです。MM、日常動作クリップ、
  状態機械対照（速度ブレンド）のどれか1つが姿勢を作り、
  受け渡し時は慣性化オフセット（時定数0.18秒）で差を消します。
  AnimationTreeのクロスフェードと二重には掛けません
- ルート権威も常に1つです。移動中はMMのroot変位、日常動作中は
  動作側（アンカーへの補間、押す・しゃがみ・運搬の速度制御）が
  位置と向きを持ちます。テレポートはしません
- 動作リクエストは速度が0.3m/s以下になるまでラッチし、
  3秒で条件が成立しなければ破棄して記録します
- 足IKは接地足の高さ合わせと部分的な水平固定、手IKは押す
  ときの握り位置合わせに使います。入力再生が手動ループのため、
  SkeletonModifierの物理コールバックに頼らず解析的な2骨CCDで解きます
- MM姿勢には体専用調整として骨盤位置の
  左右・前後0.5倍、上下1.25倍を入れています
- 対照として、同じ体・同じ入力でMMのみ（日常動作なし）と
  状態機械のみ（速度ブレンド＋日常動作）も再生できます

## 起動

```sh
just demo-godot-mm-hybrid     # デモ（WASD移動、Shift走行、Cしゃがみ、E着座/押す/運搬、Tab方式切替）
just check-godot-mm-hybrid    # 入力再生（3方式の計測要約を表示）
just measure-godot-mm-hybrid  # 計測をreports/replay.jsonへ保存
just record-godot-mm-hybrid   # 代表カットとギャラリー録画
```

## 判定

「移動＝MM、動作＝状態機械＋専用クリップ＋IK」の分担は、1体・1骨格で
成立した。判定結果は [reports/summary.md](reports/summary.md) にあります。

## ライセンス

コードはMITです。移動モーションはACCAD Open Motion Project
（Ohio State University）のCC BY 3.0で帰属表示が必要です。
体はMicrosoft RocketboxのMIT、日常動作クリップはCC0です。
詳細は [THIRD_PARTY.md](THIRD_PARTY.md) を参照してください。
