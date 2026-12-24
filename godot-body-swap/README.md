# godot-body-swap

体の最小差し替え実験です。同じ制御・同じクリップ・同じ制御定数のまま、
体だけを3種切り替えて、見た目と動作が同じ実装に揃うかを見ます。

| 体 | 出自 | 身長（実測） | 骨 | クリップの適用方式 |
|---|---|---|---|---|
| `mesh2motion` | Mesh2Motionのマネキン | 約1.83m | 66骨、指あり | ネイティブ（骨名一致） |
| `rocketbox` | Rocketbox成人女性（服・髪込み） | 約1.72m | 80骨、指・顔骨あり | GodotのBoneMapによるリターゲット |
| `rocketbox-facial` | Rocketbox成人女性facial版（シェイプキー26件） | 約1.72m | 80骨、指・顔骨あり | GodotのBoneMapによるリターゲット |
| `mpfb` | MPFB生成の成人女性（服・髪込み） | 約1.62m | 53骨、指あり | 骨名一致で直接適用 |

制御とクリップはgodot-mesh2motion（コミット `68bfd23` 時点）から
移植しました。速度駆動in-place、足IK、方向転換のcombined方式、
しゃがみ・運搬・押す・着座の姿勢状態を含みます。クリップは選別69件
（Quaternius由来16件を含む）です。制御定数は体によらず同じ絶対値で、
歩行0.98・走行2.74・後退1.02・横移動0.80・しゃがみ0.56・運搬0.63・
押す0.20 m/s、加速8.0・減速10.0 m/s²です。身長差を消すスケール統一は
しません。体ごとに合わせるのは原点校正（向き、上下位置、足首高さ、
足裏法線の軸）だけです。

マネキンでの入力再生は、移植元godot-mesh2motionの計測値を再現します
（歩行足滑り中央値0.190 m/s、転換90度0.367秒など）。これを実験条件が
揃っていることの確認としています。

## 起動

```sh
just demo-godot-body-swap      # デモ起動
just check-godot-body-swap     # 3体分の入力再生スモーク
just measure-godot-body-swap   # 3体分の計測をreports/replay-<体>.jsonへ保存
just record-godot-body-swap    # 3体分の代表カットとギャラリーを録画
```

デモではキー1/2/3で体を切り替えます。起動時の体は
`--body=mesh2motion|rocketbox|rocketbox-facial|mpfb` で指定できます。
facial版は表情試行用で、計測と録画の3体比較には含めません。
操作はWASD/矢印キー移動、Shift走行、Spaceジャンプ、F向き固定の切替、
Cしゃがみ、E椅子・箱・押す対象への操作、Tab日常・拡張動作の再生、
I足IK方式、T転換方式、R初期位置です（HUDにも表示します）。

## 構成

- `character/` — 共通制御。`character.gd` の `BODIES` 定数が体ごとの
  設定（体GLB、クリップの置き場、原点校正、骨名）を持ちます。
  `foot_ik_modifier.gd` が足IKと転換時の接地保持を行います。
- `demo/` — 評価コース、入力再生、代表カットとギャラリーの撮影。
- `assets/bodies/` — 体3種とfacial版のGLB。マネキンの外部テクスチャを含みます。
- `assets/animations/` — 骨名一致で適用するクリップ69件。
- `assets/animations_retarget/` — 同じ69件で、Rocketbox体向けに
  BoneMapリターゲットのインポート設定を付けた複製です。
- `assets/metadata.json` — クリップの台帳（用途、ループ、来歴）。
- `assets/*_bone_map.tres` — Rocketbox体とクリップのBoneMap。
- `tools/fix_imports.py` — `.import` 設定の再適用（アニメーションfps
  24固定、BoneMap、埋め込みテクスチャ）。
- `tools/fetch_rocketbox_facial.py`、`tools/convert_rocketbox_facial.py`
  — facial版原本の取得（固定コミット、SHA-256固定）とBlender変換。
- `reports/` — 体ごとの計測結果と要約。
- `previews/` — 体ごとの代表カット録画、ギャラリー録画、側面静止画。
  3体分あるためcrf 32で圧縮し、合計約11MBです。

素材のライセンスと帰属表示は [THIRD_PARTY.md](THIRD_PARTY.md) に
記録しています。計測結果と体の比較は
[reports/summary.md](reports/summary.md) にあります。
