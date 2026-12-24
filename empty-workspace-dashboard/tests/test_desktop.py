"""Run with /usr/bin/python3 -B empty-workspace-dashboard/tests/test_desktop.py."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import desktop


class DesktopTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / 'Bureau local'
        self.path.mkdir()
        self.root = desktop.Gio.File.new_for_path(str(self.path))

    def test_xdg_directory_and_disabled_home(self):
        home = self.path.parent
        env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home))
        for directory, expected in [('Bureau local', '{"items":[]}'), ('', '{"error":"disabled"}')]:
            (home / 'user-dirs.dirs').write_text(f'XDG_DESKTOP_DIR="$HOME/{directory}"\n')
            output = subprocess.check_output([sys.executable, desktop.__file__, 'list'], env=env, text=True)
            self.assertEqual(output.strip(), expected)

    def test_immediate_visible_items(self):
        folder = self.path / 'Folder'
        folder.mkdir()
        (folder / 'nested').touch()
        (self.path / '.hidden').touch()
        file = self.path / 'café #1 & 2.txt'
        file.write_text('test')
        items = {item['name']: item for item in desktop.listing(self.root)['items']}
        self.assertEqual(set(items), {folder.name, file.name})
        self.assertTrue(items[folder.name]['folder'])
        target = desktop.Gio.File.new_for_uri(items[file.name]['uri'])
        self.assertEqual(target.get_path(), str(file))
        self.assertEqual(items[file.name]['size'], 4)
        self.assertTrue(items[file.name]['type'])

    def test_missing_and_unreadable(self):
        self.path.rmdir()
        self.assertEqual(desktop.listing(self.root)['error'], 'missing')
        self.path.touch()
        self.assertEqual(desktop.listing(self.root)['error'], 'unreadable')

    @patch.object(desktop.Gio.AppInfo, 'launch_default_for_uri', return_value=True)
    def test_only_open_current_children_or_folder(self, launch):
        file = self.path / '-$(echo example).txt'
        file.touch()
        uri = desktop.Gio.File.new_for_path(str(file)).get_uri()
        self.assertTrue(desktop.open_item(self.root, uri))
        launch.assert_called_once_with(uri, None)
        file.unlink()
        launch.reset_mock()
        self.assertFalse(desktop.open_item(self.root, uri))
        self.assertFalse(desktop.open_item(self.root, self.path.parent.as_uri()))
        self.assertFalse(desktop.open_item(None))
        launch.assert_not_called()
        self.assertTrue(desktop.open_item(self.root))
        launch.assert_called_once_with(self.root.get_uri(), None)
        launch.side_effect = desktop.GLib.Error('No handler')
        with patch.object(desktop, 'desktop_dir', return_value=self.root):
            self.assertEqual(desktop.main(['open']), 1)


if __name__ == '__main__':
    unittest.main()
