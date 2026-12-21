# Walkers — 人型ロコモーションの実装比較

Godot 4 / Blender で再利用できる人型ロコモーションを、複数の実装を並べて
比較しながら開発するプロジェクトです。

**[English → README.md](README.md)** ·
**[素材とライセンスの索引 → THIRD_PARTY.md](THIRD_PARTY.md)**

## 実装一覧

| 実装 | 旧名 | 方式 | 状態 |
|---|---|---|---|
| [`implementations/procedural/`](implementations/procedural/README.ja.md) | `walkers` | 歩容の自前生成。姿勢検索、歩幅・歩調の補正、足先の慣性補間、接地IKの連携。モーションはBlenderで編集可能 | 2026-12-22にround3-ac候補を作業ベースとして採用。gait失敗4件・blender失敗13件・遷移滑りが残り、品質検査はまだ全部は通っていない |
| [`implementations/captured-motion/`](implementations/captured-motion/README.ja.md) | `walkers2` | 収録モーション（100STYLE）を灰色マネキンへリターゲットし、Godot標準のAnimationTree＋Root Motion＋TwoBoneIK3Dで動かす | アドオンとして配布できる完成度。一括検査は全件通過 |

各実装は自己完結したGodotプロジェクトです。Godot **4.8** で各実装の
`project.godot` を開いて **F5** を押すとデモが起動します。編集用の
Blenderデータ（Blender **5.3.1**）は各実装の `source/` に、再利用部品は
各実装の `addons/` にあり、ゲーム側へは同じ `res://addons/...` の位置へ
コピーします。新しい実装は `implementations/` の下に並べます。

## 比較

実装同士の比較と計測の記録は
[`comparison/`](comparison/WALKERS2_COMPARISON.ja.md) にあります。
再計測用スクリプトは `comparison/compare_locomotion_projects.py` です。

自然な歩行・ジョギングの読み物と参考文献は、版が違うため実装ごとに
残しています。
[procedural版](implementations/procedural/docs/gait_reference.ja.md)と
[captured-motion版](implementations/captured-motion/docs/gait_reference.ja.md)
があります。

## 参考元とライセンス

何が自作で、何がオープン素材由来で、何が参考のみかは実装ごとに違います。
要約は [`THIRD_PARTY.md`](THIRD_PARTY.md)、素材・版・ハッシュの詳細は
各実装の `THIRD_PARTY.md` を参照してください。

| 参考元 | procedural | captured-motion | ライセンス |
|---|---|---|---|
| MakeHuman / MPFB のコア人体・リグ・ウェイト | 人体の土台素材 | 人体の土台素材 | CC0 1.0 |
| Quaternius Universal Animation Library | 参考原本を `source/third_party/` に保持。現行モーションのカーブは新規制作 | 指の静的ポーズのみ | CC0 1.0 |
| 100STYLE Dataset（Mason、Starke、Komura） | 比較のみ。モーションデータは取り込んでいない | 15動作の収録元 | CC BY 4.0 |
| Fukuchiらの公開歩行計測データ | 独立比較の統計のみ | — | CC BY 4.0 |
| Stairs Character（Andicraft） | — | 段差移動の部品、無改変で同梱 | MIT |
| 歩容の文献・映像 | 参考のみ。同梱せずリンク | 参考のみ。同梱せずリンク | 各権利者 |
| Godot / Blender | エンジンと制作ツール | エンジンと制作ツール | MIT / GPL（ツールのみ） |

コードは両実装ともMITです。proceduralのキャラクターとモーションはCC0、
captured-motionは形状がCC0・モーションがCC BY 4.0のため、使うゲームには
`implementations/captured-motion/addons/walkers2/assets/CREDITS.md` の
クレジットを残してください。
