#!/usr/bin/env python3
"""Validate offline station coverage, photo bytes and attribution before building iOS."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / 'Go Transit-Tracker'
MANIFEST = APP / 'Resources/StationPhotos.json'


def jpeg_size(data):
    assert data[:2] == b'\xff\xd8', 'Not a JPEG'
    cursor = 2
    while cursor < len(data):
        assert data[cursor] == 0xff, 'Invalid JPEG marker'
        while data[cursor] == 0xff:
            cursor += 1
        marker = data[cursor]
        cursor += 1
        if marker in (0x01, 0xd8) or 0xd0 <= marker <= 0xd9:
            continue
        size = int.from_bytes(data[cursor:cursor + 2], 'big')
        if marker in (0xc0, 0xc1, 0xc2):
            return int.from_bytes(data[cursor + 5:cursor + 7], 'big'), int.from_bytes(data[cursor + 3:cursor + 5], 'big')
        cursor += size
    raise AssertionError('Missing JPEG dimensions')


def main():
    photos = json.loads(MANIFEST.read_text())
    stations = json.loads((ROOT / 'live-activity-server/fixtures/station-catalog.json').read_text())
    expected = {s['code'] for s in stations} | {'PA'}
    assert set(photos) == expected, f'Photo coverage mismatch: {set(photos) ^ expected}'
    total = 0
    for code, photo in photos.items():
        assert photo['asset'] == f'StationPhoto{code}', code
        assert photo['creator'].strip() and photo['location'].strip(), code
        assert photo['licence'].startswith(('CC BY ', 'CC BY-SA ', 'CC0', 'Public domain')), code
        assert photo['source'].startswith('https://commons.wikimedia.org/wiki/File:'), code
        assert photo['licenceURL'].startswith('https://'), code
        assert photo['originalURL'].startswith('https://upload.wikimedia.org/'), code
        assert photo['modification'] and photo['reviewedOn'], code
        folder = APP / 'Assets.xcassets/StationPhotos' / (photo['asset'] + '.imageset')
        contents = json.loads((folder / 'Contents.json').read_text())
        assert contents['images'] == [{'filename': 'photo.jpg', 'idiom': 'universal'}], code
        data = (folder / 'photo.jpg').read_bytes()
        assert hashlib.sha256(data).hexdigest() == photo['sha256'], f'Photo bytes changed without updating provenance: {code}'
        assert len(data) == photo['bytes'], code
        width, height = jpeg_size(data)
        assert max(width, height) <= 1280 and min(width, height) >= 400, (code, width, height)
        total += len(data)
    print(f'Validated {len(photos)} attributed station photos; {total / 1024 / 1024:.1f} MiB bundled, no remote image loading.')


if __name__ == '__main__':
    main()
