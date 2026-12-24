#!/usr/bin/env python3
"""GLBの.importファイルにリターゲット設定を書き込む。

Godotで一度インポートした後に実行し、もう一度インポートする。
体にはbody_bone_map、クリップにはclip_bone_mapを設定し、
クリップは元fps 24で取り込む。埋め込みテクスチャは抽出せず埋め込む。
"""
import glob
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def adjust(path, node_path, bone_map, extra):
    text = open(path).read()
    parts = ['"rest_pose/external_animation_library": null',
             '"retarget/bone_map": Resource("res://assets/%s")' % bone_map]
    if extra:
        parts.append(extra)
    sub = '_subresources={\n"nodes": {\n"%s": {\n%s\n}\n}\n}' % (node_path, ",\n".join(parts))
    text = re.sub(r'_subresources=\{.*?\n\}|_subresources=\{\}', sub, text, flags=re.S)
    text = text.replace("animation/fps=30", "animation/fps=24")
    text = text.replace("gltf/embedded_image_handling=1", "gltf/embedded_image_handling=3")
    text = text.replace("gltf/embedded_image_handling=2", "gltf/embedded_image_handling=3")
    open(path, "w").write(text)
    print("adjusted", os.path.relpath(path, ROOT))


for path in sorted(glob.glob(os.path.join(ROOT, "assets", "bodies", "*.glb.import"))):
    adjust(path, "PATH:Bip01/Skeleton3D", "body_bone_map.tres",
           '"retarget/rest_fixer/fix_silhouette/enable": true')
for path in sorted(glob.glob(os.path.join(ROOT, "assets", "animations", "*.glb.import"))):
    adjust(path, "PATH:Armature/Skeleton3D", "clip_bone_map.tres", "")
