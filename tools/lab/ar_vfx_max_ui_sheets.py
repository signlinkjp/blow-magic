#!/usr/bin/env python3
"""No.038: compose the UI mock screenshots (from ar_vfx_max_ui_mock.js) into contact sheets
and copy the key single-state screenshots into the output folder."""
import json
import pathlib
import shutil
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
TMP = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '/workspace/scratch/ar-magic-vfx-max-mock')
OUT = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else '/workspace/downloads/ar-magic-vfx-max')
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
    # copy key single-state screenshots
    for n in ('live-slider-min', 'live-slider-standard', 'live-slider-max',
              'ar-slider-min', 'ar-slider-standard', 'ar-slider-max',
              'live-size-min', 'live-size-standard', 'live-size-max',
              'ar-size-min', 'ar-size-standard', 'ar-size-max',
              'live-pitch-down', 'live-pitch-front', 'live-pitch-up',
              'ar-pitch-down', 'ar-pitch-front', 'ar-pitch-up',
              'ar-quick-place', 'ar-placed-xxxl'):
        shutil.copyfile(TMP / (n + '.png'), OUT / (n + '.png'))
    print('copied 20 single-state screenshots')

    sheet([('live-slider-min', '50% MIN'), ('live-slider-standard', '100% STANDARD'), ('live-slider-max', '200% MAX')],
          3, OUT / 'contact-live-vfx-slider-min-standard-max.png',
          'LIVE MAGIC - VFX power slider (魔法の迫力): MIN 50% / STANDARD 100% / MAX 200% - desktop mock')
    sheet([('ar-slider-min', '50% MIN'), ('ar-slider-standard', '100% STANDARD'), ('ar-slider-max', '200% MAX')],
          3, OUT / 'contact-ar-vfx-slider-min-standard-max.png',
          'AR MAGIC - VFX power slider (魔法の迫力): MIN 50% / STANDARD 100% / MAX 200% - desktop mock')
    sheet([('live-size-min', '0.40x MIN'), ('live-size-standard', '1.00x STANDARD'), ('live-size-max', '2.50x MAX')],
          3, OUT / 'contact-live-model-size-min-standard-max.png',
          'LIVE MAGIC - MODEL SIZE (モデル調整 > 大きさ): MIN 0.40x / STANDARD 1.00x / MAX 2.50x - desktop mock', scale=0.62)
    sheet([('ar-size-min', '0.40x MIN'), ('ar-size-standard', '1.00x STANDARD'), ('ar-size-max', '2.50x MAX')],
          3, OUT / 'contact-ar-model-size-min-standard-max.png',
          'AR MAGIC - MODEL SIZE (モデル調整 > 大きさ): MIN 0.40x / STANDARD 1.00x / MAX 2.50x - desktop mock', scale=0.62)
    sheet([('live-pitch-down', '-45 DOWN'), ('live-pitch-front', '0 FRONT'), ('live-pitch-up', '+45 UP')],
          3, OUT / 'contact-live-model-pitch-down-front-up.png',
          'LIVE MAGIC - MODEL PITCH (モデル調整 > 上下の向き): DOWN -45deg / FRONT 0deg / UP +45deg - desktop mock', scale=0.62)
    sheet([('ar-pitch-down', '-45 DOWN'), ('ar-pitch-front', '0 FRONT'), ('ar-pitch-up', '+45 UP')],
          3, OUT / 'contact-ar-model-pitch-down-front-up.png',
          'AR MAGIC - MODEL PITCH (モデル調整 > 上下の向き): DOWN -45deg / FRONT 0deg / UP +45deg - desktop mock', scale=0.62)

    report = json.loads((OUT / 'overflow-check.json').read_text())
    codes = ['ja', 'en', 'zh-Hans', 'zh-Hant', 'ko', 'es', 'fr', 'de', 'pt', 'it', 'th', 'vi']
    for size, mode in (('XXXL', 'live'), ('AX1', 'live'), ('XXXL', 'ar')):
        cases = [(f'chk-{mode}-{size}-{c}', c) for c in codes]
        sheet(cases, 4, OUT / f'ui-12langs-{size}-{mode}.png',
              f'12 languages x {size} ({mode.upper()}) - overflow check: {report["totalIssues"]} issues - desktop mock', scale=0.42)
    print('overflow totalIssues =', report['totalIssues'])


if __name__ == '__main__':
    main()
