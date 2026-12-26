# godot-cmu-stairs

CMU Graphics Lab Motion Capture Databaseの階段クリップ1件が、
素材として成立するかを判定する最小試行です。階段制御
（進入・退出・ブレンド・入力駆動）の実装ではありません。

結論は、ループ用クリップとしては撤退です。主候補8件はすべて
「平地を歩いて3段上がり、踊り場で止まる」遷移動作で、
連続4段以上の交互上りがありませんでした。3段の遷移としては
接地が安定しており、蹴上げと踏面も一定です。詳細は
[reports/summary.md](reports/summary.md) にあります。

## 軸の内訳

| 軸 | 内容 |
|---|---|
| 体 | 自作カプセル型マネキン（BVH骨格の寸法そのまま） |
| モーション | CMU Subject 83 trial 32（階段上り3段、root motion） |
| 制御 | root motion再生のみ。入力駆動なし、足IKなし |

## プレビューと動作

![godot-cmu-stairs 階段上り](previews/godot-cmu-stairs-walk-side.gif)

階段上り（平地歩行なし・終了）。自作カプセル型マネキンにCMU収録の
3段上り遷移クリップ1件をroot motion再生した判定試行です。

![godot-cmu-stairs コンタクトシート](previews/godot-cmu-stairs-contact.png)

### 動作一覧

| 層 | 動作 | 状態 | 映像 |
|---|---|---|---|
| 第1層 | 階段 | 対応（3段上りの遷移クリップ再生のみ。進入・退出・ブレンド・入力駆動なし、ループ不可） | 代表カット |
| 第1層 | 待機・歩行・走行・方向転換・発進停止・後退・横移動・坂・ジャンプ落下着地・しゃがみ | 該当なし | — |
| 第2層 | 座る立つ・横になる起きる・拾う・運ぶ・押す引く・ジェスチャ・話す待機 | 該当なし | — |
| 第3層 | 這う・泳ぐ・登り・投げる・蹴る・踊る・転倒起き上がり | 該当なし | — |

クリップには平地歩行から踊り場で止まるまでが含まれますが、
切り出して使える平地歩行・発進停止・待機としては該当なしです。
主候補8件のうちデモで再生するのはtrial 32のみで、他は測定のみです
（同じ階段遷移のため「クリップはあるが未実装」としては数えません）。

### 映像

| 種類 | リンク |
|---|---|
| 代表カット | [正面・通常速度](previews/godot-cmu-stairs-front-1x.mp4) [正面・0.5倍速](previews/godot-cmu-stairs-front-0.5x.mp4) [側面・通常速度](previews/godot-cmu-stairs-side-1x.mp4) [側面・0.5倍速](previews/godot-cmu-stairs-side-0.5x.mp4) [斜め・通常速度](previews/godot-cmu-stairs-diag-1x.mp4) [斜め・0.5倍速](previews/godot-cmu-stairs-diag-0.5x.mp4) |
| ギャラリー | 該当なし（階段のみの判定試行） |

## 起動

素材は同梱していないため、先に取得します。

```sh
python3 godot-cmu-stairs/tools/fetch_assets.py
just demo-godot-cmu-stairs
just check-godot-cmu-stairs
just measure-godot-cmu-stairs
just record-godot-cmu-stairs
```

候補の測定は次で行います。

```sh
python3 godot-cmu-stairs/tools/measure_candidates.py \
  godot-cmu-stairs/.cache/cmu/83_*.bvh godot-cmu-stairs/.cache/cmu/143_17.bvh
```

## ライセンス

素材の条件と証拠水準は [THIRD_PARTY.md](THIRD_PARTY.md) と
[cmu-data/NOTICE.md](cmu-data/NOTICE.md) にあります。公式文面は
直接取得できておらず、クロールコピーと二次引用で確認した条件です。
データ自体は同梱していません。

The data used in this project was obtained from mocap.cs.cmu.edu.
The database was created with funding from NSF EIA-0196217.
