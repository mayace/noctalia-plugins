# Empty Workspace Dashboard

A keyboard-first application launcher for Umbriel and Niri. By default the dashboard appears on the focused empty workspace, above the wallpaper and below application windows. It reserves no desktop space. Opening a window hides it; closing the last window brings it back.

See [Layouts](LAYOUTS.md) for current and planned designs and [Architecture](ARCHITECTURE.md) for the code structure and state flow.

## Requirements

- Umbriel or Niri, plus Noctalia. Stock Noctalia v5.7.0 works without dashboard shortcuts. For those shortcuts, use a build with layer `capture_keys` support (tested with patched commit `76cea7edb`).
- `/usr/bin/python3` with PyGObject and the `Gio` and `GioUnix` introspection bindings. On Arch Linux the packages are `python`, `python-gobject` and `glib2`.
- A terminal emulator configured for GIO if you use `Terminal=true` applications.

## Compositor compatibility

The plugin detects the compositor automatically. No custom Noctalia build is needed for Niri.

- **Umbriel:** Supports all visibility modes, desktop widget editor detection and optional previews. Right-click moves require `window-move-to-workspace-silent --window` in both the running compositor and the CLI. At startup, the plugin prefers `/opt/umbriel-deck/bin/umbriel` when executable, otherwise uses `umbriel` on Noctalia’s `PATH`, and checks the selected CLI for move support. If unavailable, left-click focus still works.
- **Niri:** Supports all visibility modes. Keep `niri` on `PATH` for window focusing and layer checks. While a dashboard could be visible, the plugin checks `niri msg -j layers` once a second for the widget editor and Noctalia bars. Workspace and window changes are event-driven. Preview support depends on the Niri build.
- **Other compositors:** The service stays inactive. Hyprland exposes changes but no initial snapshot through Noctalia’s plugin API. Sway has no event stream through this API in the tested build.

Tested with Niri 26.04 and a development build (`57fceb56`), stock Noctalia v5.7.0 and the keyboard patch. Multi-monitor focus transfers and output removal/reconnection were tested with two virtual outputs, not physical monitors.

## Install or update

From the repository root, run this as your desktop user while Noctalia is running:

```sh
./empty-workspace-dashboard/install.sh
```

The installer checks application discovery and lint before changing the installation. It backs up existing plugin files under `${XDG_STATE_HOME:-$HOME/.local/state}/empty-workspace-dashboard/backups/`, updates the plugin, reloads Noctalia and verifies that the plugin is enabled. Settings, pins and usage statistics are stored separately and are not overwritten.

Catalog installs use the stock manifest without `capture_keys`. The manual installer tests a copy with `capture_keys` enabled and uses it only if Noctalia accepts it. Otherwise it warns you and validates the stock manifest. **Rerun the installer after switching Noctalia builds** to match shortcut support.

The script uses `fuser` when available to find the Noctalia binary serving the current display. Otherwise it falls back to `noctalia` on `PATH`. To specify a patched build explicitly:

```sh
NOCTALIA_BIN=/path/to/patched/noctalia ./empty-workspace-dashboard/install.sh
```

## Settings panel

In **Noctalia Settings → Plugins → Empty Workspace Dashboard**, builds with plugin settings sections show collapsible groups. Older editors show the same settings in the same order as a flat list. Grouping does not change your saved values.

- **Visibility** and **Appearance** control when the launcher appears and how it looks.
- **Application sections** controls pins and app lists. Recent and most-opened sections are specific to Compact and Dashboard.
- **Open windows · Shared** controls window visibility, style and counts across layouts. **Dashboard · Open windows** controls Dashboard grouping, row limits and hover previews.
- **Overview · Navigation and grid** controls navigation, row count, serpentine order and group outlines. **Overview · Indicators** controls active workspace and window markers.
- **Window dragging · Umbriel** covers Dashboard’s Flat view and Overview. **Usage statistics and privacy** contains tracking and reset controls.

## Use

Choose **Dashboard visibility** in **Noctalia Settings → Plugins → Empty Workspace Dashboard**:

- **Focused only** (default): show the dashboard only on the focused empty workspace.
- **Always visible**: show it on every monitor whose current workspace is empty.
- **Always visible — dim unfocused**: use **Unfocused opacity (%)** (10–100%, default 70%) to fade the entire unfocused dashboard, including text and icons. This multiplies the existing background opacity rather than replacing it.

