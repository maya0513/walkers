# 素材台帳（godot-rocketbox）

## 体: Microsoft Rocketbox

- 出所: Microsoft、[Microsoft-Rocketbox](https://github.com/microsoft/Microsoft-Rocketbox)（アーカイブ済み）
- 取得日: 2026-12-24。固定コミット `0943055db6ec570bcef9f2c8b41c9e5467c808f9` のraw URLから、使う3体だけを取得しました。
- ライセンス: MIT。リポジトリへの同梱、商用利用、改変と改変物の配布ができます。著作権表示とライセンス文の保持が必要です。
- クレジット: `Microsoft Rocketbox (MIT License)`
- 使うのは体（FBXとテクスチャ）だけです。付属モーション（Assets/Animations）と顔用FBXは使いません。
- 加工: BlenderでGLBへ変換しました。テクスチャ参照をファイル名で同梱テクスチャへ張り替え、マテリアルを拡散と法線のみで作り直し（スペキュラは除去、粗さ0.8）、テクスチャを最大1024pxへ縮小し、スケールをメートルへそろえ、付属アニメーションを取り除きました。変換は `tools/convert_bodies.py` です。

| 体 | 原本FBX | 原本SHA-256 | 完成GLB | 完成SHA-256 |
|---|---|---|---|---|
| Female_Adult_07（成人女性（普段着）） | 591744バイト | `faaa677ad270784b87538d16839c179b0930a121fa0bb3fed8f3ed189b33a98a` | 7297304バイト | `293ada9e5ae6e6550929c94ecd4b52528308fe2331df7f77614004b905256276` |
| Male_Adult_04（成人男性（普段着）） | 571296バイト | `fe0d026bc59e7d7ea8f4049edf77ee8040e050224b44a10fb4727b9b3d6efba0` | 7275812バイト | `2fcc666a0300a5b2cfbae55326883a4cf077df3575366c52429c762aafc83161` |
| Medical_Female_01（医療職の女性（職業服）） | 583200バイト | `e5aeed027bfc6da910fcc4fc5c3eaabc8881541c60673b9466e908f9513e9618` | 6831900バイト | `04a85a5ee6b949dd1a52108473154affbe467895597d1dd442e6d525c9a65b70` |

テクスチャ原本は1体分約95MB（TGA 7枚）で、リポジトリには含めません。再取得は `tools/fetch_assets.py` です。

## モーション: Mesh2Motion

- 出所: Scott Petrovic、[Mesh2Motion](https://github.com/Mesh2Motion/mesh2motion-app)
- 取得日: 2026-12-24。固定コミット `342da14956893dab0d2a4687588c2ce09f423e01` のraw URLから、選別した30クリップとmanifestを取得しました。
- ライセンス: アート素材はCC0 1.0。リポジトリへの同梱、商用利用、改変と改変物の配布ができ、クレジットは必須ではありません。コードのMIT部分は同梱も実行もしていません。
- 選別: manifestでQuaternius由来とモーションキャプチャ由来のタグが付いたクリップは除外しました。
- 加工: `EXT_meshopt_compression` を解凍してGodotで読めるGLBにしました。変換は `tools/convert_clips.mjs`（glTF-Transform 4.5.1、meshoptimizer 1.3.0、Node 24）です。ループ指定は実行時に `character/character.gd` の表で与えます。

| クリップ | 原本SHA-256 | 完成GLB | 完成SHA-256 |
|---|---|---|---|
| Idle_Subtle（idle-subtle.glb） | `847e7940489504963800a04c5c25fdf29532b5f92064154c8a8cc87c74bdea30` | 61116バイト | `28a4902f1e884fc73231c481de64e5c5b4045ab355658c762974a3420df3964d` |
| Idle_Listening（idle-listening.glb） | `baf99e376c145322be3a4132603df41c9a125ec603df9f116beaca0011d20f81` | 61292バイト | `b551d8a678962ad69d2cd28f25c5498703329d649a6ff97bbe1e1ee17ff839b5` |
| Walk_Relaxed（walk-relaxed.glb） | `3c4faf439c45d808865ecf62c0f6c273b1899d70a37d3df3752e51fb92040b40` | 63580バイト | `521c473b4ed09de4de59b778f7a07fc9db39616823292ca91c442462fd1e1850` |
| Walk_Female（walk-female.glb） | `af85db7f3cc5889c9b035d18283e5454479f2bcde3501b10b4c11832cba3250e` | 69732バイト | `491b4d0e722dd15a176501aad3b8fed7eed88201b19c59002a4f03e1e8121d22` |
| Run_Female（run-female.glb） | `24f4fbe93f6be857e77a517b3d2c1bc5f5c21b2c7dc11099658e2b4590c8752f` | 59104バイト | `60620a7bfb6561114d814e5cc67e776002352e61cb03339310e40be029d8b4d6` |
| Walk_Backwards（walk-backwards.glb） | `8bda5df89c58b1cd7d8b1b25e577db53f71f6f2ae1b49049a097f9b515caf985` | 61192バイト | `0eecce6f5b4b6a5f83377358b75fb19fc72cc907bce1c031f1f06ce868317c9e` |
| Strafe_Left（strafe-left.glb） | `e71951fcfe62e967f1e514df1f33b9b5691c92868aa3857667fbccd8d83f9148` | 60568バイト | `3e417fb1f30e99c8c0c4c22c7f3eb44c91eb535eeb7a224afe1da7b77a18b294` |
| Strafe_Right（strafe-right.glb） | `a08aeaf5f88916b7c668a68e114ac3065ebd36098af4c0dc40cd12073d573713` | 60468バイト | `c13192499058bee2d90ca3a154f5d8ac4e9c243dada3bab8e962fd00ecfedfc5` |
| Jump_2（jump-2.glb） | `a76a0842d3f55e9da82a72fdec28e5f56a73311bdfe0b5ede364cc3eeae1d61b` | 61588バイト | `4115f65e5730c5d5c29c8dd816f30298d0463671319f720cd32eddf83b8fc87b` |
| Freefall（freefall.glb） | `af892d3b93bdaa937197a80b70c9dba1593f2fcc136324603a422b8288651df8` | 63440バイト | `eb3d5c947164b0ab75aa1d42037dd1ad395948dac6d5f376f3cddd31e7dae905` |
| Land_Three_Point（land-three-point.glb） | `a69e0a003e65357172b59d7583055637789b3e0697450eabbe3b00bc2e0e7063` | 67344バイト | `68ad742595f358e794ebc07647dc26eaefbeff01b7334be1390a771b4681669f` |
| Kneel（kneel.glb） | `2457c362480533e9f31c3ccd16625791dfd8737f125e2e77abd53029a3dd4418` | 68408バイト | `eb7aec6343b3900a7836a79c74f5c4cc1229a7917cdaa12ccfbef620a77bb386` |
| Pick_Up（pick-up.glb） | `e7cce9330a8402d733e06c60291667316182bf3f66b0e247478dfc66ebd75ff4` | 69472バイト | `f2a5a0562a9fe31f9c31b4864a5b3b64954c5be83e7ed7fd9128f790a97f606a` |
| Open_Door（open-door.glb） | `37b95b2d8b2e0c672068d7e7316f224b368232c3743daf0d7cb39c147aaebf18` | 86232バイト | `87df0568cbf06a64cc0c8e28c1068aa6b0afa2a8a22e7863b82db7ea3de1530a` |
| Rope_Pull（rope-pull.glb） | `607c859ba973964631575fb505e5c45ba9f7184b332c1586401f8a7833ddee00` | 65844バイト | `b0ab5c3afb767c6120af99654f8e678f6b4799256763429a00b044cdf4c34e5f` |
| Greeting（greeting.glb） | `abf286fad0374970d78e72f1d0d8ce190d4b6d976adf58d8bbd6072d873b88bf` | 83744バイト | `65ce25be0f5b67827eb553b1568a824cbf7a149b89a129c0e8a9e0b72da7ce4e` |
| Clapping（clapping.glb） | `4d603cf8b90b109950c82f73f11f00232c438670770a57a4ebb901a153319c5a` | 63368バイト | `310385fb5a37a3805f401d1766e1f244252056909ef395c77b13b457a2206c1b` |
| Head_Nod（head-nod.glb） | `8a44b309edc5c9371e10afa823caa48bfcb2d2cf4fe1faf98f036b429644a8d3` | 56320バイト | `55faf7b62581475b2d104ef034af0d489b51e1a285e471f2bd7afa368d4bdd8e` |
| Sit_Ground_Idle（sit-ground-idle.glb） | `4fd660495f41d22fb1229873395e66c15e1369b8481948c11507177ed0d2d74f` | 61672バイト | `faa4a8c1be6e39d1a4c01fcc55532fae2bb710139d0673c311ba9f3c30ed7bf8` |
| Sitting_Writing（sitting-writing.glb） | `4553a2491e586a1459c106d2b3829ba92783ea1b848612dc83b110749453ab85` | 62308バイト | `fbc45486d5d68c3d06f6cb7520b2908904db746fc67b1732bd7d689fac52ac93` |
| Sleeping（sleeping.glb） | `8da3191f387ca1c8fed4ad75b52555ac4c1a46538b7b2581eebead661c24b5fa` | 57808バイト | `6876c42f911cd1a1086bb5ec6b85a9fb0bc17a73f17d546e1cabeeb715776ca6` |
| Knock（knock.glb） | `829cd52d12607de4821f4eae344e3966d7f98e6b0114d181cf888c299f749042` | 64792バイト | `05370f9687cf170decefc50d78c22b0c8667ab1d460052b121c565f034222a4f` |
| Throw_Object（throw-ball.glb） | `2405f53a9c571f9d311f6370ffbcd7050d8d020b7747f4ca5927b9135f004ceb` | 69548バイト | `3d3f583e6392489b13921a7f2bd4ce434bc8146c622e8387e919cce9ded7dac8` |
| Crawl（crawl.glb） | `e8aa32a3796ff709930084a1b4683b200e7f6ae1dbd74840f01c73ec9de164be` | 66100バイト | `47014c2016d37fc42dc7065024a4363243f5623e044df9ab9646d24755f9f02e` |
| Swim_2（swim-2.glb） | `b955888a494c965eb5538051e9bb37d69649c01bcd3d16015d45f85c06063565` | 61720バイト | `5b7527bc965569938975825fb6ab52d88ee936ee1f9aafe76b65844ffa73eed7` |
| Climb_Ladder（climb-ladder.glb） | `8670c655c2122ab9c7e17e1e6ba491e520a7686979fbc5cee9bd94c8e02a4a6f` | 95640バイト | `4bdc57492e2e5eddd4641edec43863442af9d3ccd86866a8df7006d2b8f92aa8` |
| Kick_Front（kick-front.glb） | `44f265489d6f0c732be908919bc352b38fbcdf5dcf78ffac475f3d8e1e9e8fe2` | 61504バイト | `7a3964908879acdcfaf77006202045438e2ade2fe83e8b0736341b67d56ca5e4` |
| Dance_Arm_Pump（dance-arm-pump.glb） | `f74803590c39d8e12d9b535cb2c3056f2b8b3564ae6621fe625178caa92d0af8` | 66380バイト | `366cc0a90688b0c771ded3bc59caf0bbd86b9b0d1ec97b0646c40dbb31319a77` |
| Death_B（death-b.glb） | `ed3c28b7e5404e99b280a204c859b42d9e96ff87886f8280bb2d026d1a040150` | 67552バイト | `7270e4249f937b35911e5488c368b0c47761b36b5dab52f2aa67392aa3943a1c` |
| Zombie_Rise（zombie-rise.glb） | `529be972c672db9e54a7dab99aff13e7726059eaf61d3cf921152adc2e7caf33` | 75724バイト | `f831ff8dcfb4beaab6737d05b1e77d44514ca47969aeecce0a4857cfbcc887ed` |

## ツール

- Godot 4.8（MIT）とBlender 5.3.1（GPL）は実行エンジンと制作ツールです。配布物へバイナリは含めません。
- glTF-Transformとmeshoptimizerは変換ツールです。版は `package.json` と `package-lock.json`、Nodeの版は `mise.toml` で固定しています。
