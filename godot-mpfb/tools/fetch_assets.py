#!/usr/bin/env python3
"""MPFB本体、CC0アセットパック、Mesh2Motionクリップを取得して .cache へ置く。

取得物はリポジトリへ入れない。版とSHA-256は packs.json で固定し、
照合に失敗したら止まる。MPFBのコードはツールとしてローカル実行するだけで、
リポジトリへは持ち込まない。
"""
import hashlib
import json
import os
import subprocess
import sys
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache"
TOOLS = ROOT / "tools"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def download(url: str, dest: Path) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    print(f"download {url} -> {dest}")
    req = urllib.request.Request(url, headers={"User-Agent": "humanoid-playground-godot-mpfb"})
    with urllib.request.urlopen(req) as res, open(dest, "wb") as f:
        while True:
            chunk = res.read(1 << 20)
            if not chunk:
                break
            f.write(chunk)


def fetch_packs(packs: dict) -> Path:
    assets = CACHE / "assets"
    marker = CACHE / "packs.done.json"
    done = {}
    if marker.exists():
        done = json.loads(marker.read_text())
    for pack in packs["packs"]:
        zip_path = CACHE / "packs" / pack["file"]
        if not zip_path.exists() or sha256(zip_path) != pack["sha256"]:
            download(pack["url"], zip_path)
        actual = sha256(zip_path)
        if actual != pack["sha256"]:
            raise SystemExit(f"SHA-256 mismatch: {pack['file']} {actual}")
        if done.get(pack["id"]) != pack["sha256"]:
            print(f"extract {pack['file']}")
            assets.mkdir(parents=True, exist_ok=True)
            with zipfile.ZipFile(zip_path) as z:
                z.extractall(assets)
            done[pack["id"]] = pack["sha256"]
    marker.write_text(json.dumps(done, indent=2))
    return assets


def fetch_mpfb(packs: dict, blender: str) -> Path:
    info = packs["mpfb"]
    src = CACHE / "mpfb2"
    if not (src / ".git").exists():
        subprocess.run(
            ["git", "clone", "--filter=blob:none", info["repository"] + ".git", str(src)],
            check=True,
        )
    subprocess.run(["git", "-C", str(src), "fetch", "--depth", "1", "origin", info["commit"]], check=True)
    subprocess.run(["git", "-C", str(src), "checkout", "-q", info["commit"]], check=True)
    head = subprocess.check_output(["git", "-C", str(src), "rev-parse", "HEAD"], text=True).strip()
    if head != info["commit"]:
        raise SystemExit(f"MPFB commit mismatch: {head}")
    zip_path = CACHE / f"mpfb-{info['version']}.zip"
    if not zip_path.exists():
        subprocess.run(
            [blender, "--command", "extension", "build",
             "--source-dir", str(src / "src" / "mpfb"),
             "--output-filepath", str(zip_path)],
            check=True,
        )
    user = CACHE / "blender-user"
    installed = user / "extensions" / "user_default" / "mpfb" / "blender_manifest.toml"
    if not installed.exists():
        env = dict(os.environ, BLENDER_USER_RESOURCES=str(user))
        subprocess.run(
            [blender, "--command", "extension", "install-file",
             "--repo", "user_default", "-e", str(zip_path)],
            check=True, env=env,
        )
    return user


def fetch_clips(packs: dict) -> Path:
    info = packs["mesh2motion"]
    base = f"https://raw.githubusercontent.com/Mesh2Motion/mesh2motion-app/{info['commit']}/static/assets"
    manifest_path = CACHE / "clips" / "manifest.json"
    if not manifest_path.exists():
        download(f"{base}/manifest.json", manifest_path)
    manifest = json.loads(manifest_path.read_text())
    by_name = {a["name"]: a for a in manifest["rigs"]["human"]["animations"]}
    selection = json.loads((TOOLS / "clips.json").read_text())["clips"]
    out = []
    for entry in selection:
        anim = by_name.get(entry["name"])
        if anim is None:
            raise SystemExit(f"clip not in manifest: {entry['name']}")
        bad = set(anim["tags"]) & set(info["exclude_tags"])
        if bad:
            raise SystemExit(f"clip {entry['name']} has excluded tags {bad}")
        dest = CACHE / "clips" / Path(anim["file"]).name
        if not dest.exists() or not sha256(dest).startswith(anim["hash"]):
            download(f"{base}/{anim['file']}", dest)
        if not sha256(dest).startswith(anim["hash"]):
            raise SystemExit(f"clip hash mismatch: {entry['name']}")
        out.append({**entry, "file": dest.name, "duration": anim["duration"],
                    "manifest_loop": anim["loop"], "root_motion": anim["root_motion"],
                    "tags": anim["tags"], "sha256": sha256(dest)})
    meta = CACHE / "clips" / "selection.json"
    meta.write_text(json.dumps(out, indent=2, ensure_ascii=False))
    return meta


def main() -> None:
    blender = os.environ.get("BLENDER", "/opt/blender/5.3.1/blender")
    packs = json.loads((TOOLS / "packs.json").read_text())
    CACHE.mkdir(exist_ok=True)
    fetch_packs(packs)
    fetch_mpfb(packs, blender)
    fetch_clips(packs)
    print("fetch done")


if __name__ == "__main__":
    main()
