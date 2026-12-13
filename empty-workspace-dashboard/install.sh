#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
id=cesar/empty-workspace-dashboard
dest="${XDG_DATA_HOME:-$HOME/.local/share}/noctalia/plugins/empty-workspace-dashboard"
backups="${XDG_STATE_HOME:-$HOME/.local/state}/empty-workspace-dashboard/backups"

fail() { printf 'Install failed: %s\n' "$*" >&2; exit 1; }

# The shell serving this display may be a patched build not on PATH.
socket="${XDG_RUNTIME_DIR:?Run this in your Wayland session}/noctalia-${WAYLAND_DISPLAY:-wayland-0}.sock"
[[ -S $socket ]] || fail "No running Noctalia session at $socket"
bin=${NOCTALIA_BIN:-}
if [[ -z $bin ]] && command -v fuser >/dev/null; then
    for pid in $(fuser "$socket" 2>/dev/null); do
        exe=$(readlink "/proc/$pid/exe" || true)
        if [[ ${exe##*/} == noctalia && -x $exe ]]; then
            bin=$exe
            break
        fi
    done
fi
bin=${bin:-noctalia}
command -v "$bin" >/dev/null || fail 'Noctalia not found. Set NOCTALIA_BIN to the patched executable.'
[[ -x /usr/bin/python3 ]] || fail 'Missing /usr/bin/python3'
/usr/bin/python3 apps.py list >/dev/null || fail 'Cannot load applications. Check Python, PyGObject and GIO.'
for file in plugin.toml dashboard.luau service.luau usage.luau translations/en.json; do
    [[ -r $file ]] || fail "Missing $file"
done
printf 'Checking plugin with %s\n' "$bin"
"$bin" plugins lint . || fail 'Lint failed. Layer capture_keys requires patched Noctalia.'

plugins=$("$bin" msg plugins list)
if [[ -d $dest ]]; then
    [[ ! $dest -ef . ]] || fail 'Run from the source checkout, not the installed plugin directory.'
    mkdir -p "$backups"
    backup=$(mktemp -d "$backups/$(date +%Y%m%d-%H%M%S).XXXXXX")
    cp -a "$dest/." "$backup/"
    printf 'Backup: %s\n' "$backup"
fi
if grep -qE "^$id .* enabled( |$)" <<<"$plugins"; then
    "$bin" msg plugins disable "$id"
fi

install -d "$dest/translations"
install -m 644 plugin.toml ./*.luau apps.py "$dest/"
install -m 644 translations/*.json "$dest/translations/"
"$bin" msg config-reload
"$bin" msg plugins enable "$id"

# Enabling can finish asynchronously after the IPC reply.
for _ in {1..20}; do
    if "$bin" msg plugins list | grep -E "^$id .* enabled( |$)"; then
        printf 'Installed and enabled: %s\n' "$dest"
        exit 0
    fi
    sleep 0.25
done
fail "Could not verify that $id is enabled. Check the Noctalia log."
