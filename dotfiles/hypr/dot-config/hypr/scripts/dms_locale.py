import json
import os
import re
import sys
from functools import lru_cache
from pathlib import Path

STATE_HOME = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
DATA_HOME = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
SESSION_FILE = STATE_HOME / "dms/session.json"
SHELL_DIR = Path(os.environ.get("DMS_SHELL_DIR") or DATA_HOME / "dms-local-layout")

def read_json(path):
    try:
        value = json.loads(path.read_text())
    except (OSError, ValueError):
        return {}
    return value if isinstance(value, dict) else {}

def language_tags():
    session_locale = read_json(SESSION_FILE).get("locale")
    if not isinstance(session_locale, str):
        session_locale = ""
    system_locale = next((os.environ[key] for key in ("LC_ALL", "LC_MESSAGES", "LANG") if os.environ.get(key)), "en")
    tag = (session_locale or system_locale).split(".", 1)[0].split("@", 1)[0]
    if not re.fullmatch(r"[A-Za-z]+(?:[-_][A-Za-z0-9]+)*", tag):
        return ()
    return tuple(dict.fromkeys((tag, tag.replace("_", "-"), re.split("[-_]", tag)[0])))

@lru_cache
def catalogue(path):
    groups = read_json(path)
    translations = {}
    for context, group in groups.items():
        if not isinstance(group, dict):
            continue
        for term, text in group.items():
            if isinstance(text, str) and text and (context == term or term not in translations):
                translations[term] = text
    return translations

def translate(term):
    tags = language_tags()
    for parent in (SHELL_DIR, SHELL_DIR / "DCommon"):
        for tag in tags:
            translation = catalogue(parent / "translations/poexports" / (tag + ".json")).get(term)
            if translation:
                return translation
    return term

if __name__ == "__main__":
    print(translate(sys.argv[1]))
