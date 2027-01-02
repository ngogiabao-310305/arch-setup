import os
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch

BIN = Path(__file__).resolve().parents[1] / "dotfiles/bin/dot-local/bin"


class DesktopDefaults(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.launch = runpy.run_path(str(BIN / "desktop-launch"))["launch"]
        self.env = self.launch.__globals__
        self.env["config"] = self.root

    def test_default_changes_without_restart(self):
        first, second = Mock(), Mock()
        with patch.object(self.env["Gio"].AppInfo, "get_default_for_type", side_effect=[first, second]) as query:
            self.launch("browser", [])
            self.launch("browser", [])
            query.assert_called_with("x-scheme-handler/https", True)
            for app in (first, second):
                app.launch.assert_called_once_with([], None)

    def test_missing_editor_falls_back(self):
        override = self.root / "arch-setup/editor.desktop-id"
        override.parent.mkdir()
        override.write_text("missing-example-editor.desktop")
        with patch.object(self.env["Gio"].AppInfo, "get_default_for_type") as query:
            self.launch("editor", [])
            query.assert_called_once_with("text/plain", False)
            query.return_value.launch.assert_called_once_with([], None)

    def test_folder(self):
        with patch.object(self.env["Gio"].AppInfo, "get_default_for_type") as query:
            self.launch("files", [])
            query.assert_called_once_with("inode/directory", False)
            files, _ = query.return_value.launch.call_args.args
            self.assertEqual(files[0].get_path(), str(Path.home()))

    def test_terminal_preserves_arguments(self):
        args = ["/usr/bin/bash", "/example path/script.sh", "arch", "--inside"]
        with patch("shutil.which", return_value="/bin/xdg-terminal-exec"), patch("os.execv", side_effect=SystemExit) as execute:
            with self.assertRaises(SystemExit):
                self.launch("terminal", args)
            execute.assert_called_once_with("/bin/xdg-terminal-exec", ["/bin/xdg-terminal-exec", *args])

    def test_source_cleanup(self):
        repo = self.root / "paru/clone/example"
        repo.mkdir(parents=True)
        for tool in ("paccache", "pgrep"):
            stub = self.root / tool
            stub.write_text("#!/bin/sh\nexit " + ("1" if tool == "pgrep" else "0"))
            stub.chmod(0o755)
        def git(*args):
            subprocess.run(["git", *args], cwd=repo, check=True, stdout=subprocess.DEVNULL)
        git("init", "-q")
        (repo / "PKGBUILD").write_text("exit 1")
        (repo / ".SRCINFO").write_text(
            "source = download.zip::https://example.org/file\n"
            "source = https://example.org/changed.zip\n"
            "source = https://example.org/link.zip\n"
            "source = https://example.org/tracked.zip\n"
            + "sha256sums = e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\n" * 4)
        (repo / "tracked.zip").touch()
        git("add", ".")
        git("-c", "user.name=Test", "-c", "user.email=test@example.org", "-c", "commit.gpgsign=false", "commit", "-qm", "fixture")
        (repo / "example.pkg.tar.zst").touch()
        (repo / "download.zip").touch()
        (repo / "other.zip").touch()
        (repo / "link.zip").symlink_to("other.zip")
        (repo / "changed.zip").write_text("user edits")
        env = dict(os.environ, XDG_CACHE_HOME=str(self.root), PATH=f"{self.root}:/usr/bin")
        for mode in ("--dry-run", "--apply"):
            subprocess.run(["bash", BIN / "clean-paru-cache", mode], check=True, env=env, capture_output=True)
            self.assertEqual((repo / "download.zip").exists(), mode == "--dry-run")
            for name in ("tracked.zip", "other.zip", "link.zip", "changed.zip"):
                self.assertTrue((repo / name).exists())
