# godot-kaykit

KayKit Character Animations（CC0）の手付けクリップ集とマネキンを使い、Godot 4.8で日常動作を試す実装です。

| 軸 | 内容 |
|---|---|
| 体 | KayKitのマネキン（Rig_Medium、23骨、指なし、首なし） |
| モーション | KayKit Character Animations Free 1.1の手付けクリップ |
| 制御 | 速度駆動in-place。Idle/Walk/Runの速度ブレンドと、日常動作クリップの順次再生 |

## プレビューと動作

![godot-kaykit 歩行](previews/godot-kaykit-walk-side.gif)

![godot-kaykit コンタクトシート](previews/godot-kaykit-contact.png)

### 動作一覧

第1層は対応し、代表カットで確認できます。第2・3層の対応動作はギャラリー再生です。

- 対応（ギャラリー再生）: 座る立つ・横になる起きる・拾う・ジェスチャ（第2層）、這う・投げる・転倒（第3層）
- 該当なし: 運ぶ・押す引く・話す待機（第2層）、泳ぐ・登り・蹴る・踊る・起き上がり（第3層）

方向転換・発進停止・坂・階段に専用クリップはなく、方向転換では足裏がその場で回り、階段は坂状の当たり判定です。横移動は走行クリップのみです。座る・立つは椅子と床の両方、ジェスチャは手振り・歓声・使うで、ギャラリーには層外の腕立て伏せ・腹筋も含みます。日常動作は椅子や小物へ位置を合わせてクリップを見せる展示で、手の位置合わせや小道具の着脱はなく、拾うでは小物に手が届く前に動作が終わります。指・首がないため、手の形による説得力と視線制御はありません。

### 映像

代表カット: [正面](previews/godot-kaykit-front-1x.mp4) [正面0.5倍速](previews/godot-kaykit-front-0.5x.mp4) [側面](previews/godot-kaykit-side-1x.mp4) [側面0.5倍速](previews/godot-kaykit-side-0.5x.mp4) [斜め](previews/godot-kaykit-diag-1x.mp4) [斜め0.5倍速](previews/godot-kaykit-diag-0.5x.mp4)　ギャラリー: [50.1秒・12動作](previews/godot-kaykit-gallery-diag-1x.mp4)

## 起動

リポジトリ直下で `just demo-godot-kaykit` を実行するか、Godot 4.8でこのディレクトリの `project.godot` を開いてF5を押します。

| 入力 | 操作 |
|---|---|
| WASD / 矢印 | カメラ基準で移動 |
| Shift | 走行 |
| Space | ジャンプ |
| Ctrl | しゃがみ |
| F | 向き固定の切替（後退と横移動の確認用） |
| Q / E | 日常動作の選択 |
| R | 選択した日常動作を再生 |
| 右ドラッグ / ホイール | 視点回転 / 距離 |

## 体と速度

元の体は高さ約1.31mのデフォルメ体です。実寸の家具や階段と並べて評価できるよう、表示だけを1.30倍して約1.70mに置いています。体型の比率は変わらないため、成人プロポーションの評価ではありません。

移動速度はクリップの自然速度（表示スケール換算の推定値）に合わせ、再生速度は変えていません。

| 動作 | クリップ | 速度 |
|---|---|---|
| 歩行 | Walking_A | 約0.96 m/s |
| 走行 | Running_A | 約2.38 m/s |
| 後退 | Walking_Backwards | 約0.96 m/s |
| 横移動 | Running_Strafe_Left / Right | 約2.38 m/s |
| しゃがみ移動 | Crouching | 約0.64 m/s |

歩行と走行は成人としては遅めで、早回しせず素材の特性としてそのまま見せています。

## 評価

`just check-godot-kaykit` で共通シナリオを入力再生し、計測要約を表示します。シナリオと計測の規約は [../docs/evaluation.md](../docs/evaluation.md) にあります。録画は `just record-godot-kaykit` で代表カットを、`just record-gallery-godot-kaykit` で日常動作12項目のギャラリー（斜め・通常速度、50.1秒）を `previews/` へ置きます。コンタクトシートはギャラリー再録画時に作り直します。

撮影距離は規約の1.25倍です。

計測は `just measure-godot-kaykit` で `reports/replay.json` へ保存します。最終判定は目で行い、数値は判断材料として [reports/summary.md](reports/summary.md) に記録します。

## 素材とライセンス

素材はCC0で、商用利用と再配布ができ、帰属表示は不要です。取得手順、版、ハッシュは [THIRD_PARTY.md](THIRD_PARTY.md) にあります。
