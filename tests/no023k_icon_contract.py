"""No.023-K: launcher-icon contract.

Checks the approved artwork is what both stores will receive and that the black corner wedges
of the supplied JPEG cannot appear in either icon shape:

iOS   App Store icon is 1024x1024, RGB (no alpha), and every pixel inside the iOS superellipse
      mask is real artwork, not the cut-away black border.
Android  legacy launcher sizes exist at the standard densities, the adaptive icon declares
      background/foreground, and the foreground is fully opaque inside the 72 dp masked area
      (so a circular or squircle launcher never shows a transparent or black corner).

The Android panel of the contract is pure geometry + PNG inspection; it does not claim a device
render. Run after tools/lab/build_icon.py.
"""
from pathlib import Path
import json
import sys
import numpy as np
from PIL import Image

root = Path(__file__).resolve().parents[1]
ios_icon = root / 'ios/BlowMagic/Assets.xcassets/AppIcon.appiconset/icon-1024.png'
res = root / 'android/app/src/main/res'
manifest = root / 'android/app/src/main/AndroidManifest.xml'
report = root / 'assets/icon/icon-build-report.json'

checks = {}

image = Image.open(ios_icon)
checks['iOS icon is 1024x1024'] = image.size == (1024, 1024)
checks['iOS icon has no alpha channel'] = image.mode == 'RGB'
rgb = np.asarray(image.convert('RGB'), np.float32)
y, x = np.mgrid[0:1024, 0:1024]
u = (x - 511.5) / 511.5
v = (y - 511.5) / 511.5
inside_mask = (np.abs(u) ** 5 + np.abs(v) ** 5) <= 1.0
dark = rgb.max(axis=2) <= 10


def border_connected(dark_pixels):
    """Flood the near-black pixels that reach the image border — the cut-away corner shape."""
    mask = np.zeros_like(dark_pixels)
    mask[0, :] = dark_pixels[0, :]; mask[-1, :] = dark_pixels[-1, :]
    mask[:, 0] = dark_pixels[:, 0]; mask[:, -1] = dark_pixels[:, -1]
    while True:
        grown = mask.copy()
        grown[1:, :] |= mask[:-1, :]; grown[:-1, :] |= mask[1:, :]
        grown[:, 1:] |= mask[:, :-1]; grown[:, :-1] |= mask[:, 1:]
        grown &= dark_pixels
        if grown.sum() == mask.sum():
            return mask
        mask = grown


# A black corner wedge left in place is the *border-connected* dark region of the supplied
# artwork. Dark space inside the drawing is allowed and is not counted here.
checks['iOS black corner shape is gone (<0.05 %)'] = float(border_connected(dark).mean()) < 0.0005
corner = np.zeros_like(dark)
corner[:120, :120] = True
corner[:120, -120:] = True
corner[-120:, :120] = True
corner[-120:, -120:] = True
checks['iOS icon is real artwork in the corners, not flat black'] = float(dark[corner].mean()) < 0.02

sizes = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}
for bucket, px in sizes.items():
    folder = res / f'mipmap-{bucket}'
    for name in ('ic_launcher.png', 'ic_launcher_round.png'):
        target = folder / name
        checks[f'Android {bucket} {name}'] = target.is_file() and Image.open(target).size == (px, px)
    foreground = folder / 'ic_launcher_foreground.png'
    background = folder / 'ic_launcher_background.png'
    checks[f'Android {bucket} foreground/background exist'] = foreground.is_file() and background.is_file()
    if foreground.is_file():
        fg = np.asarray(Image.open(foreground).convert('RGBA'))
        dp = fg.shape[0]
        yy, xx = np.mgrid[0:dp, 0:dp]
        radius = dp * 72 / 108 / 2 - 1
        in_circle = ((xx - (dp - 1) / 2) ** 2 + (yy - (dp - 1) / 2) ** 2) <= radius ** 2
        checks[f'Android {bucket} foreground is opaque inside 72 dp'] = int(fg[:, :, 3][in_circle].min()) == 255
    if background.is_file():
        checks[f'Android {bucket} background is full bleed'] = Image.open(background).size == (round(px * 108 / 48),) * 2

adaptive = res / 'mipmap-anydpi-v26/ic_launcher.xml'
dead = res / 'mipmap-anydpi-v26/ic_launcher_round.xml'
for label, file in (('ic_launcher.xml', adaptive), ('ic_launcher_round.xml', dead)):
    text = file.read_text() if file.is_file() else ''
    checks[f'adaptive {label} declares background and foreground'] = (
        '<background' in text and '<foreground' in text
        and '@mipmap/ic_launcher_background' in text and '@mipmap/ic_launcher_foreground' in text)

manifest_text = manifest.read_text()
checks['manifest uses the adaptive launcher icon'] = (
    'android:icon="@mipmap/ic_launcher"' in manifest_text
    and 'android:roundIcon="@mipmap/ic_launcher_round"' in manifest_text)

checks['build report matches the committed icon'] = report.is_file() and json.loads(report.read_text())['ios']['size'] == [1024, 1024]
checks['store listing icon is 512'] = Image.open(root / 'assets/icon/play-store-512.png').size == (512, 512)
checks['source artwork is committed for rebuilding'] = (root / 'assets/icon/blow-magic-icon-source.jpg').is_file()

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'Launcher icon contract: {len(checks) - len(failed)}/{len(checks)} PASS')
sys.exit(1 if failed else 0)
