"""Blender内でMPFBを使い、recipes.jsonの体をGLBへ書き出す。

使い方: blender -b --python generate_bodies.py -- <recipes.json> <assets_dir> <out_dir>
MPFBのAPIを呼ぶだけの自作スクリプトで、MPFB内部コードは含まない。
"""
import glob
import importlib
import json
import os
import sys


def dynamic_import(pkg, key):
    for amod in sys.modules:
        if amod.endswith(pkg):
            return getattr(importlib.import_module(amod), key)
    raise ValueError(f"module not found: {pkg}")


import bpy

HumanService = dynamic_import("mpfb.services.humanservice", "HumanService")
ExportService = dynamic_import("mpfb.services.exportservice", "ExportService")
ObjectService = dynamic_import("mpfb.services.objectservice", "ObjectService")


def find_asset(assets_dir, subdir, fname):
    hits = sorted(glob.glob(os.path.join(assets_dir, subdir, "*", fname)))
    hits += sorted(glob.glob(os.path.join(assets_dir, subdir, fname)))
    if not hits:
        raise RuntimeError(f"asset not found: {subdir}/{fname}")
    return hits[0]


def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()
    for block in (bpy.data.meshes, bpy.data.armatures, bpy.data.materials,
                  bpy.data.images, bpy.data.actions):
        for item in list(block):
            if item.users == 0:
                block.remove(item)


def generate(body, rig, assets_dir, out_dir):
    clear_scene()
    basemesh = HumanService.create_human(macro_detail_dict=body["macros"])
    height = basemesh.dimensions.z
    skin = find_asset(assets_dir, "skins", body["skin"])
    HumanService.set_character_skin(skin, basemesh, skin_type="GAMEENGINE")
    HumanService.add_builtin_rig(basemesh, rig)
    parts = [
        ("eyes", "low-poly.mhclo", "Eyes"),
        ("eyebrows", "eyebrow001.mhclo", "Eyebrows"),
        ("eyelashes", "eyelashes01.mhclo", "Eyelashes"),
        ("hair", body["hair"], "Hair"),
    ] + [("clothes", name, "Clothes") for name in body["clothes"]]
    for subdir, fname, atype in parts:
        path = find_asset(assets_dir, subdir, fname)
        HumanService.add_mhclo_asset(path, basemesh, asset_type=atype,
                                     material_type="GAMEENGINE")
    export_root = ExportService.create_character_copy(basemesh, name_suffix="_export")
    export_basemesh = ObjectService.find_object_of_type_amongst_nearest_relatives(
        export_root, "Basemesh")
    ExportService.bake_modifiers_remove_helpers(
        export_basemesh, bake_masks=True, bake_subdiv=True,
        remove_helpers=True, also_proxy=True)
    bpy.ops.object.select_all(action="DESELECT")
    export_root.select_set(True)
    for child in ObjectService.get_list_of_children(export_root):
        child.select_set(True)
    bpy.context.view_layer.objects.active = export_root
    out = os.path.join(out_dir, body["id"] + ".glb")
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB",
                              use_selection=True, export_apply=True,
                              export_yup=True)
    print("BODY_RESULT " + json.dumps({
        "id": body["id"], "target_height_m": body["target_height_m"],
        "measured_height_m": round(height, 3), "file": out,
        "bytes": os.path.getsize(out)}))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    recipes_path, assets_dir, out_dir = argv
    os.makedirs(out_dir, exist_ok=True)
    recipes = json.loads(open(recipes_path).read())
    for body in recipes["bodies"]:
        generate(body, recipes["rig"], assets_dir, out_dir)


main()
