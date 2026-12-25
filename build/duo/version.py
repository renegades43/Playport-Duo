# SPDX-License-Identifier: GPL-3.0-or-later
"""Fourteen Duo updates follow upstream 0.5.0. Keep room for its next patch."""
from pathlib import Path
import plistlib
import re
import sys


def duo_version(upstream):
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", upstream):
        raise ValueError(upstream)
    major, minor, patch = map(int, upstream.split("."))
    return f"0.5.{patch + 14}" if (major, minor) == (0, 5) else upstream


def stamp(app):
    files = [app / "Info.plist", app / "PlayportJIT-Info.plist"]
    key = "CFBundleShortVersionString"
    upstream = plistlib.loads(files[0].read_bytes())[key]
    # Feather compares only this string, so each test build needs its own, above stable's 0.5.15.
    version = "0.5.15.10"
    for path in files:
        data = plistlib.loads(path.read_bytes())
        if data[key] != upstream:
            raise ValueError("App and extension versions differ")
        data[key] = version
        data["CFBundleVersion"] = "16"  # Cellular test build
        path.write_bytes(plistlib.dumps(data, sort_keys=False))
    project = app / "Xcode/project.yml"
    before = f'MARKETING_VERSION: "{upstream}"'
    text = project.read_text()
    if text.count(before) != 1:
        raise ValueError("Unexpected Xcode version")
    text = text.replace('CURRENT_PROJECT_VERSION: "1"', 'CURRENT_PROJECT_VERSION: "16"')
    project.write_text(text.replace(before, f'MARKETING_VERSION: "{version}"'))
    return version


if __name__ == "__main__":
    print(stamp(Path("app")) if sys.argv[1] == "--stamp" else duo_version(sys.argv[1]))
