# Empty Workspace Dashboard architecture

See [Layouts](LAYOUTS.md) for the design of each launcher and [README](README.md) for installation and behavior. `dashboard.luau` controls all four layouts. `dashboard_layout.luau` draws **only Dashboard**.

## Overview Desktop tab — integration research (2026-12-23)

The third tab shows the files and folders directly inside the user's XDG Desktop directory, not the installed `.desktop` application catalog. The dashboard displays and opens items; the user's file manager handles browsing and file operations.

| Option | Finding |
| --- | --- |
| A · Noctalia alone | `luau_listDir` in Noctalia's `src/scripting/luau_host.cpp` returns entry names only. It doesn't supply types, themed icons or modification times. |
| B · Python + GIO (chosen) | Reuse the PyGObject dependency and asynchronous helper pattern from `apps.py`. GLib resolves the localized Desktop path; GIO enumerates entries, provides metadata and opens URIs with the user's default handlers. No Luciole-specific build or background service is needed. |
| C · Extend Luciole | Adding a JSON listing command or D-Bus listing interface would require maintaining a custom file manager build for capabilities already available through GIO. |

### What Luciole can provide

- `src/app/cli.cpp` accepts a directory path or URI, but exposes no directory listing command. `src/fs/directory_entries.cpp` and `src/fs/directory_watch.cpp` are internal C++ implementations, not plugin APIs. Luciole's `SCOPE.md` assigns desktop icons to the shell.
- `src/app/file_manager_service.cpp` implements `org.freedesktop.FileManager1`: `ShowFolders` opens folders, `ShowItems` reveals items and `ShowItemProperties` requests properties. These are UI actions, not metadata queries. A future context menu should handle a missing service; the D-Bus provider need not be the default directory handler.
- Luciole uses the shared freedesktop thumbnail cache. A later version could reuse valid cached thumbnails, falling back to MIME icons on a miss. No embedded Luciole view is needed.

### Reusing Desktop in a layer

- Include `desktop.py`, `desktop.luau`, `desktop_grid.luau` and the `desktop.*` translation keys. Neither Luau module imports the dashboard, compositor, dock or app catalog. Register `desktop.serve()` once in the plugin service. It answers `desktopRequest` by publishing the latest helper result to `desktopListing` in plugin memory.
- Create one `model = desktop.new(redraw)` per layer. Call `model.update(visible, query)` on render, including `false` when hiding. Entering the view requests a listing; typing and sorting work locally. Route selection through `model.move(delta)` and `model.submit()`. Keep `model.uri` in session memory only. Surface `model.failure` for open errors.
- Compose `desktopGrid.render(model, options)` with `columns`, tile `width`, `height`, `gap`, optional `radius` and `iconsOnly`. Omit `lookup` for standard themed icons or pass a budgeted `(name, size)` lookup returning a path, `false` for missing or `nil` to retry next frame. Hosts that defer lookups schedule the redraw. Place `sortButtons(model, refocus)` and `folderButton(model, size)` independently.

## File map

| File | Responsibility |
| --- | --- |
| `plugin.toml`, `translations/en.json` | Service and layer registration, settings and localized labels. |
| `service.luau` | Own the shared catalog, profile, compositor subscriptions, layer visibility and preview batches. |
| `compositor.luau`, `niri.luau`, `umbriel.luau` | Select the compositor adapter, normalize events and build window commands. |
| `visibility.luau` | Decide which outputs should show an interactive or passive dashboard. |
| `usage.luau` | Restore preferences, track openings, rank apps, group windows and calculate move targets. |
| `active.luau`, `passive.luau` | Start the layer and expose host callbacks. |
| `dashboard.luau` | Resolve the effective layout, watch state, handle search, keyboard input, focus, icon lookup and launching. |
| `compact.luau` | Compose Compact's header, search, result rows and hint. |
| `dashboard_layout.luau` | Compose Dashboard's cards and footer; allocate space for pins, windows, rankings and the app grid. |
| `launchpad.luau` | Compose the shared search header, app grid, dock and footer for Launchpad and Overview. |
| `desktop.py` | Resolve the XDG Desktop, enumerate visible direct children and open URIs through GIO. |
| `desktop.luau` | Share asynchronous listings and manage per-layer filtering, sorting, selection and opening. |
| `desktop_grid.luau` | Render the file grid, themed icons, empty states and toolbar controls. |
| `overview.luau` | Switch between Windows, Apps and Desktop, size the grid by match count and render badges and the window action menu. `usage.overviewSelection` counts search results per monitor and workspace, then filters by stable ID and restores the selected window. `usage.navigationGroups` arranges the same filters for Capsules, Hierarchical and Sidebar. No matches is distinct from the Apps fallback. |
| `context_menu.luau` | Build native menus during direct right-click callbacks. Reuse `windows.outputStickers()` for move destinations only when `noctalia.layer.supportsContextMenuBadges` is available. Return false for missing support, oversized menus or rejected requests so callers keep the inline chooser. |
| `confirmation.luau` | Keep the shared Launchpad/Overview panel mounted under a centered modal. Block background focus and pointer input. The caller owns request lifetime, cancellation and action validation. |
| `dock.luau` | Page pins and running apps, handle dock clicks and inline menus, and resolve native actions against current pins and window membership. Delegate focus and window selection to `windows.luau`. |
| `apps.luau`, `toolbar.luau` | Render shared tiles, sorting, scrollable results, the layout chooser and help labels. |
| `window_sort.luau` | Shared sort button and priority editor. Views supply their own chain, toggle and change callbacks. `usage.sortedWindows` sorts a copy; views offering Stable need `firstSeen` ranks from the service’s complete window snapshots. |
| `windows.luau` | Render the Dashboard window section and own grouping, move/drag, close, hover and preview interactions. Overview delegates card input and action validation here. Moves recheck the destination against the latest window snapshot. Overview detects the exact `window-swap` and `window-swap-across` action names in one completion query. It rechecks both visible tiles and selects the matching scope on drop. Umbriel validates the scope and owns layout and focus. `targets` lists active destinations when moves are supported. `spaces` supplies all Overview filters; only opt-in Umbriel drops use it for moves. |
| `styles.luau` | Provide style definitions, headings, separators and section frames. |
| `apps.py`, `previews.py` | Discover and launch desktop entries via GIO, including explicit new-window actions; capture and clean up optional window snapshots. |
| `patches/noctalia-button-middle-click.patch` | Optional host change. Only set the button callback when `noctalia.layer.supportsButtonMiddleClick` is present. |
| `install.sh`, `tests/` | Validate and install the plugin; exercise core logic with Lua. |

