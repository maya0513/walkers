# Walkers

歩行等の基本的な動作ができる人型モデルを、オープンソースの素材と
ツールを使って様々な実装パターンで試す、個人的な実験プロジェクトです。
ゲーム作りに問題なく使える品質を目標に、日常的な動作を優先します。
有料の素材とツールは使いません。

## 実装

実装はリポジトリ直下に置き、名前は `<engine>-<主素材または方式>` の
形にします。各実装は自己完結しており、共通の文書は `docs/` にあります。
配置と命名の規約は [docs/conventions.md](docs/conventions.md) にあります。

| 実装 | 体 | モーション | 制御 | status |
|---|---|---|---|---|
| [godot-100style](godot-100style/README.md) | MakeHuman / MPFB の灰色マネキン | 100STYLE の収録モーション15クリップ | 速度駆動in-place、Idle/Walk/Jogの速度ブレンド | 試作 |
| [godot-kaykit](godot-kaykit/README.md) | KayKitのマネキン（デフォルメ体） | KayKit Character Animationsの手付けクリップ | 速度駆動in-place、Idle/Walk/Runの速度ブレンドと日常動作の順次再生 | 試作 |
| [godot-mesh2motion](godot-mesh2motion/README.md) | Mesh2Motionのマネキン（66骨、指あり） | Mesh2Motionの手付けクリップ69件を選別（Quaternius由来16件は原典確認済み） | 速度駆動in-place、速度ブレンドと向き固定モード、足IK、方向転換方式の切替、しゃがみ・運搬・押す・着座の姿勢状態 | 試作 |
| [godot-rocketbox](godot-rocketbox/README.md) | Rocketboxの完成体3体（服・髪込み、80骨） | Mesh2Motionのクリップ30件をリターゲット | 速度駆動in-place、速度と方向によるクリップ選択、日常・拡張動作のギャラリー再生 | 試作 |
| [godot-mpfb](godot-mpfb/README.md) | MPFBで生成した6体（服・髪込み、53骨） | Mesh2Motionの手付けクリップ36件を選別 | 速度駆動in-place、速度選択と向き固定モード、日常・拡張動作のギャラリー再生 | 試作 |
| [godot-accad](godot-accad/README.md) | ACCADの22骨に一致するカプセル型マネキン | ACCADの収録モーション42クリップを選別 | 速度駆動in-place、方向転換・発進・停止は専用クリップのroot軌跡で駆動 | 試作 |
| [godot-body-swap](godot-body-swap/README.md) | Mesh2Motionマネキン・Rocketbox成人女性・MPFB生成成人女性の3体切替 | Mesh2Motionの手付けクリップ69件（3体共通） | godot-mesh2motionの制御を移植し、体専用調整付きで体を差し替え | 試作 |
| [godot-motion-matching](godot-motion-matching/README.md) | ACCADの22骨に一致するカプセル型マネキン | ACCAD Female1の移動系40クリップと左右反転版 | モーションマッチング（10Hz検索、慣性化）と対照用の状態機械 | 試作 |
| [godot-mm-hybrid](godot-mm-hybrid/README.md) | Rocketbox成人女性（服・髪込み、80骨） | ACCAD移動系40クリップと左右反転版＋日常動作クリップ12件 | 移動はモーションマッチング、日常動作は状態機械＋専用クリップ＋IK | 試作 |
| [web-threejs](web-threejs/README.md) | Mesh2Motionのマネキン（66骨、指あり） | Mesh2Motionのクリップ9件を選別（Quaternius由来2件は原典確認済み） | 速度駆動in-place、位相同期した速度ブレンド、足IKなし（対照実験） | 試作 |
| [unity-humanoid](unity-humanoid/README.md) | QuaterniusのSuperhero Female / Male（+女性0.75倍変種） | Quaternius UAL1のUnity向けFBX 43クリップ（in-place版とroot motion版） | Animator状態機械＋Blend Tree、駆動3条件、Foot IK 3条件（横比較） | 試作 |
| [godot-cmu-stairs](godot-cmu-stairs/README.md) | 自作カプセル型マネキン | CMU Subject 83の階段上り3段クリップ1件を選別 | root motion再生のみ（階段クリップの成立判定、ループ不可で終了） | 終了 |

