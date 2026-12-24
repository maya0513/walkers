# godot-mpfb

MPFB（MakeHuman系のパラメトリック人体生成）で生成した体を、
Mesh2Motionのクリップで動かす実装です。体型バリエーションを
生成レシピから再現できることが、この実装の主軸です。

| 軸 | 内容 |
|---|---|
| 体 | MPFB 2.0.18で生成した6体（成人男性・成人女性・筋肉質男性・体重のある女性・高齢女性・細身男性）。game_engineリグ53骨、指あり。服・髪・靴込み |
| モーション | Mesh2Motionの手付けクリップ36件を選別（Quaternius由来とモーションキャプチャ由来は除外） |
| 制御 | 速度駆動in-place、Idle/Walk/Runの速度選択とクロスフェード、向き固定モード、日常・拡張動作のギャラリー再生 |

## 起動

Godot 4.8で `project.godot` を開いて実行します。リポジトリ直下では
次のコマンドを使います。

```sh
just demo-godot-mpfb     # デモ起動
just check-godot-mpfb    # 入力再生スモーク（6体すべて）
just measure-godot-mpfb  # 計測してreports/replay.jsonへ保存
just record-godot-mpfb   # 代表カットとギャラリー録画
```

| 入力 | 操作 |
|---|---|
| WASD | カメラ基準で移動 |
| Shift | 走行 |
| Ctrl | 向き固定（後退・横移動） |
| C | しゃがみ |
| Space | ジャンプ |
| 右ドラッグ | 視点回転 |
| Q / E、R | ギャラリー動作の選択と再生 |
| 1〜6 | 体の切り替え |

## 体の生成

体は `tools/recipes.json` のマクロ値から全自動で生成します。
身長は目標値を決めてマクロを較正済みです。再生成は次の手順です。

```sh
cd godot-mpfb
python3 tools/fetch_assets.py   # MPFB本体、CC0パック、クリップを.cacheへ取得
python3 tools/build_assets.py   # 体生成、後処理、クリップ変換
```

素材パックはCC0と確認できたものだけを `tools/packs.json` の
許可リストに載せています。CC-BYパックは使いません。MPFB本体の
コード（GPL）はツールとしてローカル実行するだけで、リポジトリへは
入れていません。生成物の権利と素材の来歴は
[THIRD_PARTY.md](THIRD_PARTY.md) にあります。

後処理では、全マテリアルが半透明（BLEND）になる書き出し結果を
髪・眉・まつ毛以外は不透明に直し、テクスチャを縮小して
JPEG化し、ウェイトを正規化しています。

## 動作の範囲

| 層 | 対応 | 該当なし |
|---|---|---|
| 第1層 | 待機、歩行、走行、方向転換（向き補間）、発進・停止、後退、横移動、坂、階段、ジャンプ・落下・着地、しゃがみ（待機のみ） | しゃがみ歩行、方向転換専用クリップ、坂・階段専用クリップ |
| 第2層 | 座る（地面）、横になる、拾う、押す・引く（ドア開け・綱引きの再生のみ）、ジェスチャ、話す待機 | 椅子への着座・起立、運搬歩行。拾う・ドアは手の位置合わせと小道具着脱を含まない |
| 第3層 | 這う、泳ぐ、はしご・壁登り、投げる、蹴る、踊る、転倒・起き上がり | — |

評価の進め方は [docs/evaluation.md](../docs/evaluation.md) にあります。
計測要約は [reports/summary.md](reports/summary.md) です。

`previews/` には代表カット（front・side・diag、各通常速度と
0.5倍速）、側面静止画 `godot-mpfb-side.png`、日常・拡張動作26件の
ギャラリー録画 `godot-mpfb-gallery-diag-1x.mp4`、6体のラインアップ
`godot-mpfb-lineup.png` があります。代表カットとギャラリー録画は
`just record-godot-mpfb` で録画します。
