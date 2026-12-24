"""List the XDG Desktop or open one of its immediate children with GIO."""

import json
import os
import sys

from gi.repository import Gio, GLib


ATTRIBUTES = (
    'standard::name,standard::display-name,standard::type,standard::is-hidden,'
    'standard::content-type,standard::icon,standard::size,time::modified'
)


def desktop_dir():
    """A Desktop mapped to HOME is disabled, not permission to list HOME."""
    path = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_DESKTOP)
    if not path or os.path.realpath(path) == os.path.realpath(GLib.get_home_dir()):
        return None
    return Gio.File.new_for_path(path)


def listing(root):
    """Return display metadata and opaque URI identities, never file contents."""
    if root is None:
        return {'error': 'disabled'}
    items = []
    try:
        entries = root.enumerate_children(ATTRIBUTES, Gio.FileQueryInfoFlags.NONE, None)
        try:
            while info := entries.next_file(None):
                if info.get_is_hidden():
                    continue
                icon = info.get_icon()
                items.append({
                    'uri': entries.get_child(info).get_uri(),
                    'name': info.get_display_name(),
                    'folder': info.get_file_type() == Gio.FileType.DIRECTORY,
                    'type': info.get_content_type() or '',
                    'icons': icon.get_names() if isinstance(icon, Gio.ThemedIcon) else [],
                    'size': info.get_size(),
                    'modified': info.get_attribute_uint64('time::modified'),
                })
        finally:
            entries.close(None)
    except GLib.Error as error:
        missing = error.matches(Gio.io_error_quark(), Gio.IOErrorEnum.NOT_FOUND)
        return {'error': 'missing' if missing else 'unreadable'}
    return {'items': items}


def open_item(root, uri=None):
    """Open the directory or a current child as data, never as a command."""
    if root is None:
        return False
    target = root
    if uri is not None:
        target = Gio.File.new_for_uri(uri)
        parent = target.get_parent()
        if not parent or not parent.equal(root):
            return False
    if target.query_file_type(Gio.FileQueryInfoFlags.NONE, None) not in (
        Gio.FileType.REGULAR, Gio.FileType.DIRECTORY
    ):
        return False
    return Gio.AppInfo.launch_default_for_uri(target.get_uri(), None)


def main(args):
    """Keep file names out of diagnostics on failure."""
    root = desktop_dir()
    if args == ['list']:
        print(json.dumps(listing(root), ensure_ascii=False, separators=(',', ':')))
        return 0
    if args[:1] == ['open'] and len(args) <= 2:
        try:
            return 0 if open_item(root, *args[1:]) else 1
        except GLib.Error:
            return 1
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
