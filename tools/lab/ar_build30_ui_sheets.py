#!/usr/bin/env python3
"""No.046 (Build 30) UI contact sheet: stitches the headless-Chromium HTML mock shots
(ar_build30_ui_mock.js) into downloads/ar-magic-build30-preview/contact-build30-ui.png.

The screens are an HTML/CSS illustration of the SwiftUI layout (not device screenshots):
  * LIVE モデル調整 header with the 「指で直接可能・首のみ推奨」 subtitle,
  * LIVE after a 長押しドラッグ move: 長押しドラッグで位置を移動 hint + 位置を戻す (panel and the
    round reset button beside the 体 / 顔 pill), creature moved off-centre,
  * AR モデル調整 header with the same subtitle,
  * LIVE at AX1 (largest text) — the hint wraps to two lines, nothing clips.
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path('/workspace/downloads/ar-magic-build30-preview')
FONTS = Path('/workspace/.fonts')

def font(size, bold=False):
    name = 'NotoSansJP-Bold.otf' if bold else 'NotoSansJP-Regular.otf'
    return ImageFont.truetype(str(FONTS / name), size)

PHONE_W, PHONE_H = 393, 852
SCALE = 0.62
W = int(PHONE_W * SCALE)
H = int(PHONE_H * SCALE)
COLS = 4

shots = [
    ('live-default.png', '① LIVE モデル調整', '副題「指で直接可能・首のみ推奨」'),
    ('live-moved.png', '② LIVE 長押し移動後', '案内＋位置を戻す（◎）'),
    ('ar-subtitle.png', '③ AR モデル調整', '共通スタイルで副題を表示'),
    ('live-moved-ax1.png', '④ LIVE 特大文字 AX1', '案内は2行・横溢れ0'),
]

PAD = 24
TITLE_H = 84
CAP_H = 70
GAP = 16
sheet_w = PAD * 2 + COLS * W + (COLS - 1) * GAP
sheet_h = TITLE_H + CAP_H + H + PAD
# dark background like the app; right side accent bar for notes
canvas = Image.new('RGB', (sheet_w, sheet_h), (16, 18, 24))
d = ImageDraw.Draw(canvas)
d.text((PAD, 18), 'AR MAGIC!! 1.0.3 (Build 30) — UI mock（HTML/CSS・実機スクショではありません）', font=font(24, True), fill=(255, 220, 160))
d.text((PAD, 54), 'No.046: モデル調整(指で直接可能・首のみ推奨) の明記 ＋ 長押しドラッグで恐竜・ドラゴンの位置を移動 ＋ 位置を戻す',
       font=font(15), fill=(200, 205, 215))

for i, (name, cap, note) in enumerate(shots):
    x = PAD + i * (W + GAP)
    y = TITLE_H
    d.text((x, y), cap, font=font(15, True), fill=(255, 255, 255))
    d.text((x, y + 24), note, font=font(12), fill=(180, 200, 230))
    src = Image.open(OUT / name).convert('RGB')
    src = src.resize((W, H), Image.LANCZOS)
    canvas.paste(src, (x, y + CAP_H - 8))
    d.rectangle([x - 1, y + CAP_H - 9, x + W, y + CAP_H - 9 + H], outline=(90, 95, 110), width=1)

out = OUT / 'contact-build30-ui.png'
canvas.save(out)
print('wrote', out, canvas.size)
