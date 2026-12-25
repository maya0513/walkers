# 素材台帳（godot-cmu-stairs）

## CMU Graphics Lab Motion Capture Database

| 項目 | 内容 |
|---|---|
| 出所 | Carnegie Mellon University Graphics Lab。BVH変換はBruce Hahne（cgspeed） |
| 取得日・版 | 2026-12-25。BVH変換版（2010年版）を、ミラー `una-dinosauria/cmu-mocap` のコミット `09a07f54f3bbb58797325f009282d0b2048a2871` から取得 |
| URL | 公式: https://mocap.cs.cmu.edu/ （直接取得は接続タイムアウトで未取得）。取得元: https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/09a07f54f3bbb58797325f009282d0b2048a2871/data/083/83_32.bvh ほか下表の9ファイル |
| ライセンス | 公式文面は直接取得できず、検索エンジンのクロールコピーと二次引用で確認。条件文は [cmu-data/NOTICE.md](cmu-data/NOTICE.md) |
| 同梱可否 | 同梱しない。再取得スクリプトとSHA-256固定で賄い、取得物は `.cache/cmu/` に置く |
| 商用可否 | クロールコピーの文面では、商用販売製品に含めてよい |
| 改変・派生配布の可否 | FAQのクロールコピーでは、複製・改変・再配布は許可なしで可能。ただしデータ自体の直接販売は変換形式でも不可 |
| ツールと出力の別 | 変換ツールは使っていない。自作パーサで読み、FKで再生する |
| 帰属表示の要否 | 依頼の形で謝辞文が示されている。[cmu-data/NOTICE.md](cmu-data/NOTICE.md) とREADMEに入れる |
| 改変内容 | 先頭Tポーズフレームの除外、長さ換算（係数0.056444）、座標変換、階段形状の推定。クリップ自体の編集はしていない |
| ハッシュ | 下表のSHA-256（取得したBVHファイル） |

The data used in this project was obtained from mocap.cs.cmu.edu.
The database was created with funding from NSF EIA-0196217.

## クリップごとの出典

元の説明文は公式索引のクロールコピーによるものです。取得元URLは
`https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/09a07f54f3bbb58797325f009282d0b2048a2871/data/<subject>/<file>`、
公式の原本は `http://mocap.cs.cmu.edu/subjects/<subject>/<subject>_<trial>.amc`
です。取得日は全件2026-12-25、変換内容はBVH変換版の測定と再生のみです。

| subject/trial | 元の説明文 | SHA-256 |
|---|---|---|
| 83/27 | walk forward stepping up stairs | `65239ea52f4aebc980ed613d4136049961c5f044614017571d68c0f6fce02cfd` |
| 83/28 | walk forward stepping up stairs | `e99c909c74b1e5c69c77bf1e386526efc86733b37ee51441c29e5b43987d2823` |
| 83/29 | walk forward stepping up stairs | `1c15492d549131dd0ac3c6f400d2a63b35521abfa45d889923bb299c4e423f48` |
| 83/30 | walk forward stepping up stairs | `92db73a9d156d680a7dafb0f4e026c8b945619970beb71598fd48e39b1a90e39` |
| 83/31 | walk forward stepping up stairs | `cde7f1bfd4e6d7d0c5388058b91dd38207059b0f79f0388f53f7514e2adff25e` |
| 83/32 | walk forward stepping up stairs | `36c8dda9408797f60263207f22d716081355f9ab6d15913786dd4a68770d83c9` |
| 83/34 | walk forward and up stairs | `e2f1e77432fdb2697f895de05c7f625a0d3d57bfe7e3c4951ec886911889a174` |
| 83/35 | walk forward and stepping up stairs | `14949e5f25991aa27a8d33eef97ec14be9e93195458cb57d585a0dd30e6195a4` |
| 143/17 | （対照用。説明文は未確認） | `604489372a2b8ff2b6990c77e99d2e34db34037c146b865d9bda1544864b32ed` |

## 自作部分

体（カプセル型マネキン）、階段形状、パーサ、デモのコードは自作で、
コードはMITです。Godot Engineは実行エンジンで、同梱しません。
