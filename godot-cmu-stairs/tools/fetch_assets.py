#!/usr/bin/env python3
"""CMU階段候補BVHを、固定コミットのミラーから明示ファイルだけ取得する。

公式サイト（mocap.cs.cmu.edu）は2026-12-25に直接取得を試みたが
接続タイムアウト／空応答で取得できなかった。そのため、Bruce Hahneの
BVH変換版を固定コミットで公開しているミラーから、対象9ファイルだけを
取得し、SHA-256で検証する。巡回取得はしない。上流コードは実行しない。
取得物は .cache/cmu/ に置き、リポジトリへ同梱しない。
"""
import hashlib
import pathlib
import sys
import urllib.request

COMMIT = "09a07f54f3bbb58797325f009282d0b2048a2871"
BASE = (
    "https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/"
    + COMMIT
    + "/data"
)
FILES = {
    "83_27.bvh": ("083", "65239ea52f4aebc980ed613d4136049961c5f044614017571d68c0f6fce02cfd"),
    "83_28.bvh": ("083", "e99c909c74b1e5c69c77bf1e386526efc86733b37ee51441c29e5b43987d2823"),
    "83_29.bvh": ("083", "1c15492d549131dd0ac3c6f400d2a63b35521abfa45d889923bb299c4e423f48"),
    "83_30.bvh": ("083", "92db73a9d156d680a7dafb0f4e026c8b945619970beb71598fd48e39b1a90e39"),
    "83_31.bvh": ("083", "cde7f1bfd4e6d7d0c5388058b91dd38207059b0f79f0388f53f7514e2adff25e"),
    "83_32.bvh": ("083", "36c8dda9408797f60263207f22d716081355f9ab6d15913786dd4a68770d83c9"),
    "83_34.bvh": ("083", "e2f1e77432fdb2697f895de05c7f625a0d3d57bfe7e3c4951ec886911889a174"),
    "83_35.bvh": ("083", "14949e5f25991aa27a8d33eef97ec14be9e93195458cb57d585a0dd30e6195a4"),
    "143_17.bvh": ("143", "604489372a2b8ff2b6990c77e99d2e34db34037c146b865d9bda1544864b32ed"),
}
ROOT = pathlib.Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache" / "cmu"


def main() -> int:
    CACHE.mkdir(parents=True, exist_ok=True)
    for name, (subject_dir, expected) in FILES.items():
        dest = CACHE / name
        if dest.exists() and hashlib.sha256(dest.read_bytes()).hexdigest() == expected:
            print(f"ok (cached) {name}")
            continue
        url = f"{BASE}/{subject_dir}/{name}"
        print(f"fetch {url}")
        req = urllib.request.Request(url, headers={"User-Agent": "humanoid-playground-godot-cmu-stairs"})
        with urllib.request.urlopen(req, timeout=60) as resp:
            data = resp.read()
        digest = hashlib.sha256(data).hexdigest()
        if digest != expected:
            print(f"SHA-256 mismatch for {name}: {digest} != {expected}", file=sys.stderr)
            return 1
        dest.write_bytes(data)
        print(f"ok {name} {len(data)} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
