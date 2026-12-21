"""Readable initial viewport and embedded editing notes for the .blend source."""
import bpy
import sys
import os
import json
from pathlib import Path
from mathutils import Vector

def prepare(metadata_path=None):
    bpy.context.scene.unit_settings.system="METRIC"
    bpy.context.scene.unit_settings.scale_length=1.0
    orientation=(Vector((0,0,.9))-Vector((3,-5,2.3))).to_track_quat("-Z","Y")
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=="VIEW_3D":
                space=area.spaces.active
                space.region_3d.view_distance=3.2
                space.region_3d.view_location=(0,0,.9)
                space.region_3d.view_rotation=orientation
                space.shading.type="SOLID"
                space.shading.color_type="MATERIAL"
                space.overlay.show_relationship_lines=False
    notes=bpy.data.texts.get("START_HERE • Walkers") or bpy.data.texts.new("START_HERE • Walkers")
    notes.clear()
    metadata_path=Path(metadata_path) if metadata_path is not None else Path(__file__).resolve().parents[1]/"addons/walkers/assets/motions.json"
    metadata=json.loads(metadata_path.read_text()) if metadata_path.exists() else {"fps":bpy.context.scene.render.fps,"clips":{}}
    ranges=[]
    for name,info in metadata["clips"].items():
        action=bpy.data.actions.get(name)
        if action is not None:
            first,last=action.frame_range
            ranges.append(f"  {name}: frames {first:g}..{last:g}; authored duration {float(info['duration']):.6g}s")
    if not ranges:
        for action in bpy.data.actions:
            first,last=action.frame_range
            ranges.append(f"  {action.name}: frames {first:g}..{last:g}")
    notes.write("""WALKERS / Blender source

Read README.ja.md for the complete Japanese guide.
Humanoid = target rig. Humanoid_CC0 = MakeHuman CC0 surface.
REFERENCE collection = hidden original Quaternius rig and animations.

Select an Action in the Action Editor. Set playback range to its actual frame
range below. The final boundary repeats the first pose for periodic clips;
exclude that duplicate endpoint when making looping image sequences.
NLA tracks are muted for normal editing, and used for GLB export.

Current ranges (read from Action.frame_range; durations from motions.json):
"""+"\n".join(ranges)+"""

Custom Properties on Humanoid:
  foot_ik_Left / Right : 0 baked FK; 1 editable foot IK.
  CTRL_Foot_Left / Right and CTRL_Knee_Left / Right are already matched to FK.
  preview_root_motion : 1 full turning preview; 0 in-place export for Godot.
  preview_heading : authored turn preview yaw. Godot steering is interruptible.

Before export: preview_root_motion=0; bake edited IK if necessary;
foot_ik_Left=foot_ik_Right=0. Select only Humanoid and Humanoid_CC0.
Export GLB: NLA Tracks; deformation bones; frame step 1; scene 60fps.
Keep duration, contact_states, support points/materials and physical phase/load
metadata consistent with edited Actions. Regenerate metadata after changes;
run the independent geometric-support and CoM validation before delivery.

Character and motion assets: CC0. Tools: MIT. See THIRD_PARTY.md.
""")

if __name__=="__main__":
    prepare()
    bpy.ops.wm.save_as_mainfile(filepath=bpy.data.filepath)
    print("SOURCE_PRESENTATION_SAVED",flush=True)
    os._exit(0)
