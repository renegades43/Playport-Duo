# SPDX-License-Identifier: GPL-3.0-or-later
"""Build a Feather listing from the actual unsigned IPA and verify its source inputs."""
import datetime
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import runpy
import shutil
import subprocess
import tarfile
import zipfile

REPO = "renegades43/Playport-Duo"
BUNDLE = "io.github.renegades43.playportduo"
APP = "Payload/S1Probe.app/"
JIT = APP + "PlugIns/PlayportJIT.appex/"
URL = "https://github.com/" + REPO


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def listing(ipa, version, revision):
    with zipfile.ZipFile(ipa) as z:
        require(not z.testzip(), "IPA integrity")
        app = plistlib.loads(z.read(APP + "Info.plist"))
        jit = plistlib.loads(z.read(JIT + "Info.plist"))
        for info, bundle, prefix in [(app, BUNDLE, APP), (jit, BUNDLE + ".PlayportJIT", JIT)]:
            require(info["CFBundleIdentifier"] == bundle, "Bundle ID changed")
            require(info["CFBundleShortVersionString"] == version, "Version differs from release")
            require(info["CFBundleVersion"] == app["CFBundleVersion"], "Extension build mismatch")
            require(z.getinfo(prefix + info["CFBundleExecutable"]).file_size > 0, "Missing executable")
        require(not any(n.endswith((".mobileprovision", ".p12", ".pfx")) for n in z.namelist()), "Signing data")
        require(any(n.startswith(APP + "Licenses/") and not n.endswith("/") for n in z.namelist()), "Notices")
        require(z.getinfo(JIT + "playport-universal.js").file_size, "Missing helper")
        require(json.loads(z.read(APP + "games.json"))["games"], "Missing compatibility reports")
    icon = f"https://raw.githubusercontent.com/{REPO}/{revision}/app/Icon/AppIcon.png"
    date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    url = f"{URL}/releases/download/duo-{version}/Playport-Duo.ipa"
    item = dict(version=version, date=date, size=ipa.stat().st_size, downloadURL=url,
                buildVersion=app["CFBundleVersion"], minOSVersion=app["MinimumOSVersion"],
                localizedDescription=f"Playport Duo {version} · After a game on cellular, choose Retry if Playport can’t restart by itself. The setup checklist now covers what JIT needs on Wi-Fi and cellular, with an optional Madeira JIT shortcut step. The Witcher 3 (DX11) uses a phone-friendly resolution and restores its saved display settings when you quit.")
    game = dict(name="Playport Duo", bundleIdentifier=BUNDLE, developerName="Playport contributors & renegades43",
                iconURL=icon, subtitle="PC games on iPhone and Duo", tintColor="F5B544",
                localizedDescription="Community fork with touch and controller support, adaptive layouts and offline compatibility reports. Keep the JIT extension when signing.",
                versions=[item], version=version, versionDate=date, size=item["size"], downloadURL=url,
                versionDescription=item["localizedDescription"], screenshotURLs=[], appPermissions={})
    return dict(name="Playport Duo", identifier=BUNDLE + ".source", website=URL, iconURL=icon, apps=[game], news=[])


LOOP = "io.github.renegades43.duoloop"


def loop_listing(ipa, version, revision):
    root = "Payload/DuoLoop.app/"
    tunnel = root + "PlugIns/TunnelProv.appex/"
    with zipfile.ZipFile(ipa) as z:
        require(not z.testzip(), "Duo Loop integrity")
        require(not any(n.lower().endswith((".mobileprovision", ".p12", ".pfx", ".key", ".pem"))
                        for n in z.namelist()), "Unexpected signing material")
        require(b"StosVPN License" in z.read(root + "DuoLoopLicense.txt"), "Missing VPN license")
        app = plistlib.loads(z.read(root + "Info.plist"))
        ext = plistlib.loads(z.read(tunnel + "Info.plist"))
        for info, path, bundle in [(app, root, LOOP), (ext, tunnel, LOOP + ".TunnelProv")]:
            require(info["CFBundleIdentifier"] == bundle, "Unexpected VPN ID")
            require(info["CFBundleShortVersionString"] == "1.0.0" and
                    info["CFBundleVersion"] == app["CFBundleVersion"], "VPN version mismatch")
            require(z.getinfo(path + info["CFBundleExecutable"]).file_size > 0, "Missing VPN executable")
        require(app["CFBundleDisplayName"] == "Duo Loop" and
                app["CFBundleURLTypes"][0]["CFBundleURLSchemes"] == ["duoloop"], "VPN handoff mismatch")
        require(ext["NSExtension"]["NSExtensionPointIdentifier"] ==
                "com.apple.networkextension.packet-tunnel", "Missing packet tunnel")
    date = "2026-12-17T00:00:00Z"
    url = f"{URL}/releases/download/duo-{version}/DuoLoop.ipa"
    about = ("Independent local tunnel based on jkcoxson/LocalDevVPN and StosVPN by the SideStore Team. "
             "Keep TunnelProv and VPN permissions when signing. In Playport select Duo Loop under Settings → Setup check → VPN app.")
    item = dict(version=app["CFBundleShortVersionString"], date=date, size=ipa.stat().st_size,
                downloadURL=url, buildVersion=app["CFBundleVersion"], minOSVersion=app["MinimumOSVersion"],
                localizedDescription=about)
    return dict(name="Duo Loop", bundleIdentifier=LOOP, developerName="renegades43",
                iconURL=f"https://raw.githubusercontent.com/{REPO}/{revision}/build/duo/loop/icon.png",
                subtitle="Local tunnel for Playport", tintColor="38E0D9", localizedDescription=about,
                versions=[item], version=item["version"], versionDate=date, size=item["size"],
                downloadURL=url, versionDescription=about, screenshotURLs=[], appPermissions={})


