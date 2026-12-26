# godot-mpfb

MPFB（MakeHuman系のパラメトリック人体生成）で生成した体をMesh2Motionのクリップで動かす実装です。

| 軸 | 内容 |
|---|---|
| 体 | MPFB 2.0.18で生成した6体（成人男性・成人女性・筋肉質男性・体重のある女性・高齢女性・細身男性）。game_engineリグ53骨、指あり。服・髪・靴込み |
| モーション | Mesh2Motionの手付けクリップ36件を選別（Quaternius由来とモーションキャプチャ由来は除外） |
| 制御 | 速度駆動in-place、Idle/Walk/Runの速度選択とクロスフェード、向き固定モード、日常・拡張動作のギャラリー再生 |

## プレビューと動作

![godot-mpfb 歩行](previews/godot-mpfb-walk-side.gif)

![godot-mpfb 6体ラインアップ](previews/godot-mpfb-lineup.png)

![godot-mpfb コンタクトシート](previews/godot-mpfb-contact.png)

### 動作一覧

第1層は対応しています（後退・横移動は向き固定モード、しゃがみは待機のみ、方向転換・坂・階段は専用クリップなしで、坂・階段は足IKなし）。第2・3層は次に挙げるものを除き、ギャラリー再生で対応しています。

- 対応（ギャラリー再生）: 座る・立つ（地面に座る・椅子に座って書く）、横になる・起きる、ジェスチャ、話す待機、這う、泳ぐ、はしご・壁登り、投げる、蹴る、踊る、転倒・起き上がり
- クリップはあるが未実装: 拾う（ギャラリー再生のみ。手の位置合わせと小道具着脱を含まない）、押す・引く（ドア開け・綱引きの再生のみ。手の位置合わせと小道具着脱を含まない）
- 該当なし: 運ぶ（運搬歩行なし）、しゃがみ歩行、椅子への着座・起立の遷移

### 映像

[代表カット正面・通常速度](previews/godot-mpfb-front-1x.mp4) [代表カット正面・0.5倍速](previews/godot-mpfb-front-0.5x.mp4) [代表カット側面・通常速度](previews/godot-mpfb-side-1x.mp4) [代表カット側面・0.5倍速](previews/godot-mpfb-side-0.5x.mp4) [代表カット斜め・通常速度](previews/godot-mpfb-diag-1x.mp4) [代表カット斜め・0.5倍速](previews/godot-mpfb-diag-0.5x.mp4) [ギャラリー（77.3秒・26動作）](previews/godot-mpfb-gallery-diag-1x.mp4) [側面静止画](previews/godot-mpfb-side.png) [6体ラインアップ](previews/godot-mpfb-lineup.png) [髪の揺れ物・成人女性ON](previews/godot-mpfb-spring-female_adult-on.mp4) [髪の揺れ物・成人女性OFF](previews/godot-mpfb-spring-female_adult-off.mp4) [髪の揺れ物・体重のある女性ON](previews/godot-mpfb-spring-female_heavy-on.mp4)

録画カメラの距離は共通カメラ（5.5m）の約0.62倍（3.4m）です。撮影時はコースの小道具としゃがみ通路のバーを写さず、ギャラリーの Sitting Writing には椅子を置き、Zombie_Rise は体が地面に埋まる開始約1.5秒を切って再生します。

評価の進め方は [docs/evaluation.md](../docs/evaluation.md) に、計測要約は [reports/summary.md](reports/summary.md) にあります。歩行GIF・コンタクトシート・ギャラリー録画の代表体は成人女性です。

## 起動

Godot 4.8で `project.godot` を開いて実行します。リポジトリ直下では次のコマンドを使います。

```sh
just demo-godot-mpfb     # デモ起動
just check-godot-mpfb    # 入力再生スモーク（6体すべて）
just measure-godot-mpfb  # 計測してreports/replay.jsonへ保存
just record-godot-mpfb   # 代表カットとギャラリー録画
just measure-godot-mpfb-spring  # 髪の揺れ物のON/OFF計測
just record-godot-mpfb-spring   # 髪の揺れ物のON/OFF録画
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
| T | 静止姿勢差補正のON/OFF |
| H | 髪の揺れ物のON/OFF |

## 体の生成

体は `tools/recipes.json` のマクロ値から全自動で生成します。身長は目標値を決めてマクロを較正済みです。再生成は次の手順です。

```sh
cd godot-mpfb
python3 tools/fetch_assets.py   # MPFB本体、CC0パック、クリップを.cacheへ取得
python3 tools/build_assets.py   # 体生成、後処理、クリップ変換
```

素材パックはCC0と確認できたものだけを `tools/packs.json` の許可リストに載せています。CC-BYパックは使いません。MPFB本体のコード（GPL）はツールとしてローカル実行するだけで、リポジトリへは入れていません。生成物の権利と素材の来歴は [THIRD_PARTY.md](THIRD_PARTY.md) にあります。

後処理では、全マテリアルが半透明（BLEND）になる書き出し結果を髪・眉・まつ毛以外は不透明に直し、テクスチャを縮小してJPEG化し、ウェイトを正規化しています。

## 静止姿勢差補正

補正は既定で有効です。取り込み時に不変として除去された回転トラック（鎖骨・脊柱等）へクリップ側の静止回転を補い、あわせて骨軸まわりのねじれ差をアニメーションキーへ焼き込みます。位置トラックと骨盤平行移動はクリップ側のままです。

結果は、待機で手が肩より後ろへ出る量が6体で0.43〜0.52mから0.020〜0.029mへ、拾うでは0.36〜0.38m後ろから0.08〜0.10m前へ変わり、共通定義の計測値は補正前とほぼ同一でした。判定基準と計測の詳細は [reports/summary.md](reports/summary.md) にあります。

## 髪の揺れ物

髪骨チェーンは体GLB・生成レシピ・素材台帳に触れず、実行時に `character/hair_sway.gd` が構築します。ポニーテール（成人女性）は1本4骨、ボブ（体重のある女性・高齢女性）は後面・左側面・右側面の3本各3骨、短髪の男性3体は頭蓋に密着するため対象外です。SpringBoneSimulator3Dで揺らし、コライダーは頭の球と首〜背面上部のカプセルだけに絞ります。既定は通常起動で有効、入力再生・代表カット・ギャラリーでは無効にしてベースラインを変えません。

判定: ポニーテールは最小試行として成立し、既定ONで採用します。ボブは破綻なし・効果小、短髪は該当なしです。判定基準とON/OFF差分画素数の表は [reports/summary.md](reports/summary.md) にあります。
