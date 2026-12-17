"""Discover and launch desktop entries for the Noctalia dashboard."""

import json
import sys

from gi.repository import Gio, GioUnix, GLib


def catalog():
    entries = {}
    for app in Gio.AppInfo.get_all():
        desktop_id = app.get_id()
        if not desktop_id or desktop_id in entries or not app.should_show():
            continue
        icon = app.get_icon()
        if isinstance(icon, Gio.ThemedIcon):
            icon_name = icon.get_names()[0]
        elif isinstance(icon, Gio.FileIcon):
            icon_name = icon.get_file().get_path()
        else:
            icon_name = None
        entries[desktop_id] = {
            "id": desktop_id,
            "name": app.get_display_name(),
            "wmClass": app.get_startup_wm_class() or "",
            "icon": icon_name or desktop_id.removesuffix(".desktop"),
        }
    return sorted(entries.values(), key=lambda app: (app["name"].casefold(), app["id"]))


def launch(app, new_window=False):
    """Request a new window when asked, otherwise use normal desktop activation."""
    if new_window:
        # Match desktop action IDs, never translated labels or private-window actions.
        actions = {key.casefold().replace("-", "").replace("_", ""): key for key in app.list_actions()}
        action = actions.get("newwindow") or actions.get("newinstance")
        if action:
            app.launch_action(action, None)
            return
    if not app.launch([], None):
        sys.exit("Launch failed")


if __name__ == "__main__":
    if sys.argv[1:] == ["list"]:
        print(json.dumps(catalog(), ensure_ascii=False))
    elif len(sys.argv) == 3 and sys.argv[1] in ("launch", "new-window"):
        try:
            app = GioUnix.DesktopAppInfo.new(sys.argv[2])
        except TypeError:  # PyGObject raises when the desktop entry no longer exists.
            sys.exit("Desktop entry unavailable")
        if not app.should_show():
            sys.exit("Desktop entry unavailable")
        try:
            launch(app, new_window=sys.argv[1] == "new-window")
        except GLib.Error as error:
            sys.exit(error.message)
    else:
        sys.exit("Usage: apps.py list | launch DESKTOP_ID | new-window DESKTOP_ID")
