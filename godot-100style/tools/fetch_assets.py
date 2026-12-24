#!/usr/bin/env python3
"""Download immutable, free sources. Network is used only when rebuilding."""
import concurrent.futures
import hashlib
import io
import json
from pathlib import Path
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / '.cache' / 'downloads'
SOURCE = ROOT / 'source' / 'third_party'
MPFB_COMMIT = 'd0a32e57a7f915cb2f2b95410e2117648c7bbb7e'
ARCHIVE_COMMIT = 'fab331eff1cb9c552c60399ea10186ef675cd460'
STAIRS_COMMIT = '5403d02f6b64b49a1d1bd7af11dd51a6edfc9e6c'

PACKS = [
    ('mpfb', f'https://codeload.github.com/makehumancommunity/mpfb2/zip/{MPFB_COMMIT}',
     'b50c69cea33cce250ca49d838079904da7fb84a21943f3cb7fc5a9bb3e0165f8',
     'https://github.com/makehumancommunity/mpfb2/tree/v2.0.18', 'MPFB 2.0.18'),
    ('quaternius', f'https://media.githubusercontent.com/media/MightyBubble/Ludots-Assets/{ARCHIVE_COMMIT}/animations/Quaternius-Universal-Animation-Library-Standard.zip',
     'cc73fc4e495b82958207316596317a3f40b9fa38065bde1027937452da537724',
     'https://quaternius.itch.io/universal-animation-library', 'Standard v3.0 (2026-06-16)'),

]


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': 'godot-100style-asset-builder/1.0'})
    with urllib.request.urlopen(req, timeout=120) as response:
        return response.read()


def download(pack):
    name, url, expected, official, release = pack
    path = CACHE / (name + '.zip')
    data = path.read_bytes() if path.exists() else get(url)
    digest = hashlib.sha256(data).hexdigest()
    if expected and digest != expected:
        raise ValueError(f'{name}: SHA-256 mismatch: {digest}')
    path.write_bytes(data)
    archive = zipfile.ZipFile(io.BytesIO(data))
    dest = SOURCE / name
    dest.mkdir(parents=True, exist_ok=True)
    records = []
    if name == 'mpfb':
        prefix = archive.namelist()[0]
        addon = ROOT / '.cache' / 'mpfb'
        addon.mkdir(parents=True, exist_ok=True)
        for member in archive.namelist():
            relative = member.removeprefix(prefix)
            if relative.startswith('src/mpfb/') and not member.endswith('/'):
                target = addon / relative.removeprefix('src/')
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(archive.read(member))
            elif relative in ('LICENSE.md', 'LICENSE.ASSETS.md', 'LICENSE.CODE.md'):
                (dest / Path(relative).name).write_bytes(archive.read(member))
        records.append({'commit': MPFB_COMMIT, 'addon_cache': '.cache/mpfb/mpfb'})
    else:
        for member in archive.namelist():
            keep = (name == 'quaternius' and ('Unreal-Godot/' in member and Path(member).name=='UAL1_Standard.glb'
                    or Path(member).name in ('License.txt', 'README.txt')))
            if keep and not member.endswith('/'):
                payload = archive.read(member)
                (dest / Path(member).name).write_bytes(payload)
                records.append({'archive_path': member, 'file': Path(member).name,
                                'sha256': hashlib.sha256(payload).hexdigest()})
    print(f'{name}: {len(data):,} bytes, {digest}', flush=True)
    return {'name': name, 'official_source': official, 'release': release, 'download_url': url,
            'sha256': digest, 'license': 'CC0-1.0 assets' if name == 'mpfb' else 'CC0-1.0',
            'files': records}


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    SOURCE.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        sources = list(pool.map(download, PACKS))
    dest = ROOT / 'addons' / 'godot_100style' / 'third_party' / 'stairs_character'
    dest.mkdir(parents=True, exist_ok=True)
    records = []
    for filename, remote in [('stairs_character.gd', 'addons/stairs-character/stairs_character.gd'),
                             ('LICENSE', 'LICENSE')]:
        url = f'https://raw.githubusercontent.com/Andicraft/stairs-character/{STAIRS_COMMIT}/{remote}'
        data = get(url)
        (dest / filename).write_bytes(data)
        records.append({'file': filename, 'sha256': hashlib.sha256(data).hexdigest(), 'url': url})
    sources.append({'name': 'Stairs Character', 'official_source': 'https://github.com/Andicraft/stairs-character',
                    'commit': STAIRS_COMMIT, 'license': 'MIT', 'files': records})
    # The author's individually published originals avoid a 1.5 GB archive
    # download. The checked-in ledger is the fixed content pin for each BVH.
    mocap = json.loads((SOURCE/'100style/manifest.json').read_text())
    for record in mocap['files']:
        path = SOURCE/'100style'/record['file']
        data = path.read_bytes() if path.exists() else get(record['url'])
        if hashlib.sha256(data).hexdigest() != record['sha256']:
            raise ValueError(f"100STYLE hash mismatch: {record['file']}")
        path.write_bytes(data)
    sources.append(mocap)
    (SOURCE / 'manifest.json').write_text(json.dumps({'sources': sources}, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    main()
