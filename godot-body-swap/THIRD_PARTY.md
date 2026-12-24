# 素材台帳（godot-body-swap）

体3種と表情試行用のfacial版1体、クリップ69件の出自とライセンスです。体は各実装で使っている
完成GLBをそのまま同梱しています。取得・生成の手順は各実装の台帳に
あります。

## 体

| ファイル | 出自 | ライセンス | 同梱 | 商用 | 改変・派生配布 | 帰属表示 |
|---|---|---|---|---|---|---|
| `assets/bodies/mesh2motion.glb` ほか外部テクスチャ1件 | Mesh2Motion（`Mesh2Motion/mesh2motion-app`、固定コミット `342da14956893dab0d2a4687588c2ce09f423e01`）の人間マネキン | CC0 1.0（アート素材） | 可 | 可 | 可 | 不要 |
| `assets/bodies/rocketbox-female.glb` | Microsoft Rocketboxの成人女性（Female_Adult_07）。Blenderで変換し、テクスチャを埋め込み・縮小した完成GLB | MIT | 可 | 可 | 可 | 必須（著作権表示とライセンス文の同梱） |
| `assets/bodies/rocketbox-female-facial.glb` | Microsoft Rocketboxの成人女性facial版（Female_Adult_07_facial）。Blenderで変換し、シェイプキーは表情試行で使う26件に絞った完成GLB | MIT | 可 | 可 | 可 | 必須（著作権表示とライセンス文の同梱） |
| `assets/bodies/mpfb-female.glb` | MPFB（MakeHuman系）でCC0パックのみを使って生成した成人女性。テクスチャ縮小済み | CC0 1.0（生成物） | 可 | 可 | 可 | 不要 |

- マネキンのSHA-256は
  `bce15f56f0ca4daf4e085337b2412116ab18d3165cb51ea672d1cb9f1194b37f`
  で、`assets/metadata.json` の記録と一致します。
- Rocketbox体のSHA-256は
  `293ada9e5ae6e6550929c94ecd4b52528308fe2331df7f77614004b905256276`
  です。ライセンス文は `assets/LICENSE-rocketbox-MIT.md`
  （Copyright (c) 2020 Microsoft）を同梱しています。
- Rocketbox facial版は2026-12-25に、固定コミット
  `0943055db6ec570bcef9f2c8b41c9e5467c808f9` の
  `Assets/Avatars/Adults/Female_Adult_07/Export/Female_Adult_07_facial.fbx`
  （2,136,864バイト、SHA-256
  `88b359300657ea0efdbb34de7ab804db8b43c58b2dc143c62ed2615e75936fbc`）と
  テクスチャ5件（body/headのcolor・normal、opacity color）を
  取得しました。取得とハッシュ固定は
  `tools/fetch_rocketbox_facial.py`、変換は
  `tools/convert_rocketbox_facial.py` です。原本は同梱せず
  `.cache/rocketbox-facial/` に置きます。完成GLBのSHA-256は
  `c2aaabf0d6c4189abb6309b16b77107829d992ed6a57549951f6adadc759e0d3`
  です。シェイプキーは原本176件（Basis含む）から、ARKit系と母音
  visemeの26件に絞っています。ライセンス文は通常版と同じ
  `assets/LICENSE-rocketbox-MIT.md` です。
- MPFB体のSHA-256は
  `b2cae840c992e25b17923304e1722d62a5ebf8b1bf7b94ec6300de89c645c958`
  です。MPFB本体のコードはGPLv3ですが、同梱しているのは生成物のみで、
  生成物への権利主張はありません。生成レシピはgodot-mpfbの台帳に
  あります。
- CC0のライセンス文は `assets/LICENSE-CC0.md` を同梱しています。

## クリップ

`assets/animations/` の69件はMesh2Motionの手付けクリップ選別です。
うち16件はQuaternius Universal Animation Library由来で、原典の
Standard版収録を確認済みです。来歴は
「Animations by Quaternius (Universal Animation Library), CC0 1.0」
です。対応表は `tools/quaternius_mapping.json`、クリップごとの
台帳（用途、ループ、元ファイルと同梱ファイルのSHA-256）は
`assets/metadata.json` にあります。

| 対象 | ライセンス | 同梱 | 商用 | 改変・派生配布 | 帰属表示 |
|---|---|---|---|---|---|
| クリップ69件（Quaternius由来16件を含む） | CC0 1.0 | 可 | 可 | 可 | 不要（来歴は上記のとおり記録） |

`assets/animations_retarget/` は同じ69件の複製で、Rocketbox体向けに
GodotのBoneMapリターゲットをインポート設定で付けたものです。
ファイル自体は同一で、適用方式だけが違います。BoneMapは
`assets/rocketbox_body_bone_map.tres`（体側）と
`assets/clip_bone_map.tres`（クリップ側）です。

## 制御コード

`character/` と `demo/` はgodot-mesh2motion（コミット `68bfd23`
時点）からの移植で、体差し替え層と体ごとの原点校正を追加しています。
コードのライセンスはリポジトリ全体と同じMITです。