Both always-visible modes work on Umbriel and Niri with stock Noctalia. Only the focused dashboard accepts input. Unfocused views are click-through, so focus the monitor before interacting. They show app icons instead of capturing window previews. Opening a window hides only that monitor’s dashboard.

All visibility modes remember each monitor’s search and selected application in memory for the plugin session. Overview also remembers the Windows, Apps or Desktop tab, window filter, selected window and selected Desktop item. Returning to any empty workspace on the same monitor restores these choices, even if the dashboard was recreated. Missing selections fall back to available results. Search queries and window IDs are not saved to disk.

Opening Noctalia’s desktop widget editor hides all dashboards so the editor toolbar can receive clicks. Closing it restores eligible dashboards. On Niri, allow about one second for either change.

### Optional: reduce focus flicker on Umbriel

With a Noctalia build that supports `interactiveOutput` and an Umbriel build that supports `focus_on_enable`, both always-visible modes can keep one dashboard mounted per monitor. Switching focus moves input instead of rebuilding the dashboard. **Focused only** is unchanged. The keyboard shortcut patch alone is not enough.

On a compatible Umbriel build, add this rule to your Umbriel configuration and reload it with `umbriel msg config-reload`:

```toml
[[layer_rule]]
match.namespace = "^noctalia-plugin:cesar/empty-workspace-dashboard:dashboard$"
match.layer = "bottom"
focus_on_enable = true
```

The plugin checks the running shell and the rule on its own mapped surface. With two empty monitors, `umbriel layers --json` should show two `:dashboard` surfaces with `focus_on_enable: true`, only one of which has `keyboard_interactivity: "on_demand"`. Remove the rule and reload to revert. Without either feature, or on Niri, the plugin automatically uses the original interactive and passive layers.

### Dashboard controls

**Floating context menus:** On Noctalia builds with `layer.openContextMenu`, right-click an Overview window, a movable Dashboard window in Flat view or a dock icon to open a compact menu at the pointer. Click outside or press **Esc** to dismiss it and resume typing in search. If a window closes while the menu is open, its entry can remain visible until dismissal, but selecting it won’t act on a different window. Stock builds and menus that exceed the host’s limits use the inline controls instead. No plugin setting is required.

With multiple monitors, builds that support native menu badges show the same colored monitor stickers as Overview beside **Move here** and **Move to**. Older native menus keep the full destination name instead.

Switch to an empty workspace. Click the **grid button** in the header and choose **Compact**, **Dashboard**, **Launchpad** or **Overview** without clearing your search. Click the highlighted layout again to dismiss the chooser. The selected app stays selected when it’s available in the new list.

- **Compact** (default) shows Pinned, Recently opened, Most opened, then All applications in alphabetical order. Typing replaces these sections with one fuzzy search list.
- **Dashboard** puts search at the top, followed by Pinned, Open windows, side-by-side Recently opened and Most opened cards, and a full-width All applications grid. If only one usage card is available, it fills the row. Click an entry or use **Tab / Shift+Tab** and **Enter** to open it.
- **Launchpad** shows large, labeled app icons under a centered search field. Scroll the grid or type to filter it. Click a grid tile to launch the app, even if it’s already running. Hover over a tile to pin or unpin it.
- **Overview** initially opens on **Windows**, with one card per open window across workspaces and monitors. Search by app name or window title and click a card or press **Enter** to focus it. Choose **Apps** to launch an app or **Desktop** to open files and folders. Switching views keeps your search. If Windows has no matches, Enter does nothing; Overview only falls back to Apps automatically when there are no windows or window display is disabled.

Use the **Windows**, **Apps** and **Desktop** buttons below search to switch views. Hover over the icons on the right for their actions. The rightmost grid icon enables **Icons only**. In **Windows**, it hides window titles but keeps the app icon and name, monitor badge and workspace label. Previews use the extra space. In **Apps** and **Desktop**, it hides labels. Click the highlighted list icon to restore labels. Hover for titles or names. The choice persists independently of Dashboard and does not affect Launchpad.

In **Overview → Desktop**, type to filter the visible files and folders directly inside your XDG Desktop directory. Click an item or press **Enter** to open it with its default application. Folders open in your file manager (for example, Luciole), not inside the dashboard. The folder button opens the Desktop directory itself. The dashboard doesn't run scripts or `.desktop` entries as commands.

