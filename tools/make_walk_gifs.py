#!/usr/bin/env python3
"""代表カット側面・通常速度から歩行GIFを生成する。

切り出し区間は tools/walk_gifs.json のマニフェストで持つ。
仕様は docs/evaluation.md の「歩行GIF」による。
使い方: python3 tools/make_walk_gifs.py [実装名 ...]
引数なしで全件、実装名を指定するとその実装だけを生成する。
"""

import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "tools" / "walk_gifs.json"
SIZE_LIMIT = 800_000
# 容量上限を超えた場合の落とし方: 色数、次にfpsの順
LADDER = [
    (256, 10),
    (192, 10),
    (128, 10),
    (96, 10),
    (64, 10),
    (128, 8),
    (96, 8),
    (64, 8),
    (64, 6),
]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def make_gif(entry: dict, colors: int, fps: int, out: Path) -> None:
    src = ROOT / entry["input"]
    start = entry["start"]
    duration = entry["duration"]
    vf = f"fps={fps},scale=320:180:flags=lanczos"
    with tempfile.TemporaryDirectory() as tmp:
        palette = Path(tmp) / "palette.png"
        subprocess.run(
            [
                "ffmpeg", "-nostdin", "-y", "-loglevel", "error",
                "-ss", str(start), "-t", str(duration), "-i", str(src),
                "-vf", f"{vf},palettegen=max_colors={colors}:stats_mode=diff",
                str(palette),
            ],
            check=True,
        )
        subprocess.run(
            [
                "ffmpeg", "-nostdin", "-y", "-loglevel", "error",
                "-ss", str(start), "-t", str(duration), "-i", str(src),
                "-i", str(palette),
                "-lavfi",
                f"{vf} [x]; [x][1:v] paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle",
                "-loop", "0",
                str(out),
            ],
            check=True,
        )


def main(argv: list[str]) -> int:
    entries = json.loads(MANIFEST.read_text(encoding="utf-8"))["gifs"]
    names = sorted({e["implementation"] for e in entries})
    if argv:
        unknown = [a for a in argv if a not in names]
        if unknown:
            print(f"未知の実装名: {', '.join(unknown)}", file=sys.stderr)
            print(f"有効な実装名: {', '.join(names)}", file=sys.stderr)
            return 1
        entries = [e for e in entries if e["implementation"] in argv]

    failed = False
    for entry in entries:
        src = ROOT / entry["input"]
        out = ROOT / entry["output"]
        if not src.exists():
            print(f"{entry['output']}: 入力がありません: {entry['input']}", file=sys.stderr)
            failed = True
            continue
        recorded = entry.get("input_sha256")
        if recorded and recorded != sha256(src):
            print(
                f"{entry['output']}: 入力のハッシュがマニフェストと違います"
                "（代表カットが再録画された可能性。切り出し区間を確認してください）",
                file=sys.stderr,
            )
        out.parent.mkdir(parents=True, exist_ok=True)
        result = None
        for colors, fps in LADDER:
            make_gif(entry, colors, fps, out)
            size = out.stat().st_size
            if size <= SIZE_LIMIT:
                result = (colors, fps, size)
                break
        if result is None:
            print(
                f"{entry['output']}: {SIZE_LIMIT}バイト上限に収まりません"
                f"（最終 {out.stat().st_size}バイト）",
                file=sys.stderr,
            )
            failed = True
        else:
            colors, fps, size = result
            print(
                f"{entry['output']}: {entry['start']}s + {entry['duration']}s, "
                f"{colors}色, {fps}fps, {size}バイト"
            )
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