## State and rendering

1. The service publishes `catalog`, `profile`, `areas` and `openWindows` via `noctalia.state`. Layers send requests such as `togglePin` and `setLayout` back to the service. Only the service writes `profile.json`.
2. The controller filters results and builds a render snapshot (`v`) containing the current data, dimensions and callbacks. The toolbar shares a small mutable `controls` table with keyboard handlers. Search stays in the controller because its keyed input must retain focus through redraws.
3. `windows.begin` clears frame-local candidates. Dashboard builds the window section. Launchpad and Overview use `usage.dockEntries` to merge unfiltered `allWindows` with visible pins, independent of Dashboard grouping. The dock chooser uses focus-only cards. `windows.snapshot` deduplicates its preview requests with Overview’s main grid. `windows.finish` reconciles preview requests even after the chooser closes or the layout changes. The controller applies output opacity and submits the final tree to the layer.
4. On supported hosts the same layer can change from focused to passive without being recreated. Keep input and capture checks live, not captured at card creation. Losing focus clears pointer state; leaving the workspace resets temporary group expansion. Only interactive views write per-monitor search, app selection and Overview tab, scope, Desktop URI and window selection to `noctalia.state` under `search:<connector>`. Restoring this session is independent of keep-alive. Never write it to the profile.

## Window swap semantics

Today `usage.windowCards` treats a tile as swap-eligible only when it is movable and neither floating, fullscreen nor explicitly maximized. `usage.swapTargets` restricts destinations to visible cards. `windows.swapDrop` checks the current snapshot again at release. Umbriel resolves both IDs and validates the requested scope. Swaps exchange compositor positions, not the Overview sort order. A workspace button is a one-way move, not a swap.

**Deferred: full window swaps.** The proposed behavior is to exchange the occupants of two positions. Keep each position’s workspace, monitor, tiled slot or floating rectangle, and maximization state. For example, swapping a maximized Kitty with a floating Orca would put Kitty in Orca’s floating rectangle and maximize Orca in Kitty’s former slot. Window identities, applications and content stay with their windows. Preserving each window’s original presentation state instead would not preserve the destination geometry.

Umbriel must validate and apply both sides together, including restore geometry and remembered focus. The dashboard should only advertise additional combinations after detecting explicit compositor support. The existing two action names establish scope, not mixed-state support. Preserve the current behavior on older builds. Fullscreen, minimized, compositor-pinned and scratchpad windows remain outside the proposal.

## Adding a layout

- Keep modules at the plugin root: `install.sh` stages and installs `*.luau`. Add required files to its preflight list. Keep host callback names stable across redraws.
- Add a panel builder that consumes the controller's snapshot. Reuse app controls and callbacks; don't create separate catalog, persistence or compositor subscriptions.
- Update `usage.validLayout` (shared by profile restoration and the service), the chooser in `toolbar.luau` and rendering in `dashboard.luau`. Extend `service.luau` window publishing only for layouts that need windows. A small output must not overwrite the saved layout.
- Document the layout in [LAYOUTS.md](LAYOUTS.md) and user-facing controls in the README. Check search, focus transfers, passive views, shortcuts and preview cleanup.

From the repository root, run `for t in empty-workspace-dashboard/tests/*.lua; do lua "$t" || break; done`. Run `noctalia plugins lint empty-workspace-dashboard` on stock Noctalia; see the README for optional `capture_keys` support. Manifest lint alone does not exercise the rendered modules.
