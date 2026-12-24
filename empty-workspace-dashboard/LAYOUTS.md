# Launcher layouts

A **layout** determines what occupies the workspace and how users navigate it. A **style** changes the appearance of the same layout. A **component** is a reusable part, such as a pin button or result list. See [Architecture](ARCHITECTURE.md) for the implementation map.

| Layout | Main task | Status |
| --- | --- | --- |
| Compact | Find an app by typing | Available, default |
| Dashboard | Browse apps and windows together | Available |
| Launchpad | Browse a spacious application grid | Available |
| Overview | Switch windows, launch apps or open Desktop items | Available |

## Compact — search first

```text
Applications                    [controls]
[ Search applications…                   ]
Pinned
  App                                  Pin
Recently opened / Most opened / All apps
  App                                  Pin
[ Keyboard hints                         ]
```

One scrolling list. Typing replaces the sections with fuzzy matches. Compact also serves as the fallback when Dashboard, Launchpad or Overview has less than 856 × 616 usable logical pixels. This does not change the saved preference.

## Dashboard — everything in view

```text
[ Search applications and windows… ][controls]
[ Pinned                                     ]
[ Open windows                               ]
[ Recently opened     ][ Most opened         ]
[ All applications                           ]
[ Shortcuts                                  ]
```

The Windows 11-inspired layout filters sections in place. Hidden or unavailable sections generally collapse; window rows can be reserved. The panel can be centered or maximized. Help keeps section headings and replaces their contents with guidance.

## Launchpad — apps first

```text
               [ Search apps… ]

       App       App       App       App
       App       App       App       App
       App       App       App       App

        [ Pins • (2) | Running • • ]
```

The macOS-inspired grid uses large labeled icons and centered search. Usage rankings are sort choices rather than separate cards. Search filters only the grid. The dock merges visible pins with running apps across monitors, pages long lists and disappears with the launcher. Click a running icon to switch windows, or choose from its individual windows when a count appears. Right-click for New Window, pinning and window selection. Middle-click requests a new window on supported builds. Grid tiles still launch apps normally. Use Overview or Dashboard for moving or closing windows. Launchpad shares Dashboard’s sort order, maximize setting and style, but not its icon-only option.

## Overview — windows first

```text
                 [ Search… ]
         [ Windows | Apps | Desktop ]
         [ All (4)  WS 1 (2)  WS 2 (2) ]
     [ Window on WS 1 ] [ Window on WS 2 ]
     [ Window on WS 1 ] [ Window on WS 2 ]
           [ Pins • (2) | Running • ]
```

This GNOME Activities-inspired layout shows individual windows across workspaces and monitors. The grid targets three full rows by default, with scrolling for overflow. It adapts to the available height after navigation and the dock, reducing the target for small panels or sparse results. Set Overview visible rows to 0 for automatic sizing. Cards show a title, app and workspace, with monitor badges on multi-output setups. Optional previews fall back to app icons. Click or press Enter to focus, hover for the close button, or right-click for window actions. These float at the pointer on builds with `layer.openContextMenu` and replace the tabs otherwise. Supported destinations include the current empty workspace and other monitors’ active workspaces. Apps reuses Launchpad’s grid. Desktop shows a folders-first grid of XDG Desktop items with its own sort controls and an Open Desktop button. All three views share a query and dock. When no windows exist or window display is disabled, Windows falls back to Apps without overriding Desktop. A query or filter with no matches leaves Windows active. Monitor and workspace filters narrow only the window grid. Their counts reflect the search across all workspaces. Capsules wrap monitor groups as units, with internal wrapping for oversized groups. Hierarchical shows just the selected monitor’s workspaces, expanding to all groups during a drag. Sidebar reserves a scrollable left column. The navigation button cycles arrangements without changing the search or scope. With Umbriel drag support enabled, workspace buttons also accept window drops.

## Styles and window options

Dashboard supports **Glass** (translucent cards), **Outline** (framed headings), **Minimal** (separators) and **Terminal** (square frames and bracketed headings). Compact keeps its own appearance.

The **Open windows** section has separate choices for arrangement (Flat, Workspace, Output columns, Output rows), card appearance and grouping by application. These are not launcher layouts. In particular, the Compact window style does not switch to the Compact launcher.
