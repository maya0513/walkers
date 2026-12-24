#!/usr/bin/env python3
"""Replay camera regressions at mismatched display/physics rates, optionally rendering."""
from pathlib import Path
import argparse, os, subprocess, sys

R = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--rendered', action='store_true', help='Open the Godot demo and sample after frame_post_draw')
p.add_argument('--fps', nargs='+', type=int, default=[30, 60, 75, 120, 144])
p.add_argument('--godot', default='/usr/local/bin/godot')
a = p.parse_args()
env = os.environ.copy()
for name, folder in [('XDG_DATA_HOME', 'data'), ('XDG_CONFIG_HOME', 'config')]:
    env[name] = str(R/'.cache/xdg'/folder)
mode = 'rendered' if a.rendered else 'headless'
logs = R/'.cache/camera_checks'
logs.mkdir(parents=True, exist_ok=True)
failed = False
for fps in a.fps:
    log = logs/f'{fps}_{mode}'
    args = [a.godot, '--path', str(R), '--audio-driver', 'Dummy', '--fixed-fps', str(fps),
            '--log-file', str(log.with_suffix('.log')), '--script', 'tests/camera.gd']
    args[1:1] = ['--rendering-method', 'gl_compatibility'] if a.rendered else ['--headless']
    if a.rendered and os.environ.get('WAYLAND_DISPLAY') and not os.environ.get('DISPLAY'):
        args[1:1] = ['--display-driver', 'wayland']
    result = subprocess.run(args+['--', str(fps)], cwd=R, env=env, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
    log.with_suffix('.stdout').write_text(result.stdout)
    ok = result.returncode == 0 and 'ERROR:' not in result.stdout
    failed |= not ok
    print(f'{"PASS" if ok else "FAIL"} camera {fps} fps / {mode}', flush=True)
    if not ok:
        print(result.stdout[-3000:], flush=True)
sys.exit(1 if failed else 0)
