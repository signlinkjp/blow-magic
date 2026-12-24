#!/usr/bin/env python3
"""No.041: compose the Build 25 UI mock screenshots (from ar_build25_ui_mock.js) into contact
sheets in the preview folder."""
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
TMP = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '/workspace/scratch/ar-magic-build25-mock')
OUT = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else '/workspace/downloads/ar-magic-build25-preview')
OUT.mkdir(parents=True, exist_ok=True)


def font(size):
    for p in ('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'):
        if pathlib.Path(p).exists():
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def sheet(names_labels, cols, out_path, title, scale=0.72, title_h=46):
    imgs = [(Image.open(TMP / (n + '.png')).convert('RGB'), lab) for n, lab in names_labels]
    w, h = int(imgs[0][0].width * scale), int(imgs[0][0].height * scale)
    rows = (len(imgs) + cols - 1) // cols
    canvas = Image.new('RGB', (cols * w, title_h + rows * h), (12, 15, 20))
    d = ImageDraw.Draw(canvas)
    d.text((12, 12), title, fill=(235, 240, 250), font=font(19))
    for i, (img, lab) in enumerate(imgs):
        r, c = divmod(i, cols)
        tile = img.resize((w, h), Image.LANCZOS)
        x, y = c * w, title_h + r * h
        canvas.paste(tile, (x, y))
        d.rectangle([x, y, x + w - 1, y + h - 1], outline=(50, 58, 70))
        if lab:
            d.rectangle([x + 8, y + 8, x + 14 + 10 * len(lab), y + 30], fill=(10, 12, 16))
            d.text((x + 14, y + 11), lab, fill=(225, 232, 240), font=font(15))
    canvas.save(out_path)
    print('wrote', out_path)


def main():
    sheet([
        ('ar-before-place', 'AR BEFORE PLACE'),
        ('ar-after-place', 'AR AFTER PLACE - no top band'),
        ('ar-viewing-mode', 'AR VIEWING (eye)'),
    ], 3, OUT / 'contact-ar-placement.png',
        'AR MAGIC - Build 25: before placement / after placement (band removed, round reset beside eye) / viewing mode - HTML mock')
    sheet([
        ('ar-body-drag', 'AR body drag (yaw +35 / pitch -15)'),
        ('ar-face-drag', 'AR face drag (yaw +30 / pitch +10)'),
        ('ar-face-mode-while-targeting', 'AR face drag while targeting a face'),
    ], 3, OUT / 'contact-hand-control-ar.png',
        'AR MAGIC - direct hand control: pinch size, drag body / face (head + neck bones) - HTML mock')
    sheet([
        ('live-body-drag', 'LIVE body drag (yaw 35 / pitch -15 / 1.35x)'),
        ('live-face-drag', 'LIVE face drag (yaw +30 / pitch +10)'),
        ('live-pinch-size', 'LIVE pinch size 2.20x'),
    ], 3, OUT / 'contact-hand-control-live.png',
        'LIVE MAGIC - direct hand control: pinch size, drag body / face - HTML mock')
    sheet([
        ('ar-after-place-xxxl', 'AR after place XXXL'),
        ('ar-after-place-ax1', 'AR after place AX1'),
        ('live-face-drag-xxxl', 'LIVE face XXXL'),
    ], 3, OUT / 'contact-large-text.png',
        'Build 25 UI mock - Dynamic Type XXXL / AX1: [body|face] pill + panel (12-language overflow 0) - HTML mock')


if __name__ == '__main__':
    main()
