from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import Mock, patch


class OverlayTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        script = Path(__file__).resolve().parents[1] / "dotfiles/bin/dot-local/bin/update-dms-overlay"
        self.env = runpy.run_path(str(script))["main"].__globals__
        self.env.update(ROOT=self.root, HOME=self.root, DATA=self.root / ".local/share",
                        STATE=self.root / "state", CONF=self.root / "config", DROP=self.root,
                        OVERRIDE=self.root / "override", session=Mock(), version=lambda: "v2.2.1")
        (self.root / "local-settings-layout.conf").write_text('Environment="DMS_SHELL_DIR=%h/.local/share/dms-local-layout"')
        self.current = self.root / ".local/share/dms-local-layout"
        self.current.mkdir(parents=True)
        (self.current / "shell.qml").write_text("original")

    def test_same_version_skips_download(self):
        self.env["fetch"] = Mock()
        with patch("sys.argv", ["update-dms-overlay"]):
            self.env["main"]()
        self.env["fetch"].assert_not_called()

    def test_successful_switch_preserves_original(self):
        candidate = self.root / "release-tmp12345678"
        candidate.mkdir()
        self.env.update(run=Mock(), read=Mock(side_effect=["123", "a", "OK", "123"]))
        with patch("time.sleep"):
            self.env["activate"](candidate, None)
        self.assertIn(candidate.name, (self.root / "override").read_text())
        self.assertEqual("original", (self.current / "shell.qml").read_text())

    def test_invalid_release(self):
        f = runpy.run_path(str(Path(__file__).resolve().parents[1] / "dotfiles/bin/dot-local/bin/update-dms-overlay"))["version"]
        f.__globals__["read"] = lambda *_: "dms v2.3.0-beta"
        with self.assertRaises(ValueError):
            f()

    def test_failed_start_reverts_override(self):
        candidate = self.root / "release-tmp12345678"
        candidate.mkdir()
        old = self.root / "release-tmpabcdefgh"
        old.mkdir()
        (self.root / "config/dms").mkdir(parents=True)
        (self.root / "config/dms/settings.json").write_text("{}")
        self.env.update(run=Mock(), read=Mock(side_effect=["123", "a", "ReferenceError: broken",
                                                        "124", "b", "OK", "124"]))
        with patch("time.sleep"), self.assertRaises(ValueError):
            self.env["activate"](candidate, old)
        self.assertIn(old.name, (self.root / "override").read_text())
        self.assertTrue(old.exists())
        self.assertFalse(candidate.exists())
        self.assertEqual("{}", (self.root / "backup/settings.json").read_text())

    def test_failed_patch_leaves_profile_untouched(self):
        self.env.update(version=lambda: "v2.3.0", fetch=Mock(),
                        build=Mock(side_effect=ValueError("conflict")), switch=Mock())
        with patch("sys.argv", ["update-dms-overlay"]), self.assertRaises(ValueError):
            self.env["main"]()
        self.env["switch"].assert_not_called()
        self.assertEqual("original", (self.current / "shell.qml").read_text())


if __name__ == "__main__":
    unittest.main()
