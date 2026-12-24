"""Run with Blender --background --factory-startup --python tools/build_body.py.

MPFB's public API creates the body, rig and weights. Only export preparation is
performed here; no animation or retargeting solver is implemented in Python.
"""
import json
from pathlib import Path
import sys
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
INPUT = ROOT / 'source' / 'retargeting' / 'input'
INPUT.mkdir(parents=True, exist_ok=True)

bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
repo = bpy.context.preferences.extensions.repos.new(
    name='godot-100style build dependencies', module='godot_100style_build',
    custom_directory=str(ROOT / '.cache' / 'mpfb'))
module = 'bl_ext.godot_100style_build.mpfb'
bpy.ops.preferences.addon_enable(module=module)
from importlib import import_module
HumanService = import_module(module + '.services.humanservice').HumanService
TargetService = import_module(module + '.services.targetservice').TargetService
ExportService = import_module(module + '.services.exportservice').ExportService

macro = TargetService.get_default_macro_info_dict()
macro.update(gender=1.0, age=0.5, muscle=0.5, weight=0.5, height=0.5, proportions=0.5)
macro['race'] = dict(african=1/3, asian=1/3, caucasian=1/3)
body = HumanService.create_human(macro_detail_dict=macro)
body.name = 'Body'
TargetService.load_target(body, str(ROOT/'.cache/mpfb/mpfb/data/targets/torso/torso-muscle-pectoral-decr.target.gz'), weight=0.25)
rig = HumanService.add_builtin_rig(body, 'game_engine')
rig.name = 'Humanoid'
ExportService.bake_modifiers_remove_helpers(body, bake_masks=True, bake_subdiv=False)
bpy.context.view_layer.objects.active = body
bpy.ops.object.select_all(action='DESELECT')
body.select_set(True)
if body.data.shape_keys:
    bpy.ops.object.shape_key_remove(all=True, apply_mix=True)

# Native Mirror modifier mirrors topology AND named deformation groups.
mirror = body.modifiers.new('Bilateral symmetry', 'MIRROR')
mirror.use_bisect_axis[0] = True
mirror.use_clip = True
mirror.use_mirror_vertex_groups = True
mirror.merge_threshold = 0.00001
while body.modifiers.find(mirror.name) > 0:
    bpy.ops.object.modifier_move_up(modifier=mirror.name)
bpy.ops.object.modifier_apply(modifier=mirror.name)
bpy.context.view_layer.objects.active = rig
body.select_set(False)
rig.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
bpy.ops.armature.select_all(action='SELECT')
bpy.ops.armature.symmetrize(direction='NEGATIVE_X')
bpy.ops.object.mode_set(mode='OBJECT')

zmin = min(v.co.z for v in body.data.vertices)
zmax = max(v.co.z for v in body.data.vertices)
scale = 1.78 / (zmax-zmin)
offset = Vector((0, 0, -zmin*scale))
for vertex in body.data.vertices:
    vertex.co = vertex.co * scale + offset
rig.location = (0, 0, 0)
body.location = (0, 0, 0)
bpy.context.view_layer.objects.active = rig
body.select_set(False)
rig.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
for bone in rig.data.edit_bones:
    bone.head = bone.head * scale + offset
    bone.tail = bone.tail * scale + offset
bpy.ops.object.mode_set(mode='OBJECT')

# Keep MPFB's deformation weights and discard helper groups before limiting.
bone_names = {b.name for b in rig.data.bones}
for group in list(body.vertex_groups):
    if group.name not in bone_names:
        body.vertex_groups.remove(group)
bpy.context.view_layer.objects.active = body
rig.select_set(False)
body.select_set(True)
bpy.ops.object.vertex_group_limit_total(limit=4)
bpy.ops.object.vertex_group_normalize_all(lock_active=False)

sys.path.insert(0, str(ROOT/'tools'))
from mesh_cleanup import clean_midline
clean_midline(body)

mat = bpy.data.materials.new('Gray')
mat.diffuse_color = (0.48, 0.48, 0.48, 1)
mat.use_nodes = True
shader = mat.node_tree.nodes.get('Principled BSDF')
shader.inputs['Base Color'].default_value = mat.diffuse_color
shader.inputs['Roughness'].default_value = 0.72
body.data.materials.clear()
body.data.materials.append(mat)
for face in body.data.polygons:
    face.use_smooth = True

rig['source'] = 'MPFB 2.0.18, official GameEngine rig and weights'
rig['license'] = 'CC0-1.0'
rig['height_m'] = 1.78
bpy.context.scene.unit_settings.system = 'METRIC'
bpy.context.scene.render.fps = 60
bpy.ops.object.select_all(action='SELECT')
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / 'source' / 'body.blend'))
bpy.ops.export_scene.gltf(filepath=str(INPUT / 'body.glb'), export_format='GLB',
                         use_selection=True, export_animations=False, export_morph=False,
                         export_def_bones=True, export_yup=True)
report = {'height_m': 1.78, 'vertices': len(body.data.vertices),
          'pectoral_decrease': 0.25, 'symmetry': 'Blender Mirror (vertex groups) + Armature Symmetrize',
          'triangles': sum(len(p.vertices)-2 for p in body.data.polygons),
          'bones': [b.name for b in rig.data.bones], 'macro': macro,
          'max_weight_influences': max(sum(g.weight > 0 for g in v.groups) for v in body.data.vertices)}
(ROOT / 'source' / 'body_build.json').write_text(json.dumps(report, indent=2) + '\n')
print('BODY_BUILD', json.dumps(report))
import os
sys.stdout.flush()
os._exit(0)
