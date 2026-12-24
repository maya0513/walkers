"""Rocketbox成人女性facial版FBXを、既存rocketbox体と同じ構造のGLBへ変換する。

Blenderで実行する:
    blender -b --python tools/convert_rocketbox_facial.py

入力は tools/fetch_rocketbox_facial.py が .cache/rocketbox-facial/ に
置いた原本。出力は assets/bodies/rocketbox-female-facial.glb。

既存の通常版体と同じく、メッシュの親子解除とスケール適用、
アニメーションデータ除去、マテリアルの拡散+法線への再構築
（スペキュラ除去、粗さ0.8、テクスチャ最大1024px）を行う。
シェイプキーは表情試行で使う26件（ARKit系と母音viseme）だけ残す。
原本の176件（Basis含む）を全部残すとGLBが大きくなるためである。
"""
import os
import sys

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, ".cache", "rocketbox-facial")
OUTPUT = os.path.join(ROOT, "assets", "bodies", "rocketbox-female-facial.glb")

KEEP_SHAPE_KEYS = [
    "Basis",
    "AK_01_BrowDownLeft", "AK_02_BrowDownRight", "AK_03_BrowInnerUp",
    "AK_04_BrowOuterUpLeft", "AK_05_BrowOuterUpRight",
    "AK_07_CheekSquintLeft", "AK_08_CheekSquintRight",
    "AK_09_EyeBlinkLeft", "AK_10_EyeBlinkRight",
    "AK_19_EyeSquintLeft", "AK_20_EyeSquintRight",
    "AK_21_EyeWideLeft", "AK_22_EyeWideRight",
    "AK_25_JawOpen", "AK_27_MouthClose",
    "AK_30_MouthFrownLeft", "AK_31_MouthFrownRight",
    "AK_32_MouthFunnel", "AK_38_MouthPucker",
    "AK_44_MouthSmileLeft", "AK_45_MouthSmileRight",
    "AA_VI_10_aa", "AA_VI_11_E", "AA_VI_12_I",
    "AA_VI_13_O", "AA_VI_14_U",
]


def make_material(name, color_file, normal_file=None, alpha=False):
    mat = bpy.data.materials.new(name)
    node_tree = mat.node_tree
    node_tree.nodes.clear()
    output = node_tree.nodes.new("ShaderNodeOutputMaterial")
    bsdf = node_tree.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.8
    bsdf.inputs["Metallic"].default_value = 0.0
    tex = node_tree.nodes.new("ShaderNodeTexImage")
    image = bpy.data.images.load(os.path.join(CACHE, color_file))
    tex.image = image
    if max(image.size) > 1024:
        image.scale(1024, 1024)
    node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if alpha:
        node_tree.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
        mat.surface_render_method = "BLENDED"
    if normal_file:
        ntex = node_tree.nodes.new("ShaderNodeTexImage")
        nimage = bpy.data.images.load(os.path.join(CACHE, normal_file))
        ntex.image = nimage
        if max(nimage.size) > 1024:
            nimage.scale(1024, 1024)
        nimage.colorspace_settings.name = "Non-Color"
        nmap = node_tree.nodes.new("ShaderNodeNormalMap")
        node_tree.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        node_tree.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    node_tree.links.new(bsdf.outputs["BSDF"], output.inputs["Surface"])
    return mat


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(
        filepath=os.path.join(CACHE, "Female_Adult_07_facial.fbx"))
    armature = [o for o in bpy.context.scene.objects
                if o.type == "ARMATURE"][0]
    mesh = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
    for obj in bpy.context.scene.objects:
        if obj.animation_data:
            obj.animation_data_clear()

    shape_keys = mesh.data.shape_keys
    total = len(shape_keys.key_blocks)
    for key_block in list(shape_keys.key_blocks):
        if key_block.name not in KEEP_SHAPE_KEYS:
            mesh.shape_key_remove(key_block)
    kept = [k.name for k in mesh.data.shape_keys.key_blocks]
    print("shape keys: %d -> %d %s" % (total, len(kept), kept))

    materials = [
        make_material("f007_body", "f007_body_color.tga",
                      "f007_body_normal.tga"),
        make_material("f007_head", "f007_head_color.tga",
                      "f007_head_normal.tga"),
        make_material("f007_opacity", "f007_opacity_color.tga",
                      alpha=True),
    ]
    # materials.clear()はポリゴンのmaterial_indexを潰すため、
    # スロットへ直接代入する。
    for index, mat in enumerate(materials):
        mesh.material_slots[index].material = mat
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)
    for mat in materials:
        mat.name = mat.name.removesuffix(".001")

    # 親子解除とスケール適用をしないと、GLBのルートに0.01スケールが
    # 残り、Godotのリターゲットで体が1/100に潰れる。
    bpy.ops.object.select_all(action="DESELECT")
    mesh.select_set(True)
    bpy.context.view_layer.objects.active = mesh
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    for obj in (armature, mesh):
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.transform_apply(
            location=True, rotation=True, scale=True)

    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=OUTPUT, export_format="GLB", export_apply=False,
        export_animations=False, export_yup=True)
    print("exported", OUTPUT, os.path.getsize(OUTPUT))


if __name__ == "__main__":
    main()
