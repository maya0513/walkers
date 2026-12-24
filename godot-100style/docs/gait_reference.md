# 歩容の見方

この実装の歩行とジョギングを、どの観点で見るかをまとめます。
歩容一般の読み物は[共通の文書](../../docs/gait_reference.md)に
あります。数値検査だけで自然さを判定せず、形と流れを
[ギャラリー](../previews/index.html)で確認します。

## 姿勢と腕

身体を起こし、肩の力を抜いた歩行とジョギングです。待機は
Neutral_IDの一姿勢で、呼吸や全身の揺れは加えていません。
歩行はNeutral_FWで、腕を長く下げます。ジョグはNeutral_FRで、
肘の曲げ伸ばしは収録動作のままです。

左脚が前へ出るときは右腕が前へ出ます。手だけでなく、肩、上腕、
肘、手首の流れを見ます。骨盤と胸郭は歩みに伴って小さく動きます。

肘の屈曲角は、まっすぐで0度とします。肩、肘、手首の内角とは
180度から差し引いた関係です。モデルの計測はボーンの関節中心から
求める幾何角で、研究の解剖学的な角度とは一致しません。計測値は
[Blenderの計測JSON](../reports/blender_validation.json)にあります。

## 支持脚と遊脚

歩行では、踵が触れ、前足部が下り、身体が支持脚の上を通り、
踵が上がって前足部から離れる流れを横から見ます。離地した脚は
膝を曲げて前へ回収します。正面では、膝とつま先の向き、足が
反対側へ踏み越えないかを見ます。

![歩行・側面](../previews/sheets/Walk_side.png)

ジョグでは、接地した脚の膝と足首が曲がって身体を受け止め、
伸び返して離地し、脚を回収して次の足へつなぎます。接触の順序と
回収はNeutral_FRのままです。

![ジョグ・側面](../previews/sheets/Jog_side.png)

接地曲線は、足裏の高さと足先の速度から付けた幾何的な注釈です。
床反力を測定した接地時間や荷重割合ではありません。

## 速度、歩幅、歩調

一歩は左足から右足へ、一周期は同じ足に戻るまでです。

| 動作 | 二歩の周期 | 歩調 | Rootの速度 | 一周期の進行 | 一歩相当の進行 |
|---|---:|---:|---:|---:|---:|
| Walk | 1.333秒 | 90.0歩/分 | 約0.912m/s | 約1.216m | 約0.608m |
| Jog | 0.767秒 | 約156.5歩/分 | 約1.779m/s | 約1.364m | 約0.682m |

速度は、収録区間と人体の縮尺から得ています。歩行とジョグの
切替はGodotの標準周期同期ブレンドで、Root Motionも同じ比率で
混ざります。標準の再生速度は1.0です。

## 旋回と発進・停止

旋回は、回る側の足を少し前へ出しながら開き、反対足を前へ運んで
歩き出す踏み替えです。90度は1.6秒、180度は1.4秒で、終わりの
姿勢から歩行へ直接つながります。旋回の腕はWalkの1周期を使います。
足順序は[Turn90正面](../previews/sheets/Turn90L_front.png)と
[Turn180斜め](../previews/sheets/Turn180L_three_quarter.png)で
確認できます。

発進と停止は前進軸のRoot Motionを使います。実行時も足の向きを
世界座標へ固定せず、支持点を保ちながら足の回転へ追従させます。

## 対応表

| 何を見るか | この実装の選択 | 確認用画像・計測 |
|---|---|---|
| 直立と胸部 | 男性成人、胸筋減少25%、Neutral_ID一姿勢 | [Idle正面](../previews/sheets/Idle_front.png)、[側面](../previews/sheets/Idle_side.png) |
| 歩行の姿勢と腕 | Neutral_FW、腕を長く下げる | [Walk斜め](../previews/sheets/Walk_three_quarter.png) |
| 腕と反対脚 | 収録動作の協調、鏡像半周期との平均 | [Walk正面](../previews/sheets/Walk_front.png)、[Jog正面](../previews/sheets/Jog_front.png) |
| 支持脚・回収・足裏 | 膝、足首、つま先の収録動作、標準IKで高さ補正 | [Walk側面](../previews/sheets/Walk_side.png)、[Jog側面](../previews/sheets/Jog_side.png) |
| 左右の均整 | 半周期の鏡像と左右アクションの鏡像 | [全53ボーンの検査](../reports/blender_validation.json) |
| 発進・停止・旋回 | 収録区間の切出しと短い端点ブレンド、標準状態機械 | [実行時GIF](../previews/runtime.gif) |
| 速度と接地の一致 | Root Motionを衝突付き移動へ渡す | [実行時計測](../reports/runtime_validation.json) |

## 参考資料

- [Mayo Clinic, Walking](https://www.mayoclinic.org/healthy-lifestyle/fitness/in-depth/walking/art-20046261) — 歩行姿勢の観察の手掛かり
- [Yegian et al. (2019)](https://journals.biologists.com/jeb/article/222/13/jeb197228/2704/Straight-arm-walking-bent-arm-running-gait) — 歩行と走行の腕の違い
- [Fukuchi et al. (2018)](https://peerj.com/articles/4640/) — 歩行の複数関節の波形
- [Fukuchi et al. (2017)](https://pubmed.ncbi.nlm.nih.gov/28503379/) — 走行速度による違い
- [Godot公式：AnimationTreeとRoot Motion](https://docs.godotengine.org/en/stable/tutorials/animation/animation_tree.html#root-motion)
- [100STYLE公式](https://www.ianxmason.com/100style/) — 動作素材の出典、CC BY 4.0
