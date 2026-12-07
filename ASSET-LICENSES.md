# 素材ライセンス管理台帳 v0.5.0

| 素材 | 配布元 | 商用利用条件 | 現状 |
|---|---|---|---|
| ドラゴン簡易メッシュ | v0.4同梱の生成コード | 権利証明書がなく要確認 | 継承 |
| ティラノサウルス簡易メッシュ | v0.4同梱の生成コード | 権利証明書がなく要確認 | 継承 |
| 外部3Dモデル | なし | 該当なし | 未導入 |

外部素材を採用するときは配布元URL、取得日、ライセンス原文、商用・改変・再配布・帰属条件を記録する。

## No.003 T-Rex
作者: Quaternius / CC0
原配布元: https://quaternius.com/packs/animateddinosaurs.html
GLB変換版: https://github.com/trebeljahr/quaternius-showcase/blob/main/public/glb/dinosaurs_pack/Trex.glb
ライセンス: https://creativecommons.org/publicdomain/zero/1.0/
変更: 待機スキニングの16フレーム化、座標・材質色の変換、顎領域の暫定変形。原GLB同梱。

## No.004 Dragon（未統合・追加照合待ち）
取得元: https://github.com/euuuuuuan/cairnfall-public/blob/main/assets/vendor/quaternius_monsters/Dragon.glb
同リポジトリCREDITS.mdはQuaternius/CC0と記載。原作者ページ・変換履歴の照合完了前であり、配信素材としての採用は未確定。テクスチャ画像0、スキン2、メッシュ2、アニメーション5。旧ドラゴンとの置換は未実施。

## No.005 ドラゴン採用
原作者ページ https://quaternius.itch.io/lowpoly-animated-monsters にCC0表記を確認。取得したHTMLをassets/dragon-license-source.htmlに収録。原モデル作者Quaternius、変換済みGLB配布元はNo.004記載のcairnfall-public。変更は両スキンの姿勢ベイク・座標と材質色の変換・ネイティブ描画データ化。商用利用・改変はCC0条件に従う。元モデルのテクスチャ画像は0枚。

## No.007 リグ改変（CC0の範囲内）
- `assets/Dragon-rigged.glb` / `assets/Trex-rigged.glb` は上記 Quaternius CC0 モデルに
  `Jaw` ボーン・逆バインド行列・スキンウェイトを追加した改変版。原GLB（`Dragon.glb` / `Trex.glb`）は無変更で同梱。
- 変換スクリプト: `tools/rig/build.py`（顎ボーン追加・16フレーム再ベイク・定数出力）。
- 変更点の記録: `assets/Dragon-rigged.json` / `assets/Trex-rigged.json`（ボーン数・顎頂点数・ヒンジ位置・開口角）。
- CC0 は改変・商用利用・再配布を許諾する。著作者表示は任意だが、原作者 Quaternius を維持する。
