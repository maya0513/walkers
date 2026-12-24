#!/usr/bin/env python3
"""Rocketbox成人女性facial版の原本を固定コミットから取得する。

取得物は godot-body-swap/.cache/rocketbox-facial/ に置く（同梱しない）。
変換は tools/convert_rocketbox_facial.py（Blender）で行う。
"""
import hashlib
import os
import urllib.request

COMMIT = "0943055db6ec570bcef9f2c8b41c9e5467c808f9"
BASE = ("https://raw.githubusercontent.com/microsoft/Microsoft-Rocketbox/"
        + COMMIT + "/Assets/Avatars/Adults/Female_Adult_07/")
FILES = {
    "Female_Adult_07_facial.fbx": (
        "Export/Female_Adult_07_facial.fbx",
        "88b359300657ea0efdbb34de7ab804db8b43c58b2dc143c62ed2615e75936fbc"),
    "f007_body_color.tga": (
        "Textures/f007_body_color.tga",
        "9a2e740bce46ff2e00c8a24074ee28a1d63198024d03718d5fde6cbfe7ef0fd3"),
    "f007_body_normal.tga": (
        "Textures/f007_body_normal.tga",
        "21a439db76068e88e9bec36cc32c678e339c13d23f897eb197711381daf272a9"),
    "f007_head_color.tga": (
        "Textures/f007_head_color.tga",
        "65e399a091d27b2e66f202ba3628c270f513f80a1ea5776771f5e9239ddeed15"),
    "f007_head_normal.tga": (
        "Textures/f007_head_normal.tga",
        "0e9ca730fe44b83bf5024673d8973ef5c0a04cc6817af42a27b4471c5bc3d5e5"),
    "f007_opacity_color.tga": (
        "Textures/f007_opacity_color.tga",
        "c7c59dfb5f79160ac7cb88091b7c3e9148f9868008915f35ebfe29dc34e917c1"),
}
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, ".cache", "rocketbox-facial")


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main():
    os.makedirs(CACHE, exist_ok=True)
    for name, (rel, expected) in FILES.items():
        path = os.path.join(CACHE, name)
        if not os.path.exists(path) or sha256(path) != expected:
            print("fetch", name)
            urllib.request.urlretrieve(BASE + rel, path)
        actual = sha256(path)
        if actual != expected:
            raise SystemExit("hash mismatch: %s %s" % (name, actual))
        print("ok", name, actual)
    print("cache:", CACHE)


if __name__ == "__main__":
    main()
