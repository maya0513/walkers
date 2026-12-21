"""Reject stale Action reuse when a generator starts with a loaded scene."""
import hashlib
import json
import os
from pathlib import Path
import sys

import bpy

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools'))
from build_character import reset_generation_scene


def main():
    loaded = Path(bpy.data.filepath) if bpy.data.filepath else None
    digest = hashlib.sha256(loaded.read_bytes()).hexdigest() if loaded else None
    # Name collisions and owners remain after object-only deletion, which was
    # the old generator behavior. Deliberately retain a fake-user Action too.
    old = bpy.data.actions.new('Walk')
    old.use_fake_user = True
    mesh = bpy.data.meshes.new('OldCharacterMesh')
    obj = bpy.data.objects.new('OldCharacter', mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.animation_data_create().action = old
    obj['stale_marker'] = 1.
    obj.keyframe_insert(data_path='["stale_marker"]', frame=0)
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    assert old.name in bpy.data.actions, 'Negative control must retain the old Action'
    reset_generation_scene()
    assert not bpy.data.objects and not bpy.data.actions and not bpy.data.meshes
    fresh = bpy.data.actions.new('Walk')
    assert fresh.name == 'Walk', fresh.name
    if loaded:
        assert hashlib.sha256(loaded.read_bytes()).hexdigest() == digest
    report = {'status': 'pass', 'scope': 'fresh generator datablocks; no motion acceptance',
              'object_only_deletion_leaves_actions_negative_control': True,
              'all_previous_owners_and_actions_removed': True,
              'new_walk_action_name': fresh.name,
              'loaded_input_bytes_unchanged': True,
              'generator_sha256': hashlib.sha256((ROOT/'tools/build_character.py').read_bytes()).hexdigest()}
    (ROOT/'reports/generation_scene_contract.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report), flush=True)


if __name__ == '__main__':
    try:
        main()
    except BaseException:
        import traceback
        traceback.print_exc(); sys.stdout.flush(); sys.stderr.flush(); os._exit(1)
    sys.stdout.flush(); os._exit(0)
