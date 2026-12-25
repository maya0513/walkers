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

## 対応する動作の範囲

| 層 | 対応 |
|---|---|
| 第1層（必須） | 階段のみ（3段上りの遷移）。他は該当なし |
| 第2層（日常動作） | 該当なし |
| 第3層（拡張） | 該当なし |

## 起動方法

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
