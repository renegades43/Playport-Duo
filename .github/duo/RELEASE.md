Community build of [Playport](https://github.com/playportdev/playport) for both Duo displays with touch controls, controller switching and offline compatibility reports.

Add this URL once in Feather under Sources.

https://github.com/renegades43/Playport-Duo/releases/latest/download/source.json

Sign **Playport-Duo.ipa** on the phone using your own development certificate. Keep the same app identifier and signing team, the PlayportJIT extension and the increased memory limit. Install over your existing Duo app. Back up important saves first.

### Source and rebuilding

The unsigned IPA includes notices in Licenses. The corresponding source is supplied in parts with this release. Use **Playport-Duo-source.tar.gz** at the revision in REVISION.txt for the app, build scripts, patches and pins. Use the attached upstream source tar for the matching third-party dependencies, plus any extra component archives listed in SOURCE.txt. The Duo source replaces the upstream app and patches. SHA256SUMS covers the assets.

For a modified build, check out that revision in your own fork, make your changes and run **Playport Duo IPA** from Actions. See build/duo, app/Xcode and docs/DISTRIBUTION.md in the source for the runtime, relinking and packaging steps. Signing credentials stay on your device. This fork is independent of the original developers.
