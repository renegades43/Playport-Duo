Community build of [Playport](https://github.com/playportdev/playport) for both Duo displays with touch controls, controller switching and offline compatibility reports.

### What changed in 0.5.16

- After a game on cellular, Playport asks before it pauses data again. With automatic Madeira JIT on, choose **Retry** to restart Playport and restore data, or **Not now** to keep data on and reopen Playport yourself. If a retry stops, Playport says why.
- The setup checklist says what built-in JIT needs on Wi-Fi and cellular. On iOS 27 it has an optional step for the Madeira JIT shortcut.
- You can test a saved pairing over cellular from Setup check.
- **The Witcher 3** (DX11) starts at 540p widescreen with a 30 fps limit. You can change both in Game options. Its saved display settings are restored when you quit.

There is no stable 0.5.15. That number was used for a test build.

### Play on cellular with Madeira JIT on iOS 27

With **Built-in** selected, pair once and launch a game on Wi-Fi to finish setup. Choose **Duo Loop** or **LocalDevVPN** in **Settings → Setup check**. Guided Play works without installing or editing a shortcut.

1. Leave cellular data on and tap **Play** on a downloaded game. Allow the VPN if prompted.
2. If Playport asks, turn off **Cellular Data** in Control Center and close it. Keep the VPN connected. Playport continues the same launch.
3. At **JIT ready**, turn data back on and close Control Center before the game opens. You can also select **Continue offline**. If you cancel or see an error, turn data back on yourself. The VPN stays connected.

For the original Steam version of BioShock 2, tap Play once with data on. Playport checks the Steam ownership ticket before asking you to pause data and retries once if Steam is disconnected.

If an old shortcut didn’t finish, check your data and VPN first, then confirm the recovery prompt on Play or open **Madeira JIT • Restore network** in Setup check. Confirming manual recovery turns off the automatic shortcut and keeps your pairing.

Playport now checks the phone through the local tunnel before asking for a data pause. It checks JIT separately. A successful check alone does not confirm a game launch. Cellular service may be interrupted during setup, and Wi-Fi or a hotspot may still be needed.

### Optional automatic setup with Madeira JIT

This optional setting uses [Madeira’s shortcut](https://www.icloud.com/shortcuts/0cd955d14dd240e3aa3fed5fa9248a37) and its [documented start and restore actions](https://github.com/willfaust/Madeira/blob/fbad430410b4075192166172447c859714726de9/docs/JIT.md). It pauses cellular data during built-in JIT setup. Wi-Fi launches use the normal flow. A persistent reset can still require Wi-Fi.

Open **Settings → Setup check → Madeira JIT • Cellular play → Set up automatic JIT** with **Built-in** selected. If pairing is needed, do that on Wi-Fi first. The guide shows your VPN and can suggest the other app if only that one is installed.

1. **Add the shortcut.** Tap **Open in Shortcuts**, review the actions and tap **Add Shortcut**. Keep the name **Madeira JIT**. Return to Playport and tap **I added it**. Already installed? Skip the import.
2. **Duo Loop only.** Open **Madeira JIT** in Shortcuts. Tap the small **×** on the **Unknown Action** immediately above **Stop and output Current VPN**, then on the one inside **If Text contains vpn-off**. These cards may instead show LocalDevVPN, Connect to If Result or Disconnect. Leave both places empty. Keep both cellular switches and the entire **vpn-restore** section, including **Connect to previous VPN**. Return to Playport and confirm both cards are gone.
3. **Test on cellular.** Disconnect Wi-Fi and leave data on. Tap **Test & enable** and allow the prompts. The test checks readiness and waits for data to come back. Check your VPN and start a downloaded game to verify activation.

After JIT starts, Playport waits for Shortcuts to finish and for cellular service to return before opening the game. If needed, follow the recovery prompt.

Playport opens Duo Loop before Shortcuts pauses cellular data and disconnects it afterward only if Playport started it. If another VPN is using the route, disconnect it before testing. Existing working setups can stay as they are. To move an older setup to direct control, open **Review shortcut** and use **Back** to reach step 2. LocalDevVPN users should keep the original shortcut.

Use **Back** to revisit a step without clearing progress. **Close** saves confirmed steps. If recovery was interrupted, reopen Playport and select **Madeira JIT • Restore network**. If Shortcuts is unavailable, restore cellular data and the VPN manually before confirming. [Backup shortcut file](https://github.com/willfaust/Madeira/raw/fbad430410b4075192166172447c859714726de9/app/Madeira/Madeira%20JIT.shortcut).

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

Duo 0.5.16 is based on Playport 0.5.0. During the 0.5 series the Duo patch number is sixteen higher than the corresponding upstream release.

### Feather

Add this URL once in Feather under Sources.

https://github.com/renegades43/Playport-Duo/releases/latest/download/source.json

Sign **Playport-Duo.ipa** on the phone using your own development certificate. Keep the same app identifier and signing team, the PlayportJIT extension and the increased memory limit. Install over your existing Duo app. Back up important saves first.

### Source and rebuilding

The unsigned IPA includes notices in Licenses. The corresponding source is supplied in parts with this release. Use **Playport-Duo-source.tar.gz** at the revision in REVISION.txt for the app, build scripts, patches and pins. Use the attached upstream source tar for the matching third-party dependencies, plus any extra component archives listed in SOURCE.txt. The Duo source replaces the upstream app and patches. SHA256SUMS covers the assets.

For a modified build, check out that revision in your own fork, make your changes and run **Playport Duo IPA** from Actions. See build/duo, app/Xcode and docs/DISTRIBUTION.md in the source for the runtime, relinking and packaging steps. Signing credentials stay on your device. This fork is independent of the original developers.
