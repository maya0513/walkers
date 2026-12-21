# 素材とライセンスの索引

ライセンスと来歴の正本は各実装の `THIRD_PARTY.md` です。このファイルは
その索引であり、条件をここで変更するものではありません。全体の説明は
[README.ja.md](README.ja.md) / [README.md](README.md) を参照してください。

## 実装ごとの要約

| 実装 | コード | モデル・アセット | モーション | 詳細 |
|---|---|---|---|---|
| `implementations/procedural/`（旧 `walkers`） | MIT | CC0 1.0 Universal | CC0 1.0 Universal（制作アニメーション） | [procedural/THIRD_PARTY.md](implementations/procedural/THIRD_PARTY.md) |
| `implementations/captured-motion/`（旧 `walkers2`） | MIT | CC0（形状・ウェイト） | CC BY 4.0（100STYLE由来、クレジット必須） | [captured-motion/THIRD_PARTY.md](implementations/captured-motion/THIRD_PARTY.md) |

## 参考元の一覧

| 参考元 | 使っている実装 | 使い方 | ライセンス |
|---|---|---|---|
| [MakeHuman / MPFB](https://static.makehumancommunity.org/about/license.html) コア人体・GameEngineリグ・ウェイト・体型ターゲット | 両方 | 人体の土台素材として加工。MPFB本体のGPLコードは同梱していない | CC0 1.0 |
| [Quaternius Universal Animation Library](https://quaternius.com/packs/universalanimationlibrary.html) | 両方 | proceduralでは比較・編集の参考原本を保持し、現行カーブは新規制作。captured-motionでは指の静的ポーズのみ | CC0 1.0 |
| [100STYLE Dataset](https://www.ianxmason.com/100style/)（Ian Mason、Sebastian Starke、Taku Komura） | captured-motion | 15動作の収録元。リターゲット・鏡像・半周期平均などの加工あり。proceduralへは取り込んでいない | CC BY 4.0 |
| Fukuchiらの公開歩行・走行計測データ（[Figshare](https://doi.org/10.6084/m9.figshare.5722711)） | procedural | 独立比較の統計のみ。波形の配布やモーションへの取り込みはしていない | CC BY 4.0 |
| [Stairs Character](https://github.com/Andicraft/stairs-character)（Andrea Jörgensen / Andicraft） | captured-motion | 段差移動の部品。原ファイルは無改変で同梱 | MIT |
| 歩容の研究論文・運動指導資料・映像 | 両方 | 観察と説明のための参考。同梱せず、各実装の `docs/gait_reference.ja.md` からリンク | 各権利者 |
| [Godot Engine](https://godotengine.org/) 4.8 / [Blender](https://www.blender.org/) 5.3.1 | 両方 | 実行エンジンと制作ツール。配布物へバイナリは含めない | MIT / GPL（ツールのみ） |

取得した原本、固定した版・コミット、SHA-256、加工内容は各実装の
`source/third_party/manifest.json` と `THIRD_PARTY.md` に記録しています。
