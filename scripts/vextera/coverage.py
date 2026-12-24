#!/usr/bin/env python3
"""Report line coverage for Dart sources added by Vextera."""

import argparse
import json
from pathlib import Path
import re
import subprocess


def uncovered_size(path):
    source = re.sub(r'/\*.*?\*/', '', path.read_text(), flags=re.S)
    source = re.sub(r'(?m)^\s*//.*$', '', source)
    source = re.sub(r'(?m)^\s*(?:import|export|part|library)\s+[^;]*;', '', source)
    # Ignore declarations only when the entire file lacks executable code.
    code = re.sub(r'\btypedef\s+[^;]*;', '', source)
    code = re.sub(r'\benum\s+\w+\s*\{[^{};()]*\}', '', code)
    code = re.sub(r'\b(?:abstract\s+)?(?:interface\s+)?class\s+\w+\s*'
                  r'\{[^{}=]*\}', '', code)
    code = re.sub(r'(?m)^\s*(?:static\s+)?const\s+[^;{}]*;', '', code)
    if not code.strip():
        return 0
    return sum(bool(line.strip()) for line in source.splitlines())


def read_report(path):
    files = {}
    lines = None
    with path.open() as report:
        for record in report:
            if record.startswith('SF:'):
                name = Path(record[3:].strip())
                if name.is_relative_to(Path.cwd()):
                    name = name.relative_to(Path.cwd())
                lines = files.setdefault(name, {})
            elif record.startswith('DA:') and lines is not None:
                number, count, *_ = record[3:].split(',')
                lines[int(number)] = lines.get(int(number), False) or int(count) > 0
            elif record.startswith('end_of_record'):
                lines = None
    if not any(files.values()):
        raise SystemExit(f'{path}: empty coverage report (no line data)')
    return files


def colour(percent):
    for limit, name in ((90, 'brightgreen'), (80, 'green'), (70, 'yellowgreen'),
                        (60, 'yellow'), (40, 'orange')):
        if percent >= limit:
            return name
    return 'red'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('report', type=Path)
    parser.add_argument('--base', default='origin/main')
    parser.add_argument('--badge', nargs=2, metavar=('OUT.json', 'LABEL'))
    args = parser.parse_args()
    files = read_report(args.report)
    added = subprocess.check_output([
        'git', 'diff', '--name-only', '-z', '--diff-filter=A',
        f'{args.base}...HEAD', '--', 'lib',
    ], text=True)
    covered = total = 0
    rows = []
    for name in sorted(added.split('\0')):
        if not name.endswith('.dart') or name.startswith('lib/generated/'):
            continue
        path = Path(name)
        lines = files.get(path)
        if lines:
            size = len(lines)
            hits = sum(lines.values())
        else:
            size = uncovered_size(path)
            hits = 0
        total += size
        covered += hits
        if hits < size or not lines:
            note = '' if lines else ' (not loaded by any test)'
            rows.append((size - hits, f'{size - hits:4} missed  {name}{note}'))
    for _, row in sorted(rows, key=lambda row: -row[0]):
        print(row)
    percent = 100 * covered / total if total else 0
    print(f'Total: {covered}/{total} lines covered ({percent:.0f}%)')
    if args.badge:
        output, label = args.badge
        badge = dict(schemaVersion=1, label=label, message=f'{percent:.0f}%',
                     color=colour(percent))
        Path(output).write_text(json.dumps(badge) + '\n')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError) as error:
        raise SystemExit(str(error)) from error
