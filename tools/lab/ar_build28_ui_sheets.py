#!/usr/bin/env python3
"""No.044: compose the Build 28 UI mock screenshots (from ar_build28_ui_mock.js) into contact
sheets in the preview folder."""
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '/workspace/downloads/ar-magic-build28-preview')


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
        ('live-wind-auto3', 'LIVE · 風 · 自動モード 3秒ごと · 魔法の大きさ 標準'),
        ('live-fire-auto5-large', 'LIVE · 炎 · 自動モード 5秒ごと · 炎の大きさ 大'),
        ('live-essential-auto', 'LIVE essential panel · 自動モード'),
    ], 3, OUT / 'contact-build28-live.png',
        'AR MAGIC!! Build 28 — bold モデル調整 header / 自動モード (手動・3秒ごと・5秒ごと) / 魔法の大きさ all spells — LIVE HTML mock')
    sheet([
        ('ar-wind-auto3', 'AR · 風 · 自動モード 3秒ごと · 魔法の大きさ 標準'),
        ('ar-fire-auto5-large', 'AR · 炎 · 自動モード 5秒ごと · 炎の大きさ 大'),
        ('ar-essential-auto', 'AR essential panel · 氷 大 · 5秒ごと'),
    ], 3, OUT / 'contact-build28-ar.png',
        'AR MAGIC!! Build 28 — AR panel: bold モデル調整, 自動モード, 魔法の大きさ for all six spells — HTML mock')
    sheet([
        ('live-wind-auto3-ax1', 'LIVE 特大文字 (AX1) 自動モード + 魔法の大きさ'),
        ('ar-wind-auto3-ax1', 'AR 特大文字 (AX1) 自動モード + 魔法の大きさ'),
        ('live-water-size-small', 'LIVE · 水 · 魔法の大きさ 小 · 手動モード'),
    ], 3, OUT / 'contact-build28-large-text.png',
        'AR MAGIC!! Build 28 — 特大文字 (AX1) fit check and 手動モード — HTML mock')


if __name__ == '__main__':
    main()
