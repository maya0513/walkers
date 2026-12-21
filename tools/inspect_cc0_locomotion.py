"""Measure the unchanged, bundled CC0 source before considering adoption.

blender -b -noaudio --python tools/inspect_cc0_locomotion.py
This does not create target Actions or replace the working character.
"""
import hashlib
import json
import math
import os
from pathlib import Path
import sys
import bpy
from mathutils import Matrix,Vector

ROOT=Path(__file__).resolve().parents[1]


def span(values):return {'min':min(values),'max':max(values),'range':max(values)-min(values)}


def main():
    asset=ROOT/'source/third_party/quaternius/AnimationLibrary_Godot_Standard.gltf'
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps=60
    bpy.ops.import_scene.gltf(filepath=str(asset))
    rig=next(o for o in bpy.context.scene.objects if o.type=='ARMATURE')
    rig.animation_data_create()
    for track in rig.animation_data.nla_tracks:track.mute=True
    clips={}
    for name in ('Walk_Loop','Walk_Formal_Loop','Jog_Fwd_Loop','Sprint_Loop'):
        action=bpy.data.actions[name]
        rig.animation_data.action=None
        for bone in rig.pose.bones:bone.matrix_basis=Matrix.Identity(4)
        rig.animation_data.action=action
        first,last=action.frame_range
        head,hips,lean,knee=[],[],[],[]
        count=max(1,round(last-first))
        for i in range(count):
            frame=first+(last-first)*i/count
            bpy.context.scene.frame_set(math.floor(frame),subframe=frame%1)
            p={bone.name:(rig.matrix_world@bone.matrix).translation for bone in rig.pose.bones}
            head.append(p['DEF-head'].z);hips.append(p['DEF-hips'].z)
            lean.append(math.degrees((p['DEF-neck']-p['DEF-hips']).angle(Vector((0,0,1)))))
            h,k,a=[p['DEF-'+n+'.L'] for n in ('thigh','shin','foot')]
            knee.append(math.degrees((k-h).angle(a-k)))
        clips[name]={'native_duration_seconds':(last-first)/60,'samples':count,
            'head_height_m':span(head),'hips_height_m':span(hips),'trunk_tilt_3d_degrees':span(lean),
            'left_whole_cycle_knee_flexion_degrees':span(knee)}
    report={'status':'source_study_not_adopted','blender':bpy.app.version_string,
        'source_gltf_sha256':hashlib.sha256(asset.read_bytes()).hexdigest(),
        'source_bin_sha256':hashlib.sha256(asset.with_suffix('.bin').read_bytes()).hexdigest(),
        'attribution':'Quaternius / Gonzalo Furnier; Universal Animation Library Standard FREE, CC0 1.0; bundled original unchanged',
        'method':'Imported source FK at native 60Hz, duplicate endpoint excluded; world Z; geometric 3D knee and Hips-to-Neck inclination',
        'limits':['Native source proportions and timing; no speed is inferred from the clip name.',
                  'Whole-cycle knee extrema do not identify support compression.',
                  'This is source evaluation, not visual or physical acceptance of the target model.'],
        'clips':clips}
    path=ROOT/'reports/cc0_source_locomotion_study.json'
    path.write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2),flush=True)
    os._exit(0)


if __name__=='__main__':
    try:main()
    except BaseException:
        import traceback
        traceback.print_exc();sys.stdout.flush();sys.stderr.flush();os._exit(1)
