# 素材とライセンスの索引

ライセンスと来歴の正本は各実装の `THIRD_PARTY.md` です。このファイルは
その索引であり、条件をここで変更するものではありません。全体の説明は
[README.ja.md](README.ja.md) / [README.md](README.md) を参照してください。

## 実装ごとの要約

| 実装 | コード | モデル・アセット | モーション | 詳細 |
|---|---|---|---|---|
| [`godot-100style/`](godot-100style/README.ja.md) | MIT | CC0 1.0 Universal（形状・ウェイト） | CC BY 4.0（100STYLE由来、クレジット必須） | [godot-100style/THIRD_PARTY.md](godot-100style/THIRD_PARTY.md) |

## 参考元の一覧

| 参考元 | 使っている場所 | 使い方 | ライセンス |
|---|---|---|---|
| [MakeHuman / MPFB](https://static.makehumancommunity.org/about/license.html) コア人体・GameEngineリグ・ウェイト | godot-100style | 人体の土台素材として加工。MPFB本体のGPLコードは同梱していない | CC0 1.0 |
| [100STYLE Dataset](https://www.ianxmason.com/100style/)（Ian Mason、Sebastian Starke、Taku Komura） | godot-100style | 15動作の収録元。リターゲット・鏡像・半周期平均などの加工あり | CC BY 4.0 |
| [Quaternius Universal Animation Library](https://quaternius.com/packs/universalanimationlibrary.html) | godot-100style | 指の静的ポーズのみ | CC0 1.0 |
| [Stairs Character](https://github.com/Andicraft/stairs-character)（Andrea Jörgensen / Andicraft） | godot-100style | 段差移動の部品。原ファイルは無改変で同梱 | MIT |
| Fukuchiらの公開歩行・走行計測データ（[Figshare](https://doi.org/10.6084/m9.figshare.5722711)） | docs | [歩容の読み物](docs/gait_reference.ja.md)の独立集計の統計のみ。波形の配布やモーションへの取り込みはしていない | CC BY 4.0 |
| 歩容の研究論文・運動指導資料・映像 | docs、godot-100style | 観察と説明のための参考。同梱せず、[docs/gait_reference.ja.md](docs/gait_reference.ja.md) からリンク | 各権利者 |
| [Godot Engine](https://godotengine.org/) 4.8 / [Blender](https://www.blender.org/) 5.3.1 | godot-100style | 実行エンジンと制作ツール。配布物へバイナリは含めない | MIT / GPL（ツールのみ） |

`docs/images/` の模式図は新規制作で、CC0 1.0 です。取得した原本、
固定した版・コミット、SHA-256、加工内容は各実装の
`source/third_party/manifest.json` と `THIRD_PARTY.md` に記録しています。
