#!/usr/bin/env python3
"""Check that relative links in tracked Markdown and HTML files resolve.

External URLs and in-page anchors are out of scope: the check runs
offline and deterministically. Anchor targets are not verified.
"""
from pathlib import Path
from urllib.parse import unquote
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
LINK = re.compile(r"!?\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
ATTR = re.compile(r"""(?:href|src)\s*=\s*["']([^"']+)["']""")
FENCE = re.compile(r"^```.*?^```", re.M | re.S)
INLINE_CODE = re.compile(r"`[^`]*`")


def tracked_files():
    out = subprocess.run(
        ["git", "ls-files"], cwd=ROOT, capture_output=True, text=True, check=True
    ).stdout.splitlines()
    return [ROOT / name for name in out if name.endswith((".md", ".html"))]


def links_in(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    if path.suffix == ".md":
        text = INLINE_CODE.sub("", FENCE.sub("", text))
        found = LINK.findall(text)
    else:
        found = ATTR.findall(text)
    for target in found:
        if target.startswith(("http:", "https:", "mailto:", "#", "data:")):
            continue
        yield target


def main():
    broken = []
    checked = 0
    for path in tracked_files():
        for target in links_in(path):
            checked += 1
            local = unquote(target.split("#", 1)[0].split("?", 1)[0])
            if not local:
                continue
            if not (path.parent / local).exists():
                broken.append(f"{path.relative_to(ROOT)} -> {target}")
    for line in broken:
        print("BROKEN", line)
    print(f"links checked: {checked}, broken: {len(broken)}")
    return 1 if broken else 0


if __name__ == "__main__":
    sys.exit(main())
