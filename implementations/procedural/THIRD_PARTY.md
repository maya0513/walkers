# 素材とライセンス

procedural実装（旧Walkers）の来歴の正本です。全体の索引は[リポジトリのTHIRD_PARTY.md](../../THIRD_PARTY.md)、実装一覧は[README.ja.md](../../README.ja.md)を参照してください。対象バージョンはGodot 4.8 / Blender 5.3.1です。

## MakeHuman / MPFB — CC0 1.0 Universal

- 制作者：MakeHuman Community / MakeHuman Team。
- 元データ：`makehumancommunity/mpfb2`の `base.obj`、ゲームエンジン用骨定義、頂点ウェイト、男性成人用の公式体型ターゲット。
- 公式ライセンス説明：<https://static.makehumancommunity.org/about/license.html>
- 元リポジトリ：<https://github.com/makehumancommunity/mpfb2>
- 改変：ヘルパーの除去、メートル単位への変換、身長1.78mの標準的な成人男性の体型への調整、Tポーズ化、ボーン名標準化、ウェイト4影響への正規化、マテリアルと編集用リグ、モーションの追加。
- 体型には`african-male-young`、`asian-male-young`、`caucasian-male-young`を各1/3、`universal-male-young-averagemuscle-averageweight`を1で適用しています。地域別ターゲットの混合は今回の中立的なマネキンを作る設定です。男性・若年成人・中間の筋肉量と体重を選び、特定個人や特定集団の標準値と主張するものではありません。
- 同梱するのはCC0のグラフィック用コア素材です。MPFB本体のGPLソースコードは同梱・転用していません。

## Universal Animation Library Standard — CC0 1.0 Universal

- 制作者：Quaternius。配布元は共同アニメーターとしてGonzalo Furnierもクレジットしています。
- 公式配布：<https://quaternius.itch.io/universal-animation-library>
- 公式紹介：<https://quaternius.com/packs/universalanimationlibrary.html>
- 取得した原本：2025-06-10配布のStandard FREE版のglTFを保存したJ-PonzoのCC0ミラー。
- ミラー：<https://github.com/J-Ponzo/gltf-universal-animation-library>
- 参照した原動作：`Idle_Loop`、`Walk_Loop`、`Jog_Fwd_Loop`。同梱の`Idle`は肩や全身を揺らさない直立へ作り直しています。
- 現行の動作は歩容の参考文献を踏まえ、姿勢・体幹・腕・脚のカーブを新規に組み立てています。Quaterniusの元リグと原動作は比較・編集の参考資料として保持しています。現行モーションの上半身へ原動作の回転をそのまま転用していません。
- 無料glTFからBlenderで編集用データを作成しています。有料Source版の `.blend` は使用していません。

原本のライセンス全文は `source/third_party/quaternius/LICENSE` に収録しています。同じCC0 1.0文面を `LICENSE-ASSETS.txt` にも同梱しています。

## Walkersで制作した内容

- GDScript、Python、シェーダー、設定・検証用コード：MIT（`LICENSE`）。
- 新規キャラクター加工、リグ、アニメーション、PNG、JPG、GIF、比較MP4、および`docs/images/`の解説用SVG：CC0 1.0 Universalとして提供します。
- ライセンス対象を除き、GodotやBlenderの実行バイナリ、追加アドオン、OSのフォントは配布物に含めません。

## 動作の参考文献

[自然な歩行と、ゆったりしたジョギングを読む](docs/gait_reference.ja.md)に、研究論文・運動指導資料16件の著者、年、題名、URL、参照箇所をまとめています。これらは動きを観察し説明するための文献です。各文献の画像、図表、映像の権利はそれぞれの権利者に帰属し、リンク先の資料をCC0として再配布するものではありません。元画像や動画は成果物へ同梱していません。解説の模式図はこのプロジェクトで新規制作しています。

### 独立比較に使用したFukuchi公開計測データ — CC BY 4.0

