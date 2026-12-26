# godot-body-swap

同じ制御・同じクリップのまま体だけを3種切り替える、体の最小差し替え実験です。

| 体 | 出自 | 身長（実測） | 骨 | クリップの適用方式 |
|---|---|---|---|---|
| `mesh2motion` | Mesh2Motionのマネキン | 約1.83m | 66骨、指あり | ネイティブ（骨名一致） |
| `rocketbox` | Rocketbox成人女性（服・髪込み） | 約1.72m | 80骨、指・顔骨あり | GodotのBoneMapによるリターゲット |
| `rocketbox-facial` | Rocketbox成人女性facial版（シェイプキー26件） | 約1.72m | 80骨、指・顔骨あり | GodotのBoneMapによるリターゲット |
| `mpfb` | MPFB生成の成人女性（服・髪込み） | 約1.62m | 53骨、指あり | 骨名一致で直接適用＋静止姿勢差補正 |

制御とクリップはgodot-mesh2motion（コミット `37ff03f` 時点）から
移植しました。速度駆動in-place、足IK、方向転換のcombined方式、
しゃがみ・運搬・押す・着座の姿勢状態を含みます。クリップは選別69件
（Quaternius由来16件を含む）です。制御定数は体によらず同じ絶対値で、
歩行0.98・走行2.74・後退1.02・横移動0.80・しゃがみ0.56・運搬0.63・
押す0.20 m/s、加速8.0・減速10.0 m/s²です。身長差を消すスケール統一は
しません。体ごとに合わせるのは原点校正（向き、上下位置、足首高さ、
足裏法線の軸）と、rocketbox体の体専用調整（後述）です。
rocketbox体の歩行足滑り中央値は補正後0.207 m/sで、マネキンの
0.190 m/sと同水準です（走行は0.875対0.579 m/s）。移動速度
倍率はスイープの結果、採用していません。計測と比較は
[reports/summary.md](reports/summary.md) にあります。

マネキンでの入力再生は移植元の計測値を再現し、実験条件が
揃っていることを確認しています。

## プレビューと動作

![godot-body-swap mesh2motion 歩行](previews/godot-body-swap-mesh2motion-walk-side.gif)
![godot-body-swap rocketbox 歩行](previews/godot-body-swap-rocketbox-walk-side.gif)
![godot-body-swap mpfb 歩行](previews/godot-body-swap-mpfb-walk-side.gif)

左からmesh2motionマネキン、rocketbox成人女性、mpfb生成成人女性です。

![godot-body-swap mesh2motion コンタクトシート](previews/godot-body-swap-mesh2motion-contact.png)

![godot-body-swap rocketbox コンタクトシート](previews/godot-body-swap-rocketbox-contact.png)

![godot-body-swap mpfb コンタクトシート](previews/godot-body-swap-mpfb-contact.png)

### 動作一覧

第1〜3層ほぼ対応です。

- クリップはあるが未実装: 横になる起きる、引く
- 対応（ギャラリー再生）: しゃがみ、座る立つ、拾う、運ぶ、押す、話す待機
- 対応（Tab再生）: ジェスチャ、這う、泳ぐ、登り、投げる、蹴る、踊る
- 対応（反応レイヤー録画）: 転倒起き上がり

「対応」はデモで再生できることを指し、状態機械への統合とは限りません。
Tab再生（日常・拡張動作のクリップ56件の単発再生）はその場再生で、小道具や
移動とは統合されていません。横になる起きるは遷移クリップが無く、引くは手の位置合わせと小道具の着脱がありません。
体ごとの品質差は [reports/summary.md](reports/summary.md) にあります。

### 映像

