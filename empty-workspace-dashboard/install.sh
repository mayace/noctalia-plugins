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
command -v "$bin" >/dev/null || fail 'Noctalia not found. Set NOCTALIA_BIN to the running executable.'
[[ -x /usr/bin/python3 ]] || fail 'Missing /usr/bin/python3'
/usr/bin/python3 apps.py list >/dev/null || fail 'Cannot load applications. Check Python, PyGObject and GIO.'
for file in plugin.toml previews.py desktop.py desktop.luau desktop_grid.luau active.luau passive.luau dashboard.luau \
    compact.luau dashboard_layout.luau launchpad.luau overview.luau dock.luau confirmation.luau context_menu.luau apps.luau toolbar.luau windows.luau window_sort.luau styles.luau \
    compositor.luau umbriel.luau niri.luau visibility.luau service.luau usage.luau translations/en.json; do
    [[ -r $file ]] || fail "Missing $file"
done
printf 'Checking plugin with %s\n' "$bin"
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
manifest="$stage/plugin.toml"
sed 's/^# capture_keys =/capture_keys =/' plugin.toml > "$manifest"
cp -r ./*.luau apps.py previews.py desktop.py translations "$stage/"
if lint=$("$bin" plugins lint "$stage" 2>&1); then
    printf '%s\n' "$lint"
elif [[ $lint == *"layer entry 'dashboard': unknown key 'capture_keys'"* ]]; then
    manifest=plugin.toml
    "$bin" plugins lint . || fail 'Lint failed without capture_keys.'
    printf 'Warning: Noctalia lacks capture_keys. Installing without dashboard shortcuts.\n' >&2
else
    printf '%s\n' "$lint" >&2
    fail 'Plugin lint failed.'
fi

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
install -m 644 "$manifest" ./*.luau apps.py previews.py desktop.py "$dest/"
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
