#!/usr/bin/env python3
"""Gate the No.022 lab captures: a file that exists is not yet a render.

The lab workflow used to check only that each expected file was non-empty, so a black screen,
a launcher ANR dialog or a frozen app could still pass. This checks what the file actually
contains:

  * every expected PNG decodes, is a sane size, and is not one flat colour
    (luminance standard deviation above `--min-variance`, plus a minimum number of
    distinct colours),
  * every expected recording is a non-trivial MP4.

    python3 tools/lab/verify_captures.py --dir /tmp/shots \
        --expect 01-stage-trex.png 02-stage-trex-cast.png \
        --want-video 02-stage-trex-cast.mp4

`--expect-video` demands the recording (a missing one fails). `--want-video` only demands that a
recording which exists is real: the emulator and simulator encoders refuse now and then, and the
screenshot of the same moment is the picture the run is judged on, so the absence is reported as
WARN instead of failing the job.

Exit status is 0 only when every required file passes.
"""
import argparse
import sys
from pathlib import Path


def check_png(path, min_variance, min_colors, min_side):
    from PIL import Image
    import numpy as np

    try:
        with Image.open(path) as image:
            image.load()
            width, height = image.size
            rgb = np.asarray(image.convert('RGB'), dtype=np.float32)
    except Exception as error:  # noqa: BLE001 - report any decoder problem as a failure
        return False, 'not a readable PNG (%s)' % error
    if width < min_side or height < min_side:
        return False, 'only %dx%d' % (width, height)
    luminance = 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]
    variance = float(luminance.std())
    colors = int(len(np.unique(rgb.reshape(-1, 3), axis=0)))
    detail = '%dx%d luminance-sd=%.2f colours=%d' % (width, height, variance, colors)
    if variance < min_variance:
        return False, detail + ' (flat image)'
    if colors < min_colors:
        return False, detail + ' (too few colours)'
    return True, detail


def check_video(path, min_bytes):
    size = path.stat().st_size
    if size < min_bytes:
        return False, '%d bytes (empty recording)' % size
    head = path.read_bytes()[:12]
    if b'ftyp' not in head:
        return False, '%d bytes (not an MP4)' % size
    return True, '%d bytes' % size


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dir', required=True, help='folder holding the captures')
    parser.add_argument('--expect', nargs='*', default=[], help='PNG files that must show a render')
    parser.add_argument('--expect-video', nargs='*', default=[], help='MP4 files that must be real')
    parser.add_argument('--want-video', nargs='*', default=[],
                        help='MP4 files that must be real when present; a missing one only warns')
    parser.add_argument('--min-variance', type=float, default=1.5)
    parser.add_argument('--min-colors', type=int, default=16)
    parser.add_argument('--min-side', type=int, default=300)
    parser.add_argument('--min-video-bytes', type=int, default=20000)
    args = parser.parse_args(argv)

    folder = Path(args.dir)
    failures = 0
    checked = 0
    for name in args.expect:
        path = folder / name
        checked += 1
        if not path.is_file():
            print('FAIL %s missing' % name)
            failures += 1
            continue
        ok, detail = check_png(path, args.min_variance, args.min_colors, args.min_side)
        print(('PASS ' if ok else 'FAIL ') + name + ' ' + detail)
        # keep the numbers visible in the run summary
        if not ok:
            failures += 1
    for name in args.expect_video:
        path = folder / name
        checked += 1
        if not path.is_file():
            print('FAIL %s missing' % name)
            failures += 1
            continue
        ok, detail = check_video(path, args.min_video_bytes)
        print(('PASS ' if ok else 'FAIL ') + name + ' ' + detail)
        if not ok:
            failures += 1
    for name in args.want_video:
        path = folder / name
        if not path.is_file():
            print('WARN %s missing (recording is evidence, the screenshots are the render)' % name)
            continue
        checked += 1
        ok, detail = check_video(path, args.min_video_bytes)
        print(('PASS ' if ok else 'FAIL ') + name + ' ' + detail)
        if not ok:
            failures += 1

    print('capture gate: %d/%d PASS' % (checked - failures, checked))
    return 0 if failures == 0 and checked > 0 else 1


if __name__ == '__main__':
    sys.exit(main())
