"""Seed the optional blue layout once, keeping existing DMS state intact."""

import json
import os
from pathlib import Path


def create(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        with path.open("x", encoding="utf-8") as stream:
            json.dump(data, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
    except FileExistsError:
        return False
    return True


def main():
    templates = Path(__file__).resolve().parents[1] / "templates"
    config = Path.home() / ".config/dms"
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    settings = json.loads((templates / "dms-settings.json").read_text())
    settings.update(json.loads((templates / "dms-blue-layout.json").read_text()))
    settings["customThemeFile"] = str(config / "custom-palette.json")
    if create(config / "settings.json", settings):
        create(state / "dms/session.json", {"isLightMode": True})


if __name__ == "__main__":
    main()
