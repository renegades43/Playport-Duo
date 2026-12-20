# SPDX-License-Identifier: GPL-3.0-or-later
import os
from pathlib import Path
import plistlib
import runpy
import subprocess
import tempfile
import unittest
import zipfile

import assemble


class FeedTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.ipa = self.root / "test.ipa"

    def make(self, bundle=assemble.BUNDLE, helper=True, signed=False):
        with zipfile.ZipFile(self.ipa, "w") as z:
            for prefix, suffix in [(assemble.APP, ""), (assemble.JIT, ".PlayportJIT")]:
                if suffix and not helper:
                    continue
                z.writestr(prefix + "Info.plist", plistlib.dumps(dict(CFBundleIdentifier=bundle + suffix,
                           CFBundleShortVersionString="0.5.0", CFBundleVersion="1",
                           CFBundleExecutable="Game", MinimumOSVersion="26.0")))
                z.writestr(prefix + "Game", b"data")
            z.writestr(assemble.APP + "Licenses/license", b"docs")
            z.writestr(assemble.APP + "games.json", b'{"games":[1]}')
            z.writestr(assemble.JIT + "playport-universal.js", b"data")
            if signed:
                z.writestr(assemble.APP + "embedded.mobileprovision", b"example")

    def test_duo_patch_tracks_upstream(self):
        version = runpy.run_path("build/duo/version.py")["duo_version"]
        self.assertEqual(version("0.5.0"), "0.5.12")
        self.assertEqual(version("0.5.1"), "0.5.13")
        self.assertEqual(version("0.6.0"), "0.6.0")

    def test_feed(self):
        self.make()
        app = assemble.listing(self.ipa, "0.5.0", "a"*40)["apps"][0]
        item = app["versions"][0]
        self.assertEqual(item["size"], self.ipa.stat().st_size)
        self.assertEqual(item["downloadURL"], app["downloadURL"])
        self.assertIn("/releases/download/duo-0.5.0/Playport-Duo.ipa", item["downloadURL"])
        self.assertEqual(app["bundleIdentifier"], assemble.BUNDLE)

    def test_reject_wrong_package(self):
        for options in [dict(bundle="wrong"), dict(helper=False), dict(signed=True)]:
            self.make(**options)
            with self.assertRaises((ValueError, KeyError)):
                assemble.listing(self.ipa, "0.5.0", "b"*40)
        self.make()
        with self.assertRaises(ValueError):
            assemble.listing(self.ipa, "0.6.0", "b"*40)

    def test_companion_handoff(self):
        source = Path("build/duo/loop/DuoLoop.swift").read_text()
        client = Path("app/Sources/S1Probe/LocalDevVPN.swift").read_text()
        info = plistlib.loads(Path("app/Info.plist").read_bytes())
        self.assertEqual(set(info["LSApplicationQueriesSchemes"]), {"duoloop", "localdevvpn"})
        self.assertIn('url.scheme == "duoloop"', source)
        routes = Path("app/PlayportKit/Sources/PlayportKit/SetupChecklist.swift").read_text()
        self.assertIn('case duoLoop = "duoloop"', routes)
        self.assertIn('case localDevVPN = "localdevvpn"', routes)
        self.assertIn("await preferred.open(stopping: stopping)", client)
        self.assertNotIn("apps.apple.com", client)
        self.assertNotIn("apps.apple.com", routes)
        self.assertIn('scheme=playport', source)
        self.assertIn('scheme=playport', routes)
        info = plistlib.loads(Path("app/Info.plist").read_bytes())
        self.assertTrue(any("playport" in row["CFBundleURLSchemes"] for row in info["CFBundleURLTypes"]))
        self.assertIn("_remotepairing._tcp", info["NSBonjourServices"])

    def test_loop_package(self):
        for problem in ("", "profile", "extension", "scheme", "version"):
            with zipfile.ZipFile(self.ipa, "w") as z:
                root = "Payload/DuoLoop.app/"
                for suffix, folder in [("", root), (".TunnelProv", root + "PlugIns/TunnelProv.appex/")]:
                    bundle = assemble.LOOP + suffix
                    if problem == "extension" and suffix:
                        bundle += "invalid"
                    info = dict(CFBundleIdentifier=bundle, CFBundleExecutable="binary",
                                CFBundleShortVersionString="0" if problem == "version" and suffix else "1.0.0",
                                CFBundleVersion="1", MinimumOSVersion="15.0", CFBundleDisplayName="Duo Loop",
                                CFBundleURLTypes=[dict(CFBundleURLSchemes=["other" if problem == "scheme" else "duoloop"])],
                                NSExtension=dict(NSExtensionPointIdentifier="com.apple.networkextension.packet-tunnel"))
                    z.writestr(folder + "Info.plist", plistlib.dumps(info))
                    z.writestr(folder + "binary", b"data")
                z.writestr(root+"DuoLoopLicense.txt", b"StosVPN License")
                if problem == "profile":
                    z.writestr(root+"embedded.mobileprovision", b"profile")
            if problem:
                with self.assertRaises(ValueError):
                    assemble.loop_listing(self.ipa, "0.5.3", "a"*40)
            else:
                item = assemble.loop_listing(self.ipa, "0.5.3", "a"*40)
                self.assertEqual(item["version"], "1.0.0")
                self.assertTrue(item["downloadURL"].endswith("/duo-0.5.3/DuoLoop.ipa"))
                self.assertEqual(item["downloadURL"], item["versions"][0]["downloadURL"])

    def test_no_repeat_or_downgrade(self):
        gh = self.root / "gh"
        gh.write_text('#!/bin/bash\nif [[ "$2" == */latest ]]; then echo "$TAG"; else echo duo-0.10.0; fi\n')
        gh.chmod(0o755)
        for tag in ["v0.10.0", "v0.9.0", "v0.11.0-beta"]:
            env = dict(PATH=str(self.root)+":"+os.environ["PATH"], RUNNER_TEMP=str(self.root),
                       GITHUB_SHA="a"*40, GITHUB_REPOSITORY=assemble.REPO, TAG=tag,
                       GITHUB_REF="refs/heads/main", GITHUB_STEP_SUMMARY=str(self.root/"summary"))
            result = subprocess.run(["bash", str(Path(__file__).with_name("prepare.sh"))], env=env, capture_output=True)
            self.assertEqual(result.returncode, 1 if "beta" in tag else 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
