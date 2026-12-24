# 素材台帳（godot-accad）

## ACCAD Open Motion Project（モーション）

| 項目 | 内容 |
|---|---|
| 出所 | ACCAD / The Ohio State University、Open Motion Project |
| 取得日・版 | 2026-12-25、Female1 の BVH 一式 |
| URL | 配布ページ https://accad.osu.edu/research/motion-lab/mocap-system-and-data 、素材 https://accad.osu.edu/sites/accad.osu.edu/files/Female1_bvh.zip |
| ライセンス | CC BY 3.0（配布ページ末尾に「Open Motion Project by ACCAD/The Ohio State University is licensed under a Creative Commons Attribution 3.0 Unported License」と明記）。全文 https://creativecommons.org/licenses/by/3.0/ |
| 同梱可否 | 可。変換後のクリップを `assets/character.glb` と `assets/clips.json` に同梱 |
| 商用可否 | 可 |
| 改変・派生配布の可否 | 可。変更した旨の表示が必要 |
| ツールと出力の別 | 該当なし |
| 帰属表示の要否 | 必須。クレジット文: 「Open Motion Project by ACCAD / The Ohio State University, CC BY 3.0。トリム、in-place化、座標変換などの変更を加えています」 |
| 改変内容 | 42クリップを選別し、区間をトリム。単位を cm から m へ、座標を Godot の向きへ変換。全クリップを in-place 化し、骨盤の水平移動と向きの変化を root 軌跡として分離。しゃがみから立つ動作は、しゃがむクリップの逆再生 |
| ハッシュ | 配布ページ SHA-256 `a8f666f15471a9ec60490a1bad2e7080a07a3385eb88a01a4af8c534d8880a10`、Female1_bvh.zip（5,171,377バイト）SHA-256 `84543297a24fe9900449675837b5b7758c5208d0f56b699d10a3eb362a46530a`、完成アセット character.glb SHA-256 `4150aee59e8273528ba2b11d6cf308c5a0b233d87b2a6837d1dd245ce8debe3a`、clips.json SHA-256 `2c0ddeef0e5290b5b42599e04a811396a1c818eea48af1a64fdcf48d017ad9d5` |

原本の BVH は同梱せず、`tools/fetch_assets.py` で再取得します
（取得物は `.cache/`、ハッシュ不一致で失敗します）。
Male1・Male2 の一式は使っていません。

## 体メッシュ（自作）

| 項目 | 内容 |
|---|---|
| 出所 | この実装の `tools/convert.py` が手続き生成 |
| ライセンス | コードと同じ MIT。ACCAD の22骨の寸法に合わせたカプセル型マネキンで、素材由来の形状は含まない |
| 同梱可否 | 可 |
| 商用可否 | 可 |
| 改変・派生配布の可否 | 可 |
| 帰属表示の要否 | 不要 |

## ツール

Godot 4.8（MIT）と Python 標準ライブラリのみを使います。
BVH の変換は Blender を経由せず、標準ライブラリのスクリプトで行います。
