"""RocketboxのFBXをBlenderでGLBへ変換する（Blenderヘッドレスで実行）。

使い方: blender -b --python tools/convert_bodies.py
cache/rocketbox/<id>/ のFBXとテクスチャを読み、
assets/bodies/<id>.glb を書く。

変換内容:
- テクスチャ参照をファイル名で同梱テクスチャへ張り替える
- マテリアルをPrincipled BSDFで作り直す（拡散と法線のみ。スペキュラは落とす）
- テクスチャを最大1024pxへ縮小する
- メッシュとアーマチュアのスケールを適用し、メートル単位にそろえる
- 付属アニメーションは取り除く
"""
import json
import os

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SELECTION = json.load(open(os.path.join(ROOT, "tools", "selection.json")))
MAX_TEXTURE = 1024


def load_texture(tex_dir, filename, colorspace):
    img = bpy.data.images.load(os.path.join(tex_dir, filename))
    img.colorspace_settings.name = colorspace
    w, h = img.size
    if max(w, h) > MAX_TEXTURE:
        s = MAX_TEXTURE / max(w, h)
        img.scale(int(w * s), int(h * s))
    img.pack()
    return img


def rebuild_materials(tex_dir):
    for mat in bpy.data.materials:
        files = {}
        if mat.node_tree:
            for node in mat.node_tree.nodes:
                if node.type == 'TEX_IMAGE' and node.image:
                    fn = os.path.basename(node.image.filepath)
                    if '_color' in fn:
                        files['color'] = fn
                    elif '_normal' in fn:
                        files['normal'] = fn
        print("material", mat.name, files)
        mat.use_nodes = True
        nt = mat.node_tree
        nt.nodes.clear()
        out_node = nt.nodes.new('ShaderNodeOutputMaterial')
        bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
        bsdf.inputs['Roughness'].default_value = 0.8
        bsdf.inputs['Metallic'].default_value = 0.0
        nt.links.new(bsdf.outputs['BSDF'], out_node.inputs['Surface'])
        if 'color' in files:
            tex = nt.nodes.new('ShaderNodeTexImage')
            tex.image = load_texture(tex_dir, files['color'], 'sRGB')
            nt.links.new(tex.outputs['Color'], bsdf.inputs['Base Color'])
            if 'opacity' in mat.name:
                nt.links.new(tex.outputs['Alpha'], bsdf.inputs['Alpha'])
                try:
                    mat.surface_render_method = 'BLENDED'
                except Exception:
                    pass
        if 'normal' in files:
            tex = nt.nodes.new('ShaderNodeTexImage')
            tex.image = load_texture(tex_dir, files['normal'], 'Non-Color')
            nm = nt.nodes.new('ShaderNodeNormalMap')
            nt.links.new(tex.outputs['Color'], nm.inputs['Color'])
            nt.links.new(nm.outputs['Normal'], bsdf.inputs['Normal'])


def convert(body):
    src_dir = os.path.join(ROOT, "cache", "rocketbox", body["id"])
    fbx = os.path.join(src_dir, "Export", body["name"] + ".fbx")
    tex_dir = os.path.join(src_dir, "Textures")
    out = os.path.join(ROOT, "assets", "bodies", body["id"] + ".glb")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=fbx)
    for ob in list(bpy.context.scene.objects):
        if ob.type == 'EMPTY':
            bpy.data.objects.remove(ob, do_unlink=True)
    rebuild_materials(tex_dir)
    arm = [o for o in bpy.context.scene.objects if o.type == 'ARMATURE'][0]
    meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    for mesh in meshes:
        bpy.ops.object.select_all(action='DESELECT')
        mesh.select_set(True)
        bpy.context.view_layer.objects.active = mesh
        bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.select_all(action='DESELECT')
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    for ob in bpy.context.scene.objects:
        if ob.animation_data:
            ob.animation_data_clear()
    for act in list(bpy.data.actions):
        bpy.data.actions.remove(act)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_yup=True,
                              export_apply=False, export_animations=False)
    print("wrote", out, os.path.getsize(out))


for body in SELECTION["bodies"]:
    convert(body)
