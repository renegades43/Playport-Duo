Community build of [Playport](https://github.com/playportdev/playport) for both Duo displays with touch controls, controller switching and offline compatibility reports.

### Guided Madeira JIT setup on iOS 27

This optional setting uses [Madeira’s shortcut](https://www.icloud.com/shortcuts/0cd955d14dd240e3aa3fed5fa9248a37) and its [documented start and restore actions](https://github.com/willfaust/Madeira/blob/fbad430410b4075192166172447c859714726de9/docs/JIT.md). It pauses cellular data during built-in JIT setup. Wi-Fi launches use the normal flow. A persistent reset can still require Wi-Fi. This needs testing on a phone.

1. In **Settings → Setup check**, select **Built-in** and check **VPN app**. Tap **Set up Madeira JIT**.
2. Tap **Add Madeira JIT** and review the actions in Shortcuts. Add it under the name **Madeira JIT**, return to Playport and tap **I have the shortcut**. Skip the import if you already have it. [Backup shortcut file](https://github.com/willfaust/Madeira/raw/fbad430410b4075192166172447c859714726de9/app/Madeira/Madeira%20JIT.shortcut).
3. **Duo Loop only** · Tap **Edit Madeira JIT**. Replace the LocalDevVPN action under \`start\` with **Set VPN → Connect → Duo Loop** and the one under \`vpn-off\` with **Set VPN → Disconnect → Duo Loop**. Keep \`vpn-restore\` unchanged. Save and return to confirm both actions. LocalDevVPN users skip this step.
4. Finish pairing if needed. Disconnect Wi-Fi, leave cellular data on, then tap **Test & enable** and review the prompts. Automatic mode turns on after JIT readiness passes, Shortcuts acknowledges recovery and the cellular connection returns. Check your VPN and try a downloaded game to verify activation.

If Shortcuts stops or the app closes, reopen Playport. If needed, tap **Restore network** in Setup check. If the shortcut is missing or blocked, restore cellular data and the VPN manually and confirm in Setup check. Playport stores the pending restore command without retaining the name of your previous VPN.

### Built-in JIT connection resets

If the phone resets the connection during the initial readiness check (error 54), Playport waits briefly, checks the local pairing service and tries one fresh connection while the VPN route is active. A persistent reset now shows **Reset (54)** in **Settings → Setup check**. This preserves pairing and the cached disk image. Cellular-only JIT remains unverified. If the reset persists, join Wi-Fi or another phone’s hotspot before restarting Duo Loop.

### BioShock 2 on Steam

For the original Steam edition (8850), Playport now opens the installed single-player game directly when it finds the expected 32-bit executable next to the launcher. This avoids a launcher crash before the game window opens. Game files stay unchanged. To restore the launcher, turn off **Options → Game → Direct single-player launch**. Multiplayer and other editions keep their usual launch paths. Gameplay still needs confirmation on a device.

### Touch navigation

Home and Library now use larger game cards that adapt to the current window. Search, switch stores, filter games and manage downloads by touch. Connecting a supported gamepad brings back the controller layout. Disconnect it to return to touch.

### Duo Loop and built-in JIT

**Duo Loop** is an optional independent companion based on [renegades43/LocalDevVPN](https://github.com/renegades43/LocalDevVPN/tree/888923552b94d112f2779cce50f45a94c6ebdcc2), [jkcoxson/LocalDevVPN](https://github.com/jkcoxson/LocalDevVPN) and StosVPN by the SideStore Team. Its source and licenses are in DuoLoop-source.tar.gz. It uses a distinct app ID and URL scheme. Only install it if your profiles support packet tunnels. Sign both the app and TunnelProv on your device with packet tunnel support and retain the app’s VPN permission.

1. Disconnect your old VPN. Open Duo Loop, approve its configuration and connect. Tap **Test tunnel** to check the running extension and its addresses.
2. Open Playport → Settings → Setup check. Tap **VPN app** to select Duo Loop. LocalDevVPN is the initial choice. **Turn it on** opens your selected app. If iOS cannot open it, Playport tries the other companion and remembers the one it opens. There is no automatic App Store redirect.
3. Tap **Check JIT** or pair this iPhone first if prompted. After a connection failure Playport checks for the pairing service advertised locally on this phone. A responding tunnel alone does not confirm JIT readiness.

### Folded layout and game debugging

Settings and game options use the width of the cover screen. Launch errors wrap and scroll above the buttons.

Built-in JIT checks that the debugging service responds before starting a game. If it times out with a VPN route active, use **Restart Duo Loop** or **Restart LocalDevVPN** in the setup sheet or Settings → Setup check. This turns the selected VPN off and back on without replacing your pairing. Keep Playport in front when you return.

### Display controls

Tap the game with three fingers or hold Home on a controller, then choose **Display → Auto → Resume**. Auto fits the largest proportional image it can identify from matching black borders in the game frame. It samples supported 8-bit Metal frames locally, before the touch controls are drawn. It leaves room above and below a widescreen game on the unfolded Duo. If the frame cannot be read, Auto starts with the whole picture.

Existing per-game choices are preserved. Reset now selects Auto. Choose Fit at 100% to disable border detection, or use its Zoom adjustment for manual control. Fill crops the edges. Stretch lets you set width and height separately.

Duo 0.5.9 is based on Playport 0.5.0. During the 0.5 series the Duo patch number is nine higher than the corresponding upstream release.

### Feather

Add this URL once in Feather under Sources.

https://github.com/renegades43/Playport-Duo/releases/latest/download/source.json

Sign **Playport-Duo.ipa** on the phone using your own development certificate. Keep the same app identifier and signing team, the PlayportJIT extension and the increased memory limit. Install over your existing Duo app. Back up important saves first.

### Source and rebuilding

The unsigned IPA includes notices in Licenses. The corresponding source is supplied in parts with this release. Use **Playport-Duo-source.tar.gz** at the revision in REVISION.txt for the app, build scripts, patches and pins. Use the attached upstream source tar for the matching third-party dependencies, plus any extra component archives listed in SOURCE.txt. The Duo source replaces the upstream app and patches. SHA256SUMS covers the assets.

For a modified build, check out that revision in your own fork, make your changes and run **Playport Duo IPA** from Actions. See build/duo, app/Xcode and docs/DISTRIBUTION.md in the source for the runtime, relinking and packaging steps. Signing credentials stay on your device. This fork is independent of the original developers.
