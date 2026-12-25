# 素材とライセンスの索引

素材の出所、版、ハッシュ、加工内容の正本は各実装の `THIRD_PARTY.md`
です。このファイルはその索引です。

## 実装

| 実装 | コード | モデル | モーション | 詳細 |
|---|---|---|---|---|
| [godot-100style](godot-100style/README.md) | MIT | CC0 1.0（形状・ウェイト） | CC BY 4.0（100STYLE由来、クレジット必須） | [godot-100style/THIRD_PARTY.md](godot-100style/THIRD_PARTY.md) |
| [godot-kaykit](godot-kaykit/README.md) | MIT | CC0 1.0 | CC0 1.0 | [godot-kaykit/THIRD_PARTY.md](godot-kaykit/THIRD_PARTY.md) |
| [godot-mesh2motion](godot-mesh2motion/README.md) | MIT | CC0 1.0 | CC0 1.0 | [godot-mesh2motion/THIRD_PARTY.md](godot-mesh2motion/THIRD_PARTY.md) |
| [godot-rocketbox](godot-rocketbox/README.md) | MIT | MIT（Rocketbox） | CC0 1.0（Mesh2Motion） | [godot-rocketbox/THIRD_PARTY.md](godot-rocketbox/THIRD_PARTY.md) |
| [godot-mpfb](godot-mpfb/README.md) | MIT | CC0 1.0（MPFB生成） | CC0 1.0（Mesh2Motion） | [godot-mpfb/THIRD_PARTY.md](godot-mpfb/THIRD_PARTY.md) |
| [godot-accad](godot-accad/README.md) | MIT | 自作（カプセル型マネキン） | CC BY 3.0（ACCAD、クレジット必須） | [godot-accad/THIRD_PARTY.md](godot-accad/THIRD_PARTY.md) |
| [godot-body-swap](godot-body-swap/README.md) | MIT | CC0 1.0（Mesh2Motion、MPFB生成）とMIT（Rocketbox） | CC0 1.0（Mesh2Motion、Quaternius由来16件を含む） | [godot-body-swap/THIRD_PARTY.md](godot-body-swap/THIRD_PARTY.md) |
| [godot-motion-matching](godot-motion-matching/README.md) | MIT | 自作（カプセル型マネキン） | CC BY 3.0（ACCAD、クレジット必須） | [godot-motion-matching/THIRD_PARTY.md](godot-motion-matching/THIRD_PARTY.md) |
| [godot-mm-hybrid](godot-mm-hybrid/README.md) | MIT | MIT（Rocketbox） | CC BY 3.0（ACCAD、クレジット必須）とCC0 1.0（日常動作） | [godot-mm-hybrid/THIRD_PARTY.md](godot-mm-hybrid/THIRD_PARTY.md) |
| [web-threejs](web-threejs/README.md) | MIT | CC0 1.0（Mesh2Motion） | CC0 1.0（Mesh2Motion、Quaternius由来2件を含む） | [web-threejs/THIRD_PARTY.md](web-threejs/THIRD_PARTY.md) |
| [unity-humanoid](unity-humanoid/README.md) | MIT | CC0 1.0（Quaternius Universal Base Characters） | CC0 1.0（Quaternius UAL1、再取得スクリプトで取得） | [unity-humanoid/THIRD_PARTY.md](unity-humanoid/THIRD_PARTY.md) |
| [godot-cmu-stairs](godot-cmu-stairs/README.md) | MIT | 自作（カプセル型マネキン） | CMU条件（公式文面は直接取得できずクロールコピーと二次引用で確認、データ自体は同梱しない） | [godot-cmu-stairs/THIRD_PARTY.md](godot-cmu-stairs/THIRD_PARTY.md) |

## 参考元

