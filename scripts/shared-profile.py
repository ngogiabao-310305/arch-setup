"""Link shared code, seed writable defaults once, and record reversible changes."""
import json
import os
import shutil
import sys
import tempfile
from pathlib import Path

base = Path(__file__).resolve().parent.parent / "current"
home = Path("/etc/skel") if os.geteuid() == 0 else Path.home()
state = Path("/var/lib/arch-setup/skel") if os.geteuid() == 0 else home / ".local/state/arch-setup-profile"


def present(path):
    return path.exists() or path.is_symlink()


def restore(folder):
    for line in reversed((folder / "changes").read_text().splitlines()):
        rel, target = json.loads(line)
        dest = home / rel
        old = folder / "before" / rel
        if present(dest):
            if dest.is_symlink() and os.readlink(dest) == target:
                dest.unlink()
            else:
                saved = folder / "after" / rel
                saved.parent.mkdir(parents=True, exist_ok=True)
                dest.rename(saved)
        if present(old):
            old.rename(dest)
    (folder / "changes").rename(folder / "restored")


def install():
    files = {}
    for kind in ("defaults", "links"):
        root = base / kind
        for src in root.rglob("*"):
            if src.is_file():
                files[src.relative_to(root)] = src if kind == "links" else None
    files[Path(".config/systemd/user/hyprland-session.target.wants/dms.service")] = Path("/usr/lib/systemd/user/dms.service")
    files[Path(".config/systemd/user/hyprland-session.target.wants/arch-dms-update.timer")] = Path("../arch-dms-update.timer")
    folder = None
    for rel, src in files.items():
        dest = home / rel
        if present(dest):
            if src is None or (dest.is_symlink() and os.readlink(dest) == str(src)):
                continue
            if os.geteuid() == 0 or (dest.is_dir() and not dest.is_symlink()):
                raise SystemExit(f"Conflict: {dest}")
            if any(parent.is_symlink() for parent in dest.parents if parent != home):
                raise SystemExit(f"Linked parent: {dest}")
    try:
        for rel, src in files.items():
            dest = home / rel
            if present(dest) and (src is None or (dest.is_symlink() and os.readlink(dest) == str(src))):
                continue
            dest.parent.mkdir(parents=True, exist_ok=True)
            if folder is None:
                state.mkdir(parents=True, exist_ok=True)
                folder = Path(tempfile.mkdtemp(dir=state))
                print("Backup:", folder, flush=True)
            if present(dest):
                old = folder / "before" / rel
                old.parent.mkdir(parents=True, exist_ok=True)
                dest.rename(old)
            with (folder / "changes").open("a") as log:
                print(json.dumps([str(rel), str(src)]), file=log)
            if src is None:
                shutil.copyfile(base / "defaults" / rel, dest)
            else:
                dest.symlink_to(src)
    except Exception:
        if folder and (folder / "changes").exists():
            restore(folder)
        raise


if __name__ == "__main__":
    if sys.argv[1:] == ["--undo"]:
        latest = max(state.glob("*/changes"), key=lambda f: f.stat().st_mtime, default=None)
        if latest:
            restore(latest.parent)
    elif len(sys.argv) == 1:
        install()
    else:
        raise SystemExit("Expected no arguments or --undo")
