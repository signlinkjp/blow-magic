# No.021-F 試験統合 技術ゲート（未完成）

## 素材

提供ZIPの軽量版 T. rex 4,857,848 B / 38,448三角形 / 84ボーン、Fire Dragon 3,171,604 B / 68,131三角形 / 55ボーン。Blenderで骨格とIdle/Roar等の動作を確認。Ashwing元版 11,407,532 B、軽量版 1,942,160 B / 12,084三角形 / 61ボーン。

Fire Dragon原配布元 vinish.dev はFire Dragonを自作・CC BY 4.0と表明。GLB内asset.copyrightとZIPの台帳を照合する。T. rexはAnimal Animator CC BY 4.0。Ashwingは独自ライセンスでアプリ組込可、単体再配布不可。これらの確認前にアプリへモデル同梱しない。

## 現行アプリの制約

iOS ARPlacement.swift はCreatureMeshの色付き三角形を毎フレーム生成しSCNGeometryへ代入。Android ARPlacementActivity.kt は6 float/頂点（座標+色）のGLES20頂点列を毎フレーム更新。両方ともUV、法線マップ、PBR材質、GLBのjoint/weight、animation samplerを読み込む経路がない。既存のCPU形状計算に高解像モデルを流し込むと性能対策を破る。

## 試験統合に必要な実装

1. iOS: GLBをインポート可能なSceneKit形式へ骨格・材質・アニメを保持して変換し、SCNNodeをARAnchor配下に一度生成。頭・顎・眼球と発射socketを参照して入力値に応じたposeを制御。SCNView.snapshotの合成経路に同じノードを使用。
2. Android: GLESカメラ描画と共存するglTF/PBRスキニング描画器を選択し、UV・関節重み・テクスチャをGPUへ一度アップロード。ARCoreのanchor、照度、深度、PixelCopy撮影経路へ接続。
3. 両OSで息検知のpowerをjaw boneに重ね、idleへ滑らかに戻す。magic sourceを毎フレーム口内socketのworld transformから計算。既存顔追跡停止・音声・15秒無音録画を回帰試験。

この環境にはXcode、Android SDK、Gradle実行環境がなく、GitHub Actions実行もユーザーの別途承認事項。従ってネイティブのビルド・アプリ内画像・息/顎/魔法動画・FPS/電池の合格を報告できない。Blender描画は前段階の資料でありアプリ内試験の代わりにならない。現行アプリはNo.019合格版のまま。追加費用0円。