| 参考元 | 使っている場所 | 使い方 | ライセンス |
|---|---|---|---|
| [MakeHuman / MPFB](https://static.makehumancommunity.org/about/license.html) コア人体・GameEngineリグ・ウェイト | godot-100style | 人体の土台素材として加工。MPFB本体のGPLコードは同梱していない | CC0 1.0 |
| [100STYLE Dataset](https://www.ianxmason.com/100style/)（Ian Mason、Sebastian Starke、Taku Komura） | godot-100style | 15動作の収録元。リターゲット、鏡像、半周期平均などの加工あり | CC BY 4.0 |
| [Quaternius Universal Animation Library](https://quaternius.com/packs/universalanimationlibrary.html) | godot-100style | 指の静的ポーズのみ | CC0 1.0 |
| Fukuchiらの公開歩行・走行計測データ（[Figshare](https://doi.org/10.6084/m9.figshare.5722711)） | docs | [歩容の読み物](docs/gait_reference.md) の独立集計の統計のみ | CC BY 4.0 |
| [KayKit Character Animations](https://kaylousberg.itch.io/kaykit-character-animations)（Kay Lousberg） | godot-kaykit | Rig_Mediumの4セットを原本のまま同梱。表示スケールとループ指定は実行時 | CC0 1.0 |
| [Mesh2Motion](https://github.com/Mesh2Motion/mesh2motion-app)（Scott Petrovic） | godot-mesh2motion | マネキンと選別クリップ69件を同梱。モーションキャプチャ由来は除外 | CC0 1.0（アート素材） |
| Quaternius（Universal Animation Library 1・2） | godot-mesh2motion | Mesh2Motion経由のQuaternius由来クリップ16件。Standard版収録を対応表で確認したものだけ | CC0 1.0 |
| [Microsoft Rocketbox](https://github.com/microsoft/Microsoft-Rocketbox)（Microsoft） | godot-rocketbox | 完成体3体をGLBへ変換して同梱。付属モーションは使わない | MIT |
| [Mesh2Motion](https://github.com/Mesh2Motion/mesh2motion-app)（Scott Petrovic） | godot-rocketbox | 選別クリップ30件を解凍して同梱。Quaternius由来とモーションキャプチャ由来は除外 | CC0 1.0（アート素材） |
| [MPFB](https://github.com/makehumancommunity/mpfb2)（MakeHuman Community） | godot-mpfb | 生成ツールとしてローカル実行。CC0パックのみ使用し、生成した6体を同梱。GPLコードは同梱していない | CC0 1.0（資産・出力） |
| [Mesh2Motion](https://github.com/Mesh2Motion/mesh2motion-app)（Scott Petrovic） | godot-mpfb | 選別クリップ36件を解凍して同梱。Quaternius由来とモーションキャプチャ由来は除外 | CC0 1.0（アート素材） |
| [ACCAD Open Motion Project](https://accad.osu.edu/research/motion-lab/mocap-system-and-data)（Ohio State University） | godot-accad | Female1のBVHから42クリップを選別し、トリムとin-place化をして同梱 | CC BY 3.0 |
| [ACCAD Open Motion Project](https://accad.osu.edu/research/motion-lab/mocap-system-and-data)（Ohio State University） | godot-motion-matching | Female1の移動系40クリップを変換し、左右反転版と合わせてデータベースとして同梱 | CC BY 3.0 |
| [ACCAD Open Motion Project](https://accad.osu.edu/research/motion-lab/mocap-system-and-data)（Ohio State University） | godot-mm-hybrid | Female1の移動系40クリップを変換し、左右反転版と合わせてデータベースとして同梱。実行時にRocketbox骨格へリターゲット | CC BY 3.0 |
| [Microsoft Rocketbox](https://github.com/microsoft/Microsoft-Rocketbox)（Microsoft） | godot-mm-hybrid | 成人女性1体をGLBへ変換して同梱。付属モーションは使わない | MIT |
| [Mesh2Motion](https://github.com/Mesh2Motion/mesh2motion-app)（Scott Petrovic） | godot-mm-hybrid | 日常動作クリップ12件を選別して同梱（Quaternius由来を含む） | CC0 1.0（アート素材） |
| [Mesh2Motion](https://github.com/Mesh2Motion/mesh2motion-app)（Scott Petrovic） | web-threejs | マネキンと選別クリップ9件を原本のまま同梱。モーションキャプチャ由来は除外 | CC0 1.0（アート素材） |
| [three.js](https://threejs.org/) | web-threejs | 実行エンジン。npmで版を固定し、同梱しない | MIT |
| [Quaternius](https://quaternius.com/) | unity-humanoid | UAL1とUniversal Base CharactersのStandard版FBX。体は同梱、クリップFBXは再取得スクリプトで取得 | CC0 1.0 |
| Unity Editor 6000.6.4f1 | unity-humanoid | 実行エンジン。同梱・再配布しない | Unity Personal |
| [CMU Graphics Lab Motion Capture Database](https://mocap.cs.cmu.edu/)（Carnegie Mellon University、BVH変換はBruce Hahne） | godot-cmu-stairs | Subject 83の階段候補8件と対照1件を測定し、trial 32を再生。データ自体は同梱せず再取得方式 | CMU条件（データ自体の直接販売は変換形式でも不可、謝辞文あり） |
| 歩容の研究論文・運動指導資料・映像 | docs | 観察と説明のための参考。同梱せず、[歩容の読み物](docs/gait_reference.md) からリンク | 各権利者 |
| [Godot Engine](https://godotengine.org/) 4.8 / [Blender](https://www.blender.org/) 5.3.1 | godot-100style | 実行エンジンと制作ツール。配布物へバイナリは含めない | MIT / GPL（ツールのみ） |

`docs/images/` の模式図は新規制作で、CC0 1.0 です。
