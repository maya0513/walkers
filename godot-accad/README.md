# godot-accad

ACCAD Open Motion Project の収録モーション（BVH）を使い、方向転換と発進・停止の専用クリップを制御に組み込んだ実装です。

モーション: Open Motion Project by ACCAD / The Ohio State University、
[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。
素材の来歴と加工内容は [THIRD_PARTY.md](THIRD_PARTY.md) にあります。

## 軸の内訳

| 軸 | 内容 |
|---|---|
| 体 | ACCAD の22骨に一致するカプセル型マネキンを手続き生成（指なし、首・つま先あり）。リターゲットなし |
| モーション | Female1 の BVH から42クリップを選別・トリムして変換 |
| 制御 | 歩行・走行・後退・横移動は in-place の速度駆動、方向転換・発進・停止は専用クリップの root 軌跡で駆動 |
| エンジン | Godot 4.8 |

## プレビューと動作

![godot-accad 歩行](previews/godot-accad-walk-side.gif)

![godot-accad コンタクトシート](previews/godot-accad-contact.png)

### 動作一覧

第1層は対応し、第2層は横になる起きる・拾う・運ぶ・ジェスチャ・話す待機、第3層は這うが対応します（第2・3層の対応動作はギャラリーで再生します）。

- 該当なし: 座る立つ・押す引く・泳ぐ・登り・投げる・蹴る・踊る・転倒起き上がり・しゃがんだままの移動

坂・階段は専用クリップが無く、歩行クリップのまま地形に沿って移動します。足裏角度は地形に追従しません（足IKなし）。拾う・置くは箱の位置合わせと着脱まで含みます。転倒そのものは無く、起き上がりは横になる・起きるで代用しています。

### 映像

代表カット [正面](previews/godot-accad-front-1x.mp4) [正面0.5倍速](previews/godot-accad-front-0.5x.mp4) [側面](previews/godot-accad-side-1x.mp4) [側面0.5倍速](previews/godot-accad-side-0.5x.mp4) [斜め](previews/godot-accad-diag-1x.mp4) [斜め0.5倍速](previews/godot-accad-diag-0.5x.mp4)、ギャラリー [97.1秒・24動作](previews/godot-accad-gallery-diag-1x.mp4)

撮影距離は規約の約0.65倍です。

## 制御の考え方

移動量そのものが動作の意味であるかどうかで切り分けます。

- 定常の歩行・走行・後退・横移動・運搬・這う: in-place クリップを
  速度駆動し、待機・歩行・走行は速度ブレンドします。目標速度は
  クリップの自然速度（歩行1.06m/s、走行4.42m/s）に合わせています
- 方向転換（左右45・90・135度、180度、走行90度）: 入力方向との
  角度差が55度を超えたら、角度に合う転換クリップへ入り、root 軌跡の
  水平移動と向きの変化で体を駆動します。小さい角度差は向きの追従で
  吸収します
- 発進・停止・歩行と走行の間の遷移: 専用クリップの root 軌跡で
  駆動します。発進時に向きが大きく違う場合は、まず発進してから
  転換クリップへつなぎます
- ジャンプは物理の垂直移動と跳躍クリップの姿勢を組み合わせます
- 拾う・置く・しゃがむ・横になる・起きるは状態として扱い、
  運搬中は運搬歩行クリップと箱の表示を切り替えます

root 軌跡の状態では入力速度を加算せず、速度駆動の状態では root 変位を
使いません。各軸の権威は常にどちらか一方です。

## 起動

```sh
just demo-godot-accad     # デモ起動
just check-godot-accad    # 入力再生スモーク
just measure-godot-accad  # 共通定義の計測
just record-godot-accad   # 代表カットとギャラリーの録画
```

デモ操作: WASD 移動、Shift 走行、Space 跳躍、F 向き固定、
C しゃがみ、E 箱を持つ・置く、G 動作再生、Q・R カメラ回転。

素材の再取得と再変換:

```sh
python3 godot-accad/tools/fetch_assets.py
python3 godot-accad/tools/convert.py
```

## 構成

- `character/` — キャラクター制御。入力とカメラを持たず、移動方向と
  目標速度だけを受け取ります
- `demo/` — 評価コース兼デモ。入力再生、代表カット撮影、
  ギャラリー撮影を含みます
- `assets/` — 変換済みの体とクリップ（`character.glb`）と、
  root 軌跡を含むクリップ情報（`clips.json`）
- `tools/` — 取得・変換スクリプトと選別表（`selection.json`）。
  トリム範囲と方式は選別表に記録し、生成物は手で編集しません
- `previews/` — 代表カット6本、側面静止画、ギャラリー録画、
  歩行GIF、コンタクトシート
- `reports/` — 計測要約と計測結果
