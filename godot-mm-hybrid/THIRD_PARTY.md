# 素材台帳（godot-mm-hybrid）

移動モーション、体、日常動作クリップの出自とライセンスです。
素材はgodot-motion-matchingとgodot-body-swapで使っている
完成アセットをそのまま同梱しています。取得・変換の手順は
各実装の台帳にあります。

## 移動モーション（ACCAD Female1）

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
| ツールと出力の別 | 変換ツールは自作（Python標準ライブラリのみ、`tools/convert.py`）。出力はACCAD素材の派生物 |
| 帰属表示の要否 | 必須。「Motion data: Open Motion Project by ACCAD/The Ohio State University, licensed under CC BY 3.0. Changes were made.」 |
| 改変内容 | 移動系40クリップを選別。座標変換、仮想rootの平滑化と正規化、左右反転版の生成、特徴量の付加。実行時にACCAD骨格からRocketbox骨格へリターゲットする |
| ハッシュ | 原本zip SHA-256 `84543297a24fe9900449675837b5b7758c5208d0f56b699d10a3eb362a46530a`。`assets/database.bin` SHA-256 `4702e08ad1da854a1ba199d42dcd4187b46fbd888c91c9c1bc9261822a4235e2` |

再取得は `python3 tools/fetch_assets.py`、変換は
`python3 tools/convert.py`。取得物は `.cache/` に置き、
コミットしません。

## 体（Rocketbox成人女性）

| 項目 | 内容 |
|---|---|
| ファイル | `assets/bodies/rocketbox-female.glb`（Female_Adult_07） |
| 出所 | Microsoft Rocketbox。Blenderで変換し、テクスチャを埋め込み・縮小した完成GLB |
| ライセンス | MIT。ライセンス文は `assets/LICENSE-rocketbox-MIT.md`（Copyright (c) 2020 Microsoft）を同梱 |
| 同梱可否 | 可 |
| 商用可否 | 可 |
| 改変・派生配布の可否 | 可 |
| 帰属表示の要否 | 必須（著作権表示とライセンス文の同梱） |
| ハッシュ | SHA-256 `293ada9e5ae6e6550929c94ecd4b52528308fe2331df7f77614004b905256276` |

BoneMapは `assets/rocketbox_body_bone_map.tres`（体側）と
`assets/clip_bone_map.tres`（クリップ側）です。

## 日常動作クリップ12件

`assets/animations/` の12件はMesh2Motionの手付けクリップ選別で、
うち着座・しゃがみ・運搬・押す・拾うはQuaternius Universal
Animation Library由来（原典のStandard版収録を確認済み）です。
来歴は「Animations by Quaternius (Universal Animation Library),
CC0 1.0」です。CC0のライセンス文は `assets/LICENSE-CC0.md` を
同梱しています。

| ファイル | 役割 | SHA-256 |
|---|---|---|
| `idle-subtle.glb` | 待機 | `28a4902f1e884fc73231c481de64e5c5b4045ab355658c762974a3420df3964d` |
| `walk-female.glb` | 歩行（状態機械対照） | `491b4d0e722dd15a176501aad3b8fed7eed88201b19c59002a4f03e1e8121d22` |
| `run-female.glb` | 走行（状態機械対照） | `60620a7bfb6561114d814e5cc67e776002352e61cb03339310e40be029d8b4d6` |
| `crouch-idle.glb` | しゃがみ待機 | `e7d712606bd9a8348e1dfb04c3251f118c324e0b76191dbd3443839843bb6af2` |
| `crouch-walk.glb` | しゃがみ移動 | `acac6b2d8eabe6c68c3d006f6d12d24e858980ffd7e6083e1cdb825680493856` |
| `sitting-enter.glb` | 椅子に座る遷移 | `08bd73c499041c03eb2e81fff6d890499632dc1662d95ebe55e9f3b1b737b5bb` |
| `sitting-exit.glb` | 椅子から立つ遷移 | `3f1321de66739eab30a8147a0ccdc5f07a1d96fddc09ec17f35158079c9f053d` |
| `sitting-idle.glb` | 椅子に座る待機 | `7c509c1096c7e2fc2f31a083300c505239e643fdc4d14c8f601be5bb4ba5abba` |
| `sitting-talking.glb` | 座って話す | `7f39f93d69f7ae2d712ae5e90dc5dd40a1a4fc0d1de95afad6fdef1a98264c1e` |
| `push.glb` | 押す | `5ada41b1d9d3a1d33abc729a5ca804b89b41b90ed906713d93d55cc378063764` |
| `walk-carry.glb` | 運搬歩行 | `841217515e095f8b269857b173428a0f240db46b9c20851264d58ae334ad80b5` |
| `pickup-table.glb` | 台から拾う | `5f452bcab1c28ba54d341161138fcfd61de4baee4d0fb6dd1b5aedc7c4f870fe` |

| 対象 | ライセンス | 同梱 | 商用 | 改変・派生配布 | 帰属表示 |
|---|---|---|---|---|---|
| クリップ12件（Quaternius由来を含む） | CC0 1.0 | 可 | 可 | 可 | 不要（来歴は上記のとおり記録） |

## 制御コード

`character/` と `demo/` は自作で、モーションマッチングの検索・
慣性化はgodot-motion-matching、日常動作の姿勢状態と体専用調整の
考え方はgodot-body-swapから引き継いでいます。コードの
ライセンスはリポジトリ全体と同じMITです。
