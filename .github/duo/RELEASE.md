Community build of [Playport](https://github.com/playportdev/playport) for both Duo displays with touch controls, controller switching and offline compatibility reports.

### Folded layout and game debugging

Settings and game options use the width of the cover screen. Launch errors wrap and scroll above the buttons.

Built-in JIT checks that the debugging service responds before starting a game. If it times out with a VPN route active, use **Restart LocalDevVPN** in the setup sheet or Settings → Setup check. This turns LocalDevVPN off and back on without replacing your pairing. Keep Playport in front when you return.

### Display controls

Tap the game with three fingers or hold Home on a controller, then choose **Display**. Fit keeps the picture proportional. Fill crops the edges. Stretch lets you set width and height separately. Zoom removes extra borders inside the game image. Reset returns to Fit at 100%. Each game saves its own settings under Options → Graphics.

Duo 0.5.2 is based on Playport 0.5.0. During the 0.5 series the Duo patch number is two higher than the corresponding upstream release.

### Feather

Add this URL once in Feather under Sources.

https://github.com/renegades43/Playport-Duo/releases/latest/download/source.json

Sign **Playport-Duo.ipa** on the phone using your own development certificate. Keep the same app identifier and signing team, the PlayportJIT extension and the increased memory limit. Install over your existing Duo app. Back up important saves first.

### Source and rebuilding

The unsigned IPA includes notices in Licenses. The corresponding source is supplied in parts with this release. Use **Playport-Duo-source.tar.gz** at the revision in REVISION.txt for the app, build scripts, patches and pins. Use the attached upstream source tar for the matching third-party dependencies, plus any extra component archives listed in SOURCE.txt. The Duo source replaces the upstream app and patches. SHA256SUMS covers the assets.

For a modified build, check out that revision in your own fork, make your changes and run **Playport Duo IPA** from Actions. See build/duo, app/Xcode and docs/DISTRIBUTION.md in the source for the runtime, relinking and packaging steps. Signing credentials stay on your device. This fork is independent of the original developers.
