# 素材台帳

## ACCAD Open Motion Project（Female1）

| 項目 | 内容 |
|---|---|
| 出所 | Open Motion Project by ACCAD / The Ohio State University |
| 取得日・版 | 2026-12-25、Female1 BVH一式 |
| URL | https://accad.osu.edu/research/motion-lab/mocap-system-and-data |
| 取得ファイル | https://accad.osu.edu/sites/accad.osu.edu/files/Female1_bvh.zip |
| ライセンス | Creative Commons Attribution 3.0 Unported（CC BY 3.0） https://creativecommons.org/licenses/by/3.0/ |
| 同梱可否 | 可。変換済みデータベースを同梱し、BVH原本は同梱しない |
| 商用可否 | 可 |
| 改変・派生配布の可否 | 可。変更表示が必要 |
| ツールと出力の別 | 変換ツールは自作（Python標準ライブラリのみ）。出力はACCAD素材の派生物 |
| 帰属表示の要否 | 必須。「Motion data: Open Motion Project by ACCAD/The Ohio State University, licensed under CC BY 3.0. Changes were made.」 |
| 改変内容 | 移動系40クリップを選別。座標変換（cm→m、Godot座標）、仮想rootの平滑化と正規化、左右反転版の生成、特徴量計算用の足位置・速度の付加。骨格と姿勢そのものへのリターゲットはしていない |
| ハッシュ | 原本zip SHA-256 `84543297a24fe9900449675837b5b7758c5208d0f56b699d10a3eb362a46530a`。完成アセット `assets/database.bin` のSHA-256は `assets/database.json` の `database_sha256` に記録 |

ライセンス表示の証拠として、配布ページ（取得日2026-12-24、SHA-256
`a8f666f15471a9ec60490a1bad2e7080a07a3385eb88a01a4af8c534d8880a10`）の末尾に
「Open Motion Project by ACCAD/The Ohio State University is licensed under a
Creative Commons Attribution 3.0 Unported License」と明記され、CC BY 3.0へ
リンクしていることを確認した。zip内にライセンス文面は同梱されていない。

再取得は `python3 tools/fetch_assets.py`、変換は `python3 tools/convert.py`。
取得物は `.cache/` に置き、コミットしない。

## 体（カプセル型マネキン）

ACCADの22骨に合わせてコードで手続き生成した自作形状。外部素材は使っていない。

## 既製モーションマッチング実装の調査

GuilhermeGSousa/godot-motion-matching（MIT、Godot 4.4向けGDExtension）は
試行の土台候補として調査したが、採用していない。コードとデモ資産は
このリポジトリに取り込んでいない。自前実装を採用した理由は
[README](README.md) に書く。
