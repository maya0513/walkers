#!/usr/bin/env python3
"""GLBの.importでanimation/fpsを24に固定する。

素材は24fpsで、Godotの既定30fpsだと再サンプリングされる。
godot --headless --import の後に実行し、もう一度インポートする。
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    changed = 0
    for path in sorted((ROOT / "assets").rglob("*.glb.import")):
        text = path.read_text()
        new = re.sub(r"animation/fps=\d+", "animation/fps=24", text)
        if new != text:
            path.write_text(new)
            changed += 1
    print(f"{changed}件の.importを24fpsに固定した")
    return 0


if __name__ == "__main__":
    sys.exit(main())
