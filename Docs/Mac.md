# Conflux for Mac

[Overview](../README.md) · [Setup](#mac-setup) · [Keyboard & Mouse](#keyboard--mouse) · [Workspaces](#workspaces) · [Automation](#command-line) · [Troubleshooting](#troubleshooting)

**Conflux 1.7 Preview** runs in the menu bar on Apple Silicon Macs with macOS 13 or later. You can switch a shared monitor manually, follow a pair of Bluetooth devices or follow a physical USB switch. Keep the Mac awake for automatic switching.

For the 1.8 source build, see [New Tools and Test Coverage](Preview18.md). **Check Compatibility** is now **Compatibility**. Monitor setup and reset have moved to **Help → Monitor Help & Setup**.

## Mac Setup

Install from [Homebrew](#homebrew-setup) or [download the Mac ZIP](../README.md#macos) and move **Conflux.app** to Applications. Keep the separate `conflux` executable if you want [automation](#command-line). The preview is ad hoc signed and unnotarized. If macOS blocks it, [build from source](../README.md#build-from-source).

1. Connect both computers to separate video inputs. Wake them, enable **DDC/CI** in the monitor menu and show the Mac full screen. Note the Mac’s physical input so you can return manually.
2. Open **Conflux** from Applications and click the menu bar icon. On first launch, Conflux opens **Monitor Setup** when it detects a standard display. If necessary, choose **Set Up Another Monitor**. A recognized [LG 34U640B](#lg-34u640b) has separate controls.
3. Choose **Help → Check Compatibility** to review the inputs the monitor reports. **Refresh** reads the display without switching. **Copy Report** copies the summary locally. Review it before sharing. A readable input list alone cannot prove that switching back works.
4. Return to setup and choose **Other Input**. USB-C may appear as DisplayPort. For two computers, leave **Arrival Mode** off. For three or more, see [Arrival Mode](#arrival-mode).
5. Choose **Test Both Inputs**. The picture should move to the other computer and back. If the link drops, use the monitor’s Input menu to return. Choose **Save Inputs** only if you saw both pictures in that order. Repeat for each display.

<p align="center">
  <img src="Previews/standard.png" width="340" alt="Choose the second video input during Monitor Setup">
  <img src="Previews/compatibility.png" width="340" alt="Review a compatibility report locally before copying it">
</p>

For automatic startup, turn on **Help → Launch at Login** in the installed app. If prompted, use **Open Login Items** to review approval in System Settings. The screenshots use example devices and reduced transparency.

**Network permissions.** When hosting from the menu bar, look for **Conflux** in the incoming connections prompt. If you see an unfamiliar program name, decline and check which app started sharing. Monitor switching alone needs no incoming network access.

## Switch Computers

Choose **This Mac** or **Other Computer** to change the picture on a single standard display. Use [Workspaces](#workspaces) for multiple displays. These controls leave your keyboard and mouse connected where they are. To have the picture follow the devices instead, choose one mode under **Devices**. Choose **Off** for manual control.

### New in 1.7

- [Clipboard Sync](Setup.md#clipboard-sync) works with another Mac, Linux or Windows computer. Choose the clipboard icon beside **Refresh**. Choose **Automatic** or **30 Minutes**, then **Host on This Mac** or **Join a Host**. Compare every group before you confirm. Pause before copying secrets. The gear opens Sync Settings.
- [Linked Mouse](Linked.md) can also receive pointer input on this Mac. Choose **Devices → Network → Options → Receive Mouse**.

The preview uses an ad hoc signature. On the test Mac, macOS indexed the two actions but declined registration without an Apple Team ID. Native Shortcuts invocation remains unverified. If you have an Apple signing identity, build with `CONFLUX_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./build.sh`, substituting the exact name from `security find-identity -v -p codesigning`.

- In **Shortcuts**, search for **Conflux**. Start with **Check Display Compatibility** for a read-only report. Add **Switch Display** and choose **This Mac** before creating an **Other Computer** action. **Work**, **Personal** and **Mixed** require a verified multi-display workspace. Arrival Mode permits only the local destination. These actions change the picture only and require an unlocked Mac.
- If the actions are missing or cannot run, use **Run Shell Script** with the full path to the companion executable. For a local build in `~/Conflux`, try `"$HOME/Conflux/dist/conflux" check` for the dedicated profile or append `standard` for other displays. For a return action, replace `check` with `usb-c` for the dedicated profile or `workspace local` for a saved standard setup. These commands run independently of the app’s window restoration.
- [Set up a Stream Deck key](StreamDeck.md) or enable [Restore Windows](WindowsOnMac.md) under **Help**.
- To switch just the keyboard and keep the mouse on your Mac, try [Linked Mouse](Linked.md).

### Keyboard Shortcuts

| Default | Action |
|---|---|
| ⌃⌥⌘1 | Return all configured displays to this Mac |
| ⌃⌥⌘2 | Switch all configured displays to the other computer |

Press **Control + Option + Command** with the final key on a keyboard connected to the Mac. Open **Shortcuts** to change that key or choose **Off**. A return request can wait for a switch in progress. **Quit** or ⌘Q releases the shortcuts. Click an active panel button again or choose **Done** to return to the main view.

## Keyboard & Mouse

For two computers, only the Mac needs Conflux if the monitor accepts commands from the Mac while showing the other input. Neither local follow mode sends keystrokes over a network. Both are opt-in.

### Follow the Bluetooth Switches

1. Pair the keyboard and mouse with both computers using separate Bluetooth slots. Keep the Mac pairings intact. Verify typing and pointing on each computer.
2. Return both devices to the Mac. Choose **Devices → Bluetooth**. Check that the right devices show **On Mac**. Conflux selects a keyboard and mouse automatically when there is only one of each.
3. Switch one device to the other computer, wait about **three seconds**, then switch the second. Conflux waits two seconds after both leave before requesting the other input.
4. Switch both back to the Mac to return.

Conflux observes connection changes. It cannot select a Bluetooth slot or identify the destination computer. **Away** can also mean asleep or out of range. Departures must be 0.35–20 seconds apart to filter out a single dropout or a simultaneous radio reset.

### Follow a USB Switch

A physical USB switch moves the peripherals. Each computer still needs its own video cable to the monitor.

1. Connect the switch to this Mac. Eject any storage on the switch before changing computers.
2. Choose **Devices → USB → Learn Switch**. Press the hardware button once, wait **eight seconds**, then press it again to return. Leave other USB devices connected. The display stays on this Mac while Conflux learns.
3. Wait for the group to reconnect. Review the list and choose **Enable USB Follow** only if the devices belong to your switch. Wait for **USB Follow Ready**.
4. Press the switch and allow a few seconds for the whole group to move. Press again to return. Disconnecting the entire group can look like a button press. Use **Pause** before unplugging it or **Forget Group** to learn a new setup.

<p align="center">
  <img src="Previews/usb.png" width="340" alt="Start learning a physical USB switch">
  <img src="Previews/usbGroup.png" width="340" alt="Check the detected USB group before enabling automatic switching">
</p>

### Arrival Mode

For three or more computers, use the standard profile and enable **Arrival Mode** during setup on each participating computer. Each selects its own input when the devices arrive. A departure cannot tell Conflux which computer you chose. Only the local shortcut is available in this mode. See the [Linux & Windows guide](Setup.md) for the other computers.

## Workspaces

On the Mac, test and save each standard display separately. Conflux uses the order you confirmed them. Set **This Mac** to **Work** or **Personal** to identify the computer. The other computer gets the remaining role.

| Preset | Display 1 | Other Displays |
|---|---|---|
| Work | Work | Work |
| Personal | Personal | Personal |
| Mixed | Work | Personal |

<p align="center">
  <img src="Previews/workspaceSetup.png" width="340" alt="Test each display separately, starting with display 1 of 2">
  <img src="Previews/workspace.png" width="340" alt="Mixed workspace with the first display on Work and the second on Personal">
</p>

Conflux checks the group before switching one display at a time. If a check fails, switching stops. Use **Return** on a specific display, then **Refresh Displays**. Arrival Mode offers **Return All to This Mac** in place of the three presets. Displays with identical monitor IDs cannot be distinguished safely.

## Command Line

Run `conflux --help` to check the installed tool. For ZIP installations, run `./conflux` from the extracted folder. Save the standard inputs in **Conflux.app** before running workspace commands.

| Command | Action |
|---|---|
| `conflux check standard` | Read standard display capabilities and current inputs without switching |
| `conflux workspace local` | Return configured displays to this Mac |
| `conflux workspace other` | Show the other computer |
| `conflux workspace work` | Show the Work computer |
| `conflux workspace personal` | Show the Personal computer |
| `conflux workspace mixed` | Put display 1 on Work and the rest on Personal |

The command prints each monitor’s reported input after a successful switch. Verify the pictures during setup. Use the [model-specific commands](#lg-34u640b) for the separate LG profile.

<details>
<summary><strong>Shell and Hotkey Alternatives</strong></summary>

Run `command -v conflux` in Terminal to find the installed path. Replace the path in this example if yours differs. Start with a return command and test it before creating an away action.

```sh
#!/bin/sh
exec /opt/homebrew/bin/conflux workspace local
```

- **Apple Shortcuts** — Create a shortcut called **Return to Mac**, add **Run Shell Script** and paste the example. Review [Apple’s script settings](https://support.apple.com/guide/shortcuts-mac/advanced-shortcuts-settings-apdfeb05586f/mac) if prompted. Duplicate the shortcut and change `local` to `mixed` for a two-display preset.
- **Stream Deck** — Assign **System → Hotkey** to ⌃⌥⌘1 for a running Conflux app. For a named workspace, save the example as a plain-text file such as `~/conflux-mixed.sh`, change `local` to `mixed`, run `chmod +x "$HOME/conflux-mixed.sh"` and select the file under [System → Open](https://help.elgato.com/hc/en-us/articles/360028234471-Elgato-Stream-Deck-System-Actions-Hotkey-Open-Website-Multimedia). Keep a return key connected to the Mac.

</details>

## Troubleshooting

| What Happened | What to Try |
|---|---|
| Lost the Mac picture | Wait for the switch to finish. Return your keyboard to the Mac and press ⌃⌥⌘1. If the link disappeared, use the monitor’s Input menu. |
| Missing inputs or no response | Wake the display, connect directly without a dock, quit other DDC utilities and refresh. The standard profile needs a reliable input list and readback. macOS updates can affect the private IOAVService interface. |
| Only some displays switched | Use **Return** for each affected display. Restore the cable or monitor that stopped responding, then refresh. When replacing a display, use **Help → Reset Inputs** and repeat setup. Resetting clears the saved group. |
| Bluetooth missed the switch | Reconnect both devices to the Mac after sleep. Use **Refresh Devices** in the device selector. Devices without distinct identifiers or those that stay connected to both computers may not work. |
| USB learning failed | Keep the same ports and devices connected. Finish the round trip within a minute. If the group changed, choose **Forget Group** and learn it again. Switches that keep USB devices visible to both computers cannot trigger Follow. |
| A shortcut does nothing | Check the assignment under **Shortcuts** and choose an unused key. Verify that the Mac receives the keystroke and the monitor is awake. |

<details>
<summary><strong>Recover a Partial Switch</strong></summary>

<p align="center">
  <img src="Previews/recovery.png" width="340" alt="Return each affected display, then refresh after reconnecting">
</p>

If a display reads **Unknown**, check its picture before using **Return**. If Conflux cannot reach it, select the Mac’s input on the monitor itself.

</details>

## Homebrew Setup

If you installed the ZIP, quit Conflux and move the existing app out of Applications before installing. If you put a standalone `conflux` command on your PATH, check `which -a conflux` for duplicate copies.

```sh
brew tap codelikeabhi/conflux https://github.com/codelikeabhi/conflux.git
brew install --cask codelikeabhi/conflux/conflux
open /Applications/Conflux.app
```

The app appears in the menu bar. Run `conflux --help` to check the command-line tool without changing the display. To install only the app, add `--no-binaries` to the install command.

| Action | Command |
|---|---|
| Update After Quitting Conflux | `brew update && brew upgrade --cask codelikeabhi/conflux/conflux` |
| Uninstall | `brew uninstall --cask codelikeabhi/conflux/conflux` |
| Remove the Tap After Uninstalling | `brew untap codelikeabhi/conflux` |

Uninstalling leaves your preferences and monitor pairing in place.

## LG 34U640B

<details>
<summary><strong>Tested Example · Mac via USB-C and Linux via HDMI 1</strong></summary>

Connect one LG 34U640B directly to the Mac over USB-C and the other computer to HDMI 1. Choose **Help → Use LG 34U640B** if needed. The first status check pairs the app and CLI with that display. To replace it, quit Conflux, move `~/Library/Application Support/Conflux/monitor.sha256` aside and reopen with only the replacement LG connected.

In **Single**, choose **This Mac** for USB-C or **Computer 2** for HDMI 1. Allow about 7–9 seconds for each switch and its checks. Select **Input → USB-C** on the LG if the link drops. Bluetooth Follow was tested with a [Kreo Swarm](https://kontrol.kreo-tech.com/downloads/swarm) and [Amkette XS Flow](https://www.amkette.com/products/xs-series-flow-wireless-mouse).

<p align="center">
  <img src="Previews/light.png" width="340" alt="LG controls for USB-C and HDMI 1">
  <img src="Previews/bluetooth.png" width="340" alt="A Bluetooth keyboard and mouse connected to the Mac">
</p>

**Last Request** shows the most recent input requested successfully by Conflux in Single mode. Hover for the time. Manual changes can leave this history out of date.

During a visually confirmed USB-C → HDMI 1 → USB-C test, the picture changed twice. The values below never changed. Neither the source codes nor signal timing distinguished the pictures on this LG.

| Reading | USB-C | HDMI 1 | Back on USB-C |
|---|---|---|---|
| Input source `0x60` | `0x000F` | `0x000F` | `0x000F` |
| LG input `0xF4` | `0x0006` | `0x0006` | `0x0006` |
| Horizontal frequency `0xAC` | `0x0064` | `0x0064` | `0x0064` |
| Vertical frequency `0xAE` | `0x000A` | `0x000A` | `0x000A` |

The table records raw current values. See the [ddcutil VCP reference](https://www.ddcutil.com/vcpinfo_output/) for standard code definitions. The standard monitor profile uses the source the monitor reports.

Drag **Brightness** or **Contrast** and release to apply. Conflux reads back the result. Use refresh after manual changes.

### Use Two Inputs

<p align="center">
  <img src="Previews/pbp.png" width="340" alt="PBP 50/50 splits the display into equal halves">
  <img src="Previews/pip.png" width="340" alt="Close PIP returns to a single picture">
</p>

- **Picture by Picture** — Click **PBP 50/50** or press ⌃⌥⌘P. Choose **Single** for full width. If half is blank, select the secondary source in the LG menu and enable video output on that computer.
- **Picture in Picture** — Enable the inset on the LG under **Input → PBP/PIP**. Refresh Conflux, then choose **Close PIP** or press ⌃⌥⌘I. Closing PIP leaves PBP intact.

Automatic switching pauses in both layouts. PIP activation, inset size and position, source assignment, unequal splits, HDMI 2 and standalone DisplayPort have no verified controls in this preview.

### LG Commands

Run `conflux status` to pair and read the display, or `conflux check` to see its compatibility summary. A successful input command confirms that the LG responded. Only the picture confirms which source is visible.

| Command | Action |
|---|---|
| `conflux usb-c` or `conflux hdmi-1` | Request an input in Single mode |
| `conflux single` | Exit PBP or PIP |
| `conflux pbp` or `conflux toggle-pbp` | Enable or toggle the equal split |
| `conflux pip-off` | Close an active inset |
| `conflux brightness 55` or `conflux contrast 70` | Set a level from 0 to 100 |
| `conflux capabilities`, `conflux probe`, `conflux layout-probe` | Read monitor capabilities or diagnostic values |

### Linux Resolution Warning

Choose an advertised timing in Linux display settings. The Mac cannot see which timing Linux selected.

| Layout | Recommended Linux Timing |
|---|---|
| Full screen, HDMI compatibility 2.1 | 3440 × 1440 at 100 Hz |
| Full screen, HDMI compatibility 1.4 | 3440 × 1440 at 50 Hz |
| 50/50 PBP | 1720 × 1440 near 60 Hz |
| PIP secondary picture | 1920 × 1080 near 60 Hz |

See [LG’s timing tables](https://gscs-b2c.lge.com/open/downloadFile?fileId=gqnvVQCCrPYVUqkuHZ5HQ) and [LG’s resolution reminder guide](https://www.lg.com/us/support/help-library/lg-monitor-the-message-says-it-is-not-set-to-the-recommended-resolution-CT30017683-20154861533414).

</details>

## Network Sharing With Linux

<details>
<summary><strong>Experimental Deskflow Receiver</strong></summary>

This mode uses a separate receiver on Linux. For pointer-only sharing with Conflux 1.7 see [Linked Mouse](Linked.md). The Conflux Switch package serves a different purpose and cannot receive keystrokes. Conflux targets the [Deskflow 1.27 client](https://github.com/deskflow/deskflow/releases/tag/v1.27.0) using [Synergy protocol 1.6](https://github.com/deskflow/deskflow/blob/v1.27.0/src/lib/client/Client.cpp). The handshake and input packets have been tested on loopback. A live Linux desktop test is still needed.

1. Put both machines on the same trusted local network. On Linux, open Deskflow as a **client**. Enable TLS and peer fingerprint verification. On Wayland, allow the input control request from the desktop portal. See [Deskflow's Linux notes](https://github.com/deskflow/deskflow#readme) if the portal is missing.
2. Obtain the **Linux client's own** certificate fingerprint from Deskflow. If needed, use the certificate path shown in its security settings with `openssl x509 -in /path/to/certificate.pem -noout -fingerprint -sha256`. Transfer only the 64 hex digits, optionally separated by colons. Keep the PEM file private.
3. On the Mac choose **Devices → Network**, paste the Linux fingerprint and click **Start Listening**. Allow Local Network and incoming connections for Conflux if prompted. No SSH account, root access, Accessibility permission or Input Monitoring is required.
4. On Linux connect to the Mac address shown in Conflux on TCP port **24800**. If the local name fails, use the Mac's LAN IP. Compare **all** digits of the Mac fingerprint shown by Conflux with the prompt on Linux before accepting. Stop on a mismatch.
5. Try **Send Input** in PBP first so both screens are visible. In Single mode, **Linux + Input** or **⌃⌥⌘2** requests HDMI 1 and starts forwarding after the display checks. Wait for the checks before typing. The LG cannot confirm the visible input.
6. Press **Control + Escape** or the Mac shortcut to end forwarding. In Single mode Conflux requests USB-C. **Devices → Network → Stop** closes the listener. Choose **Forget** to remove the saved Linux fingerprint.

Only events delivered to Conflux's focused Linux window are forwarded, including input from the Mac's built-in keyboard and trackpad. System-reserved shortcuts, media keys and some layouts may differ. Losing focus or the receiver ends forwarding. Sleep stops listening. A reconnect requires a new send action. The listener uses TLS 1.3, checks one pinned client certificate and disables clipboard exchange. The Mac identity stays in `~/Library/Application Support/Conflux/Sharing/`. Keep that folder private.

</details>
