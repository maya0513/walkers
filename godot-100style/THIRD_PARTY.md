# 素材・ツール・ライセンス

godot-100style実装の来歴の正本です。全体の索引は[リポジトリのTHIRD_PARTY.md](../THIRD_PARTY.md)、実装一覧は[README.ja.md](../README.ja.md)を参照してください。対象バージョンはGodot 4.8 / Blender 5.3.1です。

コードは[MIT](LICENSE)、モデルの形状・ウェイトはCC0、100STYLE由来の15動作はCC BY 4.0です。CC0のモデルへCC BYの動作を収録しているため、完成GLBを利用する場合もモーションの作者・配布元・ライセンス・加工表示を残してください。[そのまま使えるクレジット](addons/godot_100style/assets/CREDITS.md)とライセンス全文を同梱しています。

| 素材 / ツール | 作者・公式配布元 | 固定版 | 今回の使用・加工 | ライセンス |
|---|---|---|---|---|
| MPFB / MakeHumanコア人体・GameEngineリグ・ウェイト | [MakeHuman Community](https://static.makehumancommunity.org/about/license.html) / [MPFB](https://github.com/makehumancommunity/mpfb2) | MPFB 2.0.18、`d0a32e57a7f915cb2f2b95410e2117648c7bbb7e` | 男性成人、中間筋量・体重、身長1.78m、胸筋減少25%、Mirror / Symmetrize、補助形状除去、4影響、灰色材質 | **コア素材CC0**。制作アドオンのコードはGPL、通常利用には不要 |
| 100STYLE Dataset | [Ian Mason, Sebastian Starke, Taku Komura](https://www.ianxmason.com/100style/) / [Zenodo](https://zenodo.org/records/8127870) | 2026-10-23時点の固定スナップショット、5個のBVHをSHA-256で固定 | 最終版はNeutral_ID/FW/FRの9区間を使用。標準リターゲット、鏡像・半周期平均・端点接続・前進Root・足高補正、90度と独立した180度収録の選定・元周期の保持、校正腕上げの除外・Walkの腕周期を旋回へ接続して計15動作へ60fpsベイク。TR1とProud_FWは選定記録のみ | **CC BY 4.0** |
| Universal Animation Library Standard | [Quaternius](https://quaternius.itch.io/universal-animation-library) | Standard v3.0、ミラー固定コミット `fab331eff1cb9c552c60399ea10186ef675cd460` | Idleの0.4秒から**指だけの静的リラックス姿勢**。歩行・ジョグは使用しない | **CC0** |
| Stairs Character | [Andrea Jörgensen / Andicraft](https://github.com/Andicraft/stairs-character) | `5403d02f6b64b49a1d1bd7af11dd51a6edfc9e6c` | 原ファイルは無改変。継承側にJoltのスイープ開始位置・最低先読み補正 | **MIT**、[同梱全文](addons/godot_100style/third_party/stairs_character/LICENSE) |
| Blender | [Blender Foundation](https://www.blender.org/) | 5.3.1 | BVH/glTF標準入出力、Mirror、Armature Symmetrize、Copy/Paste Pose Flipped、標準Quaternion補間、編集用Action保存 | GPL、制作時のみ |
| Godot | [Godot Engine](https://godotengine.org/) | 4.8 stable | 標準Humanoidリターゲット、AnimationTree、Root Motion、TwoBoneIK3D、CopyTransformModifier3D、内蔵Jolt、SpringArm3D | MIT / 同梱依存のライセンスはGodot配布物を参照 |
| FFmpeg | [FFmpeg](https://ffmpeg.org/) | 8.1.2（確認画像の制作環境） | GIFと確認動画の符号化。ゲーム実行には不要 | 制作ツール。バイナリーは本配布物へ含めない |

購入素材は使用していません。KayKit、旧14動作の完成データ、旧動画・画像・ZIPは今回の配布物へ含めていません。

## 原本とハッシュ

- [素材台帳JSON](source/third_party/manifest.json)：公式配布元、実際の取得URL、版・コミット、SHA-256。
- [100STYLE原本の一覧](source/third_party/100style/manifest.json)：ファイルごとのURLとSHA-256。
- [切出し記録](source/mocap_selection.json)：元BVHの0始まりフレーム、位相の移動、基準姿勢補正、Root軌跡。
- [完成アセット台帳](addons/godot_100style/assets/asset_manifest.json)：上記情報、人体設定、完成GLB・接地JSONのハッシュ。
- 配布ディレクトリの `SHA256SUMS.txt`：ZIP・GLB・Blenderなどの照合用。作業プロジェクトでは `dist/SHA256SUMS.txt` に生成します。

原本のBVH、Quaterniusの使用ファイルと配布時の説明・ライセンス、MPFBのライセンスを `source/third_party/` に保存しています。MPFBアドオン本体は固定URLから制作キャッシュへ取得します。[再生成手順](docs/rebuild.md)を参照してください。データ取得方法と版・ハッシュの記録、資料・ギャラリーの配置は同リポジトリの `implementations/procedural/`（旧 `maya0513/walkers`）を参考にしています。独自歩容生成コードは取り込んでいません。

## ゲームのクレジット例

> Motion: The 100STYLE Dataset — Ian Mason, Sebastian Starke, Taku Komura. https://www.ianxmason.com/100style/ — CC BY 4.0, https://creativecommons.org/licenses/by/4.0/ . Retargeted, mirrored, blended, root-motion prepared, foot-height adjusted and baked for godot-100style.

モデル自体へのCC0表記も同梱クレジットに残してあります。CC BYの帰属表示は、原作者が本製品やゲームを推奨しているように見せない形で使用してください。
