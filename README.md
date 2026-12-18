# Noctalia plugins

Plugins for Noctalia on Umbriel and Niri. Both plugins target **Noctalia plugin API 54** and were tested with Noctalia v5.8.0 on Umbriel.

| Plugin | Compositor | What it does |
| --- | --- | --- |
| [Empty Workspace Dashboard](empty-workspace-dashboard/README.md) | Umbriel, Niri | Search and launch applications from an empty workspace. |
| [Workspace Navigator](workspace-navigator/README.md) | Umbriel | Show your position and navigate Deck tiles or Scrolling columns. |

Custom Media Mini uses the legacy QML plugin format and is not included in the [v5 catalog](catalog.toml).

## Requirements

- **Empty Workspace Dashboard:** `/usr/bin/python3` with PyGObject and the `Gio` and `GioUnix` bindings. On Arch Linux, install `python`, `python-gobject` and `glib2`. Catalog installs omit optional keyboard shortcuts. For patched builds with `capture_keys`, see the [manual installer](empty-workspace-dashboard/README.md#install-or-update).
- **Workspace Navigator:** Umbriel must report `column_count` in `umbriel windows --json`. Leave at least 8 logical pixels in the bottom gap. Wheel navigation requires a Noctalia build with layer `onScroll` support; hover and click work without it.

## Install from GitHub

In Noctalia **Settings → Plugins → Sources**, choose **Add Source** and enter:

- **Source ID:** `mayace`
- **Kind:** `Git`
- **Location:** `https://github.com/mayace/noctalia-plugins`

Save the source, then enable the plugins you want in the plugin manager.

Alternatively, run the following in your desktop session with Noctalia running:

```sh
noctalia msg plugins source add mayace git https://github.com/mayace/noctalia-plugins
```

Enable either plugin or both:

```sh
noctalia msg plugins enable cesar/empty-workspace-dashboard
noctalia msg plugins enable cesar/workspace-navigator
```

Check which plugins are enabled with `noctalia msg plugins list`.

## Updates

| Source | Does Noctalia fetch updates automatically? | How to update manually |
| --- | --- | --- |
| GitHub (`Git`) | Yes, when **Auto-Update Plugins** is set to **All** | Use the plugin manager or the command below. |
| Local checkout (`Path`) | No | Run `git pull --ff-only` in the checkout. |
| Shared clone or symlink in `/opt` (`Path`) | No | The checkout owner pulls once for all users. |

Noctalia v5.8.0 checks for Git updates at startup and every six hours. **Official only** excludes this repository.

For Path sources, Noctalia can reload changes to active Luau files automatically. This is separate from fetching updates. Manifest changes may require restarting Noctalia.

To update enabled plugins from the Git source manually:

```sh
noctalia msg plugins update mayace
```

## Share a checkout through `/opt`

To share one checkout across users, run this once from the repository root. The destination must not already exist.

```sh
sudo ln -sT -- "$PWD" /opt/noctalia-plugins
```

The symlink does not grant access. Each user needs permission to traverse the checkout’s parent directories and read the plugin files. **Only trusted maintainers should have write access** because their changes can run in other users’ sessions, even before they commit them.

Each user registers the **Path** source instead of the Git source in their own Noctalia session, without `sudo`:

```sh
noctalia msg plugins source add mayace path /opt/noctalia-plugins
```

Each user can then enable plugins independently using the commands above. Noctalia does not fetch updates for Path sources. To update the shared checkout for everyone, run this as its owner:

```sh
git -C /opt/noctalia-plugins pull --ff-only
```

## Local development

To load plugins directly from a checkout, register a **Path** source instead of the Git source. From the repository root, run:

```sh
noctalia msg plugins source add mayace path "$PWD"
```

Use the same enable commands as above. Noctalia reads the plugin files from your checkout, so no manual copy is needed. Update the checkout with `git pull` rather than the Git source update command.
