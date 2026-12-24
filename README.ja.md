# Walkers — 人型モデルの実装実験

歩行等の基本的な動作ができる人型モデルを、オープンソースの素材と
ツールに頼りながら、様々な実装パターンで試すプロジェクトです。
ゲーム作りに問題なく使える品質を目標に、日常的な動作を優先します。

**[English → README.md](README.md)** ·
**[素材とライセンスの索引 → THIRD_PARTY.md](THIRD_PARTY.md)**

## 実装一覧

実装はリポジトリ直下に並べ、名前は `<engine>-<主素材または方式>` の
形にします。各実装は自己完結しており、共通の文書は
[`docs/`](docs/evaluation.ja.md) にあります。

| 実装 | 体 | モーション | 制御 | status |
|---|---|---|---|---|
| [`godot-100style/`](godot-100style/README.ja.md) | MakeHuman / MPFB の灰色マネキン（成人男性、約1.78m） | 100STYLE の収録モーション15クリップ | Godot標準のAnimationTree、Root Motion、TwoBoneIK3D | 基準 |

`godot-100style` は Godot **4.8** で `project.godot` を開いて **F5** を
押すとデモが起動します。編集用のBlenderデータ（Blender **5.3.1**）は
実装の `source/` に、再利用部品は `addons/godot_100style/` にあり、
ゲーム側へは同じ `res://addons/godot_100style/` の位置へコピーします。

## 共通の文書

- [評価](docs/evaluation.ja.md) — 共通シナリオ、撮影・計測の規約、動作の範囲
- [自然な歩行と、ゆったりしたジョギングを読む](docs/gait_reference.ja.md) — 歩容の読み物と参考文献
- [規約](docs/conventions.ja.md) — 命名、実装の追加、素材台帳、生成物の扱い

## 参考元とライセンス

何が自作で、何がオープン素材由来で、何が参考のみかは実装ごとに
違います。要約は [`THIRD_PARTY.md`](THIRD_PARTY.md)、素材・版・
ハッシュの詳細は各実装の `THIRD_PARTY.md` を参照してください。

コードはMITです。`godot-100style` のモデル形状はCC0、100STYLE由来の
モーションはCC BY 4.0のため、使うゲームには
`godot-100style/addons/godot_100style/assets/CREDITS.md` のクレジットを
残してください。
