#!/usr/bin/env python3
"""No.045: compose the Build 29 UI mock screenshots (from ar_build29_ui_mock.js) into contact
sheets in the preview folder."""
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '/workspace/downloads/ar-magic-build29-preview')


def font(size):
    for p in ('/workspace/.fonts/NotoSansJP-Bold.otf',
              '/workspace/.fonts/NotoSansJP-Regular.otf',
              '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'):
        if pathlib.Path(p).exists():
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def sheet(names_labels, cols, out_path, title, scale=0.72, title_h=46):
    imgs = [(Image.open(OUT / (n + '.png')).convert('RGB'), lab) for n, lab in names_labels]
    w, h = int(imgs[0][0].width * scale), int(imgs[0][0].height * scale)
    rows = (len(imgs) + cols - 1) // cols
    canvas = Image.new('RGB', (cols * w, title_h + rows * h), (12, 15, 20))
    d = ImageDraw.Draw(canvas)
    d.text((12, 10), title, fill=(235, 240, 250), font=font(17))
    for i, (img, lab) in enumerate(imgs):
        r, c = divmod(i, cols)
        tile = img.resize((w, h), Image.LANCZOS)
        x, y = c * w, title_h + r * h
        canvas.paste(tile, (x, y))
        d.rectangle([x, y, x + w - 1, y + h - 1], outline=(50, 58, 70))
        if lab:
            tw = int(d.textlength(lab, font=font(14))) + 18
            d.rectangle([x + 8, y + 8, x + 8 + tw, y + 30], fill=(10, 12, 16))
            d.text((x + 15, y + 11), lab, fill=(225, 232, 240), font=font(14))
    canvas.save(out_path)
    print('wrote', out_path)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    sheet([
        ('live-eye', 'LIVE 視聴モード · 右下の目ボタンの隣に 魔法(✦)・写真(📷)・動画(⏺) 40pt'),
        ('live-eye-rec', 'LIVE 視聴モード · 録画中：動画ボタン赤点灯＋録画停止'),
        ('ar-eye', 'AR 視聴モード · 同じ小ボタン群（右上の戻る・↩は非表示のまま）'),
        ('ar-eye-rec', 'AR 視聴モード · 録画中：動画ボタン赤点灯＋録画停止'),
    ], 4, OUT / 'contact-build29-eye-mode.png',
        'AR MAGIC!! Build 29 — viewing mode (eye): small 魔法 / 写真 / 動画 buttons beside the eye button (HTML mock)')
    sheet([
        ('live-compact-fire', 'LIVE フルパネル · 炎 大 · 5秒ごと · パネル高さ40%＋半透明'),
        ('live-compact-wind', 'LIVE フルパネル · 風 標準 · 3秒ごと · スクロールで下の設定へ'),
        ('ar-compact-fire', 'AR フルパネル · 炎 大 · 5秒ごと · パネル高さ40%＋半透明'),
        ('ar-compact-wind', 'AR フルパネル · 風 標準 · 3秒ごと · キャラと魔法が上部に見える'),
    ], 4, OUT / 'contact-build29-compact-panel.png',
        'AR MAGIC!! Build 29 — compact translucent settings panel (max 40% height, glass 70%) so the creature / mouth / magic stay visible (HTML mock)')
    sheet([
        ('live-compact-ax1', 'LIVE 特大文字 (AX1) · フルパネル 40%'),
        ('ar-compact-ax1', 'AR 特大文字 (AX1) · フルパネル 40%'),
        ('live-eye-ax1', 'LIVE 特大文字 (AX1) · 視聴モード'),
        ('ar-eye-ax1', 'AR 特大文字 (AX1) · 視聴モード'),
    ], 4, OUT / 'contact-build29-large-text.png',
        'AR MAGIC!! Build 29 — 特大文字 (AX1) fit check: compact panel and viewing mode (eye) (HTML mock)')


if __name__ == '__main__':
    main()
