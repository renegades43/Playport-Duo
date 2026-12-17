"""Prepare an independently branded companion from the pinned Duo fork checkout."""
from pathlib import Path
import plistlib
import shutil

here = Path(__file__).resolve().parent
app = Path("LocalDevVPN")
project = Path("LocalDevVPN.xcodeproj/project.pbxproj")
project.write_text("".join(line for line in project.read_text().splitlines(True) if "AppIcon.icon" not in line))
config = Path("Build.xcconfig")
lines = dict(DEVELOPMENT_TEAM="", PRODUCT_BUNDLE_IDENTIFIER="io.github.renegades43.duoloop",
             ORG_IDENTIFIER="io.github.renegades43", MARKETING_VERSION="1.0.0")
config.write_text("".join(f"{key} = {lines[key]}\n" if key in lines else line
                          for line in config.read_text().splitlines(True) for key in [line.partition(" =")[0]]))
info = app / "Info.plist"
data = plistlib.loads(info.read_bytes())
data.update(CFBundleName="Duo Loop", CFBundleDisplayName="Duo Loop",
            CFBundleURLTypes=[dict(CFBundleURLName=lines["PRODUCT_BUNDLE_IDENTIFIER"], CFBundleURLSchemes=["duoloop"])])
info.write_bytes(plistlib.dumps(data))
icons = app / "Assets.xcassets/AppIcon.appiconset"
shutil.rmtree(icons)
icons.mkdir()
shutil.copyfile(here / "icon.png", icons / "DuoLoop.png")
(icons / "Contents.json").write_text('{"images":[{"filename":"DuoLoop.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}')
shutil.rmtree(app / "Assets.xcassets/AppIcon.brandassets")
shutil.rmtree("AppIcon.icon")
shutil.copyfile(here / "DuoLoop.swift", app / "LocalDevVPNApp.swift")
for p in (app / "Localization").glob("*/*.strings"):
    p.write_text(p.read_text().replace("LocalDevVPN", "Duo Loop"))
shortcuts = app / "VPNShortcuts.swift"
shortcuts.write_text(shortcuts.read_text().replace('"LocalDevVPN"', '"Duo Loop"').replace("toggles LocalDevVPN.", "toggles Duo Loop."))
main = app / "ContentView.swift"
s = main.read_text().replace('"LocalDevVPN"', '"Duo Loop"').replace("LocalDevVPN's Local Network Tunnel", "Duo Loop")
# Feather can rewrite the extension identifier when signing. Use its installed identifier.
s = s.replace('Bundle.main.bundleIdentifier!.appending(".TunnelProv")', '''if let path = Bundle.main.builtInPlugInsURL?.appendingPathComponent("TunnelProv.appex"),
           let id = Bundle(url: path)?.bundleIdentifier, let parent = Bundle.main.bundleIdentifier,
           id.hasPrefix(parent + ".") { return id }
        return Bundle.main.bundleIdentifier!.appending(".TunnelProv")''')
anchor = '                    if tunnelManager.tunnelStatus == .connected {\n                        ConnectionStatsView()'
assert s.count(anchor) == 1
main.write_text(s.replace(anchor, '                    TunnelCheck()\n' + anchor))
provider = Path("TunnelProv/PacketTunnelProvider.swift")
s = provider.read_text()
assert s.count("    func setPackets()") == 1
provider.write_text(s.replace("    func setPackets()", '''    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        guard messageData == Data("duo-check".utf8) else { completionHandler?(nil); return }
        completionHandler?(Data((tunnelIfaceIP + " → " + tunnelPeerIP).utf8))
    }

    func setPackets()'''))
notice = "Duo Loop is based on renegades43/LocalDevVPN, jkcoxson/LocalDevVPN and StosVPN by the SideStore Team.\n"
(app / "DuoLoopLicense.txt").write_text(notice + Path("LICENSE").read_text() + "\n" + Path("LICENSE-old").read_text())
Path("README.md").write_text(notice + "Independent build. See LICENSE and LICENSE-old.\n")
