"""No.023-K: build every launcher-icon size from the approved artwork.

The supplied JPEG is a rounded square drawn on pure black, so the corners would show as black
wedges inside the iOS mask. Instead of zooming the composition away, the black border region is
detected, filled from the artwork around it and blended, and only then scaled. That keeps the
whole lens/fire/ice composition and leaves no black at any corner.

Outputs (all overwritten, deterministic):
  ios/BlowMagic/Assets.xcassets/AppIcon.appiconset/icon-1024.png   1024x1024, RGB, no alpha
  android/app/src/main/res/mipmap-*/ic_launcher.png                legacy launcher sizes
  android/app/src/main/res/mipmap-*/ic_launcher_foreground.png     adaptive foreground (transparent)
  android/app/src/main/res/mipmap-*/ic_launcher_background.png     adaptive background (full bleed)
  android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml       adaptive icon (round + square)
  assets/icon/play-store-512.png                                    store listing icon

Usage: python3 tools/lab/build_icon.py [source.jpg]
"""
from pathlib import Path
import json
import sys
import numpy as np
from PIL import Image, ImageFilter

root = Path(__file__).resolve().parents[2]
source = Path(sys.argv[1]) if len(sys.argv) > 1 else root / 'assets/icon/blow-magic-icon-source.jpg'
appicon = root / 'ios/BlowMagic/Assets.xcassets/AppIcon.appiconset'
res = root / 'android/app/src/main/res'
store = root / 'assets/icon'
store.mkdir(parents=True, exist_ok=True)

BLACK = 10          # a border pixel this dark belongs to the cut-away corner
FEATHER = 3.0       # blur applied to the filled region only


def border_mask(luma: np.ndarray) -> np.ndarray:
    """Pixels that are near-black AND connected to the image border."""
    dark = luma <= BLACK
    mask = np.zeros_like(dark)
    mask[0, :] = dark[0, :]; mask[-1, :] = dark[-1, :]
    mask[:, 0] = dark[:, 0]; mask[:, -1] = dark[:, -1]
    while True:
        grown = mask.copy()
        grown[1:, :] |= mask[:-1, :]
        grown[:-1, :] |= mask[1:, :]
        grown[:, 1:] |= mask[:, :-1]
        grown[:, :-1] |= mask[:, 1:]
        grown &= dark
        if grown.sum() == mask.sum():
            return mask
        mask = grown


def fill_from_edges(rgb: np.ndarray, mask: np.ndarray) -> np.ndarray:
    """Diffuse the neighbouring artwork into the masked corners."""
    out = rgb.astype(np.float32).copy()
    filled = ~mask
    for _ in range(max(rgb.shape[:2])):
        if filled.all():
            break
        total = np.zeros_like(out)
        count = np.zeros(rgb.shape[:2], np.float32)
        for shift, axis in ((1, 0), (-1, 0), (1, 1), (-1, 1)):
            moved = np.roll(out, shift, axis=axis)
            known = np.roll(filled, shift, axis=axis)
            if axis == 0:
                if shift == 1:
                    known[0, :] = False
                else:
                    known[-1, :] = False
            else:
                if shift == 1:
                    known[:, 0] = False
                else:
                    known[:, -1] = False
            total += moved * known[:, :, None]
            count += known
        ready = (~filled) & (count > 0)
        out[ready] = total[ready] / count[ready][:, None]
        filled = filled | ready
    return np.clip(out, 0, 255)


