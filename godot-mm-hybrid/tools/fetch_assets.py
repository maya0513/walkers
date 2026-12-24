#!/usr/bin/env python3
"""ACCAD Female1 BVH一式を固定URLから取得し、ハッシュを確認する。"""

from __future__ import annotations

import hashlib
import pathlib
import sys
import urllib.request
import zipfile

URL = "https://accad.osu.edu/sites/accad.osu.edu/files/Female1_bvh.zip"
SHA256 = "84543297a24fe9900449675837b5b7758c5208d0f56b699d10a3eb362a46530a"
ROOT = pathlib.Path(__file__).resolve().parents[1]
CACHE = ROOT / ".cache"
ZIP_PATH = CACHE / "Female1_bvh.zip"
EXTRACT_DIR = CACHE / "Female1_bvh"


def sha256(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    CACHE.mkdir(parents=True, exist_ok=True)
    if not ZIP_PATH.exists() or sha256(ZIP_PATH) != SHA256:
        print(f"download {URL}")
        with urllib.request.urlopen(URL) as response:
            ZIP_PATH.write_bytes(response.read())
    actual = sha256(ZIP_PATH)
    if actual != SHA256:
        print(f"SHA-256 mismatch: {actual} != {SHA256}", file=sys.stderr)
        return 1
    EXTRACT_DIR.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(ZIP_PATH) as archive:
        for name in archive.namelist():
            if pathlib.PurePosixPath(name).name != name or not name.endswith(".bvh"):
                continue
            target = EXTRACT_DIR / name
            target.write_bytes(archive.read(name))
    print(f"verified {ZIP_PATH} sha256={actual}")
    print(f"extracted BVH files to {EXTRACT_DIR}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
