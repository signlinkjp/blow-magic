# AR MAGIC!! No.039 — AR炎クオリティをLIVEと統一・ARサイズを1.0.2相当へ復元・ARの向き操作を確実化

2026-12-24 / ブランチ `feat/vfx-max-power-slider`（基点 `7c2a7a9` = 1.0.3 (Build 22) / `2d65dec` = No.038）
**CI発火・ASC変更・main マージは未実施（トモアキさん確認後に Build 23 発火）。**

## 指示（原文・2026-12-24 20:27）

> ARマジック、
> ・ARモードと、通常モードの炎のクオリティが違ってましたよ。
> ・あとARモードの方小さくなって、さっきの方が良かったし、
> ・向きも変えれなくなってます。

前提：Build 22 の CI（Run `51573290513`）は **success（archive 3m8s）**、TestFlight には Build 22 が届いた状態。
したがってこの3点は **Build 22（No.038）で入った変更の回帰** として調査した。

## 事実確認（Build 21 = `7c5d2ad` vs Build 22 = `7c2a7a9` の差分精査）

| 指摘 | Build 22 で起きていたこと | 原因 |
| --- | --- | --- |
| ① ARとLIVEの炎クオリティ差 | LIVE は `FlameStyle.scale(level:creature:)`（**T-Rex 1.80×** / ドラゴン 1.00×、小0.8/標準1.0/大1.3）と加算グロー（半径 `(2.15+f·2.3)×`、強さ 0.54、色 1.00/0.56/0.16、a² フェード）で炎を描くが、**AR の SceneKit リグは FlameStyle を一切読んでおらず、グロー層も無かった**（No.037 の4層のまま） | `ARMagicVfx.swift` / `ARPlacement.swift` に配線漏れ |
| ② ARが小さくなった | 配置が「床レイキャスト（ユーザーがタップした床の位置＝実測 1.0–1.5m 前後）」→「カメラ前方 **1.35m** 水平＋**1.25m** 下＝**3D距離 1.84m 固定**」に変更され、実質 **1.84/1.25 ≒ 1.5倍遠く** なった。`ARPlacementPolicy.scale`（ドラゴン0.75 / T-Rex0.45）自体は 1.0.2 と同じ | `ARPlacementPolicy.frontDistance/frontDrop` の固定値 |
| ③ 向きが変えれない | (a) 1本指ドラッグ（pan）が `.ended` で `placeInFront()` を呼ぶ「前方へ置き直し」に変わっており、**ドラッグで回転できない**。(b) Build 21 にあった「向き」スライダーが**閉じた `DisclosureGroup("モデル調整")` の中に隠れた**（初期値 collapsed）。(c) 「人物を狙う」ON のときは追跡が aimYaw を毎フレーム上書きするのに、スライダーは有効なままで無反応に見えた | `ARPlacement.swift` の `move(_:)` / `modelPanelOpen=false` / スライダーの disabled なし |

> 補足：AR の `content.simdOrientation = R_y(aimYaw)·R_z(pitch)` の数式自体は正しく、自由方向では
> `aimYaw = parent.yaw` が毎フレーム反映される。純粋関数として `MagicModelAdjust.arOrientation /
> arForward / arWorldForward` に切り出し、**単体テストで「スライダー・ドラッグで確実に回る」ことを保証**した。

## 変更内容（iOS のみ。Android は未変更）

### 1) 炎クオリティの統一（`MagicVfxCore.swift` / `ARMagicVfx.swift` / `ARPlacement.swift`）
- AR も LIVE と同じ **`@AppStorage("magic.flame")` + `FlameStyle.scale(level:creature:)`** を読む：
  `flame:FlameStyle.scale(level:flameLevel, creature:kind)` を `WorldScene` → `ARMagicVfxRig.update(..., flame:)` へ渡す。
- リグは `MagicVfxCore.fireFlameGainLayer(effect, layer)`（**炎の `flame` と `halo` のみ**）に倍率を適用
  （LIVE も炎パフとそのグローだけに `flame` を掛けており、コア/煙/火花には掛けない = 同じ規則）。
  迫力スライダー倍率と合成：`spec.size * size * gain`、`sizeCurve * size * gain`。
  `lastFlame` を追加し、**炎の大きさを変えた瞬間に再スケール**。
- **炎の加算グロー層 `halo` を新設**（`MagicVfxCore.fireLayers` に追加＝ `core, flame, halo, smoke, sparks`）：
  - 共有定数 `fireGlowRadius=2.15 / fireGlowGrowth=2.3 / fireGlowStrength=0.54 / fireGlowCore=0.50 / fireGlowRGB=(1.00,0.56,0.16)`
    ＝ LIVE の `(2.15+f*2.3)*flame`・`glowStrength=0.54`・`renderGlow(1.00,0.56,0.16,0.50)` と同値。
  - テクスチャ `ARMagicTextures.fireGlow`（`alpha = core·(1−t)^2.2`、LIVE のグロースプライトと同一式）。
  - `opacityCurve [0.54, 0.23, 0.04, 0]`（時間 `[0, 0.35, 0.72, 1]`）＝ LIVE の `a²·0.54`。
  - `sizeCurve [0.22, 0.48, 0.67, 0.39]`＝炎カーブ × 1.4（LIVE のグロー直径÷パフ高さ `2(2.15+2.3f)/(3.1(1+f)) ≈ 1.4`）。
  - `halo` は炎と同じ速度・加速度・広がりで口元から出る（各パフが自分の光をまとう）。
