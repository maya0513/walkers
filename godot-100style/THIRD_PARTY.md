# 素材とライセンス

godot-100styleの素材の出所、版、加工内容、ライセンスです。
全体の索引は[リポジトリのTHIRD_PARTY.md](../THIRD_PARTY.md)、
実装一覧は[README.md](../README.md)にあります。
対象バージョンはGodot 4.8、Blender 5.3.1です。

コードは[MIT](LICENSE)、モデルの形状とウェイトはCC0、
100STYLE由来の15動作はCC BY 4.0です。完成GLBを使う場合も、
モーションの作者、配布元、ライセンス、加工表示を残してください。
[そのまま使えるクレジット](character/assets/CREDITS.md)と
ライセンス全文を同梱しています。

| 素材 / ツール | 作者・公式配布元 | 固定版 | 使用・加工 | ライセンス |
|---|---|---|---|---|
| MPFB / MakeHumanコア人体・GameEngineリグ・ウェイト | [MakeHuman Community](https://static.makehumancommunity.org/about/license.html) / [MPFB](https://github.com/makehumancommunity/mpfb2) | MPFB 2.0.18、`d0a32e57a7f915cb2f2b95410e2117648c7bbb7e` | 男性成人、中間筋量・体重、身長1.78m、胸筋減少25%、Mirror / Symmetrize、補助形状除去、4影響、灰色材質 | コア素材CC0。制作アドオンのコードはGPL、通常利用には不要 |
| 100STYLE Dataset | [Ian Mason、Sebastian Starke、Taku Komura](https://www.ianxmason.com/100style/) / [Zenodo](https://zenodo.org/records/8127870) | 2026-10-23時点の固定スナップショット、5個のBVHをSHA-256で固定 | Neutral_ID/FW/FRの9区間を使用。標準リターゲット、鏡像、半周期平均、端点接続、前進Root、足高補正、90度と180度の旋回区間の選定、元の周期の保持、計15動作へ60fpsベイク | CC BY 4.0 |
| Universal Animation Library Standard | [Quaternius](https://quaternius.itch.io/universal-animation-library) | Standard v3.0、ミラー固定コミット `fab331eff1cb9c552c60399ea10186ef675cd460` | Idleの0.4秒から指だけの静的リラックス姿勢。歩行・ジョグは使用しない | CC0 |
| Blender | [Blender Foundation](https://www.blender.org/) | 5.3.1 | BVH/glTF標準入出力、Mirror、Armature Symmetrize、Copy/Paste Pose Flipped、標準Quaternion補間、編集用Action保存 | GPL、制作時のみ |
| Godot | [Godot Engine](https://godotengine.org/) | 4.8 stable | AnimationTreeによる速度ブレンド、Root Motion抽出、CharacterBody3D | MIT |

## 原本とハッシュ

- 完成GLB `character/assets/gray_humanoid.glb` のSHA-256は
  `fb0a4c16a0c4363d755e3fd75d20bd2fe1ab2f72c4732f5fb41f3da3f7f35f0d` です
- [素材台帳JSON](source/third_party/manifest.json) — 公式配布元、取得URL、版・コミット、SHA-256
- [100STYLE原本の一覧](source/third_party/100style/manifest.json) — ファイルごとのURLとSHA-256
- [切出し記録](source/mocap_selection.json) — 元BVHのフレーム、位相の移動、基準姿勢補正、Root軌跡

原本のBVH、Quaterniusの使用ファイルとライセンス、MPFBのライセンスは
`source/third_party/` にあります。編集用Blenderデータは
`source/character.blend` と `source/body.blend` です。

## クレジット例

> Motion: The 100STYLE Dataset — Ian Mason, Sebastian Starke, Taku Komura. https://www.ianxmason.com/100style/ — CC BY 4.0, https://creativecommons.org/licenses/by/4.0/ . Retargeted, mirrored, blended, root-motion prepared, foot-height adjusted and baked for godot-100style.

CC BYの帰属表示は、原作者が本製品やゲームを推奨しているように
見せない形で使用してください。
