"""Capture one bounded batch of private, per-window stills for the dashboard."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

PREFIX = 'empty-workspace-previews-'


def capture(root, size, ids):
    scale = {'medium': '0.375', 'large': '0.5'}.get(size, '0.25')
    # Recover abandoned batches after a shell crash or plugin reload.
    for old in root.glob(PREFIX + '*'):
        if old.is_dir() and not old.is_symlink() and time.time() - old.stat().st_mtime > 3600:
            shutil.rmtree(old, ignore_errors=True)
    directory = Path(tempfile.mkdtemp(prefix=PREFIX, dir=root))
    paths = {}
    deadline = time.monotonic() + 3
    for index, window in enumerate(ids[:12]):
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            break
        path = directory / f'{index}.png'
        try:
            subprocess.run(['grim', '-s', scale, '-T', window, str(path)],
                           check=True, timeout=min(remaining, 0.6), stderr=subprocess.DEVNULL)
            paths[window] = str(path)
        except (subprocess.SubprocessError, OSError):
            path.unlink(missing_ok=True)
    if not paths:
        directory.rmdir()
        return {}
    return {'batch': directory.name, 'paths': paths}


if __name__ == '__main__':
    root = Path(os.environ['XDG_RUNTIME_DIR'])
    action, *args = sys.argv[1:]
    if action == 'capture' and shutil.which('grim'):
        print(json.dumps(capture(root, args[0], args[1:])))
    elif action == 'clear' and len(args) == 1:
        name = args[0]
        if name.startswith(PREFIX) and Path(name).name == name:
            shutil.rmtree(root / name, ignore_errors=True)
