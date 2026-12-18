# Workspace Navigator

A Noctalia layer for the focused Umbriel workspace. It shows one marker per Deck tile or Scrolling column (a proportional track above ten). Hover for the current position and total, scroll vertically to move between columns, or click for Deck or Spread. For stacked columns, the wheel targets the first non-hidden row. The layer takes no keyboard focus and reserves no space.

## Appearance

Open **Settings → Plugins → Workspace Navigator → ⚙**, or run `noctalia msg settings-open-plugin cesar/workspace-navigator`.

- **Show application icons on hover** displays up to seven columns in workspace order alongside the count. The highlighted icon follows the focused window. Missing icons use a generic glyph. Turn this off for the count alone.
- **Position marker** switches between automatic dots/track and an always-visible track.
- **Highlight color** uses the theme's primary, secondary or tertiary accent.

The hover strip is click-through. The only input area is the original 112 × 8 handle.

## Requirements

- Umbriel with `column_count` in `windows --json`. Unsupported layouts, floating focus, fullscreen and single columns hide the handle. Leave at least 8 logical pixels in the bottom gap so windows don't cover it.
- Noctalia plugin API 54 or later. Wheel navigation needs the custom layer `onScroll` support. Without it, position, hover and click still work.
- Use `appearance.navigation_handle = false` in Umbriel to avoid overlapping native and shell controls. `appearance.position_indicator` is independent. The plugin changes neither setting.

## Local setup

From the plugin repository root, with the desired Noctalia instance running:

```sh
noctalia plugins lint workspace-navigator
dest="${XDG_DATA_HOME:-$HOME/.local/share}/noctalia/plugins/workspace-navigator"
mkdir -p "$dest"
cp -r workspace-navigator/{plugin.toml,*.luau,translations} "$dest/"
noctalia msg plugins enable cesar/workspace-navigator
```

Disable with `noctalia msg plugins disable cesar/workspace-navigator`. Run commands in the intended session. Window actions use `/opt/umbriel-deck/bin/umbriel` when available, otherwise `umbriel` on PATH, targeting the socket inherited by Noctalia.

## Checks

Run `for t in workspace-navigator/tests/*.lua; do lua "$t" || break; done` from the repository root. In a session, check focus, reorder, fast wheel input, selector open/close, hover leave and fullscreen. The service relies on `windows`, `workspaces` and `overview` snapshots; it does not poll or change compositor settings.