- 制作者：Reginaldo K. Fukuchi、Claudiane A. Fukuchi、Marcos Duarte。
- 走行：[Figshare 4543435 v5](https://doi.org/10.6084/m9.figshare.4543435.v5)、原著の参加者001〜028、2.5・3.5m/s。
- 歩行：[Figshare 5722711 v6](https://doi.org/10.6084/m9.figshare.5722711.v6)、原著の若年参加者01〜24、一人ずつ手すりを持たない最寄1.4m/sの試技。
- ライセンス：[Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)。元の公開データと本文の統計的記述をCC0素材と混同しません。
- 利用内容：原著の角度定義に従う股・膝・足首のイベント値、300Hzの床反力から接地時間・周期・支持割合を新規集計し、独立比較の統計としました。時間波形の配布、モーションへのリターゲット、記録波形へ生成軌道を当てはめる処理は行いません。キャラクター、リグと独自アニメーションのCC0条件を維持します。
- 原本はGit無視対象の`.cache/gait_reference/`へ保存し、ZIPへ同梱しません。配布する[独立集計記録](reports/gait_reference_metrics.json)には取得版、個別SHA-256、元ファイルID、処理方法、分布だけを記録します。統計は著者名・元資料・変更内容を付記したCC BY資料の分析記録であり、CC0アセット一覧の対象外です。
- 再生成は`/usr/bin/python3 tools/reference_gait.py --fetch`、取得済み原本によるオフライン照合は`/usr/bin/python3 tools/reference_gait.py --check`。通常のGodot実行とモーション制作はこのキャッシュやダウンロードに依存しません。
- 追加の[離地付近の集計](reports/departure_reference_summary.json)は、同じ走行データv5の原著28名・2.5m/sについて、20Nを超える最後の正規化支持サンプル、その後3%周期の膝角変化、付近の最小膝角の時刻を集計しています。`tools/analyze_departure_reference.py`で取得済み原本から再計算できます。101点の正規化信号に基づくため、連続した正確な離地時刻や実装の幾何膝角と同一視しません。上記と同じ帰属付き分析記録です。
- [関節の速度・加速度の独立集計](reports/gait_rate_reference.json)は同じ28名・2.5m/sの平均解剖角度について、原床反力の周期から時刻を近似して中央差分を計算したものです。原著の10Hzフィルター、101点の平均化、角度定義の違いを記録しています。生成モーションへ波形をコピーする入力ではありません。
- [足首と離地の独立集計](reports/ankle_departure_reference.json)はFukuchiらの走行v5・原著28名と歩行v6・原著若年24名について、最後の支持サンプルと前後10%周期の底屈角を集計します。[支持中央の荷重集計](reports/support_loading_reference.json)は同じ走行群の2.5m/sについて、正規化支持区間の25〜70%の垂直荷重最小値と最大荷重の時期を集計します。いずれも著者・元データの版・個別ハッシュ・計算内容を記した帰属付き分析記録で、CC0素材ではありません。原波形を制作アニメーションへ取り込まず、個々の人やキャラクターの理想値とも扱いません。
- Bath BATH-01341（Carterほか、2024、CC BY 4.0）は説明書と取得条件の確認にとどめ、配布する統計の根拠やモーション素材としては使用していません。

### 部分質量・慣性モデルの技術資料

- de Leva, P.（1996）“Adjustments to Zatsiorsky-Seluyanov's segment inertia parameters.” *Journal of Biomechanics*, 29(9), 1223–1230. DOI: [10.1016/0021-9290(95)00178-6](https://doi.org/10.1016/0021-9290(95)00178-6)。[書誌情報・要旨（PMID 8872282）](https://pubmed.ncbi.nlm.nih.gov/8872282/)。2026年10月20日確認。
- 利用内容：男性の部分質量・重心比を参考に、全身質量を1へ正規化した独自の計算モデルを構成しています。胴体は一つの部分、頭や足などは関節位置による代理形状、横軸の自転は細長い棒状慣性の近似です。軸回りのねじり慣性を推定せず、筋・軟部組織を含む精密な人体モデルではありません。
- この文献を歩行やジョギングの動作素材として使ったものではなく、床反力・足圧を実測したものでもありません。原著の本文・図表は配布しません。実装・適用範囲は[モーション生成の技術メモ](docs/motion_generation.ja.md)に記載し、人間向けの歩き方・走り方の解説とは分けています。

## 固定バージョンとハッシュ

`source/third_party/manifest.json`に、原本ごとのリポジトリ、コミットSHA、取得URL、SHA-256を記録しています。`tools/validate_assets.py`で同梱原本のハッシュを再検証できます。


### 胴体モデルの基準点の照合

- de Leva (1996), DOI:10.1016/0021-9290(95)00178-6 と、[HAS Motion公式パラメータ表](https://has-motion.com/wiki/doku.php?id=visual3d%3Adocumentation%3Adefinitions%3Aadjusted_zatsiorsky-seluyanov_s_segment_inertia_parameters)を、CERV–MIDHの男性質量・重心・回転半径の規約の照合に用いています。
- Bova, M., Massaro, M., Petrone, N. (2020), “A Three-Dimensional Parametric Biomechanical Rider Model for Multibody Applications”, Applied Sciences10,4509, [DOI](https://doi.org/10.3390/app10134509), AppendixA.1/TableA1。基準点と座標の変換を照合する資料で、走行の運動素材ではありません。原著の図表・PDFは配布しません。
- モデル上の代理点・等方慣性の制限と、旧係数からの修正は[技術メモ](docs/motion_generation.ja.md)と[監査記録](reports/body_model_audit.json)へ分けて記載しています。新しい力学値を、旧モデルの検証記録と混同しません。