使い方は各実装のREADMEにあります。

## 文書

- [評価](docs/evaluation.md) — 共通シナリオ、撮影・計測の規約、動作の範囲
- [歩容の読み物](docs/gait_reference.md) — 自然な歩行と軽いジョギングの見方、参考文献
- [規約](docs/conventions.md) — 命名、実装の追加、素材台帳、生成物の扱い
- [素材とライセンスの索引](THIRD_PARTY.md)

## 開発

タスクランナーは `just` です。`just --list` でレシピを表示します。
`just` の版は `mise.toml` で固定しています。GodotとBlenderは
システム導入を使います。

```sh
just implementations        # 実装一覧
just check-links            # 相対リンク切れの確認
just check-godot-100style   # godot-100styleの入力再生スモーク
just check-godot-kaykit     # godot-kaykitの入力再生スモーク
just check-godot-mesh2motion # godot-mesh2motionの入力再生スモーク
just check-godot-rocketbox   # godot-rocketboxの入力再生スモーク
just check-godot-mpfb        # godot-mpfbの入力再生スモーク
just check-godot-accad       # godot-accadの入力再生スモーク
just check-godot-body-swap   # godot-body-swapの入力再生スモーク（3体分）
just check-godot-motion-matching # godot-motion-matchingの入力再生スモーク
just demo                   # godot-100styleのデモ起動
just demo-godot-kaykit      # godot-kaykitのデモ起動
just demo-godot-mesh2motion # godot-mesh2motionのデモ起動
just demo-godot-rocketbox   # godot-rocketboxのデモ起動
just demo-godot-accad        # godot-accadのデモ起動
just demo-godot-mpfb        # godot-mpfbのデモ起動
just demo-godot-body-swap   # godot-body-swapのデモ起動
just demo-godot-motion-matching # godot-motion-matchingのデモ起動
just check-godot-mm-hybrid # godot-mm-hybridの入力再生スモーク
just demo-godot-mm-hybrid  # godot-mm-hybridのデモ起動
just setup-web-threejs       # web-threejsの依存を取得する
just check-web-threejs       # web-threejsの入力再生スモーク
just demo-web-threejs        # web-threejsのデモ起動（静的サーバ）
just setup-unity-humanoid    # unity-humanoidの素材取得とプレイヤービルド
just check-unity-humanoid    # unity-humanoidの入力再生スモーク
just demo-unity-humanoid     # unity-humanoidのデモ起動（Unity Editor）
just setup-godot-cmu-stairs  # godot-cmu-stairsの素材取得
just check-godot-cmu-stairs  # godot-cmu-stairsの入力再生スモーク
just demo-godot-cmu-stairs   # godot-cmu-stairsのデモ起動
```

## ライセンス

コードはMITです。素材のライセンスは実装ごとに違います。
`godot-100style` のモデル形状はCC0、100STYLE由来のモーションは
CC BY 4.0です。`godot-kaykit` と `godot-mesh2motion` の素材はCC0です。
`godot-rocketbox` の体はMIT、モーションはCC0です。
`godot-mpfb` の体とモーションはCC0です。
`godot-accad` のモーションはCC BY 3.0（ACCAD）、体は自作です。
`godot-body-swap` は上記の体の組み合わせで、体はCC0とMIT（Rocketbox）、
モーションはCC0です。`godot-motion-matching` のモーションはCC BY 3.0（ACCAD）、体は自作です。
`godot-mm-hybrid` は体がMIT（Rocketbox）、移動モーションがCC BY 3.0（ACCAD）、日常動作クリップがCC0です。`web-threejs` の素材はCC0、three.jsはMITです。
`unity-humanoid` の素材はCC0、Unity Editorは再配布しません。
`godot-cmu-stairs` のモーションはCMU由来で、データ自体は同梱せず、
条件は公式文面の直接取得ではなくクロールコピーと二次引用で確認しています。詳細は
[THIRD_PARTY.md](THIRD_PARTY.md) と各実装の `THIRD_PARTY.md` を
参照してください。