代表カット（mesh2motion）: [正面](previews/godot-body-swap-mesh2motion-front-1x.mp4) [正面0.5倍速](previews/godot-body-swap-mesh2motion-front-0.5x.mp4) [側面](previews/godot-body-swap-mesh2motion-side-1x.mp4) [側面0.5倍速](previews/godot-body-swap-mesh2motion-side-0.5x.mp4) [斜め](previews/godot-body-swap-mesh2motion-diag-1x.mp4) [斜め0.5倍速](previews/godot-body-swap-mesh2motion-diag-0.5x.mp4)
代表カット（rocketbox）: [正面](previews/godot-body-swap-rocketbox-front-1x.mp4) [正面0.5倍速](previews/godot-body-swap-rocketbox-front-0.5x.mp4) [側面](previews/godot-body-swap-rocketbox-side-1x.mp4) [側面0.5倍速](previews/godot-body-swap-rocketbox-side-0.5x.mp4) [斜め](previews/godot-body-swap-rocketbox-diag-1x.mp4) [斜め0.5倍速](previews/godot-body-swap-rocketbox-diag-0.5x.mp4)
代表カット（mpfb）: [正面](previews/godot-body-swap-mpfb-front-1x.mp4) [正面0.5倍速](previews/godot-body-swap-mpfb-front-0.5x.mp4) [側面](previews/godot-body-swap-mpfb-side-1x.mp4) [側面0.5倍速](previews/godot-body-swap-mpfb-side-0.5x.mp4) [斜め](previews/godot-body-swap-mpfb-diag-1x.mp4) [斜め0.5倍速](previews/godot-body-swap-mpfb-diag-0.5x.mp4)
ギャラリー（mesh2motion）: [33.5秒・9動作](previews/godot-body-swap-mesh2motion-gallery-diag-1x.mp4)
ギャラリー（rocketbox）: [33.5秒・9動作](previews/godot-body-swap-rocketbox-gallery-diag-1x.mp4)
ギャラリー（mpfb）: [33.5秒・9動作](previews/godot-body-swap-mpfb-gallery-diag-1x.mp4)

ギャラリーの9動作はしゃがみ移動、拾う、運搬歩行、置く、座る、座って話す、
立つ、押す、話す待機です（補助区間を除きます）。

## 起動

```sh
just demo-godot-body-swap      # デモ起動
just check-godot-body-swap     # 3体分の入力再生スモーク
just measure-godot-body-swap   # 3体分の計測をreports/replay-<体>.jsonへ保存
just record-godot-body-swap    # 3体分の代表カットとギャラリーを録画
just record-godot-body-swap-secondary  # 二次モーションのON/OFF録画
just measure-godot-body-swap-secondary # 二次モーションシナリオの計測
```

デモではキー1/2/3/4で体を切り替えます（4はfacial版）。起動時の体は
`--body=mesh2motion|rocketbox|rocketbox-facial|mpfb` で指定できます。
facial版は表情試行用で、計測と録画の3体比較には含めません。
操作はWASD/矢印キー移動、Shift走行、Spaceジャンプ、F向き固定の切替、
Cしゃがみ、E椅子・箱・押す対象への操作、Tab日常・拡張動作の再生、
I足IK方式、T転換方式、G視線、H手IK、J表情のON/OFF、R初期位置です
（HUDにも表示します）。

## 構成

- `character/` — 共通制御。`character.gd` の `BODIES` 定数が体ごとの
  設定（体GLB、クリップの置き場、原点校正、骨名）を持ちます。足IKと
  転換時の接地保持、二次モーション（視線、手IK、指ポーズ、表情）も
  ここにあります。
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
- `previews/` — 体ごとの代表カット録画、ギャラリー録画、側面静止画と、
  二次モーションのON/OFF録画、表情の近距離録画。3体分あるため
  crf 32〜34で圧縮し、合計約17MBです（共通規約の12MB目安を超えます）。
  代表カットとギャラリーの撮影距離は規約の0.7倍です。

## 二次モーション

視線・手IK・指ポーズ・表情の最小試行です。Godot標準の
LookAtModifier3D（首・頭・眼球）とTwoBoneIK3D（両腕）を使い、体ごとの
骨名の違いは役割プロファイルで吸収します。各機能は個別にON/OFFでき、
通常起動では有効、入力再生と代表カット・ギャラリー録画では既定で
無効です。`--secondary=on|off` で明示できます。

- 視線: 注視対象へ首・頭・眼球を角度制限付きで向けます。デモでは
  カメラの向いている方向を見ます。`--secondary` シナリオでは各区間で
  決定的な対象を追い、赤いマーカーで対象を表示します。
- 手IK: 運搬・押す・拾う・置くで手首を小道具の握り位置へ合わせ、
  指は状態ごとの屈曲量（運搬0.55、拾う0.45、押す0.05 rad/関節）に
  切り替えます。届かない目標は腕長の95%にクランプします。
