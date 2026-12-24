# 素材とクレジット

モデル本体：MakeHuman Community / MPFB core assets — CC0 1.0。
https://static.makehumancommunity.org/about/license.html

全15動作：The 100STYLE Dataset — Ian Mason, Sebastian Starke, Taku Komura — CC BY 4.0。
https://www.ianxmason.com/100style/
https://zenodo.org/records/8127870
https://creativecommons.org/licenses/by/4.0/

加工：既存の収録動作を切り出し、Godot標準のHumanoidリターゲット、Blender標準の鏡像貼り付けと姿勢ブレンドによる左右対称化、ループ・端点の接続、基準姿勢・足高の調整、Root Motionの分離、60fpsベイクを行いました。原作者による本製品の推奨を示すものではありません。

基準姿勢の固定補正：歩行の足先を外へ12度、ジョグを外へ10度、移動動作の股関節外転を1度、ジョグのSpineを後ろへ6度調整。鏡像と端点接続の前にBlenderのポーズ変換で適用しています。旋回は収録された移動を保持し、前へ踏み出す形へ端点を整えました。

旋回の追加整形：足先の外向き22度・股関節外転3度の基準姿勢補正。Neutral_FWの6128〜6224フレームを鏡像化して使い、回る側の足から前へ開き、反対足が歩行へ続くようにしました。足首の軌跡はBlender標準BVH評価から取り、モデルの縮尺と直立時の位置を基準に揃え、初期正面方向の変位を2倍に調整。支持する先行足にRoot終端を合わせ、最後の16フレームでRootと足を同時に歩行姿勢（左旋回は位相0.45、右は鏡像の0.95）へブレンドします。標準TwoBoneIK3D/CopyTransformで足の目標を保ったまま身体の向きを両足の間へ合わせ、Root曲線の小さな逆戻りを除去。90度は元の1.6秒を維持。180度はNeutral_FWの7588〜7672フレームを独立して採用し、元の1.4秒と曲がる軌跡を維持します（前方変位の2倍補正は90度のみ）。90度の反復接続・時間圧縮は使いません。

発進・停止はRootの横移動を除き、元の前進量・加減速を保持。ジョグ停止はNeutral_FRの前進減速へ変更し、収録校正の腕上げが始まる前に上半身を既存Idleへブレンドしました。元区間・補正・合成手順は asset_manifest.json に記録しています。

待機姿勢はGodot標準TwoBoneIK3Dで両足を10cm前へ置き直し、骨盤を5mm上げ、Spineを2.5度補正し、足裏の傾きと胴体の基準姿勢を補正。発進・停止・旋回の待機側の端点にも同じ姿勢を適用しています。

静的な指のリラックス姿勢のみ：Quaternius / Universal Animation Library Standard — CC0 1.0。
https://quaternius.itch.io/universal-animation-library

Stairs Character：Andrea Jörgensen — MIT。ライセンス全文は third_party/stairs_character/LICENSE に同梱。
本部品のGDScript・制作・検証スクリプト：MIT。

ゲーム等で利用するときは上記100STYLEの著者名・URL・ライセンス・加工表示をクレジットへ含めてください。モデルのCC0とモーションのCC BY 4.0を区別してください。

180度の直立時の足幅補正は各足の収録上の向きとともに回し、共通の位置合わせは保持しています。収録冒頭の校正姿勢を除くため、胴体は最初の16フレームを既存Idle、次の16フレームを収録姿勢への標準ブレンドにしました。

旋回の腕の振りは、同じ100STYLE由来の既存Walkの肩・腕・手の1周期を使用します。位相0.45から1.45までを旋回の元周期へ合わせ、最初の16フレームをIdleからブレンドして、歩行接続の位相を揃えています。膝は標準TwoBoneIK3Dのポール目標を足先の向きへ置いて安定させています。
