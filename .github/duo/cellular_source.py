# SPDX-License-Identifier: GPL-3.0-or-later
"""Prepare the dedicated Feather test feed from the verified cellular build."""
import json
from pathlib import Path
import shutil
import tarfile

from assemble import BUNDLE, URL, digest, listing, require

TAG = "duo-test-0.5.15.11-b17"
REVISION = "934022809b2b27417630e160f2784c98ca3866d0"
IPA = "Playport-Duo-0.5.15.11-Touch-b17.ipa"
SOURCE = "Playport-Duo-source.tar.gz"
HASH = "6b6ee6bafe123d969b50d8bb73a82523564e6f71db4477453079e96574a01a14"
SOURCE_HASH = "4be26150466141837a28c7b71c9e7bae130af076f52d94710ad52e08cc732560"
FEED = "https://raw.githubusercontent.com/renegades43/Playport-Duo/feather-test/source.json"
NOTES = ("Touch controls test · 0.5.15.11 build 17. New in BALL x PIT: in a fight, a finger on the lower half of the screen aims "
         "up the field, so you can aim from behind your character. Slide it left or right to aim flat, or touch beside the "
         "field. The game itself stops a little above level. The Move button is gone: use the game’s four-arrow icon in your "
         "base. Not tested on a phone yet. "
         "From build 16: in your base, touch a building, then tap Dismantle to take it apart. R and Dismantle show only there. "
         "From build 15: aiming a harvest no longer zooms the screen, and holding a finger after you launch speeds the harvest "
         "up. Flick a list to scroll it, and use two fingers to zoom. "
         "From build 13: shaders take less work to prepare, which should shorten the first-time stutter; the first launch of "
         "each game after that update may stutter more. Report a problem includes speed figures. "
         "From build 11: in BALL x PIT one tap picks, and holding a finger on an upgrade shows it first. Aiming doesn’t shoot "
         "by itself: turn Auto on. If you saved your own controls for this game, reset them to get the new buttons. "
         "From build 10: a fix for the short pause about every 30 seconds in The Witcher 3. "
         "From build 7: a fix for BALL x PIT crashing while it loads. In DirectX 9 to 11 games, objects are left out for a "
         "moment while their shader compiles, so some may appear late the first time you see them. The Witcher 3 (DX11) runs "
         "at 720p. "
         "From build 4: with Automatic Madeira JIT on, choose Retry if Playport can’t reconnect to the phone after a game. "
         "Choose Not now to keep data on and reopen Playport yourself. If service doesn’t return, check Cellular "
         "Data in Control Center. Report a problem includes the error codes of the latest restart.")

def feed(ipa):
    require(digest(ipa) == HASH, "Wrong cellular IPA")
    source = listing(ipa, "0.5.15.11", REVISION)
    app = source["apps"][0]
    item = app["versions"][0]
    require(item["buildVersion"] == "17" and app["bundleIdentifier"] == BUNDLE, "Wrong build")
    source.update(name="Playport Duo Test", identifier=BUNDLE + ".source.test",
                  website=f"{URL}/releases/tag/{TAG}")
    download = f"{URL}/releases/download/{TAG}/{IPA}"
    item.update(downloadURL=download, date="2026-12-28T05:04:01Z", localizedDescription=NOTES)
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