- 密度上限：`liveCap 240 → 280`（炎 MAX の定常ライブ粒子が halo 込みで 217.8 → 261.0 になるため）。

### 2) ARサイズを 1.0.2 基準以上に復元（`ARPlacementPolicy.swift` / `ARPlacement.swift`）
- 配置距離：`frontDistance 1.35 → 1.05m`（クランプ 0.95–1.25）、`frontDrop 1.25 → 1.10m`
  → **3D距離 1.84m → 1.52m**。
- 表示ゲイン `frontPresence = 1.35`：`content.scale = scale·presence`（共通の `ARPlacementPolicy.scale` と
  その行は不変＝ Android パリティ契約 no023k も維持）。
- 見かけサイズの計算を実装・テスト：`apparentSize = scale / 距離`、1.0.2 の床タップ代表値 `legacyTapDistance = 1.25m` と比較。
  - ドラゴン：1.0.2 0.600 → **0.666（+11%）** / Build 22 0.408 → **1.63倍**
  - T-Rex： 1.0.2 0.360 → **0.400（+11%）** / Build 22 0.244 → **1.64倍**
  - つまり **スライダー 1.00× が「1.0.2 の床タップ以上」**、`0.5×` で旧より小さく、`2.0×` でさらに大きくできる。
- 待機なしの即配置・「配置を戻す」・`ここに置く` の動線は不変。

### 3) ARの向き操作（`ARPlacement.swift` / `MagicScreen.swift` / `MagicVfxCore.swift`）
- **1本指ドラッグ＝回転**に変更：pan の `translation` から
  `yaw = MagicModelAdjust.dragYaw(startYawDeg:deltaX:)`（0.45°/pt）、
  `pitch = MagicModelAdjust.dragPitch(startPitchDeg:deltaY:)`（0.20°/pt、上ドラッグで上向き、±45°クランプ）。
  2本指回転（`turn`）とピンチ（`resize`）は従来どおり併用可。再配置は「配置を戻す」→タップ／「ここに置く」。
- **「モデル調整」を初期状態で展開**（`modelPanelOpen = true`）にし、配置直後から 大きさ / 上下の向き / 左右の向き が見える。
- 「人物を狙う」ON 中は **左右の向きスライダーを無効化**（`.disabled(!yawEnabled)` + 減光）。
  上下の向きは追跡中も有効。自由方向では従来どおりスライダー即反映。
- 純粋関数化と単体テスト（`tests/vfx/main.swift`）：
  - `MagicModelAdjust.arOrientation(yawRadians:pitchDeg:)` → 単位クォータニオン `(x,y,z,w)`（`R_y(yaw)·R_z(pitch)`）。
    `ARPlacement.refresh()` は `simd_quatf(ix:iy:iz:r:)` でこれをそのまま使う。
  - `arForward` / `arWorldForward`（アンカーの `frontYaw` 込み）：配置直後はカメラを向き、yaw で回り、pitch+ で上向き。
  - `freeAimYaw(faceMode:trackedYaw:sliderYawDeg:)`：自由方向はスライダー yaw に即追従、顔追跡中は追跡値を保持。

## 検証（ローカル / Linux ツールチェーン）

`bash tests/run-no007.sh` **全PASS**（`SWIFTC=/workspace/tmp/bin/swiftc` 等）:
- `VFX core Swift 36527 PASS`（前回 36,476 → 追加テスト込みで増）
- `AR fast placement Swift 34 PASS`（No.039 のサイズ検査を追加）
- `No.037 AR VFX contract 25/25 PASS`（halo 層・`vfx.update(... flame:)` へ更新）
- `No.038 VFX MAX contract 26/26 PASS`（`liveCap 280`・presence 行・`arOrientation` 等へ更新）
- **新規 `No.039 AR fire parity / size / direction contract 20/20 PASS`**
- 既存：no022b 54 / no023k **22/22**（`yawEnabled:!faceMode` へ更新）/ no023i / no024 25 / no025 27 / no025b / no026d 22 / no028 / no029 50 / performance 24 / edition 17 / pro 44 / home_settings 11 / localization 225×12 / ar_capture 12 / recording_smooth 18 / recording_audio 42 — すべて PASS。
- `swiftc -parse`：変更 Swift 6ファイル（ARPlacement / ARPlacementPolicy / ARMagicVfx / MagicScreen / MagicVfxCore / CreatureStage）すべて 0 エラー。

## 未検証・注意

- **実機未検証**：SceneKit の halo 層の見え方（加算グローの明るさ・大きさ）、T-Rex の `flame ×1.8` が白飛びしないか、
  AR 即配置 1.52m＋presence 1.35 の実際の大きさ、1本指ドラッグの回転感は TestFlight Build 23 で要確認。
  迫力スライダー（50–200%）で上げ下げできるので、強すぎ・弱すぎはそこで即調整可能。
- プレビュー画像（`downloads/ar-magic-vfx-max/`）は No.038 時点の数式のまま。今回の halo / presence / flame 倍率は未再生成。
- Android は未変更（文字列・旧床認識キーはそのまま。iOS のみの修正）。
- CI発火・ASC・main マージは未実施。
