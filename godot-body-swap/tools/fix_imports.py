#!/usr/bin/env python3
"""GLBの.importに取り込み設定を書き込む。

Godotで一度インポートした後に実行し、もう一度インポートする。
クリップは元fps 24で取り込む。リターゲット用クリップ
（animations_retarget/）にはclip_bone_map、Rocketboxの体には
rocketbox_body_bone_mapを設定する。埋め込みテクスチャは抽出せず埋め込む。
"""
import glob
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def adjust(path, node_path=None, bone_map=None, extra=""):
    text = open(path).read()
    if bone_map:
        parts = ['"rest_pose/external_animation_library": null',
                 '"retarget/bone_map": Resource("res://assets/%s")' % bone_map]
        if extra:
            parts.append(extra)
        sub = '_subresources={\n"nodes": {\n"%s": {\n%s\n}\n}\n}' % (
            node_path, ",\n".join(parts))
        text = re.sub(r'_subresources=\{.*?\n\}|_subresources=\{\}',
                      sub, text, flags=re.S)
    text = re.sub(r"animation/fps=\d+", "animation/fps=24", text)
    # 埋め込みテクスチャは抽出せず、インポート済みシーンへ埋め込む。
    text = re.sub(r"gltf/embedded_image_handling=\d+",
                  "gltf/embedded_image_handling=2", text)
    open(path, "w").write(text)
    print("adjusted", os.path.relpath(path, ROOT))


for path in sorted(glob.glob(os.path.join(ROOT, "assets", "**", "*.glb.import"),
                             recursive=True)):
    rel = os.path.relpath(path, ROOT)
    if rel in (os.path.join("assets", "bodies", "rocketbox-female.glb.import"),
               os.path.join("assets", "bodies",
                            "rocketbox-female-facial.glb.import")):
        adjust(path, "PATH:Bip01/Skeleton3D", "rocketbox_body_bone_map.tres",
               '"retarget/rest_fixer/fix_silhouette/enable": true')
    elif rel.startswith(os.path.join("assets", "animations_retarget")):
        adjust(path, "PATH:Armature/Skeleton3D", "clip_bone_map.tres")
    else:
        adjust(path)
