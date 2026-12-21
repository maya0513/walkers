# Walkers — 人型ロコモーションの実装比較

Godot 4 / Blender で再利用できる人型ロコモーションを、複数の実装を並べて
比較しながら開発するプロジェクトです。

## 実装一覧

| 実装 | 旧名 | 方式 |
|---|---|---|
| [`implementations/procedural/`](implementations/procedural/README.ja.md) | `walkers` | 歩容の自前生成。姿勢検索、歩幅・歩調の補正、足先の慣性補間、接地IKの連携。モーションはBlenderで編集可能 |
| [`implementations/captured-motion/`](implementations/captured-motion/README.ja.md) | `walkers2` | 収録モーション（100STYLE）を灰色マネキンへリターゲットし、Godot標準のAnimationTree＋Root Motion＋TwoBoneIK3Dで動かす |

各実装は自己完結したGodotプロジェクトです。Godot **4.7.2** で各実装の
`project.godot` を開いて **F5** を押すとデモが起動します。編集用の
Blenderデータ（Blender **5.2.2**）は各実装の `source/` に、再利用部品は
各実装の `addons/` にあり、ゲーム側へは同じ `res://addons/...` の位置へ
コピーします。

## 比較

実装同士の比較と計測の記録は
[`comparison/`](comparison/WALKERS2_COMPARISON.ja.md) にあります。

## ライセンスと来歴

コード・アセット・モーションのライセンスは実装ごとに異なります。索引は
[`THIRD_PARTY.md`](THIRD_PARTY.md)、素材・版・ハッシュの詳細は各実装の
`THIRD_PARTY.md` を参照してください。
