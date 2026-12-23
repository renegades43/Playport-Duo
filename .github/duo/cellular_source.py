# SPDX-License-Identifier: GPL-3.0-or-later
"""Prepare the dedicated Feather test feed from the verified cellular build."""
import json
from pathlib import Path
import shutil
import tarfile

from assemble import BUNDLE, URL, digest, listing, require

TAG = "duo-test-0.5.15.2-b8"
REVISION = "abd6220121be7c20b6db4e1fd9dafe72ad779f31"
IPA = "Playport-Duo-0.5.15.2-Touch-b8.ipa"
SOURCE = "Playport-Duo-source.tar.gz"
HASH = "fb0a1918ee943a9ecdc354b2c509fab06f55f75710c10901beb854f65f80a383"
SOURCE_HASH = "0ca81862b91457895a9c3ba2857dd4c2242212041ed9d163467e68cbe04e914d"
FEED = "https://raw.githubusercontent.com/renegades43/Playport-Duo/feather-test/source.json"
NOTES = ("Touch controls test · 0.5.15.2 build 8. New: BALL x PIT has its own touch controls, with nothing to set up. "
         "Hold the phone sideways. Your left thumb moves, touching anywhere else aims and shoots there, and a tap picks menus "
         "and upgrades. Auto switches auto-fire, + and − change the speed. If you already chose controls for this game, tap "
         "with three fingers, then Controls, then Aim. Other games can use the same layout, Move & aim. "
         "Not tested on a phone yet. "
         "From build 7: a fix for BALL x PIT crashing while it loads. It changes how games pause their own threads, so also "
         "check that Unity games don’t freeze. In DirectX 9 to 11 games, objects are left out for a moment while their shader "
         "compiles, so some may appear late the first time you see them. The Witcher 3 (DX11) runs at 720p. "
         "From build 4: with Automatic Madeira JIT on, choose Retry if Playport can’t reconnect to the phone after a game. "
         "Choose Not now to keep data on and reopen Playport yourself. If service doesn’t return, check Cellular "
         "Data in Control Center. Report a problem includes the error codes of the latest restart.")

def feed(ipa):
    require(digest(ipa) == HASH, "Wrong cellular IPA")
    source = listing(ipa, "0.5.15.2", REVISION)
    app = source["apps"][0]
    item = app["versions"][0]
    require(item["buildVersion"] == "8" and app["bundleIdentifier"] == BUNDLE, "Wrong build")
    source.update(name="Playport Duo Test", identifier=BUNDLE + ".source.test",
                  website=f"{URL}/releases/tag/{TAG}")
    download = f"{URL}/releases/download/{TAG}/{IPA}"
    item.update(downloadURL=download, date="2026-12-23T07:47:32Z", localizedDescription=NOTES)
    app.update(name="Playport Duo Test", versionDate=item["date"], downloadURL=download,
               buildVersion=item["buildVersion"], versionDescription=NOTES,
               localizedDescription="Test build for iPhone and Duo. Back up important saves. Sign with the same team and app ID and keep PlayportJIT. " + NOTES)
    return json.dumps(source, indent=2, ensure_ascii=False) + "\n"

def package():
    files, dist = Path("built"), Path("dist")
    require((files/"REVISION.txt").read_text().strip() == REVISION, "Wrong revision")
    require(digest(files/SOURCE) == SOURCE_HASH, "Wrong source")
    with tarfile.open(files/SOURCE) as archive:
        require(archive.pax_headers.get("comment") == REVISION, "Wrong source revision")
    dist.mkdir()
    for name in [SOURCE, "REVISION.txt", "Playport-Duo.entitlements"]:
        shutil.copyfile(files/name, dist/name)
    shutil.copyfile(files/"Playport-Duo-unsigned.ipa", dist/IPA)
    (dist/"source.json").write_text(feed(dist/IPA))
    # Third-party inputs are identical to the stable 0.5.14 runtime.
    (dist/"SOURCE.txt").write_text(
        f"Playport Duo source, build scripts and patches at {REVISION} are in {SOURCE}.\n"
        "Use the following shared dependencies from the same repository. Replace the upstream "
        "Playport tree with the Duo source. Rebuild Wine with build/stages/unix.sh.\n" +
        "".join(f"{URL}/releases/download/duo-0.5.14/{name}\n" for name in [
            "Playport-0.5.0-source.tar", "nghttp2-85e300c79f.tar.gz", "xgameruntime-ab2fac35b5.tar.gz", "SHA256SUMS"]))
    (dist/"SHA256SUMS").write_text("".join(f"{digest(f)}  {f.name}\n" for f in sorted(dist.iterdir())))
    Path("notes.md").write_text(
        "This unsigned test build updates Playport Duo in place. Keep your existing installation and back up important saves. "
        "Use the same signing team and app ID, keep the PlayportJIT extension and increased memory entitlement. "
        "Your existing Duo Loop can stay installed.\n\n" + NOTES + "\n\n"
        f"Add the [Playport Duo Test source]({FEED}) in Feather. The stable source is unchanged.\n\n"
        "The matching app source is attached. See SOURCE.txt for the shared dependency archives.\n")

if __name__ == "__main__":
    package()
