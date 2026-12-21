"""CLI mutations for structural metadata changes and harmless float roundoff."""
import copy
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    source = ROOT/'addons/walkers/assets'
    metadata = json.loads((source/'motions.json').read_text())
    # Older production assets need not contain the new envelope header. The
    # comparator is schema-agnostic, so use the same synthetic header in both
    # fixture copies to exercise the integer/boolean distinction as well.
    metadata.setdefault('sole_envelope', {'version': 1})
    original_glb = hashlib.sha256((source/'humanoid.glb').read_bytes()).hexdigest()
    cases = []
    with tempfile.TemporaryDirectory(prefix='walkers-metadata-scope-', dir='/tmp') as temp:
        folder = Path(temp)
        for name in ('before', 'after'):
            assets = folder/name/'addons/walkers/assets'
            assets.mkdir(parents=True)
            (assets/'humanoid.glb').symlink_to(source/'humanoid.glb')
        def check(label, before, after, expected):
            for name, value in (('before', before), ('after', after)):
                (folder/name/'addons/walkers/assets/motions.json').write_text(json.dumps(value))
            output = folder/(label+'.json')
            command = [sys.executable, str(ROOT/'tools/compare_candidate_animations.py'),
                       '--baseline-root', str(folder/'before'), '--candidate-root', str(folder/'after'),
                       '--output', str(output)]
            result = subprocess.run(command, text=True, capture_output=True, timeout=30)
            report = json.loads(output.read_text())
            assert report['status'] == expected, (label, result.stdout, result.stderr)
            assert bool(result.returncode) == (expected == 'fail'), (label, result.returncode)
            cases.append({'case': label, 'status': report['status'],
                          'unexpected_changes': report['unexpected_changes']})
        check('identical', metadata, metadata, 'pass')
        altered = copy.deepcopy(metadata)
        altered['clips']['Walk']['loads'][0][0] += 1e-13
        check('clip_roundoff', metadata, altered, 'pass')
        altered['clips']['Walk']['loads'][0][0] += .001
        check('meaningful_load_change', metadata, altered, 'fail')
        altered = copy.deepcopy(metadata)
        assert type(altered['sole_envelope']['version']) is int
        altered['sole_envelope']['version'] = True
        check('global_integer_to_boolean', metadata, altered, 'fail')
        altered = copy.deepcopy(metadata)
        altered['unexpected_schema_key'] = None
        check('global_null_added', metadata, altered, 'fail')
        check('global_null_removed', altered, metadata, 'fail')
        altered = copy.deepcopy(metadata)
        altered['clips']['MissingClip'] = None
        check('null_clip_added', metadata, altered, 'fail')
        check('null_clip_removed', altered, metadata, 'fail')
    assert hashlib.sha256((source/'humanoid.glb').read_bytes()).hexdigest() == original_glb
    report = {'status': 'pass', 'scope': 'actual CLI metadata-scope mutations; no motion acceptance',
              'cases': cases, 'source_glb_bytes_unchanged': True,
              'comparator_sha256': hashlib.sha256((ROOT/'tools/compare_candidate_animations.py').read_bytes()).hexdigest()}
    (ROOT/'reports/metadata_scope_contract.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report), flush=True)


if __name__ == '__main__':
    main()
