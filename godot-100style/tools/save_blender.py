"""Import the finished, baked GLB into an editable Blender file."""
from pathlib import Path
import bpy
import math

ROOT = Path(__file__).resolve().parents[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
# glTF's importer converts seconds to frames at the current scene rate.
# Setting this only after import saved actions at 2.5x their intended speed.
bpy.context.scene.render.fps = 60
bpy.ops.import_scene.gltf(filepath=str(ROOT/'addons/godot_100style/assets/gray_humanoid.glb'))
rig = next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE')
rig.name = 'GrayHumanoid'
# The Blender importer creates an Icosphere for custom bone display. Keep the
# editable deliverable to its actual skinned body and ordinary Blender bones.
for bone in rig.pose.bones:
    bone.custom_shape = None
for obj in list(bpy.context.scene.objects):
    if obj.type == 'MESH' and not any(m.type == 'ARMATURE' for m in obj.modifiers):
        bpy.data.objects.remove(obj, do_unlink=True)
for action in bpy.data.actions:
    action.use_fake_user = True
if rig.animation_data:
    for track in rig.animation_data.nla_tracks:
        track.mute = True
    idle=bpy.data.actions.get('Idle')
    rig.animation_data.action=idle
    if idle.slots:
        rig.animation_data.action_slot=idle.slots[0]
bpy.context.scene.render.fps = 60
bpy.context.scene.unit_settings.system = 'METRIC'
bpy.context.scene.frame_start = math.floor(min(a.frame_range[0] for a in bpy.data.actions))
bpy.context.scene.frame_end = math.ceil(max(a.frame_range[1] for a in bpy.data.actions))
bpy.context.scene.frame_set(bpy.context.scene.frame_start)
rig['license'] = 'Mesh CC0-1.0; 15 100STYLE motions CC-BY-4.0; static fingers CC0-1.0. See assets/CREDITS.md.'
rig['instructions'] = 'Select an Action in the Action Editor. All 15 actions are baked; MPFB is not needed.'
for filename in ['CREDITS.md','licenses/CC-BY-4.0.txt','licenses/CC0-1.0.txt']:
    text=bpy.data.texts.new(filename.rsplit('/',1)[-1])
    text.write((ROOT/'addons/godot_100style/assets'/filename).read_text())
bpy.ops.object.select_all(action='DESELECT')
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
for area in bpy.context.screen.areas:
    if area.type == 'VIEW_3D':
        area.spaces.active.region_3d.view_distance = 3.2
        area.spaces.active.region_3d.view_location = (0, 0, 0.9)
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'source/character.blend'))
print('BLENDER_ACTIONS', [a.name for a in bpy.data.actions])
import os,sys
sys.stdout.flush()
os._exit(0)
