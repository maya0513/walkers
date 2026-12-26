#!/usr/bin/env python3
"""固定コミットからRocketboxの体とMesh2Motionのクリップを取得する。

取得物は cache/ に置く。上流のコードは取得も実行もしない。
体はFBXとテクスチャ、クリップはGLBとmanifestだけを取る。
"""
import hashlib
import json
import os
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, "cache")
os.makedirs(CACHE, exist_ok=True)
open(os.path.join(CACHE, ".godotignore"), "w").close()
SELECTION = json.load(open(os.path.join(ROOT, "tools", "selection.json")))


def fetch(url, dest):
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        print("skip", os.path.relpath(dest, ROOT))
    else:
        print("fetch", url)
        for attempt in range(8):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": "humanoid-playground-godot-rocketbox"})
                with urllib.request.urlopen(req, timeout=30) as res, open(dest + ".part", "wb") as f:
                    while True:
                        chunk = res.read(1 << 20)
                        if not chunk:
                            break
                        f.write(chunk)
                os.rename(dest + ".part", dest)
                break
            except Exception as err:
                print("retry", attempt, err)
                if attempt == 7:
                    raise
    data = open(dest, "rb").read()
    return {"path": os.path.relpath(dest, ROOT), "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest()}


def github_list(repo, commit, path):
    url = f"https://api.github.com/repos/{repo}/contents/{path}?ref={commit}"
    req = urllib.request.Request(url, headers={
        "Accept": "application/vnd.github+json", "User-Agent": "humanoid-playground-godot-rocketbox"})
    with urllib.request.urlopen(req) as res:
        return json.load(res)


def main():
    records = []
    commit = SELECTION["rocketbox_commit"]
    raw = f"https://raw.githubusercontent.com/microsoft/Microsoft-Rocketbox/{commit}"
    for body in SELECTION["bodies"]:
        base = body["path"]
        dest_dir = os.path.join(CACHE, "rocketbox", body["id"])
        records.append(fetch(f"{raw}/{base}/Export/{body['name']}.fbx",
                             os.path.join(dest_dir, "Export", body["name"] + ".fbx")))
        for entry in github_list("microsoft/Microsoft-Rocketbox", commit, base + "/Textures"):
            if entry["type"] == "file":
                records.append(fetch(f"{raw}/{entry['path']}",
                                     os.path.join(dest_dir, "Textures", entry["name"])))
    commit = SELECTION["mesh2motion_commit"]
    raw = f"https://raw.githubusercontent.com/Mesh2Motion/mesh2motion-app/{commit}/static/assets"
    records.append(fetch(f"{raw}/manifest.json", os.path.join(CACHE, "mesh2motion", "manifest.json")))
    for clip in SELECTION["clips"]:
        records.append(fetch(f"{raw}/human/animations/{clip['file']}.glb",
                             os.path.join(CACHE, "mesh2motion", "animations", clip["file"] + ".glb")))
    out = os.path.join(CACHE, "fetch_records.json")
    with open(out, "w") as f:
        json.dump(records, f, indent=2)
    print(f"{len(records)} files, records in {out}")
    for r in records:
        print(r["sha256"], r["bytes"], r["path"])


if __name__ == "__main__":
    sys.exit(main())