The four buttons left of search sort by name (A–Z), file type, size (largest first) or modification time (newest first). Folders stay first. Sorting is local to the current layer and doesn't change app sorting. The list refreshes when you enter the tab or the dashboard reappears. To see changes while it stays open, switch away and back. Hidden entries are omitted. If Desktop points to your home directory, the tab reports it as disabled instead of listing your home. Filenames and selected item URIs stay in memory, not in the dashboard profile.

In **Overview → Apps**, a top-left sticker shows the recorded opening count for each of your 10 most-opened installed apps. Hover for the app name and exact count. Search, sorting and **Icons only** don’t change which apps get stickers. Unlike dock badges, stickers count past openings, not currently open windows. They appear only when saved statistics are available.

In **Overview → Windows**, **Active workspace indicator style** marks the workspace currently displayed on each monitor. Choose **Underline** (default), **Full border**, **Dot**, **Tinted background**, **Border + tint** or **None**. Choosing **None** hides only the workspace marker, not the selected filter or window indicators.

A dot marks windows on the displayed workspace, even if another window covers them. **Active window indicator position** places the dot beside **WS** (default), at the top left or at the top right of each card. Turn on **Show “Active” text** to add a label. The top-right indicator stays in place when the close button appears over it. Set **Visible workspace indicator color** to **Monitor color** (default) to match each monitor badge when available, or **Active green** for green workspace markers and window dots on every monitor. This leaves the badges, selected filter and keyboard selection unchanged.

In **Overview → Windows**, click the **sort button** to the right of the tabs. Choose up to four levels in priority order, for example **Monitor → Workspace → Application → Window title**. Click a numbered level to remove it. The same tie-breakers as Dashboard apply. **Reset** restores compositor order (most recently focused first on Umbriel). Click the sort button again to close the menu.

Enable **Serpentine window layout** (off by default) to alternate row direction in **Overview → Windows**. The first row runs left to right, the second right to left, and so on. A short last row starts directly below the previous row’s last card. Keyboard navigation follows the sorted windows around each turn. This works with or without group highlighting.

Enable **Highlight window groups in Overview** to outline groups when sorting first by Monitor, Workspace or Application. Set **Overview group border width (px)** to 1–10 (default **2**) and **Overview group inner padding (px)** to 0–10 (default **4**) for the space between each outline and its cards. The grid reserves space for both settings only when distinct groups are outlined, leaving 6 px between groups. The outlines have no background fill. When a group wraps onto the next row, its outlines connect where the two segments overlap. Segments that don’t overlap keep separate outlines.

Choose **Stable** instead of a sort chain to keep windows in first-seen order. New windows appear at the end and closed windows leave no gaps. Focus changes, workspace moves and searches do not change the underlying order. Overview saves its sort choice independently of Dashboard, Apps and the dock. The first-seen order starts fresh when the plugin service restarts.

**Overview visible rows** targets **3** full rows before scrolling. Choose **1–6** in plugin settings, or **0** for Auto. The grid uses fewer rows when space is tight or there are fewer matches. It accounts for the dock and navigation layout; temporary menus can cover part of the grid without resizing cards.

When the Overview window grid is empty, **Show all windows** resets the monitor or workspace filter without clearing your search. **Clear search** keeps the selected monitor or workspace. Both actions appear when both filters apply.

**Overview filters** appear under **Windows**. Select a monitor to see its windows, a workspace number to narrow the grid, or **All** to reset. Badges count search matches. Dimmed workspaces remain selectable. Hover for the full connector and workspace name. These buttons filter the grid; they don’t switch your desktop or change the dock.

**Reorder monitors:** On custom Noctalia builds with layer drag support and interactive outputs, drag a monitor name onto the left or right edge of another monitor name (top or bottom in Sidebar). Release at the highlighted edge to insert before or after it. Clicking still filters. **All** stays first. This works independently of window dragging and never moves actual windows or changes compositor settings.

The Overview grid follows your monitor order, applying the selected window sort within each monitor. The order is saved by connector across restarts and reconnects. New connectors appear last. **Right-click All** to clear the custom order and return to the normal filter order and global window sort. Dashboard and the dock are unaffected.

