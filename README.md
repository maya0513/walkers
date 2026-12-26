# Humanoid Playground

歩行等の基本的な動作ができる人型モデルを、オープンソースの素材と
ツールを使って様々な実装パターンで試す、個人的な実験プロジェクトです。
ゲーム作りに問題なく使える品質を目標に、日常的な動作を優先します。
有料の素材とツールは使いません。

## 歩行プレビュー

各実装の歩行です。godot-cmu-stairsだけ平地歩行が無いため階段上りです。可能なモーション全体は各実装のREADMEにあります。

<table>
<tr>
<td><a href="godot-100style/README.md">godot-100style</a><br><img src="godot-100style/previews/godot-100style-walk-side.gif" alt="godot-100style 歩行" width="320"><br>MPFB灰色マネキン／100STYLE収録モーション<br><a href="godot-100style/previews/godot-100style-diag-1x.mp4">代表カット</a></td>
<td><a href="godot-kaykit/README.md">godot-kaykit</a><br><img src="godot-kaykit/previews/godot-kaykit-walk-side.gif" alt="godot-kaykit 歩行" width="320"><br>KayKitデフォルメ体／手付けクリップ<br><a href="godot-kaykit/previews/godot-kaykit-diag-1x.mp4">代表カット</a></td>
<td><a href="godot-mesh2motion/README.md">godot-mesh2motion</a><br><img src="godot-mesh2motion/previews/godot-mesh2motion-walk-side.gif" alt="godot-mesh2motion 歩行" width="320"><br>Mesh2Motionマネキン（66骨、指あり）／手付けクリップ69件<br><a href="godot-mesh2motion/previews/godot-mesh2motion-diag-1x.mp4">代表カット</a></td>
</tr>
<tr>
<td><a href="godot-rocketbox/README.md">godot-rocketbox</a><br><img src="godot-rocketbox/previews/godot-rocketbox-walk-side.gif" alt="godot-rocketbox 歩行" width="320"><br>Rocketbox完成体（服・髪込み）／Mesh2Motionクリップをリターゲット<br><a href="godot-rocketbox/previews/godot-rocketbox-diag-1x.mp4">代表カット</a></td>
<td><a href="godot-mpfb/README.md">godot-mpfb</a><br><img src="godot-mpfb/previews/godot-mpfb-walk-side.gif" alt="godot-mpfb 歩行" width="320"><br>MPFB生成体6体（服・髪込み）／手付けクリップ36件<br><a href="godot-mpfb/previews/godot-mpfb-diag-1x.mp4">代表カット</a></td>
<td><a href="godot-accad/README.md">godot-accad</a><br><img src="godot-accad/previews/godot-accad-walk-side.gif" alt="godot-accad 歩行" width="320"><br>カプセル型マネキン／ACCAD収録モーション42クリップ<br><a href="godot-accad/previews/godot-accad-diag-1x.mp4">代表カット</a></td>
</tr>
<tr>
<td><a href="godot-body-swap/README.md">godot-body-swap</a><br><img src="godot-body-swap/previews/godot-body-swap-rocketbox-walk-side.gif" alt="godot-body-swap 歩行" width="320"><br>3体切替（GIFはrocketbox体）／手付けクリップ69件を共通制御<br><a href="godot-body-swap/previews/godot-body-swap-rocketbox-diag-1x.mp4">代表カット</a></td>
<td><a href="godot-motion-matching/README.md">godot-motion-matching</a><br><img src="godot-motion-matching/previews/godot-motion-matching-walk-side.gif" alt="godot-motion-matching 歩行" width="320"><br>カプセル型マネキン／ACCAD移動系をモーションマッチング<br><a href="godot-motion-matching/previews/godot-motion-matching-diag-1x.mp4">代表カット</a></td>
<td><a href="godot-mm-hybrid/README.md">godot-mm-hybrid</a><br><img src="godot-mm-hybrid/previews/godot-mm-hybrid-walk-side.gif" alt="godot-mm-hybrid 歩行" width="320"><br>Rocketbox成人女性／移動はモーションマッチング、日常動作は状態機械<br><a href="godot-mm-hybrid/previews/godot-mm-hybrid-diag-1x.mp4">代表カット</a></td>
</tr>
<tr>
<td><a href="web-threejs/README.md">web-threejs</a><br><img src="web-threejs/previews/web-threejs-walk-side.gif" alt="web-threejs 歩行" width="320"><br>Mesh2Motionマネキン／three.js対照実験<br><a href="web-threejs/previews/web-threejs-diag-1x.mp4">代表カット</a></td>
<td><a href="unity-humanoid/README.md">unity-humanoid</a><br><img src="unity-humanoid/previews/unity-humanoid-walk-side.gif" alt="unity-humanoid 歩行" width="320"><br>Quaterniusの体／UAL1をUnity Humanoidで再生<br><a href="unity-humanoid/previews/unity-humanoid-diag-1x.mp4">代表カット</a></td>
<td><a href="godot-cmu-stairs/README.md">godot-cmu-stairs</a><br><img src="godot-cmu-stairs/previews/godot-cmu-stairs-walk-side.gif" alt="godot-cmu-stairs 階段上り" width="320"><br>階段上り（平地歩行なし・終了）／CMU収録クリップ1件<br><a href="godot-cmu-stairs/previews/godot-cmu-stairs-diag-1x.mp4">代表カット</a></td>
</tr>
</table>

