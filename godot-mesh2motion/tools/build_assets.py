#!/usr/bin/env python3
"""選別した素材をassets/へ構築する。

前提: tools/fetch_assets.pyで.cache/upstreamへ取得済みであること。
変換はtools/convert.mjs（glTF-Transform）で行い、選別外のクリップは
同梱しない。原本と完成アセットのSHA-256をassets/metadata.jsonへ残す。
"""
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache"
UP = CACHE / "upstream" / "static" / "assets"
ASSETS = ROOT / "assets"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    if not UP.exists():
        print("先に tools/fetch_assets.py を実行してください", file=sys.stderr)
        return 1
    selection = json.loads((ROOT / "tools" / "selection.json").read_text())
    files = [c["file"] for c in selection["clips"]]

    converted = CACHE / "converted"
    subprocess.run(
        ["mise", "exec", "--", "node", "tools/convert.mjs",
         str(UP / "human" / "animations"), str(converted), *files],
        cwd=ROOT, check=True)

    (ASSETS / "animations").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(UP / "human" / "model.glb", ASSETS / "model.glb")
    shutil.copyfile(CACHE / "upstream" / "LICENSE-CC0.MD",
                    ASSETS / "LICENSE-CC0.md")
    for f in files:
        shutil.copyfile(converted / f, ASSETS / "animations" / f)

    metadata = {
        "upstream": "Mesh2Motion/mesh2motion-app",
        "upstream_commit": selection["upstream_commit"],
        "license": "CC0 1.0 Universal（アート素材）",
        "model": {
            "file": "model.glb",
            "source": "static/assets/human/model.glb",
            "sha256": sha256(ASSETS / "model.glb"),
        },
        "clips": [],
    }
    manifest = json.loads((UP / "manifest.json").read_text())
    by_file = {Path(a["file"]).name: a
               for a in manifest["rigs"]["human"]["animations"]}
    for c in selection["clips"]:
        a = by_file[c["file"]]
        metadata["clips"].append({
            **c,
            "manifest_name": a["name"],
            "tags": a["tags"],
            "loop_declared": a["loop"],
            "root_motion_declared": a["root_motion"],
            "duration_s": a["duration"],
            "source_sha256": sha256(UP / "human" / "animations" / c["file"]),
            "asset_sha256": sha256(ASSETS / "animations" / c["file"]),
        })
    (ASSETS / "metadata.json").write_text(
        json.dumps(metadata, ensure_ascii=False, indent=1) + "\n")
    print(f"モデル1件とクリップ{len(files)}件をassets/へ構築した")
    return 0


if __name__ == "__main__":
    sys.exit(main())
