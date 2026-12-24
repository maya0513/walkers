# 素材とライセンス

godot-mpfbの来歴の正本です。全体の索引は
[リポジトリのTHIRD_PARTY.md](../THIRD_PARTY.md) にあります。

コードはMITです。体の形状・服・髪はCC0素材から生成し、
モーションはCC0クリップです。帰属表示は不要です。

| 素材 / ツール | 出所 | 取得日・版 | ライセンス | 同梱 | 商用 | 改変・派生配布 | 帰属 |
|---|---|---|---|---|---|---|---|
| MPFB（生成ツール） | MakeHuman Community、https://github.com/makehumancommunity/mpfb2 | 2026-12-25、2.0.18、commit `d0a32e57a7f915cb2f2b95410e2117648c7bbb7e` | コードGPL-3.0-or-later、バンドル資産CC0 1.0、出力に権利主張なし | コードは同梱しない | 可 | 出力可 | 不要 |
| makehuman_system_assets | https://files.makehumancommunity.org/asset_packs/makehuman_system_assets/makehuman_system_assets_cc0.zip | 2026-12-25、SHA-256 `b542127a8e25547c7c29c19f2d1d2adb9a664c80396ecd694095dbc8028a0107` | CC0 1.0 | 生成物のみ | 可 | 可 | 不要 |
| shirts01 | https://files.makehumancommunity.org/asset_packs/shirts01/shirts01_cc0.zip | 2026-12-25、SHA-256 `a5a723b0e84a109bb190fcfeac7f1de4138d875da3e30fe5b3340eac9f38bcd3` | CC0 1.0 | 生成物のみ | 可 | 可 | 不要 |
| pants01 | https://files.makehumancommunity.org/asset_packs/pants01/pants01_cc0.zip | 2026-12-25、SHA-256 `e4e0ec60db34f279be291a83cfd7b342a7c5cf09bb7676682a5f39f4f6ac4ad9` | CC0 1.0 | 生成物のみ | 可 | 可 | 不要 |
| shoes01 | https://files.makehumancommunity.org/asset_packs/shoes01/shoes01_cc0.zip | 2026-12-25、SHA-256 `ded3f70428505eabbf1f6d7b5f61196a7366ef20757103d276ad0ed336c35ada` | CC0 1.0 | 生成物のみ | 可 | 可 | 不要 |
| hair01 | https://files.makehumancommunity.org/asset_packs/hair01/hair01_cc0.zip | 2026-12-25、SHA-256 `49445d69848a313ec41a9970f6a0fe4bcf925c9f1c6ef40a76f119c2e07940c9` | CC0 1.0 | 生成物のみ | 可 | 可 | 不要 |
| Mesh2Motionクリップ36件 | Scott Petrovic、https://github.com/Mesh2Motion/mesh2motion-app | 2026-12-25、commit `342da14956893dab0d2a4687588c2ce09f423e01` | CC0 1.0（アート素材） | 可 | 可 | 可 | 不要 |
| Blender 5.3.1 / Godot 4.8 | Blender Foundation / Godot Engine | システム導入 | GPL / MIT（ツールのみ） | 同梱しない | 可 | — | 不要 |

素材パックはCC0と確認できたものだけを `tools/packs.json` の
許可リストに載せています。CC-BYパックは使っていません。
Mesh2MotionクリップはQuaternius由来タグとモーションキャプチャ由来
タグのものを除外して選別しています。

加工内容: 体は `tools/recipes.json` のマクロ値で生成し、
game_engineリグを付与してglTFへ書き出した後、マテリアルの
alphaMode修正、テクスチャ縮小とJPEG化、ウェイト正規化を
行っています。クリップはmeshopt圧縮を解凍しています。
完成アセットのハッシュは `assets/manifest.json` にあります。
