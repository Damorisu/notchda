#!/bin/sh
set -eu
NOTCHDA_UX_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
export NOTCHDA_UX_ROOT
exec python3 - "$@" <<'PY'
import argparse
import os
from pathlib import Path
import re
import signal
import shutil
import subprocess
import sys
import tempfile
import threading
import time

# The shell supplies the script directory independently of the caller's cwd.
ROOT = Path(os.environ['NOTCHDA_UX_ROOT'])
SCENES = ['home', 'media', 'shelf-files', 'shelf-clips', 'devices']
BACKDROPS = ['none', 'light', 'dark', 'art']
p = argparse.ArgumentParser(description='Capture interactive quality review frames (800×360pt).')
p.add_argument('--out', required=True, type=Path)
p.add_argument('--app', type=Path, default=ROOT / 'build/Notchda.app/Contents/MacOS/Notchda')
p.add_argument('--backdrop', default='light,dark,none')
p.add_argument('--dry-run', action='store_true')
p.add_argument('scenes', nargs='*')
a = p.parse_args()
scenes = a.scenes or SCENES
backdrops = a.backdrop.split(',')
if any(s not in SCENES for s in scenes): p.error('unknown scene')
if any(b not in BACKDROPS for b in backdrops): p.error('unknown backdrop')
if len(set(scenes)) != len(scenes) or len(set(backdrops)) != len(backdrops): p.error('duplicate scene or backdrop')

def targets(scene):
    return {
        'home': ['timer-dial', 'timer-start', 'timer-preset-5', 'calendar-*'],
        'media': ['media-play', 'media-next', 'media-devices'],
        'shelf-files': [], 'shelf-clips': ['clip-*', 'clip-copy'], 'devices': ['device-*']
    }[scene]

STEPS = [('hover', 'Hover feedback is visible'), ('held', 'Pressed feedback remains while held'),
         ('click-0.3', 'Action responds with correct feedback'), ('click-1.5', 'Focus feedback has settled'),
         ('outside', 'Focus clears after clicking elsewhere')]
if a.dry_run:
    for scene in scenes:
        for bg in backdrops:
            print(f'{scene}/{bg}: base; crop=centered 800x360pt')
            for target in targets(scene):
                for step, expectation in STEPS: print(f'  {step}: {target} — {expectation}')
            if scene == 'home': print('  double-click: timer-dial — Time editor opens; outside-edit — Draft cancels and key focus clears')
            print('  tab-transition: 0.06s, 0.12s, 0.35s; contrast; opaque; keyboard for home/clips')
            if scene in ['devices', 'shelf-clips']: print('  scroll: list — vertical scrolling in progress')
    print('Per backdrop: home 40, media 21, shelf-files 6, shelf-clips 29, devices 12 frames; wildcards select one visible control.')
    sys.exit(0)

if not a.app.is_file() or not os.access(a.app, os.X_OK): p.error('app executable missing')
a.out.mkdir(parents=True, exist_ok=True)
manifest = (a.out / 'manifest.md').open('w')
manifest.write('| File | Scene | Backdrop | Step | Control | Expected result |\n| --- | --- | --- | --- | --- | --- |\n')
process = None
reader = None
pointer = None
original = None
held = None
scroll_process = None

def call(*args): return subprocess.check_output([str(x) for x in args], text=True).strip()
def mouse(command, x, y, *extra): return call(pointer, command, x, y, *extra)
def stop():
    global process
    if process:
        process.stdin.close()
        try: process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.terminate()
            process.wait(timeout=3)
        process = None
        if reader: reader.join(timeout=2)

def interrupted(signum, frame): raise KeyboardInterrupt
signal.signal(signal.SIGTERM, interrupted)
signal.signal(signal.SIGINT, interrupted)

