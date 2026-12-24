# 元素材と最終動作の比較

元BVHの区間をGodot標準Humanoidで本モデルへ移した段階と、左右対称化・接続・足高調整をした最終GLBを、同じ縮尺・床・照明で比較できます。元の人物の写真ではなく、同じ男性モデルへ移した姿の比較です。原本は9区間で、左右対は鏡像です。180度は90度とは独立した収録区間を使い、両旋回とも元の再生時間を保持します。画像の時刻・長さも確認できます。

標準リターゲット直後の骨対応・足高補正は [retargeting.json](retargeting.json)、元フレーム・位相・基準姿勢補正は [切出し記録](../source/mocap_selection.json)、数値は [source_comparison.json](source_comparison.json)にあります。

比較元にも、切出し・基準姿勢合わせ・リターゲット時の平地校正は適用済みです。未加工のBVHそのものとの比較ではありません。画像は原収録の左右・旋回方向を示し、最終版の `mirror_input` が有効な区間とは向きが逆になる場合があります。数値比較ではその鏡像対応とRoot軌跡を揃えています。[比較画像の一覧とハッシュ](source_inventory.json)を同梱しています。

| 動作 | 元BVH / 0始まり区間 | 元を人体へ移した姿 | 最終 |
|---|---|---|---|
| Idle | Neutral_ID.bvh / 1050–1051 | [正面](source_sheets/Idle_front.png) / [側面](source_sheets/Idle_side.png) / [斜め](source_sheets/Idle_three_quarter.png) | [正面](../previews/sheets/Idle_front.png) / [側面](../previews/sheets/Idle_side.png) / [斜め](../previews/sheets/Idle_three_quarter.png) |
| Walk | Neutral_FW.bvh / 530–610 | [正面](source_sheets/Walk_front.png) / [側面](source_sheets/Walk_side.png) / [斜め](source_sheets/Walk_three_quarter.png) | [正面](../previews/sheets/Walk_front.png) / [側面](../previews/sheets/Walk_side.png) / [斜め](../previews/sheets/Walk_three_quarter.png) |
| Jog | Neutral_FR.bvh / 502–548 | [正面](source_sheets/Jog_front.png) / [側面](source_sheets/Jog_side.png) / [斜め](source_sheets/Jog_three_quarter.png) | [正面](../previews/sheets/Jog_front.png) / [側面](../previews/sheets/Jog_side.png) / [斜め](../previews/sheets/Jog_three_quarter.png) |
| StartWalkL | Neutral_FW.bvh / 260–342 | [正面](source_sheets/StartWalkL_front.png) / [側面](source_sheets/StartWalkL_side.png) / [斜め](source_sheets/StartWalkL_three_quarter.png) | [正面](../previews/sheets/StartWalkL_front.png) / [側面](../previews/sheets/StartWalkL_side.png) / [斜め](../previews/sheets/StartWalkL_three_quarter.png) |
| StopWalkL | Neutral_FW.bvh / 5860–5926 | [正面](source_sheets/StopWalkL_front.png) / [側面](source_sheets/StopWalkL_side.png) / [斜め](source_sheets/StopWalkL_three_quarter.png) | [正面](../previews/sheets/StopWalkL_front.png) / [側面](../previews/sheets/StopWalkL_side.png) / [斜め](../previews/sheets/StopWalkL_three_quarter.png) |
| StartJogL | Neutral_FR.bvh / 300–372 | [正面](source_sheets/StartJogL_front.png) / [側面](source_sheets/StartJogL_side.png) / [斜め](source_sheets/StartJogL_three_quarter.png) | [正面](../previews/sheets/StartJogL_front.png) / [側面](../previews/sheets/StartJogL_side.png) / [斜め](../previews/sheets/StartJogL_three_quarter.png) |
| StopJogL | Neutral_FR.bvh / 4238–4310 | [正面](source_sheets/StopJogL_front.png) / [側面](source_sheets/StopJogL_side.png) / [斜め](source_sheets/StopJogL_three_quarter.png) | [正面](../previews/sheets/StopJogL_front.png) / [側面](../previews/sheets/StopJogL_side.png) / [斜め](../previews/sheets/StopJogL_three_quarter.png) |
| Turn90L | Neutral_FW.bvh / 6128–6224 | [正面](source_sheets/Turn90L_front.png) / [側面](source_sheets/Turn90L_side.png) / [斜め](source_sheets/Turn90L_three_quarter.png) | [正面](../previews/sheets/Turn90L_front.png) / [側面](../previews/sheets/Turn90L_side.png) / [斜め](../previews/sheets/Turn90L_three_quarter.png) |
| Turn180L | Neutral_FW.bvh / 7588–7672 | [正面](source_sheets/Turn180L_front.png) / [側面](source_sheets/Turn180L_side.png) / [斜め](source_sheets/Turn180L_three_quarter.png) | [正面](../previews/sheets/Turn180L_front.png) / [側面](../previews/sheets/Turn180L_side.png) / [斜め](../previews/sheets/Turn180L_three_quarter.png) |

## 読み方

元動作の左右差は、鏡像半周期との平均で取り除いています。発進・停止・旋回の両端は、共通のIdleや歩行・ジョグの位相へ短く接続しました。右側アクションは左側の鏡像です。形・周期・前進量は既存収録から採り、歩幅や関節角を独自に生成していません。

固定ポーズ補正（足先の外向き、股関節外転、ジョグの上体）は [symmetry_build.json](../source/retargeting/symmetry_build.json) に記録しています。発進・停止のRootは前進軸へ投影しました。旋回は回る側の足が前へ出て反対足が歩行へ続く区間を採用。Blender標準BVH評価で元の足首軌跡を採り、回転のみのリターゲットで生じた後退を除き、直立からの足の変位と歩行終端を整え、標準IKで足の目標を保って身体を両足の向きの間へ揃えています。180度は独立した連続旋回の収録を使い、ジョグ停止の上半身は校正用の腕上げが始まる前にIdleへブレンドしています。比較元にはこれらを適用していません。

歩行はProud_FWの候補からNeutral_FWへ変更しています。腕を構えたProudより、腕を長く下げたNeutralを採用しました。頭頸部の一定の基準姿勢補正も切出し記録へ明示しています。最終的な見た目の点検は [VISUAL_REVIEW.md](VISUAL_REVIEW.md)です。

## 元・最終GLB・実行時の接地を分ける

次の値は静的な平面に対する足裏外接面の最小高です。マイナスは平面より下です。実行時の変形済み404頂点/足の貫通とは別の計測です。原素材は最終版と同じ接地重みで比較しており、原人物の床反力を再判定した値ではありません。

| 動作 | 標準リターゲット後の最小高 cm | 最終GLBの最小高 cm | 最終GLBの支持マーカー移動 cm（IK前） |
|---|---:|---:|---:|
| Idle | 1.198 | 0.565 | 0.000 |
| Walk | 0.565 | 0.565 | 2.274 |
| Jog | 0.565 | 0.565 | 0.214 |
| StartWalkL | 0.565 | 0.565 | 12.143 |
| StopWalkL | 0.565 | 0.565 | 5.738 |
| StartJogL | 0.565 | 0.565 | 7.559 |
| StopJogL | 0.565 | 0.565 | 5.094 |
| Turn90L | 0.565 | 0.565 | 5.448 |
| Turn180L | 0.556 | 0.565 | 4.655 |

地形IK後の実行時結果は [VALIDATION.md](VALIDATION.md)を参照してください。元動作にある足の運びと、ゲーム側の接地補正を分けて扱っています。
