# Empty Workspace Dashboard

A keyboard-first application launcher for Umbriel. The dashboard appears on the focused empty workspace, above the wallpaper and below application windows. It reserves no desktop space. Opening a window hides it; closing the last window brings it back.

## Requirements

- Umbriel and a **patched Noctalia build** with layer `capture_keys` support (tested with commit `76cea7edb`). Stock Noctalia v5.7.0 does not support this feature, even though the manifest declares plugin API 54. Make sure the running shell uses the patched build.
- `/usr/bin/python3` with PyGObject and the `Gio` and `GioUnix` introspection bindings. On Arch Linux the packages are `python`, `python-gobject` and `glib2`.
- A terminal emulator configured for GIO if you use `Terminal=true` applications.

## Install or update

From the repository root, with the patched `noctalia` on your `PATH`:

```sh
/usr/bin/python3 empty-workspace-dashboard/apps.py list
noctalia plugins lint empty-workspace-dashboard
```

The first command should print a JSON list of visible desktop applications. If updating an enabled prototype, disable it before copying the new files.

```sh
dest="${XDG_DATA_HOME:-$HOME/.local/share}/noctalia/plugins/empty-workspace-dashboard"
mkdir -p "$dest"
cp empty-workspace-dashboard/{plugin.toml,service.luau,dashboard.luau,apps.py} "$dest/"
noctalia msg config-reload
noctalia msg plugins enable cesar/empty-workspace-dashboard
```

## Use

Opening Noctalia’s desktop widget editor hides the dashboard so the editor toolbar can receive clicks. Closing the editor restores the dashboard only if the focused workspace is still empty.

Switch to an empty workspace and type part of an application name. Without a query, applications are sorted alphabetically. Search uses Noctalia’s fuzzy matcher.

- **Up / Down** select a result. **Enter** opens it.
- **Escape** clears the query and refocuses search.
- Scroll to browse or click a row to launch it.

The service loads the catalog once on startup and shares it with new dashboard instances. GIO handles desktop entry visibility, user overrides and launching by desktop ID. After installing or removing applications, refresh the catalog by disabling and enabling the plugin. To leave it disabled, run only the first command:

```sh
noctalia msg plugins disable cesar/empty-workspace-dashboard
noctalia msg plugins enable cesar/empty-workspace-dashboard
```

## Known limitations

- Overview or a Noctalia panel can leave the dashboard unfocused after dismissal. Switching to another empty workspace restores focus.
- Reconnecting an output can leave the dashboard on the wrong monitor. Reloading the plugin and switching workspaces can restore targeting.
- GIO can report a successful launch even if an app exits immediately or activates a window elsewhere. Only workspace occupancy hides the dashboard. Repeated launches are suppressed while the helper runs and for one second after success.
