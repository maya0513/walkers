#!/usr/bin/env python3
"""Godotの.import設定を固定する。

アニメーションは24fps源のまま取り込み、埋め込みテクスチャは
外部ファイルへ抽出せずGLB内に保持する。
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

for imp in ROOT.rglob("*.glb.import"):
    if ".cache" in imp.parts:
        continue
    text = imp.read_text()
    text = re.sub(r"animation/fps=\d+", "animation/fps=24", text)
    text = re.sub(r"gltf/embedded_image_handling=\d+",
                  "gltf/embedded_image_handling=2", text)
    imp.write_text(text)
    print("fixed", imp.relative_to(ROOT))
