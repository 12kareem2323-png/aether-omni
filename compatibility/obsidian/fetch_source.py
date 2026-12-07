#!/usr/bin/env python3
"""Download immutable source archive(s) without installing or running any upstream code."""
import argparse
import csv
import gzip
import hashlib
import json
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import tempfile
from urllib.request import urlopen
from urllib.error import HTTPError, URLError
from urllib.parse import quote

CATALOG = Path(__file__).with_name('ports.json')
KNOWN = {'MIT', 'Apache-2.0', 'ISC', 'BSD-3-Clause', 'Unlicense',
         'GPL-2.0 (see grant)', 'GPL-3.0 (see grant)', 'AGPL-3.0 (see grant)', 'MPL-2.0'}
MIB = 1024 * 1024


def fetch(plugin, target, limit):
    identity = plugin['id']
    repo = plugin['repo']
    revision = plugin['commit']
    url = f"https://codeload.github.com/{quote(repo, safe='/')}/tar.gz/{quote(revision, safe='')}"
    dest = target / f"{identity}--{revision}.tar.gz"
    row = dict(id=identity, commit=revision, source=url, archive=dest.name, bytes=0, sha256='', status='')
    if plugin['license_label'] not in KNOWN or not plugin['source_verified']:
        row.update(status='Requires individual source/license review', archive='')
        return row
    tmp = None
    try:
        if not dest.is_file():
            with urlopen(url, timeout=45) as response:
                length = int(response.headers.get('Content-Length') or 0)
                if length > limit: raise ValueError(f'Source archive exceeds {limit // MIB} MiB')
                with tempfile.NamedTemporaryFile(dir=target, suffix='.partial', delete=False) as out:
                    tmp = Path(out.name)
                    count = 0
                    while chunk := response.read(256 * 1024):
                        count += len(chunk)
                        if count > limit: raise ValueError(f'Source archive exceeds {limit // MIB} MiB')
                        out.write(chunk)
            # Read the gzip stream to EOF to check its CRC before publishing the local file.
            with gzip.open(tmp, 'rb') as stream:
                total = 0
                while chunk := stream.read(MIB):
                    total += len(chunk)
                    if total > max(512 * MIB, limit * 12): raise ValueError('Uncompressed archive exceeds scan budget')
            os.replace(tmp, dest)
        digest = hashlib.sha256()
        with dest.open('rb') as data:
            while chunk := data.read(MIB): digest.update(chunk)
        row.update(bytes=dest.stat().st_size, sha256=digest.hexdigest(), status='Downloaded')
    except (HTTPError, URLError, TimeoutError, OSError, ValueError) as error:
        row.update(status=str(error), archive='')
    finally:
        if tmp: tmp.unlink(missing_ok=True)
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('plugin', help='Plugin ID, or --all with no plugin', nargs='?')
    parser.add_argument('--all', action='store_true', help='Download identified source for every recognized root license')
    parser.add_argument('--into', type=Path, required=True)
    parser.add_argument('--max-mib', type=int, default=48, help='Compressed size limit for each file')
    args = parser.parse_args()
    if bool(args.plugin) == args.all or args.max_mib < 1: parser.error('Choose one ID or --all, and a positive size limit.')
    records = json.loads(CATALOG.read_text())['plugins']
    if args.plugin:
        records = [p for p in records if p['id'] == args.plugin]
        if not records: parser.error('Unknown plugin ID')
    args.into.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        rows = list(pool.map(lambda p: fetch(p, args.into, args.max_mib * MIB), records))
    receipt = args.into / ('sources.csv' if args.all else f"{args.plugin}--source.csv")
    with tempfile.NamedTemporaryFile('w', newline='', dir=args.into, delete=False) as out:
        writer = csv.DictWriter(out, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)
        tmp_receipt = out.name
    os.replace(tmp_receipt, receipt)
    count = sum(p['status'] == 'Downloaded' for p in rows)
    print(f"{count}/{len(records)} archives downloaded. Receipt: {receipt}")
    return 0 if args.all or count else 2


if __name__ == '__main__':
    raise SystemExit(main())
