#!/usr/bin/env python3
"""Quaternius素材（CC0）をitch.io公式配布から取得し、ハッシュ検証して展開する。

取得物は .cache/ に置き、必要なFBXだけを Assets/Imported/ へ配置する。
UAL1のFBX（各約24MB）はGitに入れず、再取得で賄う。
体FBX（Superhero Male/Female）はリポジトリに同梱済みのため、ここでは取得しない。
"""
import hashlib
import http.cookiejar
import json
import pathlib
import re
import sys
import urllib.parse
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache"
IMPORTED = ROOT / "Assets" / "Imported"

# 2026-12-25取得時点の固定値。ハッシュが違えば失敗させる。
PACKS = [
    {
        "slug": "universal-animation-library",
        "zip_name": "ual1-standard.zip",
        "zip_sha256": "cc73fc4e495b82958207316596317a3f40b9fa38065bde1027937452da537724",
        "files": {
            "Universal Animation Library[Standard]/Unity/UAL1_Standard.fbx":
                "21b32d912da3cb93426d974fb945e86f5b2e86970acd2ce89905e0fbf9f1dcc2",
            "Universal Animation Library[Standard]/Unity/UAL1_Standard_RM.fbx":
                "5a5f5de6f18e9c91cdbc40eb26319ec85cc45070bc00965bc2737beb4b2984ea",
        },
    },
]


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def download_itch_free(slug: str) -> bytes:
    """itch.ioの無料（任意価格）配布を、公式ページの手続きで取得する。"""
    cj = http.cookiejar.CookieJar()
    op = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj))
    op.addheaders = [
        ("User-Agent", "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36"),
        ("X-Requested-With", "XMLHttpRequest"),
    ]
    base = "https://quaternius.itch.io/" + slug
    html = op.open(base + "/purchase").read().decode("utf-8", "replace")
    csrf = re.search(r'name="csrf_token" value="([^"]+)"', html).group(1)
    req = urllib.request.Request(
        base + "/download_url",
        data=urllib.parse.urlencode({"csrf_token": csrf}).encode(),
    )
    dl_url = json.loads(op.open(req).read())["url"]
    page = op.open(dl_url).read().decode("utf-8", "replace")
    uploads = re.findall(
        r'data-upload_id="(\d+)"[^>]*>Download</a>.*?title="([^"]+)"', page, re.S
    )
    if not uploads:
        raise SystemExit("download pageにuploadが見つかりません: " + slug)
    # 先頭がStandard版（無料）であることを名前で確認する
    upload_id, title = uploads[0]
    if "Standard" not in title:
        raise SystemExit("先頭uploadがStandard版ではありません: " + title)
    csrf2 = re.search(r'name="csrf_token" value="([^"]+)"', page).group(1)
    req = urllib.request.Request(
        base + "/file/" + upload_id,
        data=urllib.parse.urlencode({"csrf_token": csrf2}).encode(),
    )
    file_url = json.loads(op.open(req).read())["url"]
    return op.open(file_url).read()


def main() -> int:
    CACHE.mkdir(exist_ok=True)
    IMPORTED.mkdir(parents=True, exist_ok=True)
    for pack in PACKS:
        zip_path = CACHE / pack["zip_name"]
        if zip_path.exists() and sha256(zip_path.read_bytes()) == pack["zip_sha256"]:
            print("cache hit:", zip_path.name)
        else:
            print("downloading:", pack["slug"])
            data = download_itch_free(pack["slug"])
            if sha256(data) != pack["zip_sha256"]:
                print("SHA-256不一致（版が変わった可能性）:", pack["slug"], file=sys.stderr)
                return 1
            zip_path.write_bytes(data)
        with zipfile.ZipFile(zip_path) as zf:
            for member, expected in pack["files"].items():
                data = zf.read(member)
                if sha256(data) != expected:
                    print("FBX SHA-256不一致:", member, file=sys.stderr)
                    return 1
                out = IMPORTED / pathlib.Path(member).name
                out.write_bytes(data)
                print("extracted:", out.relative_to(ROOT), len(data))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
