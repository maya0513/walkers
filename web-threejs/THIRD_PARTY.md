# web-threejs 素材台帳

素材の来歴の正本です。取得日は2026-12-25です。
選別表とハッシュは [assets/metadata.json](assets/metadata.json) にあります。

## Mesh2Motion マネキンとクリップ

| 項目 | 内容 |
|---|---|
| 出所 | Mesh2Motion（Scott Petrovic）、公式リポジトリ https://github.com/Mesh2Motion/mesh2motion-app |
| 取得日・版 | 2026-12-25、コミット `342da14956893dab0d2a4687588c2ce09f423e01` に固定 |
| URL | https://raw.githubusercontent.com/Mesh2Motion/mesh2motion-app/342da14956893dab0d2a4687588c2ce09f423e01/static/assets/human/model.glb ほか、ファイルごとのURLは metadata.json の source_path から組み立てます |
| ライセンス | アート素材はCC0 1.0。全文は [assets/LICENSE-CC0.md](assets/LICENSE-CC0.md) に同梱 |
| 同梱可否 | 可。原本GLBを加工せず同梱しています |
| 商用可否 | 可 |
| 改変・派生配布の可否 | 可 |
| ツールと出力の別 | Mesh2Motionのコード（MIT）は使っていません。素材だけを使います |
| 帰属表示の要否 | 不要。来歴として「3D models and animations by Mesh2Motion, CC0 1.0」と記します |
| 改変内容 | なし。クリップの選別と実行時の再生だけです。アニメーションGLBは `EXT_meshopt_compression` 必須の原本のままです |
| ハッシュ | metadata.json にファイルごとのSHA-256を記録しています。manifest.json のSHA-256は `a9fa1b1d2041c42bb3764cd18ff619e19d2d9bafaee0dbe3d49031546bab736e` |

選別は体1件とクリップ9件です。Idle_Subtle、Walk_Female、Run_Female、
Walk_Backwards、Strafe_left、Strafe_right、Jump_2、Crouch_Idle、Crouch_Walk。
モーションキャプチャ由来のクリップは含めていません。

## Quaternius由来クリップ（Crouch_Idle、Crouch_Walk）

| 項目 | 内容 |
|---|---|
| 出所 | Quaternius Universal Animation Library 1・2。Mesh2Motion経由で取り込まれたもの |
| 取得日・版 | Mesh2Motionの上記コミット経由。原典は無料Standard版 |
| URL | https://quaternius.com/packs/universalanimationlibrary.html |
| ライセンス | CC0 1.0（公式パックページとitch.ioの表示。Standard版収録を対応表で確認済みの範囲） |
| 同梱可否 | 可（確認できたものだけ） |
| 商用可否 | 可 |
| 改変・派生配布の可否 | 可 |
| ツールと出力の別 | 該当なし |
| 帰属表示の要否 | 不要。来歴として「Animations by Quaternius (Universal Animation Library), CC0 1.0」と記します |
| 改変内容 | なし |
| ハッシュ | metadata.json に記録しています |

## three.js

| 項目 | 内容 |
|---|---|
| 出所 | three.js authors、https://threejs.org/ |
| 取得日・版 | 2026-12-25、npm `three@0.188.0` に固定（package.json と package-lock.json） |
| URL | https://registry.npmjs.org/three |
| ライセンス | MIT |
| 同梱可否 | コードは同梱せず、npmで取得します。node_modules はコミットしません |
| 商用可否 | 可 |
| 改変・派生配布の可否 | 可（著作権表示の保持が条件） |
| ツールと出力の別 | ライブラリとして実行時に使います。MeshoptDecoder も three.js 同梱のものを使います |
| 帰属表示の要否 | MITの著作権表示を保持します |
| 改変内容 | なし |
| ハッシュ | package-lock.json の integrity で固定しています |

## playwright-core（録画ツール）

| 項目 | 内容 |
|---|---|
| 出所 | Microsoft、https://playwright.dev/ |
| 取得日・版 | 2026-12-25、npm `playwright-core@1.66.1` に固定 |
| URL | https://registry.npmjs.org/playwright-core |
| ライセンス | Apache-2.0 |
| 同梱可否 | コードは同梱せず、npmで取得します |
| 商用可否 | 可 |
| 改変・派生配布の可否 | 可 |
| ツールと出力の別 | 録画時のブラウザ操作だけに使うツールです。ブラウザ本体はシステム導入のChromeを使い、環境変数 `CHROME` で差し替えられます |
| 帰属表示の要否 | Apache-2.0の表示を保持します |
| 改変内容 | なし |
| ハッシュ | package-lock.json の integrity で固定しています |
