#!/usr/bin/env python3
"""素材取得から体生成、後処理、クリップ変換までを通して assets/ を作る。

前提: fetch_assets.py で .cache が揃っていること。Node依存は
tools/package.json で固定し、miseのnodeで実行する。
"""
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache"
TOOLS = ROOT / "tools"
ASSETS = ROOT / "assets"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def run(cmd, **kw):
    print("+", " ".join(str(c) for c in cmd))
    subprocess.run([str(c) for c in cmd], check=True, **kw)


def main() -> None:
    blender = os.environ.get("BLENDER", "/opt/blender/5.3.1/blender")
    if not (TOOLS / "node_modules").exists():
        run(["mise", "exec", "--", "npm", "install", "--no-audit", "--no-fund"], cwd=TOOLS)
    raw = CACHE / "raw-bodies"
    env = dict(os.environ, BLENDER_USER_RESOURCES=str(CACHE / "blender-user"))
    run([blender, "-b", "--python", TOOLS / "generate_bodies.py", "--",
         TOOLS / "recipes.json", CACHE / "assets", raw], env=env)
    bodies = []
    recipes = json.loads((TOOLS / "recipes.json").read_text())
    for body in recipes["bodies"]:
        dest = ASSETS / "bodies" / f"{body['id']}.glb"
        dest.parent.mkdir(parents=True, exist_ok=True)
        run(["mise", "exec", "--", "node", TOOLS / "postprocess.mjs",
             "body", raw / f"{body['id']}.glb", dest], cwd=ROOT)
        bodies.append({"id": body["id"], "label_ja": body["label_ja"],
                       "target_height_m": body["target_height_m"],
                       "file": f"bodies/{body['id']}.glb",
                       "bytes": dest.stat().st_size, "sha256": sha256(dest)})
    selection = json.loads((CACHE / "clips" / "selection.json").read_text())
    clips = []
    for entry in selection:
        dest = ASSETS / "animations" / entry["file"]
        dest.parent.mkdir(parents=True, exist_ok=True)
        run(["mise", "exec", "--", "node", TOOLS / "postprocess.mjs",
             "clip", CACHE / "clips" / entry["file"], dest], cwd=ROOT)
        clips.append({**entry, "file": f"animations/{entry['file']}",
                      "converted_sha256": sha256(dest)})
    manifest = {"bodies": bodies, "clips": clips}
    (ASSETS / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
    total = sum(b["bytes"] for b in bodies)
    print(f"bodies {len(bodies)} total {total/1e6:.1f}MB, clips {len(clips)}")


if __name__ == "__main__":
    main()
