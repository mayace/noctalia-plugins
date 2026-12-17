# Launcher layouts

A **layout** determines what occupies the workspace and how users navigate it. A **style** changes the appearance of the same layout. A **component** is a reusable part, such as a pin button or result list. See [Architecture](ARCHITECTURE.md) for the implementation map.

| Layout | Main task | Status |
| --- | --- | --- |
| Compact | Find an app by typing | Available, default |
| Dashboard | Browse apps and windows together | Available |
| Launchpad | Browse a spacious application grid | Available |
| Overview | Switch between open windows | Planned |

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

One scrolling list. Typing replaces the sections with fuzzy matches. Compact also serves as the fallback when Dashboard or Launchpad has less than 856 × 616 usable logical pixels. This does not change the saved preference.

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

             [ Pinned app dock ]
```

The macOS-inspired grid uses large labeled icons, centered search and a pinned dock. Usage rankings are sort choices rather than separate cards. Search filters only the grid. The dock pages long lists and disappears with the launcher. It shows pins, not running windows; use Dashboard for window actions. Launchpad shares Dashboard’s sort order, maximize setting and style, but not its icon-only option.

## Overview — windows first (planned)

```text
         [ Search… ]   [ Windows | Apps ]
     [ Window on WS 1 ] [ Window on WS 2 ]
     [ Window on WS 3 ] [ Window on WS 4 ]
               [ Pinned app dock ]
```

Adapt GNOME Activities to an empty workspace: prioritize windows on other workspaces and monitors. Fall back to Apps if windows are disabled or none are open. Preserve the query when switching views. Keep previews opt-in and use icons when snapshots are unavailable.

## Styles and window options

Dashboard supports **Glass** (translucent cards), **Outline** (framed headings), **Minimal** (separators) and **Terminal** (square frames and bracketed headings). Compact keeps its own appearance.

The **Open windows** section has separate choices for arrangement (Flat, Workspace, Output columns, Output rows), card appearance and grouping by application. These are not launcher layouts. In particular, the Compact window style does not switch to the Compact launcher.
