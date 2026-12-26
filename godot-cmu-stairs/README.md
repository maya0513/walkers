# godot-cmu-stairs

階段上り（平地歩行なし・終了）として、CMU Graphics Lab Motion
Capture Databaseの階段クリップ1件がループ用素材として成立するかを
判定した試行です。

結論はループ用クリップとしては撤退で、3段の遷移としては接地が
安定しており、詳細は [reports/summary.md](reports/summary.md) にあります。

## 軸の内訳

| 軸 | 内容 |
|---|---|
| 体 | 自作カプセル型マネキン（BVH骨格の寸法そのまま） |
| モーション | CMU Subject 83 trial 32（階段上り3段、root motion） |
| 制御 | root motion再生のみ。入力駆動なし、足IKなし |

## プレビューと動作

![godot-cmu-stairs 階段上り](previews/godot-cmu-stairs-walk-side.gif)

![godot-cmu-stairs コンタクトシート](previews/godot-cmu-stairs-contact.png)

### 動作一覧

階段の3段上りのみ。他は対象外です。

### 映像

[正面・通常速度](previews/godot-cmu-stairs-front-1x.mp4) [正面・0.5倍速](previews/godot-cmu-stairs-front-0.5x.mp4) [側面・通常速度](previews/godot-cmu-stairs-side-1x.mp4) [側面・0.5倍速](previews/godot-cmu-stairs-side-0.5x.mp4) [斜め・通常速度](previews/godot-cmu-stairs-diag-1x.mp4) [斜め・0.5倍速](previews/godot-cmu-stairs-diag-0.5x.mp4)。ギャラリーは該当なし（階段のみの判定試行）。

## 起動

素材は同梱していないため、先に取得します。

```sh
just setup-godot-cmu-stairs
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
