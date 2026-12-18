# Workspace Navigator

A Noctalia plugin for the focused Umbriel workspace. Use its bottom handle, optional bar widget, or both. The bottom handle shows one marker per Deck tile or Scrolling column (a proportional track above ten). Hover for the current position and total, scroll vertically to move between columns, or click for Deck or Spread. For stacked columns, the wheel targets the first non-hidden row. The layer takes no keyboard focus and reserves no space.

## Optional bar widget

Enable the plugin, then use the bar's **Add widget** picker to add `cesar/workspace-navigator:position`. No bar placement is added automatically. For bar-only mode, turn off **Show bottom handle** in the plugin settings. No workspace gap is needed for the widget.

The widget shows the current position and total on the focused output. It stacks them on side bars. Toggle **Show focused application icon** per placement. Scroll vertically to navigate or click to open Deck or Spread. The widget uses Noctalia's built-in wheel support, independent of the layer callback.

For manual configuration, add `navigator` to an existing bar's `start`, `center` or `end` list and define:

```toml
[widget.navigator]
type = "cesar/workspace-navigator:position"
```

## Appearance

Open **Settings → Plugins → Workspace Navigator → ⚙**, or run `noctalia msg settings-open-plugin cesar/workspace-navigator`.

- **Show application icons on hover** displays up to seven columns in workspace order alongside the count. The highlighted icon follows the focused window. Missing icons use a generic glyph. Turn this off for the count alone.
- **Position marker** switches between automatic dots/track and an always-visible track.
- **Highlight color** uses the theme's primary, secondary or tertiary accent.

The hover strip is click-through. The bottom handle's input area stays at 112 × 8.

## Requirements

- Umbriel with `column_count` in `windows --json`. Unsupported layouts, floating focus, fullscreen and single columns hide both controls. Leave at least 8 logical pixels in the bottom gap when using the handle.
- Noctalia plugin API 54 or later. Wheel navigation on the bottom handle needs the custom layer `onScroll` support. Without it, position, hover and click still work.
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