In **Windows**, click the navigation icon to the left of the display toggle to cycle through three arrangements:

- **Capsules** (default) groups each monitor with its workspaces above the grid.
- **Hierarchical** shows monitors first and the selected monitor’s workspaces underneath. A single monitor shows its workspaces immediately. During a window drag, all monitor groups become available.
- **Sidebar** stacks monitor groups in a scrollable column to the left of the grid. Each monitor heading is centered above three equal-width workspace columns. Partial rows start on the left.

The choice persists across restarts. Changing **Default Overview navigation** in plugin settings clears the in-panel override.

Counts reflect your search across all workspaces, before the selected filter. Empty workspaces remain available. Switching to Apps and back keeps the filter. If the selected workspace or monitor disappears, the grid returns to All.

**Overview window cards** resize as the number of matches changes. Each shows the window title, an app badge and its workspace when known. With multiple monitors, a colored badge identifies the output. Overview uses icons by default. Choose **Preview** under **Default open window style** or use Dashboard’s photo button for snapshots. The same capture limits and privacy rules apply.

- Hover over a card and click **×** to request a normal close. The app can still ask you to save.
- Right-click a card for **Focus** and **Close window**. The inline fallback temporarily replaces the Overview tabs. Choose **Cancel**, right-click the same card again or press **Esc** (with shortcut support) to dismiss it without clearing your search.
- On Niri or a compatible Umbriel build, hover over a movable card and click the **Move here** down-arrow beside **×** to bring the window to the dashboard’s workspace. Right-click for **Move here** or **Move to** another monitor’s active workspace. The current workspace is omitted. Moving a window here hides Overview because the workspace is no longer empty. Application grouping remains in Dashboard.

The **Launchpad and Overview dock** keeps pins in their saved order and shows other running apps after a divider. Search filters the grid, not the dock. Use the arrows to page through long lists.