- 表情: facial版のシェイプキー26件で、まばたき、感情プリセット
  （喜び・驚き・怒り・悲しみ）、音量連動の口開きを試します。感情
  プリセットは眉と口角を主手がかり、頬と目を補助として強めます。
  口は音量に連動するだけで、リップシンクではありません。近距離は
  `--secondary-face` シナリオで撮ります。他の体では無効になります。
- 揺れ物: 3体とも髪の骨チェーンが無いため未検証です。

手IKは日常動作の手位置合わせにそのまま使える水準で、視線は対象選択と
体ごとの調整を前提に使えます。表情はfacial版を使う場合に限って成立し、
揺れ物は素材側の条件待ちです。計測と判定基準は
[reports/summary.md](reports/summary.md) の二次モーションの節にあります。

## 反応レイヤー

衝撃に対するよろけ・転倒・起き上がりの最小試行です。案Aはよろけ・
転倒・起き上がりまでアニメーション主導（よろけはidle_hurt、転倒は
death_aを1.6秒へ圧縮、起き上がりはlaytoidle）、案Bはよろけまで
案Aと共通で、転倒が確定した時点から通常ラグドール
（PhysicalBoneSimulator3D）に切り替え、静止後に倒れた姿勢
（仰向け・うつ伏せ・横向き）を判定してルートを骨盤の位置と向きへ
再配置し、案Aと同じ起き上がりクリップへ接続します。筋肉のある
反応（衝突でよろけて踏み替える）は標準機能にないため対象外です。

衝撃は質量で正規化した運動量変化（速度変化換算）で定義し、弱1.2・
中2.4・強4.0 m/sの3段階です。転倒判定の規則（方向・部位・移動状態の
係数と閾値）は案A・案B共通です。

既定は通常起動で有効、入力再生・代表カット・ギャラリー録画では無効
です。通常起動ではXキーで正面からの強い衝撃、Shift+Xで横からの衝撃を
与えられます。`--reaction=on|off` で明示切替、
`--reaction-mode=anim|ragdoll` で案A／案Bを選べます。

計測は `just measure-godot-body-swap-reaction` で、代表体rocketboxに
衝撃32条件（中核24条件＝方向4×強さ3×移動状態2・部位は胸、部位補助
8条件＝方向2×強さ2×部位2・歩行中）を案A・案Bで与えます。録画は
`just record-godot-body-swap-reaction` で代表8条件を案A・案Bで撮ります。

計測結果と判定基準は [reports/summary.md](reports/summary.md) の
反応レイヤー節にあります。
案Bは倒れた姿勢が衝撃方向と部位に応じて変わり、復帰時間中央値は
案Aと同等でした。起き上がり接続のブレンドで足が床下へ入ることと
静止待ちのばらつきが残るため、強い衝撃で転倒したときだけ使う
範囲で価値がある、という判定です。

## 体専用調整

rocketbox体への体専用調整の試行です。同じ制御定数で体だけを替えた
実験では、rocketbox体で足滑りが増え、顎が上がり、押す目標に手が
届きませんでした。調整は `character/character.gd` の `BODIES` に
体単位の単一パラメータとして集約します。移動速度倍率
`loco_scale`（歩行・走行・後退・横移動・しゃがみ・運搬に適用し、
押す速度には適用しない。目標速度とブレンド点を一緒に動かす）、
頭骨のピッチ補正 `head_pitch_deg`（正の値で顎を下げる。手IKと
視線より前に適用し、二次モーションのON/OFFとは独立）、押す開始
位置の前進量 `push_forward_offset`（手IK目標の定義は変えない）
の3つです。rocketbox-facialは同一骨格のため同じ値を持ちます。
計測用の上書きとして `--loco-scale=<倍率>` で倍率を振れます。

頭ピッチ補正と押す開始位置を採用し、移動速度倍率は採用していません。
計測結果と判定基準は [reports/summary.md](reports/summary.md) の
体専用調整の節にあります。

## 足滑りの原因調査と改善

rocketbox体の足滑り増加の原因を切り分け、改善を試しました。速度
スイープで主因が歩幅と移動速度の不一致ではないことは確認済みです
（体専用調整の節）。計測の共通定義
（[docs/evaluation.md](../docs/evaluation.md)）は変えていません。
補正により歩行足滑りはマネキンと同水準になりました。計測結果と
判定基準は [reports/summary.md](reports/summary.md) の足滑りの節に
あります。

素材のライセンスと帰属表示は [THIRD_PARTY.md](THIRD_PARTY.md) に
記録しています。
