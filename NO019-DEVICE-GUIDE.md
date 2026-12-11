# No.019 実機検証手順

同一端末・OS・輝度・電源・室温・カメラ・キャラクター・魔法でNo.017/018-A/018-B/018-C/019を比較し、生値と条件を保存する。各測定は3回。未測定は未検証。

## 開発ログ

iOS DebugビルドのXcodeコンソールで `BlowMagicDev`、Android debuggableビルドでは `adb logcat -s BlowMagicDev:D` を検索。Releaseでは計測を起動せず、画面・保存物への表示、送信、永続保存はしない。AR描画中5秒ごとに描画コールの平均FPS、最大間隔による瞬間最低FPS、目標FPS/間隔、メモリ、熱、電池残量差を採る。AndroidはプロセスCPU時間とPSS、iOSはresident memory。CPU時間は使用率でない。電池残量の整数刻みと5秒差では消費電力を精密測定できず、描画コール頻度は画面提示FPSを保証しない。

## 外部計測

| 項目 | iOS | Android |
| --- | --- | --- |
| CPU使用率・起動時間 | Instruments Time Profiler / App Launch | Android Studio CPU Profiler / Macrobenchmarkまたは `adb shell am start -W` |
| GPU・フレーム時間 | Instruments Metal System Trace / Core Animation、GPU Frame Capture | Android GPU Inspector（対応端末）/ Perfetto FrameTimeline・GPU counters |
| メモリ | Instruments Allocations / VM Tracker | Android Studio Memory Profiler / `adb shell dumpsys meminfo jp.signlink.blowmagic.prototype` |
| 発熱・電池 | Instruments Energy Log、thermalState、充電せず30分の残量差 | Perfetto thermal、`adb shell dumpsys thermalservice` / `dumpsys batterystats` |
| 息から発射 | 外部高速撮影で息の開始音と画面の最初の魔法のフレーム差を測る | 同左。アプリ内の検知時刻だけでは物理的な息の開始を測れない |

## 受入シナリオ

1. カメラ・マイク権限を許可/拒否し、通常カメラ/ARを起動。AR非対応端末は通常カメラ、バックグラウンド復帰も確認。
2. ドラゴンとティラノサウルスで待機、呼吸、まばたき、首、翼、尾、顎、方向転換、息の強弱、口内発射、停止後の待機を動画で確認。
3. 風・泡・炎・氷・水・花を各キャラで弱/強の息と長押しで確認。対象喪失で発射停止。音源15種と音量を確認。
4. ARと通常カメラを10往復。写真と最大15秒無音動画10本を連続保存・再生し、映像・3D・魔法の合成と操作ボタン/顔枠の除外を確認。
5. ARを連続5/15/30分使用。FPS、フレーム時間、CPU/GPU、メモリ、熱、電池、停止・クラッシュを時系列記録。待機・負荷時の自動品質/FPS調整と60fps条件を実測。

各記録に端末型番、OS、ビルドSHA、開始終了時刻、結果、証拠ファイル、条件を付ける。改善率は同一条件かつ同一指標で計算し、実機測定前は空欄にする。
