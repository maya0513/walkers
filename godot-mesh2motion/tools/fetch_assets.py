#!/usr/bin/env python3
"""Mesh2Motionの固定コミットから素材だけを取得する。

上流のコードは実行しない。tarballからmanifest、ライセンス文面、
人間モデルのGLB、人間アニメーションのGLBだけを取り出し、
ファイル種別とSHA-256を確認してキャッシュへ置く。
"""
import hashlib
import io
import json
import sys
import tarfile
import urllib.request
from pathlib import Path

COMMIT = "342da14956893dab0d2a4687588c2ce09f423e01"
URL = f"https://codeload.github.com/Mesh2Motion/mesh2motion-app/tar.gz/{COMMIT}"
ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache" / "upstream"
PREFIX = f"mesh2motion-app-{COMMIT}/"


def wanted(name: str) -> bool:
    if not name.startswith(PREFIX):
        return False
    rel = name[len(PREFIX):]
    if rel in ("LICENSE-CC0.MD", "static/assets/manifest.json",
               "static/assets/human/model.glb",
               "static/assets/human/skeleton.glb"):
        return True
    return (rel.startswith("static/assets/human/animations/")
            and rel.endswith(".glb"))


def check_kind(rel: str, data: bytes) -> None:
    if rel.endswith(".glb"):
        if data[:4] != b"glTF":
            raise SystemExit(f"GLBではない: {rel}")
    elif rel.endswith(".json"):
        json.loads(data)
    elif rel.endswith(".MD"):
        data.decode("ascii")


def main() -> int:
    CACHE.mkdir(parents=True, exist_ok=True)
    print(f"取得: {URL}")
    with urllib.request.urlopen(URL) as res:
        blob = res.read()
    print(f"tarball {len(blob)} bytes sha256={hashlib.sha256(blob).hexdigest()}")
    hashes = {}
    with tarfile.open(fileobj=io.BytesIO(blob), mode="r:gz") as tar:
        for member in tar.getmembers():
            if not member.isfile() or not wanted(member.name):
                continue
            rel = member.name[len(PREFIX):]
            data = tar.extractfile(member).read()
            check_kind(rel, data)
            dest = CACHE / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)
            hashes[rel] = hashlib.sha256(data).hexdigest()
    (CACHE / "hashes.json").write_text(
        json.dumps(hashes, indent=1, sort_keys=True) + "\n")
    print(f"{len(hashes)}ファイルを {CACHE} へ置いた")
    return 0


if __name__ == "__main__":
    sys.exit(main())