try:
    work = tempfile.mkdtemp(prefix='notchda-ux-')
    pointer = Path(work) / 'ux-pointer'
    subprocess.run(['swiftc', '-warnings-as-errors', '-module-cache-path', work + '/modules',
                    str(ROOT / 'scripts/ux-pointer.swift'), '-o', str(pointer)], check=True)
    original = call(pointer, 'position').split()
    info = call(a.app, '--screen-info').splitlines()
    if not info or not any('screenWidth=' in entry for entry in info): raise RuntimeError('No display available for review captures')
    line = next((s for s in info if re.search(r'notch=[1-9]', s)), info[0])
    def value(key): return int(re.search(r'\b' + key + r'=(-?\d+)', line).group(1))
    x = value('captureX') + (value('screenWidth') - 800) // 2
    y = value('captureY')
    rect = f'{x},{y},800,360'
    outside = (x + 10, y + 340)
    sequence = 0
    controls = {}
    ready = threading.Event()
    lock = threading.Lock()
    errors = []
    def read_output(stream):
        for line in stream:
            if line.strip() == 'READY': ready.set()
            elif line.startswith('CONTROL '):
                parts = line.split()
                if len(parts) == 6:
                    with lock: controls[parts[1]] = tuple(float(v) for v in parts[2:])
            else: errors.append(line.rstrip())
    def launch(scene, bg, accessibility='normal'):
        global process, reader
        stop()
        controls.clear(); ready.clear(); errors.clear()
        mouse('move', *outside)
        process = subprocess.Popen([str(a.app), '--qa-scene', scene, '--backdrop', bg, '--duration', '60', '--accessibility', accessibility],
                                   stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                   text=True, bufsize=1)
        reader = threading.Thread(target=read_output, args=(process.stdout,), daemon=True)
        reader.start()
        if not ready.wait(12): raise RuntimeError('Scene did not become READY: ' + '\n'.join(errors))
        time.sleep(.2)
        with lock: frames = dict(controls)
        seen = {}
        for identifier, frame in frames.items():
            if frame[2] >= 480: raise RuntimeError('Oversized CONTROL: ' + identifier)
            if frame in seen: raise RuntimeError('Duplicate CONTROL bounds: ' + seen[frame] + ' / ' + identifier)
            seen[frame] = identifier
    def center(control):
        with lock: frame = controls.get(control)
        if frame is None: raise RuntimeError('Missing CONTROL: ' + control)
        cx, cy, w, h = frame
        if w >= 480 or w <= 1 or h <= 1: raise RuntimeError('Invalid CONTROL bounds: ' + control)
        with lock:
            duplicates = [key for key, value in controls.items() if key != control and value == frame]
        if duplicates: raise RuntimeError('Duplicate CONTROL bounds: ' + control + ' / ' + ', '.join(duplicates))
        return cx + w / 2, cy + h / 2
    def capture(scene, bg, step, control, expected):
        global sequence
        sequence += 1
        safe = re.sub(r'[^A-Za-z0-9_-]', '-', control)
        name = f'{sequence:04d}-{scene}-{bg}-{step}-{safe}.png'
        subprocess.run(['screencapture', '-x', '-R' + rect, str(a.out / name)], check=True)
        manifest.write(f'| {name} | {scene} | {bg} | {step} | {control} | {expected} |\n')
        manifest.flush()
    for scene in scenes:
        for bg in backdrops:
            launch(scene, bg)
            capture(scene, bg, 'base', 'panel', 'Expanded scene with deterministic fixtures')
            with lock: available = list(controls)
            selected = []
            for pattern in targets(scene):
                if pattern.endswith('*'):
                    matches = [c for c in available if c.startswith(pattern[:-1])]
                    if pattern == 'clip-*': matches = [c for c in matches if c not in ['clip-copy', 'clip-paste', 'clip-list']]
                    if pattern == 'device-*': matches = [c for c in matches if c != 'device-list']
                else: matches = [pattern] if pattern in available else []
                if not matches: raise RuntimeError(f'Missing controls: {scene}/{pattern}')
                selected.extend(matches[:1] if pattern.endswith('*') else matches)
            for target in selected:
                launch(scene, bg)  # Reset after actions that change the available controls.
                cx, cy = center(target)
                mouse('move', cx, cy); time.sleep(.2)
                capture(scene, bg, 'hover', target, STEPS[0][1])
                mouse('down', cx, cy); held = (cx, cy); time.sleep(.12)
                capture(scene, bg, 'held', target, STEPS[1][1])
                mouse('up', cx, cy); held = None
                released = time.monotonic()
                time.sleep(.3)
                capture(scene, bg, 'click-0.3', target, STEPS[2][1])
                time.sleep(max(0, released + 1.5 - time.monotonic()))
                capture(scene, bg, 'click-1.5', target, STEPS[3][1])
                mouse('click', *outside); time.sleep(.2)
                capture(scene, bg, 'outside', target, STEPS[4][1])
            if scene == 'home':
                launch(scene, bg)
                mouse('double-click', *center('timer-dial')); time.sleep(.2)
                capture(scene, bg, 'double-click', 'timer-dial', 'Time editor opens and receives keyboard focus')
                mouse('click', *outside); time.sleep(.2)
                capture(scene, bg, 'outside-edit', 'timer-dial', 'Draft cancels and panel releases key focus')
            launch(scene, bg)
            tab = 'tab-media' if scene == 'home' else 'tab-home'
            mouse('click', *center(tab))
            transition = time.monotonic()
            for delay in [.06, .12, .35]:
                time.sleep(max(0, transition + delay - time.monotonic()))
                capture(scene, bg, f'tab-transition-{delay}', tab, 'Tab changes and settles without stale content')
            if scene in ['devices', 'shelf-clips']:
                launch(scene, bg)
                target = 'device-list' if scene == 'devices' else 'clip-list'
                cx, cy = center(target)
                scroll_process = subprocess.Popen([str(pointer), 'scroll', str(cx), str(cy), '-12'])
                time.sleep(.1)
                capture(scene, bg, 'scroll', target, 'List scrolls vertically with clipped rows')
                scroll_process.wait(); scroll_process = None
            if scene in ['home', 'shelf-clips']:
                launch(scene, bg, 'keyboard')
                call(pointer, 'tab'); time.sleep(.2)
                capture(scene, bg, 'keyboard', 'tab', 'Keyboard focus follows the control shape')
                for step in range(2, 13):
                    call(pointer, 'tab'); time.sleep(.1)
                    capture(scene, bg, f'keyboard-{step}', 'tab', 'Keyboard traversal includes dial and history rows')
            for mode in ['contrast', 'opaque']:
                launch(scene, bg, mode)
                capture(scene, bg, mode, 'panel', 'Accessibility surface and text remain readable')
            stop()
    print(f'{sequence} frames; manifest: {a.out / "manifest.md"}')
except (RuntimeError, subprocess.SubprocessError, KeyboardInterrupt) as error:
    print(str(error) or 'Interrupted', file=sys.stderr)
    sys.exit(1)
finally:
    if scroll_process: scroll_process.terminate(); scroll_process.wait()
    if pointer and pointer.exists():
        if held: mouse('up', *held)
        if original: mouse('move', *original)
    stop()
    manifest.close()
    if "work" in globals(): shutil.rmtree(work, ignore_errors=True)
PY
