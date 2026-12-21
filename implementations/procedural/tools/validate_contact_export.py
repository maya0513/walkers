"""Round-trip actual evaluated mesh contact against delivered metadata."""
import hashlib
import argparse
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ACTIVE_REPORT=None


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--blend',type=Path,default=ROOT/'source/character.blend')
    parser.add_argument('--metadata',type=Path,default=ROOT/'addons/walkers/assets/motions.json')
    parser.add_argument('--output',type=Path,default=ROOT/'reports/contact_export_validation.json')
    parser.add_argument('--blender',default=os.environ.get('WALKERS_BLENDER_BIN') or shutil.which('blender'))
    args=parser.parse_args()
    # Check before creating a report or marking it running. A mistyped report
    # path must never truncate the very metadata or .blend being inspected.
    resolved_output=args.output.resolve()
    for source in (args.blend,args.metadata):
        if resolved_output==source.resolve() or (args.output.exists() and source.exists() and args.output.samefile(source)):
            raise ValueError('Contact validation report aliases an input: '+str(source))
    global ACTIVE_REPORT
    ACTIVE_REPORT=args.output
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps({'status':'running','scope':'evaluated contact export roundtrip'})+'\n')
    if not args.blender:raise RuntimeError('Blender executable not found')
    version=subprocess.check_output([args.blender,'--version'],text=True,timeout=15).splitlines()[0]
    if not version.startswith('Blender 5.2.2 '):raise RuntimeError('Contact roundtrip requires Blender 5.2.2: '+version)
    original = args.metadata
    with tempfile.TemporaryDirectory(prefix='walkers-contact-export-') as directory:
        output = Path(directory)/'motions.json'
        result = subprocess.run([args.blender, '-b', str(args.blend), '-noaudio',
            '--python', str(ROOT/'tools/export_contact_metadata.py'), '--', '--metadata='+str(original),
            '--output='+str(output)], capture_output=True, text=True, timeout=180)
        if result.returncode:
            raise RuntimeError(result.stdout[-1500:]+result.stderr[-1500:])
        before, after = json.loads(original.read_text()), json.loads(output.read_text())
        if set(before['clips'])!=set(after['clips']):raise ValueError('Contact roundtrip changed the clip set')
        for name in before['clips']:
            expected=before['clips'][name]['frames']+1
            for info in (before['clips'][name],after['clips'][name]):
                if len(info['support_offsets'])!=expected or len(info['support_materials'])!=expected:
                    raise ValueError('Missing contact samples: '+name)
                if any(len(frame)!=2 for frame in info['support_offsets']+info['support_materials']):
                    raise ValueError('Missing foot in contact sample: '+name)
                if any(not math.isfinite(x) for frame in info['support_offsets'] for foot in frame for x in foot):
                    raise ValueError('Nonfinite contact offset: '+name)
                for frame in info['support_materials']:
                    for foot in frame:
                        if not foot or any(not math.isfinite(entry['weight']) or entry['weight']<0 or
                            any(not math.isfinite(x) for x in entry['position']) for entry in foot):
                            raise ValueError('Invalid material support binding: '+name)
        per_clip={clip:max(math.dist(a,b) for old,new in zip(before['clips'][clip]['support_offsets'],after['clips'][clip]['support_offsets'])
            for a,b in zip(old,new)) for clip in before['clips']}
        maximum = max(math.dist(a, b) for clip in before['clips']
            for old, new in zip(before['clips'][clip]['support_offsets'], after['clips'][clip]['support_offsets'])
            for a, b in zip(old, new))
        samples = sum(len(clip['support_offsets'])*2 for clip in after['clips'].values())
        weight_error = max(abs(sum(entry['weight'] for entry in foot)-1)
            for clip in after['clips'].values() for frame in clip['support_materials'] for foot in frame)
        failures = []
        if maximum > .00002: failures.append('Evaluated mesh contact differs from delivered authored support by >20 micrometres')
        if weight_error > 1e-6: failures.append('Exported support material skin weights do not sum to one')
        if after['support_material_space'] != 'rest_skeleton': failures.append('Missing rest-skeleton material coordinate marker')
        report = {'status':'fail' if failures else 'pass', 'source_blend_sha256':hashlib.sha256(args.blend.read_bytes()).hexdigest(),
            'blender_executable':str(Path(args.blender).resolve()),'blender_version':version,
            'motion_metadata_sha256':hashlib.sha256(original.read_bytes()).hexdigest(), 'clips':len(after['clips']),
            'sole_envelope':before.get('sole_envelope','legacy_schema3'),'per_clip_maximum_offset_difference_m':per_clip,
            'foot_samples':samples, 'maximum_offset_difference_m':maximum, 'maximum_weight_sum_error':weight_error,
            'method':'Regenerate bindings from Blender evaluated skinned mesh and compare with delivered analytic-author metadata; no Action or mesh edits.',
            'failures':failures}
        args.output.parent.mkdir(parents=True,exist_ok=True)
        args.output.write_text(json.dumps(report, indent=2)+'\n')
        print('CONTACT_EXPORT_VALIDATION', samples, maximum, failures)
        raise SystemExit(bool(failures))


if __name__ == '__main__':
    try:main()
    except Exception as error:
        if ACTIVE_REPORT is not None:
            ACTIVE_REPORT.write_text(json.dumps({'status':'fail','error':str(error)})+'\n')
        raise
