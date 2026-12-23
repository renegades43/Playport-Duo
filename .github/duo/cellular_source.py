# SPDX-License-Identifier: GPL-3.0-or-later
"""Prepare the dedicated Feather test feed from the verified cellular build."""
import json
from pathlib import Path
import shutil
import tarfile

from assemble import BUNDLE, URL, digest, listing, require

TAG = "duo-test-0.5.15.1-b7"
REVISION = "5ac08f3e12feae684ce4e967e9f0a4733396e820"
IPA = "Playport-Duo-0.5.15.1-Cellular-b7.ipa"
SOURCE = "Playport-Duo-source.tar.gz"
HASH = "7bedcd45bc3c7f7d716adb7d882dc5dd5bcf570e03ccaf82c57386a93f83e369"
SOURCE_HASH = "1815e983d8fd6f8770347c0ea706dd792c6eceb5e674094cfe56d0811c9cbe6d"
FEED = "https://raw.githubusercontent.com/renegades43/Playport-Duo/feather-test/source.json"
NOTES = ("Cellular JIT test · 0.5.15.1 build 7. New: a fix for BALL x PIT crashing while it loads. It changes how "
         "games pause their own threads, so also check that Unity games don’t freeze. In DirectX 9 to 11 games, objects "
         "are left out for a moment while their shader compiles, instead of freezing the picture, so some may appear late "
         "the first time you see them. The Witcher 3 (DX11) runs at 720p. Not tested on a phone yet. "
         "From build 4: with Automatic Madeira JIT on, choose Retry if Playport can’t reconnect to the phone after a game. "
         "Choose Not now to keep data on and reopen Playport yourself. If service doesn’t return, check Cellular "
         "Data in Control Center. Report a problem includes the error codes of the latest restart.")

def feed(ipa):
    require(digest(ipa) == HASH, "Wrong cellular IPA")
    source = listing(ipa, "0.5.15.1", REVISION)
    app = source["apps"][0]
    item = app["versions"][0]
    require(item["buildVersion"] == "7" and app["bundleIdentifier"] == BUNDLE, "Wrong build")
    source.update(name="Playport Duo Test", identifier=BUNDLE + ".source.test",
                  website=f"{URL}/releases/tag/{TAG}")
    download = f"{URL}/releases/download/{TAG}/{IPA}"
    item.update(downloadURL=download, date="2026-12-23T06:02:12Z", localizedDescription=NOTES)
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