def prepare(source_image: Image.Image) -> Image.Image:
    rgb = np.asarray(source_image.convert('RGB'), np.float32)
    luma = rgb.max(axis=2)
    mask = border_mask(luma)
    filled = fill_from_edges(rgb, mask)
    result = rgb.copy()
    result[mask] = filled[mask]
    # Blend only the filled corners so there is no hard seam against the artwork.
    blur = np.asarray(Image.fromarray(np.clip(result, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(FEATHER)), np.float32)
    alpha = np.zeros_like(luma, np.float32)
    alpha[mask] = 1.0
    alpha = np.asarray(Image.fromarray((alpha * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(FEATHER)), np.float32)[:, :, None] / 255.0
    result = result * (1 - alpha) + blur * alpha
    return Image.fromarray(np.clip(result, 0, 255).astype(np.uint8), 'RGB')


def feather_edges(image: Image.Image, fraction: float) -> Image.Image:
    """Fade the outer ring to transparent so the adaptive bleed blends into the background."""
    w, h = image.size
    alpha = Image.new('L', (w, h), 255)
    draw_alpha = np.zeros((h, w), np.float32)
    border = max(1, int(round(min(w, h) * fraction)))
    ramp = np.ones((h, w), np.float32)
    ramp[:border, :] *= np.linspace(0, 1, border)[:, None]
    ramp[-border:, :] *= np.linspace(1, 0, border)[:, None]
    ramp[:, :border] *= np.linspace(0, 1, border)[None, :]
    ramp[:, -border:] *= np.linspace(1, 0, border)[None, :]
    out = image.convert('RGBA')
    out.putalpha(Image.fromarray((np.clip(ramp, 0, 1) * 255).astype(np.uint8), 'L'))
    return out


def blurred_background(square: Image.Image, size: int) -> Image.Image:
    """Full-bleed dark version used behind the adaptive foreground."""
    small = square.resize((32, 32), Image.LANCZOS).filter(ImageFilter.GaussianBlur(2))
    big = small.resize((size, size), Image.BICUBIC)
    arr = np.asarray(big, np.float32) * 0.78
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), 'RGB')


def main() -> None:
    art = prepare(Image.open(source))
    ios = art.resize((1024, 1024), Image.LANCZOS)
    ios.save(appicon / 'icon-1024.png', optimize=True)
    art.resize((512, 512), Image.LANCZOS).save(store / 'play-store-512.png', optimize=True)

    legacy = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}
    for bucket, px in legacy.items():
        folder = res / f'mipmap-{bucket}'
        folder.mkdir(parents=True, exist_ok=True)
        art.resize((px, px), Image.LANCZOS).save(folder / 'ic_launcher.png', optimize=True)
        art.resize((px, px), Image.LANCZOS).save(folder / 'ic_launcher_round.png', optimize=True)
        # Adaptive layers are 108 dp: 432, 324, 216, 144, 108 px.
        dp = round(px * 108 / 48)
        # 88 dp of artwork, feathered over 6 %: the opaque core stays wider than the 72 dp
        # masked area, so every launcher shape shows artwork only (no square seam, no black).
        safe = round(dp * 88 / 108)
        background = blurred_background(art, dp)
        background.save(folder / 'ic_launcher_background.png', optimize=True)
        foreground = Image.new('RGBA', (dp, dp), (0, 0, 0, 0))
        inset = (dp - safe) // 2
        tile = feather_edges(art.resize((safe, safe), Image.LANCZOS), 0.06)
        foreground.paste(tile, (inset, inset), tile)
        foreground.save(folder / 'ic_launcher_foreground.png', optimize=True)

    anydpi = res / 'mipmap-anydpi-v26'
    anydpi.mkdir(parents=True, exist_ok=True)
    adaptive = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
'''
    (anydpi / 'ic_launcher.xml').write_text(adaptive)
    (anydpi / 'ic_launcher_round.xml').write_text(adaptive)

    report = {
        'source': str(source.relative_to(root)),
        'source_size': list(Image.open(source).size),
        'ios': {'path': str((appicon / 'icon-1024.png').relative_to(root)), 'size': [1024, 1024], 'mode': 'RGB'},
        'android_legacy': legacy,
        'android_adaptive': 'mipmap-anydpi-v26/ic_launcher.xml (foreground 72dp of 108dp, blurred full-bleed background)',
        'store': str((store / 'play-store-512.png').relative_to(root)),
    }
    (store / 'icon-build-report.json').write_text(json.dumps(report, indent=2, ensure_ascii=False))
    print(json.dumps(report, indent=2, ensure_ascii=False))


if __name__ == '__main__':
    main()
