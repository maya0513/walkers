# 素材とライセンス

この実装の素材の来歴です。全体の索引は
[リポジトリのTHIRD_PARTY.md](../THIRD_PARTY.md) にあります。

## Mesh2Motion

| 項目 | 内容 |
|---|---|
| 出所 | Mesh2Motion（Scott Petrovic） |
| 取得日・版 | 2026-12-24、commit `342da14956893dab0d2a4687588c2ce09f423e01` で固定 |
| URL | https://github.com/Mesh2Motion/mesh2motion-app |
| ライセンス | アート素材（モデル、リグ、アニメーション）はCC0 1.0 Universal。全文は [assets/LICENSE-CC0.md](assets/LICENSE-CC0.md)。コードはMITだが同梱していない |
| 同梱可否 | 可。モデル1件と選別クリップ53件を同梱 |
| 商用可否 | 可 |
| 改変・派生配布の可否 | 可 |
| ツールと出力の別 | 上流のコードは実行していない。取得物からはGLB素材、manifest、ライセンス文面だけを取り出した |
| 帰属表示の要否 | 不要 |
| 改変内容 | アニメーションGLBのEXT_meshopt_compressionをglTF-Transformで解凍し、拡張を外して書き戻した。クリップの内容自体は変更していない |
| ハッシュ | 原本と完成アセットのSHA-256は [assets/metadata.json](assets/metadata.json) に記録 |

選別の内訳と除外の理由は `tools/selection.json` にあります。

- Quaternius由来とタグ付けされたクリップ87件は同梱していません。
  Mesh2Motion側はアート素材すべてをCC0と明示していますが、Quaterniusの
  ライセンスページは素材そのものの再配布を禁じるQAL v1.0
  （2026-08-28更新）を掲げており、Universal Animation Libraryの
  パックページのCC0表示と矛盾します。原典の裏付けが取れるまで
  公開リポジトリへは置きません
- モーションキャプチャ由来とタグ付けされた16件は、出自が確認できない
  ため同梱していません
- 体のバリエーション29件も出自が確認できないため使っていません。
  基本モデルのみを使います

## 変換ツール

| 項目 | 内容 |
|---|---|
| 出所 | glTF-Transform（Don McCurdy）、meshoptimizer（Arseny Kapoulkine） |
| 版 | @gltf-transform/core・extensions 4.5.1、meshoptimizer 1.3.0。`tools/package-lock.json` で固定 |
| ライセンス | MIT |
| 使い方 | 変換時のみ。配布物へコードは含めない。Nodeは `mise.toml` で24.21.0に固定 |

## Godot

Godot Engine 4.8（MIT）を実行エンジンとして使います。バイナリは
同梱していません。
