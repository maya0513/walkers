#!/usr/bin/env python3
"""ACCAD Open Motion Project の BVH 一式を取得する。

配布ページと Female1 の BVH zip を .cache/ へ取得し、SHA-256 を
確認して展開する。zip のハッシュが固定値と違う場合は失敗する。
配布ページは CC BY 3.0 表示の証拠としてハッシュを表示する。
"""
import hashlib
import pathlib
import sys
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache"
PAGE_URL = "https://accad.osu.edu/research/motion-lab/mocap-system-and-data"
ZIP_URL = "https://accad.osu.edu/sites/accad.osu.edu/files/Female1_bvh.zip"
ZIP_NAME = "Female1_bvh.zip"
ZIP_SHA256 = "84543297a24fe9900449675837b5b7758c5208d0f56b699d10a3eb362a46530a"


def fetch(url, dest):
    req = urllib.request.Request(url, headers={"User-Agent": "humanoid-playground-fetch"})
    with urllib.request.urlopen(req) as res:
        data = res.read()
    dest.write_bytes(data)
    return data


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    page = CACHE / "accad-page.html"
    if not page.exists():
        fetch(PAGE_URL, page)
    print("page", PAGE_URL)
    print("page sha256", hashlib.sha256(page.read_bytes()).hexdigest())
    if b"creativecommons.org/licenses/by/3.0" not in page.read_bytes():
        print("error: CC BY 3.0 link not found on page", file=sys.stderr)
        return 1
    zpath = CACHE / ZIP_NAME
    if not zpath.exists():
        fetch(ZIP_URL, zpath)
    digest = hashlib.sha256(zpath.read_bytes()).hexdigest()
    print("zip", ZIP_URL)
    print("zip sha256", digest)
    if digest != ZIP_SHA256:
        print("error: zip hash mismatch", file=sys.stderr)
        return 1
    out = CACHE / "Female1"
    out.mkdir(exist_ok=True)
    with zipfile.ZipFile(zpath) as zf:
        for name in zf.namelist():
            if name.endswith(".bvh"):
                (out / pathlib.Path(name).name).write_bytes(zf.read(name))
    print("extracted", len(list(out.glob("*.bvh"))), "bvh files to", out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
