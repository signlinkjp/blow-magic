"""No.025-B: compare the two importers on the same fixture bytes.

`tests/custom_import/main.swift` and `tests/custom_import/main.kt` both print one
`RESULT {...}` line per fixture. This script requires

  * every fixture to produce the reason the manifest expects, and
  * iOS and Android to agree on the reason, the vertex/triangle counts and the bounds.

Run: python3 tests/custom_import_parity.py --swift <binary> --kotlin <jar>
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / 'tests/fixtures/custom'


def run(command):
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        raise SystemExit(f'harness failed: {" ".join(command)}\n{result.stdout}\n{result.stderr}')
    reports = {}
    for line in result.stdout.splitlines():
        if not line.startswith('RESULT '):
            continue
        report = json.loads(line[len('RESULT '):])
        reports[report['name']] = report
    return reports


def rounded(values):
    return [round(v, 2) for v in values] if values is not None else None


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--swift', help='path to the compiled Swift harness')
    parser.add_argument('--kotlin', help='path to the Kotlin harness jar')
    parser.add_argument('--java', default='java')
    args = parser.parse_args()

    manifest = json.loads((FIXTURES / 'manifest.json').read_text())
    platforms = {}
    if args.swift:
        platforms['swift'] = run([args.swift, str(FIXTURES)])
    if args.kotlin:
        platforms['kotlin'] = run([args.java, '-jar', args.kotlin, str(FIXTURES)])
    if not platforms:
        raise SystemExit('nothing to compare: pass --swift and/or --kotlin')

    failures = []
    # only the cases both harnesses print can be compared; each platform still has to cover
    # every case the manifest names
    names = sorted(set.intersection(*(set(reports) for reports in platforms.values())))
    for name in names:
        if name not in manifest:
            continue
        expected = manifest.get(name, {}).get('issue')
        values = {platform: reports.get(name) for platform, reports in platforms.items()}
        for platform, report in values.items():
            if report is None:
                failures.append(f'{name}: {platform} produced no result')
                continue
            if report.get('issue') != expected:
                failures.append(f'{name}: {platform} said {report.get("issue")!r}, manifest says {expected!r}')
            if expected is None:
                # Parity alone misses a regression shared by both implementations.
                for field in ('vertices', 'triangles'):
                    wanted = manifest[name].get(field)
                    if wanted is not None and report.get(field) != wanted:
                        failures.append(f'{name}: {platform} {field}={report.get(field)!r}, expected {wanted!r}')
        if len(platforms) == 2 and all(values.values()):
            a = values['swift']
            b = values['kotlin']
            if a.get('vertices') != b.get('vertices') or a.get('triangles') != b.get('triangles'):
                failures.append(f'{name}: vertex/triangle mismatch swift={a.get("vertices")}/{a.get("triangles")} '
                                f'kotlin={b.get("vertices")}/{b.get("triangles")}')
            for field in ('normals', 'doubleSided'):
                if a.get(field) != b.get(field):
                    failures.append(f'{name}: {field} mismatch swift={a.get(field)} kotlin={b.get(field)}')
            if rounded(a.get('bounds')) != rounded(b.get('bounds')):
                failures.append(f'{name}: bounds mismatch swift={a.get("bounds")} kotlin={b.get("bounds")}')
            if expected is None and manifest.get(name, {}).get('normals') is not None and a.get('normals') != manifest.get(name, {}).get('normals'):
                failures.append(f'{name}: normals {a.get("normals")} differ from the manifest {manifest.get(name, {}).get("normals")}')
            if expected is None and manifest.get(name, {}).get('doubleSided') is not None and a.get('doubleSided') != manifest.get(name, {}).get('doubleSided'):
                failures.append(f'{name}: doubleSided {a.get("doubleSided")} differ from the manifest {manifest.get(name, {}).get("doubleSided")}')
            if expected is None and a.get('bounds') != manifest.get(name, {}).get('bounds'):
                failures.append(f'{name}: bounds {a.get("bounds")} differ from the manifest {manifest.get(name, {}).get("bounds")}')
        if 'deterministic' in (values.get('swift') or {}):
            pass

    for name in manifest:
        for platform, reports in platforms.items():
            if name not in reports:
                failures.append(f'{name}: {platform} printed no result')

    for platform, reports in platforms.items():
        repeat = reports.get('repeat-decode')
        if repeat is None or repeat.get('deterministic') is not True:
            failures.append(f'{platform}: decoding the same bytes twice did not give the same mesh')

    for platform, reports in platforms.items():
        print(f'{platform}: {len(reports)} results')
    if failures:
        for failure in failures:
            print('FAIL ' + failure)
        print(f'No.025-B import parity: {len(failures)} problem(s)')
        sys.exit(1)
    print(f'No.025-B import parity: {len(names)} results agree'
          + (f' across {len(platforms)} platforms' if len(platforms) > 1 else ''))


if __name__ == '__main__':
    main()
