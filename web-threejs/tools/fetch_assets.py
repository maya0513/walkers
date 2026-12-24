#!/usr/bin/env python3
"""Mesh2Motionの固定コミットから選別素材を取得し、SHA-256を検証する。

同梱済みの assets/ を再現するためのスクリプト。取得物は加工せず、
metadata.json のハッシュと一致しない場合は失敗する。
"""
import hashlib
import json
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
METADATA = ROOT / "assets" / "metadata.json"


def main() -> int:
    meta = json.loads(METADATA.read_text(encoding="utf-8"))
    base = (
        "https://raw.githubusercontent.com/Mesh2Motion/mesh2motion-app/"
        + meta["commit"]
        + "/"
    )
    for entry in meta["files"]:
        url = base + entry["source_path"]
        dest = ROOT / entry["path"]
        dest.parent.mkdir(parents=True, exist_ok=True)
        with urllib.request.urlopen(url, timeout=60) as response:
            data = response.read()
        digest = hashlib.sha256(data).hexdigest()
        if digest != entry["sha256"] or len(data) != entry["bytes"]:
            print(f"hash mismatch: {entry["path"]}", file=sys.stderr)
            return 1
        dest.write_bytes(data)
        print(f"ok {entry["path"]} {len(data)} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
