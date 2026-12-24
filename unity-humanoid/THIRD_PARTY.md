# 素材台帳

取得日はいずれも2026-12-25。itch.io公式配布ページから無料Standard版を取得し、SHA-256で固定している（`tools/fetch_assets.py`）。有料版・Asset Store素材は使っていない。

| 素材 | 出所 | ライセンス | 同梱 | 商用 | 改変・派生配布 | 帰属表示 |
|---|---|---|---|---|---|---|
| Universal Animation Library 1 Standard（UAL1、Unity向けFBX 43クリップ、root motion版とin-place版） | Quaternius、itch.io `universal-animation-library` | CC0 1.0（同梱License.txt、[licenses/UAL1-License.txt](licenses/UAL1-License.txt)） | しない（各約24MB。再取得スクリプト＋ハッシュ固定） | 可 | 可 | 不要（来歴として本表に記録） |
| Universal Base Characters Standard（Superhero Female / Male FullBody FBX） | Quaternius、itch.io `universal-base-characters` | CC0 1.0（同梱License_Standard.txt、[licenses/UniversalBaseCharacters-License.txt](licenses/UniversalBaseCharacters-License.txt)） | する（計約1.8MB） | 可 | 可 | 不要（来歴として本表に記録） |
| Unity Editor 6000.6.4f1 | Unity Technologies | Unity Personal | しない（Editor再配布不可） | Personal資格の範囲 | — | — |
| Animation Rigging 1.3.0 | Unity公式パッケージ | Unity Companion License | しない（Packages/manifest.jsonで固定しUPM解決） | 可 | — | — |

## ハッシュ（SHA-256）

- UAL1 Standard zip（15,904,933バイト）: `cc73fc4e495b82958207316596317a3f40b9fa38065bde1027937452da537724`
- `UAL1_Standard.fbx`: `21b32d912da3cb93426d974fb945e86f5b2e86970acd2ce89905e0fbf9f1dcc2`
- `UAL1_Standard_RM.fbx`: `5a5f5de6f18e9c91cdbc40eb26319ec85cc45070bc00965bc2737beb4b2984ea`
- Universal Base Characters Standard zip（128,968,391バイト）: `fdbf1804c90dfc1ea03e992bff7da2dfd1a79318e13270a660180f9308455f40`
- `Superhero_Female_FullBody.fbx`: `0727e7b236eeea4115531e07aeb2bb7690c1a58155f743bbf54282944fb97ea9`
- `Superhero_Male_FullBody.fbx`: `79344418d754a59730b79d1874752e9592143db34abe8adf138fa9a92a4768e9`

## 注意

- UAL1はGodot側実装で使っているQuaterniusクリップの原典FBXである。クリップ専用FBXも自身の骨格からHumanoid Avatarを生成し、CopyFromOtherは使わない。
- 体2体は同じ作者の同じシリーズで、身長・脚長比の差は小さい。身長比の違う条件として女性体の0.75倍スケール変種を計測条件に加えている（均一スケールであり骨格比率の差ではない）。
- Unity Personalの資格は直近12か月のTotal Finances 200,000米ドル以下。第三者が再現する場合は各自のUnity IDとPersonal資格が必要。