def sources(dist, version, revision, official):
    # The official release supplies the pinned third-party source. Always replace
    # the app and patches with the Duo revision and pack any additional git trees.
    archive = Path(f"Playport-{version}-source.tar")
    sums = {name: sha for sha, name in (line.split() for line in Path("SHA256SUMS").read_text().splitlines())}
    require(digest(archive) == sums[archive.name], "Upstream source checksum")
    with tarfile.open(archive) as tar:
        manifest = json.load(tar.extractfile(archive.stem + "/SOURCE-MANIFEST.json"))
    release_source = manifest["playport"]
    print(f"Official tag {official}, release sources {release_source}, Duo {revision}", flush=True)
    require(manifest["status"] == "complete" and re.fullmatch("[0-9a-f]{40}", release_source), "Upstream source manifest")
    # Playport refreshed its 0.5.0 assets after the tag. Verify the actual
    # source is between the tag and the Duo build, with identical shared pins.
    subprocess.run(["git", "merge-base", "--is-ancestor", official, release_source], check=True)
    subprocess.run(["git", "merge-base", "--is-ancestor", release_source, revision], check=True)
    official = release_source
    def read(sha, file):
        return subprocess.check_output(["git", "show", sha + ":" + file])
    pack = runpy.run_path("build/source-bundle.py")
    pins = pack["parse_pins"](read(revision, "pins.lock").decode())
    catalog = json.loads(read(revision, "build/source-bundle.json"))
    raw_catalog = read(official, "build/source-bundle.json")
    require(hashlib.sha256(raw_catalog).hexdigest() == manifest["catalog_sha256"], "Upstream source catalog")
    original = json.loads(raw_catalog)
    for key in ["files", "crates", "run_files"]:
        require(catalog[key] == original[key], "Review source changes in " + key)
    require(not catalog["missing"], "Source omissions")
    for name, pin in pack["parse_pins"](read(official, "pins.lock").decode()).items():
        require(pins.get(name) == pin, "Different dependency: " + name)
    require(read(revision, "build/gstreamer-notices.sources.json") ==
            read(official, "build/gstreamer-notices.sources.json"), "GStreamer inputs differ")
    included = {entry["name"]: entry["commit"] for entry in manifest["git"]}
    notes = [f"Duo app, build scripts and patches: Playport-Duo-source.tar.gz ({revision})",
             f"Shared dependencies: {archive.name} ({official}). Replace its Playport tree with Duo.",
             "The generated Wine configuration in that archive belongs to upstream. Rebuild it with build/stages/unix.sh.",
             "Additional dependency sources:"]
    for entry in catalog["git"]:
        if entry["pin"] == "superproject":
            continue
        pin = pins[entry["pin"]]
        commit = entry.get("commit", pin["value"])
        if included.get(entry["name"]) == commit:
            continue
        require(entry["name"] in {"xgameruntime", "nghttp2"}, "Review missing dependency")
        dest = dist / f"{entry['name']}-{commit[:10]}.tar.gz"
        pack["Packer"](pack["Objects"](Path(".work/source-cache"), False, print)).component(
            entry, commit, pin["url"], [], dest)
        notes.append(f"{dest.name} ({commit})")
    shutil.move(archive, dist / archive.name)
    (dist / "SOURCE.txt").write_text("\n".join(notes) + "\n")


def main():
    version, revision, official = (os.environ[k] for k in ("VERSION", "REVISION", "OFFICIAL"))
    dist = Path("dist")
    dist.mkdir()
    files = Path("built")
    require((files / "REVISION.txt").read_text().strip() == revision, "Wrong build revision")
    ipa = files / "Playport-Duo-unsigned.ipa"
    source = files / "Playport-Duo-source.tar.gz"
    sums = {name: sha for sha, name in (line.split() for line in (files / "SHA256SUMS").read_text().splitlines())}
    require(digest(ipa) == sums[ipa.name] and digest(source) == sums[source.name], "Build checksum")
    with tarfile.open(source) as tar:
        require(tar.pax_headers.get("comment") == revision, "Wrong source revision")
    data = listing(ipa, version, revision)
    loop, loop_source = files / "DuoLoop.ipa", files / "DuoLoop-source.tar.gz"
    for path in [loop, loop_source]:
        require(digest(path) == sums[path.name], "Companion checksum")
        shutil.copyfile(path, dist / path.name)
    with tarfile.open(loop_source) as tar:
        require(tar.extractfile("DuoLoop/BASE_REVISION.txt").read().strip() ==
                b"888923552b94d112f2779cce50f45a94c6ebdcc2", "Wrong VPN source")
        require(tar.extractfile("DuoLoop/LocalDevVPN/LocalDevVPNApp.swift").read() ==
                Path("build/duo/loop/DuoLoop.swift").read_bytes(), "Wrong companion app")
        with zipfile.ZipFile(loop) as z:
            require(tar.extractfile("DuoLoop/LocalDevVPN/DuoLoopLicense.txt").read() ==
                    z.read("Payload/DuoLoop.app/DuoLoopLicense.txt"), "Companion notices differ")
    data["apps"].append(loop_listing(loop, version, revision))
    (dist / "source.json").write_text(json.dumps(data, indent=2) + "\n")
    shutil.copyfile(ipa, dist / "Playport-Duo.ipa")
    for file in [source, files / "REVISION.txt", files / "Playport-Duo.entitlements"]:
        shutil.copyfile(file, dist / file.name)
    sources(dist, os.environ["UPSTREAM_VERSION"], revision, official)
    checks = "".join(f"{digest(f)}  {f.name}\n" for f in sorted(dist.iterdir()))
    (dist / "SHA256SUMS").write_text(checks)
    print(checks)


if __name__ == "__main__":
    main()
