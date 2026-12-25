# CMUデータの条件文

このディレクトリは、CMU Graphics Lab Motion Capture Database由来の
データに関する条件の置き場所です。データ自体は同梱せず、
`tools/fetch_assets.py` で `.cache/cmu/` へ取得します。

公式サイトの文面は2026-12-25に直接取得を試みましたが、
接続タイムアウトと空応答で取得できませんでした。以下は検索エンジンの
クロールコピー（2026-12-17取得分）と二次引用で確認した条件です。
証拠水準は「公式文面の直接取得ではなく、クロールコピーと二次引用」
です。

確認できた条件の要点は次のとおりです。「free for all uses」だけでは
無条件ではありません。

- データは研究プロジェクトで自由に使えます
- 商用販売製品に含めてよいです
- ただし、データ自体を直接販売してはなりません。変換形式でも同じです
- FAQのクロールコピーでは、モーションキャプチャデータは許可なしで
  複製・改変・再配布できるとされています
- 品質は保証されません

謝辞文は公式文面の依頼どおり、そのまま入れます。

> The data used in this project was obtained from mocap.cs.cmu.edu.
> The database was created with funding from NSF EIA-0196217.

BVH変換はBruce Hahne（cgspeed）によるもので、取得元ミラーの
READMEFIRST.txtに変換の経緯が書かれています。変換版には先頭に
Tポーズフレームが追加され、関節名がMotionBuilder式に変更されています。
