# SPDX-License-Identifier: GPL-3.0-or-later
"""Duo 0.5.1 adds display controls over upstream 0.5.0. Keep room for its next patch."""
from pathlib import Path
import plistlib
import re
import sys


def duo_version(upstream):
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", upstream):
        raise ValueError(upstream)
    major, minor, patch = map(int, upstream.split("."))
    return f"0.5.{patch + 1}" if (major, minor) == (0, 5) else upstream


def stamp(app):
    files = [app / "Info.plist", app / "PlayportJIT-Info.plist"]
    key = "CFBundleShortVersionString"
    upstream = plistlib.loads(files[0].read_bytes())[key]
    version = duo_version(upstream)
    for path in files:
        data = plistlib.loads(path.read_bytes())
        if data[key] != upstream:
            raise ValueError("App and extension versions differ")
        data[key] = version
        path.write_bytes(plistlib.dumps(data, sort_keys=False))
    project = app / "Xcode/project.yml"
    before = f'MARKETING_VERSION: "{upstream}"'
    text = project.read_text()
    if text.count(before) != 1:
        raise ValueError("Unexpected Xcode version")
    project.write_text(text.replace(before, f'MARKETING_VERSION: "{version}"'))
    return version


if __name__ == "__main__":
    print(stamp(Path("app")) if sys.argv[1] == "--stamp" else duo_version(sys.argv[1]))