## 実装

実装はリポジトリ直下に置き、名前は `<engine>-<主素材または方式>` の形にします。配置と命名の規約は [docs/conventions.md](docs/conventions.md) にあります。使い方は各実装のREADMEにあります。

| 実装 | 制御 | status |
|---|---|---|
| [godot-100style](godot-100style/README.md) | 速度ブレンド | 試作 |
| [godot-kaykit](godot-kaykit/README.md) | 速度ブレンドと日常動作の順次再生 | 試作 |
| [godot-mesh2motion](godot-mesh2motion/README.md) | 速度ブレンド、足IK、しゃがみ・運搬・押す・着座の姿勢状態 | 試作 |
| [godot-rocketbox](godot-rocketbox/README.md) | 速度と方向によるクリップ選択、ギャラリー再生 | 試作 |
| [godot-mpfb](godot-mpfb/README.md) | 速度選択、ギャラリー再生 | 試作 |
| [godot-accad](godot-accad/README.md) | 方向転換・発進・停止は専用クリップのroot軌跡で駆動 | 試作 |
| [godot-body-swap](godot-body-swap/README.md) | godot-mesh2motionの制御で3体を差し替え | 試作 |
| [godot-motion-matching](godot-motion-matching/README.md) | モーションマッチングと対照用の状態機械 | 試作 |
| [godot-mm-hybrid](godot-mm-hybrid/README.md) | 移動はモーションマッチング、日常動作は状態機械 | 試作 |
| [web-threejs](web-threejs/README.md) | 位相同期した速度ブレンド（対照実験） | 試作 |
| [unity-humanoid](unity-humanoid/README.md) | Animator状態機械＋Blend Tree（横比較） | 試作 |
| [godot-cmu-stairs](godot-cmu-stairs/README.md) | root motion再生のみ | 終了 |

## 文書

- [評価](docs/evaluation.md) — 共通シナリオ、撮影・計測の規約、動作の範囲
- [歩容の読み物](docs/gait_reference.md) — 自然な歩行と軽いジョギングの見方、参考文献
- [規約](docs/conventions.md) — 命名、実装の追加、素材台帳、生成物の扱い
- [素材とライセンスの索引](THIRD_PARTY.md)

## 開発

タスクランナーは `just` です。`just --list` でレシピを表示します。`just` の版は `mise.toml` で固定しています。GodotとBlenderはシステム導入を使います。

## ライセンス

コードはMITです。素材は [THIRD_PARTY.md](THIRD_PARTY.md) と各実装の台帳を参照してください。
