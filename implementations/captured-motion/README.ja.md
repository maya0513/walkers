# Captured-motion実装（旧Walkers 2）— 既成モーションで動く男性型マネキン

[Walkers実装比較](../../README.ja.md)のうち、収録モーションを使う実装です。歩容を自前生成する実装と比較記録が並んでいます。

Godot **4.8**で `project.godot` を開いてF5を押すと、そのままWASDで操作できます。素材の取得、モード選択、自動移動はありません。通常利用にはBlender・MPFB・ネット接続は不要です。

成人男性・身長約1.78m・標準的な中間筋量と体重の灰色モデルに、**人の収録動作から作った15クリップ**を収録しています。歩行とジョグは半周期で左右が入れ替わる対称動作、発進・停止・旋回は鏡像対です。ジャンプ・しゃがみ・着席・向き固定は収録していません。

物理補間を有効にし、身体・カメラ・衝突判定の更新周期を揃えています。階段の追従と壁からのカメラ復帰も平滑化しています。[画面の揺れの検証](reports/CAMERA_STABILITY.md)。

## 操作

| 入力 | 操作 |
|---|---|
| WASD / 矢印 | カメラ基準で移動 |
| Shift | ジョギング |
| 右ドラッグ / ホイール | 視点回転 / 距離 |
| R / F1 | 初期位置へ戻る / 操作説明 |

開始時はキャラクターの背面斜めから見ます。坂・階段・壁は奥にあります。速度は採用素材の周期と歩幅に合わせ、目標速度への早回しをしていません。

A/Dも方向指定です。回る側の足を少し前へ出して向きを変え、反対足から歩行へ続きます。横歩きは行いません。旋回中にキーを離すと待機へ戻り、逆方向への押し直しは最新の方向へ向き直します。

## 動きを確認する

- **[オフラインギャラリー](previews/index.html)** — 全15動作のGIFと、17姿勢を横一列に並べたパノラマ。正面・側面・斜め。歩行・ジョグは0.5倍速もあります。
- **[自然な歩行・軽いジョギングの見方](docs/gait_reference.ja.md)** — 資料の読み物、参考文献、確認項目と本モデルの対応。
- **[検証結果](reports/VALIDATION.md)** — 左右対称性、接地、操作、Blender再読込、空プロジェクトへの持ち込み。
- [検査コマンドと検出範囲](docs/validation.md) — コードの静的検査、GLBの前傾・内股検査、描画なしの入力・地形再生。
- [操作動画](reports/runtime_demo.mp4) / [実行時GIF](previews/runtime.gif)。

## 自分のゲームへ持ち込む

`addons/walkers2/`を同じ場所へコピーし、`gray_humanoid.tscn`を配置します。入力やカメラを組み込まず、ゲーム側から移動方向とジョグ要求を渡せます。[導入とAPI](docs/integration.md)を参照してください。

GLBにはメッシュ・53ボーン・15動作とRoot Motionを収録しています。Godot部品は標準AnimationTreeで前進量と旋回量を取り出し、衝突付きで移動します。地形への足合わせは標準TwoBoneIK3D、段差移動はMITのStairs Characterを使用します。独自の歩容生成・IKソルバーはありません。

| 場所 | 内容 |
|---|---|
| `addons/walkers2/` | 他のゲームへコピーする部品 |
| `demo/` | 入力、SpringArm3D追従カメラ、小さな試験場 |
| `source/character.blend` | 全15 Actionを直接編集できるBlenderデータ |
| `source/body.blend` | MPFBから生成した男性モデル |
| `source/third_party/` | 固定した原素材と取得・ライセンス台帳 |
| `source/retargeting/` | Godotの骨対応と制作途中のデータ |
| `docs/` / `previews/` / `reports/` | 説明、目視確認、計測結果 |
| `tools/` / `tests/` / `dist/` | 再生成、検証、配布ZIP・単体データ |

## 制作・ライセンス

[再生成手順](docs/rebuild.md)、[素材とライセンス](THIRD_PARTY.md)を同梱しています。実行コードはMIT、モデルはCC0、100STYLE由来の動作はCC BY 4.0です。[必要なクレジット](addons/walkers2/assets/CREDITS.md)をゲーム等へ含めてください。

同リポジトリの `implementations/procedural/`（旧 `maya0513/walkers`）の目指す操作体験・資料とギャラリーの構成・取得記録を参考にしました。その歩容生成・支持ソルバーは流用していません。

参考元をまとめると、15動作は100STYLE Dataset（Mason、Starke、Komura。CC BY 4.0）の収録をリターゲット・加工したもので、人体の土台素材はMakeHuman / MPFBのコア素材（CC0）、指の静的ポーズはQuaternius Universal Animation Library（CC0）、段差移動はStairs Character（MIT、無改変）を使っています。隣のprocedural実装の歩容生成は流用していません。全体の索引は[リポジトリのTHIRD_PARTY.md](../../THIRD_PARTY.md)にあります。
