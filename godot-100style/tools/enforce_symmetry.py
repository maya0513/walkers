"""Keep native flat-ground corrections bilateral through Blender's flipped paste.

Native IK is evaluated before this step. The final mirror prevents solver roundoff
and frame evaluation order from introducing an asymmetric delivered animation.
Root travel is retained separately for the periodic actions.
"""
from pathlib import Path
import bpy, json, os, sys
from mathutils import Vector

R = Path(__file__).resolve().parents[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.scene.render.fps = 60
bpy.ops.import_scene.gltf(filepath=str(R/'addons/godot_100style/assets/gray_humanoid.glb'))
rig = next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE')
for track in list(rig.animation_data.nla_tracks):
    rig.animation_data.nla_tracks.remove(track)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.select_all(action='DESELECT')
rig.select_set(True)
bpy.ops.object.mode_set(mode='POSE')
bpy.ops.pose.select_all(action='SELECT')
for b in rig.pose.bones:
    b.rotation_mode = 'QUATERNION'
names = [b.name for b in rig.pose.bones]

def pose():
    return {b.name: (b.location.copy(), b.rotation_quaternion.copy(), b.scale.copy()) for b in rig.pose.bones}

def apply(p):
    for b in rig.pose.bones:
        b.location, b.rotation_quaternion, b.scale = p[b.name]
    bpy.context.view_layer.update()

def mirror(p):
    apply(p)
    bpy.ops.pose.copy()
    bpy.ops.pose.paste(flipped=True)
    return pose()

def average(a, b):
    return {k: (a[k][0].lerp(b[k][0], .5), a[k][1].slerp(b[k][1], .5),
                a[k][2].lerp(b[k][2], .5)) for k in names}

original = {}
for name in ['Idle', 'Walk', 'Jog', 'StartWalkL', 'StopWalkL', 'StartJogL', 'StopJogL', 'Turn90L', 'Turn180L']:
    action = bpy.data.actions[name]
    rig.animation_data.action = action
    rig.animation_data.action_slot = action.slots[0]
    start, end = action.frame_range
    seq = []
    for i in range(round(end-start)+1):
        for b in rig.pose.bones:
            b.location = (0, 0, 0)
            b.rotation_quaternion = (1, 0, 0, 0)
            b.scale = (1, 1, 1)
        bpy.context.scene.frame_set(round(start)+i)
        bpy.context.view_layer.update()
        seq.append(pose())
    original[name] = seq
rig.animation_data.action = None
for action in list(bpy.data.actions):
    bpy.data.actions.remove(action)

sequences = {}
for name, seq in original.items():
    n = len(seq)-1
    if name == 'Idle':
        p = average(seq[0], mirror(seq[0]))
        sequences[name] = [p for _ in seq]
    elif name in ('Walk', 'Jog'):
        half = n//2
        first = [average(seq[i], mirror(seq[i+half])) for i in range(half)]
        result = first + [mirror(p) for p in first] + [first[0].copy()]
        for i, p in enumerate(result):
            p['Root'] = seq[i]['Root']
        sequences[name] = result
    else:
        sequences[name] = seq
        sequences[name[:-1]+'R'] = [mirror(p) for p in seq]

for name, seq in sequences.items():
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    rig.animation_data.action = action
    for frame, p in enumerate(seq):
        apply(p)
        for b in rig.pose.bones:
            for path in ('location', 'rotation_quaternion', 'scale'):
                b.keyframe_insert(data_path=path, frame=frame, group=b.name)
    for slot in action.slots:
        for layer in action.layers:
            for strip in layer.strips:
                bag = strip.channelbag(slot)
                if bag:
                    for fc in bag.fcurves:
                        for kp in fc.keyframe_points:
                            kp.interpolation = 'LINEAR'
    print('FINAL_MIRROR', name, len(seq), flush=True)
rig.animation_data.action = bpy.data.actions['Idle']
rig.animation_data.action_slot = rig.animation_data.action.slots[0]
bpy.context.scene.frame_set(0)
bpy.ops.object.mode_set(mode='OBJECT')
bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.gltf(filepath=str(R/'addons/godot_100style/assets/gray_humanoid.glb'),
    export_format='GLB', use_selection=True, export_animation_mode='ACTIONS',
    export_frame_range=False, export_force_sampling=True, export_bake_animation=True,
    export_skins=True, export_yup=True)
sys.stdout.flush()
os._exit(0)