- Click an idle pin to launch it. A dot means the app has an open window. Click a running app to focus its window.
- A count means multiple windows are open. **Left-click** the icon to open the inline picker above the dock. The **Preview** window style enables snapshots in this picker; otherwise it uses icons. The floating menu lists window titles and locations instead.
- **Right-click** any dock icon to open its menu, even if it has one window or none. Choose **New Window**, **Pin to Dock** or **Unpin from Dock**, or select an open window. Apps without a matching desktop entry offer window selection and closing only. To dismiss the inline picker, right-click again on stock builds, choose **Cancel**, type a search or press **Esc** (with shortcut support).
- **Close Window** requests a normal close for a single window. With multiple windows, choose **Close All Windows (N)**. A centered dialog shows the app and count. Choose **Close All** to proceed, or cancel with **Cancel**, a click outside the dialog or **Esc** (with shortcut support). This includes the app’s windows across all monitors and workspaces, regardless of search or filters. If the set changes, the request is canceled. Apps can still prompt to save changes. Idle pins have no close action.
- **Middle-click** requests a new window directly on builds with [button middle-click support](#optional-middle-click-support). Both paths prefer the desktop entry’s New Window or New Instance action. Otherwise they launch the app normally, which can focus an existing window for single-instance apps.
- **Reorder pins:** On custom Noctalia builds with layer drag support and interactive outputs, drag the pinned icon itself. If your build supports middle-click only on buttons, drag the short bar below the icon instead. Release at the highlighted gap to save the new order, or outside the pinned row to cancel. This works within one page, with at least two pins visible, independently of the Umbriel window-drag setting.
- Unpinning a running app keeps it in the running section until its last window closes. Turn off **Show open windows in Dashboard, Launchpad and Overview** for a pins-only dock.

In Dashboard, click **ⓘ** beside Settings in the top toolbar to enter **Help mode**. The dashboard keeps its visible sections and replaces their contents with a guide to the controls, including window layouts, monitor stickers and usage rankings. Active window options are highlighted. Click **ⓘ** again or press **Esc** (with shortcut support) to return without clearing your search.

Typing in Dashboard filters every visible section in place. Apps match by name, and windows also match by title. Pins and usage cards keep their order; All applications ranks matches by fuzzy score. Window groups and counts reflect matching windows only. A section with no matches keeps its heading. Clear the query to restore the unfiltered view.

Use the button beside **Pinned** or **All applications** to switch that grid between **Icons with names** (default) and **Icons only**. Each grid adapts to the available width and scrolls separately. Hover over a tile to see its full name and use the corner pin to pin or unpin it. The plugin remembers each grid’s choice independently of the other grid and the Open windows style.

Use the sort buttons beside **All applications** in Dashboard or to the left of search in Launchpad and Overview’s Apps view to choose **Alphabetical** (A–Z, default), **Recently opened** (newest first) or **Most opened** (highest count first). The highlighted choice persists across restarts. Apps without recorded openings follow in alphabetical order. With no statistics, all three choices show A–Z. Sorting works even if the usage cards are hidden. While searching, the buttons disappear and results use fuzzy relevance. Clear the search to restore your sort order.

In Dashboard mode, hover over a pinned app and click the filled pin in the top-right corner to unpin it. In **Recently opened** and **Most opened**, click the pin at the end of a row to pin or unpin the app without launching it.

**Open windows** appears below pins in Dashboard mode. Each card shows a window title, workspace and monitor. Click a card or use **Tab / Shift+Tab** and **Enter** to focus that window through `umbriel msg window-focus` or `niri msg action focus-window --id`. Scroll for more windows. Turn off **Show open windows in Dashboard, Launchpad and Overview** to hide the section, disable Overview’s Windows view and hide running apps in the dock. Window titles stay in memory and do not require usage tracking.

Hover over an individual window card and click **×** in the top-right corner to close it without focusing it first. Dashboard doesn’t ask for confirmation for a single window. Applications can still prompt you to save changes.

A badge on an application icon shows how many windows are in the group. Hover over the group and click **×** to review the count, then choose **Close all** or **Cancel**. **Esc** also cancels with shortcut support. This closes only the windows counted by the badge, respecting search, workspace and monitor filters. If the group’s membership changes, Dashboard cancels the request. To close just one window, expand the group and use that window’s **×**.

In plugin settings, **Minimum visible window rows** (0–10, default **0**) and **Maximum visible window rows** (1–10, default **2**) control when scrolling starts. By default, the section hides when no windows are open, grows from one to two rows, then scrolls. A positive minimum reserves rows even when empty. Set both values to **2** to reserve two rows. If the minimum exceeds the maximum, the minimum wins. Headings don’t count as rows. Available space can limit how many rows fit.

Click the **sort button** beside the stack in **Open windows**. Choose up to four levels in priority order. For example, click **Application → Monitor → Workspace → Window title** to keep each app’s windows together, then order them by monitor, workspace number and finally title A–Z.

Numbered buttons show the active order. Click a numbered button to remove that level, then select it again to move it to the end. **Reset** restores compositor order. Each change takes effect immediately. Click the sort button again to close the menu.

Explicit levels always come first. If windows still tie, the first level determines which remaining fields break the tie, skipping fields already selected:

| First level | Automatic tie-breakers |
| --- | --- |
| **Application** | Window title |
| **Monitor** | Workspace number → application → window title |
| **Workspace** | Monitor name → application → window title |
| **Window title** | None |

Any remaining ties keep compositor order.

**Flat** sorts the whole grid. Other layouts sort within each monitor or workspace, leaving headings in place. With application grouping enabled, the first window in the sorted list determines each group’s position. Expand a group to see its windows in the selected order. The Dashboard remembers this choice across restarts, independently of **All applications**. It doesn’t reorder Overview or the dock.

Use the two sets of buttons in the **Open windows** header to switch layouts and styles. Active choices are highlighted. **Show window counts in headings and filters** controls totals for the window section, monitors, workspaces and Overview filters; application groups retain their counts.

Choose **Default open window layout** in plugin settings. **Use previous grouping setting** honors the existing workspace toggle (Flat on new installs).

- **Flat** shows all windows in one grid.
- **Workspace** groups windows under headings like **DP-1 · WS 2**, sorted numerically within each monitor.
- **Output columns** gives each monitor with windows its own independently scrollable column. If the columns won't fit, the dashboard uses rows without changing your preference.
- **Output rows** puts each monitor's windows under its own heading in one scrolling list.

On **Niri** or a supported **Umbriel** build, right-click an individual window in **Flat** view for move options. Only the inline fallback replaces the grid. Choose **Move here** to bring the window to the dashboard’s workspace, or select another monitor to send it to that monitor’s active workspace. The current location of the window is omitted. Moving a window here hides the dashboard because the workspace is no longer empty. Choose **Cancel** or press **Esc** (with shortcut support) to exit the inline chooser. Expand application groups before moving a window. Umbriel excludes pinned, minimized, scratchpad and unassigned windows from moves.

**Drag and drop (Umbriel only):** Enable **Drag windows in Flat view and Overview (Umbriel)** in plugin settings. This is off by default because it requires both Umbriel’s move-by-ID support and a Noctalia build with `ui.dragSource` and `ui.dropZone` enabled on plugin layers. The keyboard patch alone is not enough.

In **Overview**, drag a window card to a workspace button, including an empty or inactive workspace on another monitor. **All** and monitor buttons are filters only. A drop on the source workspace does nothing. If needed, scroll the destination into view before starting the drag. Workspace drops are not supported on Niri; click to filter or use the right-click menu for supported moves.

In **Overview → Windows**, drop a tile on another tile marked **⇄** to exchange their actual positions. Choose **All** to see windows on other workspaces and monitors. Each window takes the other’s layout slot without switching workspaces or moving keyboard focus. The grid keeps its selected sort order. Dropping on a workspace button still moves only the dragged window.

Swaps require drag lifecycle callbacks (**Always show drop targets** off). Umbriel’s `window-swap` action enables same-workspace swaps; `window-swap-across` adds swaps between workspaces, including on different monitors. Older builds keep workspace drops only. Floating, minimized, pinned, fullscreen and maximized windows aren’t targets. Umbriel rejects cross-workspace swaps involving a window that holds keyboard focus.

**Why do only some Deck windows show ⇄?** Deck fills the usable workspace even for an ordinary tile. A maximized tile can look identical, but Overview excludes it from swaps. With `default_maximize = true`, opening another maximized tile on the same Deck workspace can clear the previous tile’s maximized flag. This can happen to two Kitty windows launched the same way. Neither the launcher nor a dock pin sets that flag. Pinning an app to the dock is different from pinning a window in Umbriel.

To avoid requesting maximization for every new tile, edit the existing rule in your active Umbriel config (for example, `~/.config/umbriel/deck.toml`):

```toml
[[window_rule]]
match.is_floating = false
default_maximize = false
```

This applies to new tiled windows in **all layouts using that config**, not just Deck. It doesn’t unmaximize existing windows or prevent an app from requesting maximization. For an existing window, check `umbriel windows --json` for `maximized`, `floating` and `fullscreen`. If `maximized` is true, focus that window and use `umbriel msg window-toggle-maximize` to restore it. Use the CLI matching your running build. The dashboard’s own Maximize button is unrelated.

In **Flat** view, drag anywhere on an individual window card except the **×** button, including on the app icon. The **Open windows** toolbar temporarily switches to **Move window**. Drop on **Drop here** or a monitor name, or release elsewhere to cancel. The toolbar returns when the drag ends. Targets stay inside the focused dashboard; you don’t drag across physical screens. Click or right-click the card itself as usual. Expand grouped applications first.

Enable **Use separate drag handles** to drag only from the handle on the right edge of each card. This leaves the rest of the card available for clicking and hovering. Use this option on older builds that lack `onRightClick`, `onHover` and `focusable` support on `ui.dragSource`.

Dynamic targets require `onDragStart` and `onDragEnd` support on `ui.dragSource`. On older custom builds with layer drag and drop but no lifecycle callbacks, enable **Always show drop targets** to keep smaller destinations beside the toolbar buttons.

Click the **stack button** beside **Open windows** to toggle application grouping in any layout and style. **Flat** groups across all monitors. **Workspace** groups within each workspace. **Output columns** and **Output rows** group within each monitor. Click an application with a count to expand or collapse it. Single windows activate directly.

The stack button beside a workspace or monitor overrides the global choice for that section. **Right-click** it to follow the global choice again. Monitor overrides are shared between rows and columns. Workspace overrides are separate and keyed by connector and workspace ID. The plugin remembers these choices across layout changes and restarts. **Group windows by application by default** sets the initial global choice.

**Default open window style** works with all four layouts. **Layout default** keeps the original presentation. Choose **Icons only** for a dense grid with title and location tooltips, **Compact** for small icons and titles, or **Details** for larger icons and a second line with location or application information not already in the heading. This setting does not change the Compact launcher.

Select the **photo button** in Open windows for **Preview**. This opt-in style shows still snapshots beside window titles and locations, including windows on other workspaces. Expand an application group to preview its windows. Install `grim` with `-T` support for per-window capture. Missing, unavailable or blocked captures fall back to app icons; the plugin never substitutes a screenshot of the whole monitor. Niri must support per-window image capture: the tested 26.04 release showed icons, while development build `57fceb56` displayed inline and hover previews. The plugin does not use Niri’s screenshot action because that would replace the clipboard.

**Hover previews** are off by default. Enable **Preview windows on hover** in plugin settings, then rest the pointer on an individual window for 300 ms. A larger snapshot, title and location appear above the dashboard footer without moving the grid. Move away to dismiss it. Expand grouped applications first. With hover previews enabled, choose **Hover preview size**: **Small** (306 × 164, default), **Medium** (420 × 236) or **Large** (560 × 315). Larger sizes use higher-resolution snapshots. The panel shrinks to fit below the window grid when needed. Inline Preview cards keep their original size. Preview style reuses its existing snapshots; other styles request just the hovered window and release its snapshot when you leave. The same `grim` requirement and icon fallback apply.

**Preview privacy:** Like other styles, Preview stays selected until you change it. While the dashboard is visible, it requests snapshots of up to the first 12 individual cards when the displayed window IDs change, not a continuous feed. Snapshots can show sensitive content. The plugin keeps them in a private folder under `$XDG_RUNTIME_DIR` and requests removal when the batch changes, you leave Preview, open Help or the dashboard hides. Interrupted sessions may leave files until a later capture clears batches older than an hour or the runtime directory is removed.

With multiple monitors connected, **Flat → Icons only** adds a colored output sticker (e.g. `DP1` or `HDM1`) to each window icon. The sticker abbreviates the connector name. If an application group spans monitors, expand it to see each window’s sticker.

Noctalia settings are read-only to plugins. Header buttons save overrides without changing the Settings screen. Selecting the configured default clears an override, as does changing that default in Settings. Expanding an application group is temporary.

In Dashboard, Launchpad or Overview, click **Maximize** to fill the same usable area as a maximized window, leaving reserved bars visible. Click **Restore** to return to the centered panel. These three layouts share the same maximization preference across workspaces and restarts. Compact mode stays the same size.

The layouts omit hidden or empty sections unless you reserve rows for Open windows. Search works even if every section is hidden. The layout preference applies across monitors and restarts. If an output has less than 856 × 616 logical pixels available after scaling and reserved bars, it uses compact mode without changing your preference.

On all builds, type to search, press **Enter** to open the selected result, or scroll and click an app to launch it. Click the pin icon to pin or unpin an app, including in search. A filled pin means the app is pinned. Pins appear in the order you added them.

With `capture_keys` support, these additional shortcuts are available:

- **Up** or **Ctrl+P** selects the previous result. **Down** or **Ctrl+N** selects the next.
- **Ctrl+Shift+P** pins or unpins the selected app.
- **Escape** exits Help mode if open. Otherwise it clears the query and refocuses search.

The service loads the catalog once on startup and shares it with new dashboard instances. GIO handles desktop entry visibility, user overrides and launching by desktop ID. After installing or removing applications, refresh the catalog by disabling and enabling the plugin. To leave it disabled, run only the first command:

```sh
noctalia msg plugins disable cesar/empty-workspace-dashboard
noctalia msg plugins enable cesar/empty-workspace-dashboard
```

## Appearance

Choose **Default dashboard style** in **Noctalia Settings → Plugins → Empty Workspace Dashboard**:

- **Glass** (default) uses translucent cards, shaded headings and subtle borders.
- **Outline** leaves card interiors transparent and puts titles and controls in the top border. The dashboard background still follows your opacity setting.
- **Minimal** removes section backgrounds and borders, leaving thin separators beside each heading.
- **Terminal** uses square accent-colored frames and bracketed uppercase headings.

In Dashboard mode, click the **palette button** beside Maximize to see all four styles in the toolbar. Choose a style without clearing your search, or click the highlighted style to dismiss the chooser. The choice persists across restarts without changing Settings. Switching back to the configured default or changing the default in Settings clears the override. Launchpad follows the selected style for dock borders, fills and corner shapes, but always shows names under grid icons. All styles use Noctalia's colors and leave Compact mode, window grouping and app icon preferences unchanged.

In **Noctalia Settings → Plugins → Empty Workspace Dashboard**, **Follow bar opacity** is on by default. The dashboard follows the first configured top bar’s background opacity, falling back to the default or first available bar. Turn it off to set **Background opacity (%)** from 0 to 100 (default 25%). Only the background changes; text, icons and selection stay opaque. This does not enable compositor blur.

Enable **Show footer capsule** (off by default) to put Dashboard shortcuts on one centered background for better contrast over wallpaper. It also applies in Help mode and leaves Compact unchanged. The capsule uses the same bar’s capsule opacity even when **Follow bar opacity** is off. It has rounded ends except in Terminal, which keeps square corners.

## Usage statistics and privacy

Tracking is **off by default**. In **Noctalia Settings → Plugins → Empty Workspace Dashboard**, enable **Track application openings** to collect statistics. You can also show or hide each section and set separate limits for recent and most-opened apps (1–20, default 5). Hiding a section does not change collection.

Each newly observed window counts once, including windows opened outside the dashboard on other workspaces. Existing windows at startup, reconnect or tracking enablement are ignored. Moving or focusing a window, opening a browser tab, and activating an existing instance do not count. The dashboard matches desktop IDs and `StartupWMClass` aliases, skipping unknown or ambiguous matches.

Turning tracking off stops collection but keeps saved statistics. In plugin settings, type `RESET` in **Reset statistics** to permanently clear opening counts and timestamps without changing pins, layout or tracking preferences. After the confirmation notification, empty the field so you can use it again. Leaving `RESET` in place does not repeat the reset on restart or other settings changes.

The service stores layout, style, app sort order, maximize and global, monitor and workspace grouping preferences, ordered pins, and per-app counts and last-opened timestamps locally in `profile.json` under `noctalia.pluginDataDir()` (normally `~/.local/state/noctalia/plugins/data/cesar/empty-workspace-dashboard/`). It does not save window IDs, titles, URLs or an event history.

## Optional middle-click support

The right-click menu works without a patch. Stock Noctalia v5.7.0 and the keyboard-only patch do not expose middle-click on `ui.button`. The optional [Noctalia patch](patches/noctalia-button-middle-click.patch) adds the callback and a capability flag. It targets the custom Noctalia checkout at `53032288d`, not the plugin. Skip it if the host already exposes `noctalia.layer.supportsButtonMiddleClick`. From this plugin repository’s root, set `NOCTALIA_SRC` to that checkout, then run:

```sh
patch="$PWD/empty-workspace-dashboard/patches/noctalia-button-middle-click.patch"
git -C "$NOCTALIA_SRC" apply --check "$patch" && git -C "$NOCTALIA_SRC" apply "$patch"
```

For **whole-icon dragging with middle-click**, the [drag-source patch](patches/noctalia-drag-source-middle-click.patch) extends the button patch on custom `c7af9bc84`. Skip this step if `noctalia.layer.supportsDragSourceMiddleClick` is already available.

```sh
patch="$PWD/empty-workspace-dashboard/patches/noctalia-drag-source-middle-click.patch"
git -C "$NOCTALIA_SRC" apply --check "$patch" && git -C "$NOCTALIA_SRC" apply "$patch"
```

Rebuild Noctalia and run the patched shell to enable the shortcut. The plugin installer does not patch, install or restart Noctalia.

## Known limitations

- Niri does not report the usable area in its event stream. The dashboard estimates it from logical output dimensions and mapped Noctalia bars, including their configured edge margins. Auto-hidden bars, docks and other applications’ reserved areas can leave gaps or cause clipping. If the layer query fails at startup, sizing falls back to the full logical output and editor detection waits for a successful query.
- The compositor’s overview or a Noctalia panel can leave the dashboard unfocused after dismissal. Switching to another empty workspace restores focus.
- Reconnecting an output can leave the dashboard on the wrong monitor. Reloading the plugin and switching workspaces can restore targeting.
- GIO can report a successful launch even if an app exits immediately or activates a window elsewhere. Only workspace occupancy hides the dashboard. Repeated launches are suppressed while the helper runs and for one second after success.
