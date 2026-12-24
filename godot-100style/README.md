# godot-100style

100STYLEの収録モーションを使う、Godotの人型モデル実装です。
現状のままではゲーム開発に使える品質ではなく、引き算で素直に
実装し直す予定の試作です。

成人男性・身長約1.78mの灰色マネキンに、収録動作から作った
15クリップが入っています。歩行とジョグは半周期で左右が入れ替わる
対称動作、発進・停止・旋回は鏡像対です。ジャンプ、しゃがみ、
着席、向き固定は入っていません。

## デモ

Godot **4.8** で `project.godot` を開いてF5を押すと、WASDで
操作できます。通常利用にBlender、MPFB、ネット接続は不要です。

| 入力 | 操作 |
|---|---|
| WASD / 矢印 | カメラ基準で移動 |
| Shift | ジョギング |
| 右ドラッグ / ホイール | 視点回転 / 距離 |
| R / F1 | 初期位置へ戻る / 操作説明 |

移動は方向指定です。横歩きはせず、回る側の足を少し前へ出して
向きを変えます。速度は素材の周期と歩幅に合わせています。

## 構成

| 場所 | 内容 |
|---|---|
| `addons/godot_100style/` | 他のゲームへコピーする部品 |
| `demo/` | 入力、追従カメラ、小さな試験場 |
| `source/character.blend` | 全15 Actionを編集できるBlenderデータ |
| `source/body.blend` | MPFBから生成した男性モデル |
| `source/third_party/` | 固定した原素材と取得・ライセンス台帳 |
| `source/retargeting/` | 骨対応と制作途中のデータ |
| `docs/` | 導入、再生成、検査、歩容の見方 |
| `previews/` | 動作のGIFと姿勢シート |
| `reports/` | 計測結果 |
| `tools/` / `tests/` | 再生成と検証 |

GLBにはメッシュ、53ボーン、15動作、Root Motionが入っています。
制御はGodot標準のAnimationTree、地形への足合わせは標準の
TwoBoneIK3D、段差移動はStairs Character（MIT）を使います。

## 文書

- [導入とAPI](docs/integration.md)
- [歩容の見方](docs/gait_reference.md)
- [再生成手順](docs/rebuild.md)
- [検査](docs/validation.md)
- [素材とライセンス](THIRD_PARTY.md)
- [ギャラリー](previews/index.html) — 全15動作のGIFと姿勢シート
- [検証結果](reports/VALIDATION.md)

## ライセンス

実行コードはMIT、モデルはCC0、100STYLE由来の動作はCC BY 4.0です。
使うゲームには
[クレジット](addons/godot_100style/assets/CREDITS.md) を含めてください。
