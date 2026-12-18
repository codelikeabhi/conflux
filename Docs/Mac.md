# Conflux for Mac

[Overview](../README.md) · [Keyboard & Mouse](#keyboard--mouse) · [Keyboard Shortcuts](#keyboard-shortcuts) · [Troubleshooting](#troubleshooting)

## Mac Setup

The screenshots show the Reduce Transparency layout. The system provides the glass effects in the running app.

| Light | Dark |
|:---:|:---:|
| ![Conflux in light mode with MacBook on USB-C and Linux on HDMI 1](Previews/light.png) | ![Conflux in dark mode with Single selected and both picture sliders visible](Previews/dark.png) |

### Homebrew Setup

This repository doubles as a [Homebrew tap](https://docs.brew.sh/Taps). The [Conflux cask](../Casks/conflux.rb) installs the 1.5 preview on Apple Silicon Macs running macOS 13 or later.

If you installed the ZIP, quit Conflux and move the existing app out of Applications before installing. If you put a standalone `conflux` command on your PATH, check `which -a conflux` for duplicate copies.

```sh
brew tap codelikeabhi/conflux https://github.com/codelikeabhi/conflux.git
brew install --cask codelikeabhi/conflux/conflux
open /Applications/Conflux.app
```

The app appears in the menu bar. Run `conflux --help` to check the LG command-line tool without changing the display. To install only the app, add `--no-binaries` to the install command.

| Action | Command |
|---|---|
| Update After Quitting Conflux | `brew update && brew upgrade --cask codelikeabhi/conflux/conflux` |
| Uninstall | `brew uninstall --cask codelikeabhi/conflux/conflux` |
| Remove the Tap After Uninstalling | `brew untap codelikeabhi/conflux` |

Uninstalling leaves your preferences and monitor pairing in place. The preview is ad hoc signed and unnotarized. If macOS blocks it, [build from source](../README.md#build-from-source).

### Standard DDC/CI Monitors

1. Run the 1.5 preview with one external monitor connected. Enable DDC/CI on the monitor and show this Mac full screen.
2. Click **Set Up Another Monitor** in the connection panel or under **Help**. USB-C can appear as DisplayPort. Select a second connected input. For three or more computers choose **Arrival Mode (3+ Computers)**.
3. Click **Test Both Inputs**. Conflux requests the second source, checks the reading, then requests the original input. If the monitor stops responding, select the Mac input with its physical controls.
4. Return to the menu and choose **Save Inputs** only if both pictures appeared. This makes **Shortcuts** and **Devices** available. Open **Devices → Bluetooth** and check the keyboard and mouse selectors. Use **Help** to reset the setup or return to the LG profile.

| Choose an Input | Review the Test |
|:---:|:---:|
| ![Monitor Setup with the current DisplayPort input and a second input picker](Previews/standard.png) | ![HDMI 1 selected with recovery advice and Test Both Inputs enabled](Previews/selected.png) |

### LG 34U640B

1. Connect the LG directly to an Apple Silicon Mac over **USB-C**. Connect the second computer to **HDMI 1**.
2. Install with [Homebrew](#homebrew-setup) or [download the Mac ZIP](../README.md#macos) and move **Conflux.app** to Applications.
3. Open Conflux and click the display icon in the menu bar. Look for the green dot and **DDC Connected**. There is no Dock window.

Conflux targets macOS 13 or later. The preview is ad hoc signed and has not been notarized by Apple. If macOS blocks the download, you can [build from source](../README.md#build-from-source).

In the LG profile the first status check pairs the app and CLI with one LG 34U640B. Connect only one matching display during setup. The monitor fingerprint stays in `~/Library/Application Support/Conflux/monitor.sha256`. Other models and ambiguous matches are blocked.

## LG Controls on Mac

### Switch Computers

Select **Single**, then choose **MacBook** for USB-C or **Linux** for HDMI 1. The names describe the tested setup. The buttons select physical ports regardless of the computer attached.

Keep the Mac awake and use a keyboard connected to it. The quickest way back from HDMI 1 is **⌃⌥⌘1**. Allow about 7–9 seconds for each switch and its checks. A return request can wait for an in-progress switch to finish.

**Last Request** shows the last port requested through the app or CLI after the LG responded. Hover over it to see when. It appears in Single mode after your first successful request and is saved locally for the paired display. A manual change on the LG can leave this history out of date.

<details>
<summary>Why Can’t Conflux Show the Active Input?</summary>

During a visually confirmed USB-C → HDMI 1 → USB-C test, the picture changed twice. The values below never changed. Neither the source codes nor signal timing distinguished the pictures on this LG.

| Reading | USB-C | HDMI 1 | Back on USB-C |
|---|---|---|---|
| Input source `0x60` | `0x000F` | `0x000F` | `0x000F` |
| LG input `0xF4` | `0x0006` | `0x0006` | `0x0006` |
| Horizontal frequency `0xAC` | `0x0064` | `0x0064` | `0x0064` |
| Vertical frequency `0xAE` | `0x000A` | `0x000A` | `0x000A` |

The table records raw current values. See the [ddcutil VCP reference](https://www.ddcutil.com/vcpinfo_output/) for standard code definitions. The standard monitor profile uses the source the monitor reports.

</details>

### Use Two Inputs

| Picture by Picture | Picture in Picture |
|:---:|:---:|
| ![PBP 50/50 selected, with a reminder to select Single before switching inputs](Previews/pbp.png) | ![Picture in Picture detected with the Close PIP button available](Previews/pip.png) |

- **PBP** — Click **PBP 50/50** to split the display into two equal halves. Choose **Single** to return to full width. If the second half is blank, select the secondary input in the LG menu and enable the external output on that computer.
- **PIP** — Enable the inset on the monitor under **Input → PBP/PIP**. Click refresh in Conflux, then **Close PIP** to return to Single. Closing PIP leaves a PBP split intact.

PIP activation, inset size and position, source assignment, unequal splits, HDMI 2 and the standalone DisplayPort input have no verified controls in this preview.

### Adjust the Picture

Drag **Brightness** or **Contrast** and release to apply the level. Conflux reads back the result. Use the refresh button in the upper right to check the monitor after a manual change.

## Keyboard & Mouse

Open **Devices**. The 1.5 preview lets you select a connected Bluetooth keyboard and mouse from any vendor. When there is only one of each, Conflux selects them automatically. Ambiguous devices without a distinct identifier cannot be used. If your build lacks this panel, [build from source](../README.md#build-from-source). Both features are experimental and start off on first launch. Choose **Off** for display-only shortcuts.

| Bluetooth | Network |
|:---:|:---:|
| ![Bluetooth with the Kreo Swarm and Amkette XS Flow detected on the Mac](Previews/bluetooth.png) | ![Network pairing with the Linux certificate fingerprint field](Previews/network.png) |

### Follow the Bluetooth Switches

1. Keep the existing Mac pairing on each device. Pair Linux on a **spare** Bluetooth slot on each device. The tested pair was the [Kreo Swarm](https://kontrol.kreo-tech.com/downloads/swarm) and [Amkette XS Flow](https://www.amkette.com/products/xs-series-flow-wireless-mouse). Check that each device works on both computers. Never hold a pairing key on the Mac slot.
2. Return both devices to the Mac, select **Single**, then choose **Devices → Bluetooth**. Check that both rows say **On Mac** and the header shows **Bluetooth Follow Ready**. Seeing both devices while **Off** is selected leaves automatic switching disabled.
3. Select the Linux slot on one device, wait about three seconds, then switch the other. Conflux waits two seconds after both leave before requesting HDMI 1.
4. Switch both devices back to the Mac for USB-C. In PBP or PIP, use the same hardware switches to change computers while keeping the layout.

Conflux reads Mac connection metadata for the selected devices. It cannot select their Bluetooth slots or see which computer they joined. **Away** can also mean asleep or out of range. The two departures must be 0.35–20 seconds apart, so a single dropout or simultaneous radio reset is ignored. Bluetooth mode is remembered. After sleep or a missed switch, return both devices to the Mac and use **⌃⌥⌘1** if needed.

### Network Sharing With Linux

This experimental mode requires the Mac LG profile and a separate receiver on Linux. The Conflux Switch package serves a different purpose and cannot receive keystrokes. This build targets the [Deskflow 1.27 client](https://github.com/deskflow/deskflow/releases/tag/v1.27.0) using [Synergy protocol 1.6](https://github.com/deskflow/deskflow/blob/v1.27.0/src/lib/client/Client.cpp). The handshake and input packets have been tested on loopback. A live Linux desktop test is still needed.

1. Put both machines on the same trusted local network. On Linux, open Deskflow as a **client**. Enable TLS and peer fingerprint verification. On Wayland, allow the input control request from the desktop portal. See [Deskflow's Linux notes](https://github.com/deskflow/deskflow#readme) if the portal is missing.
2. Obtain the **Linux client's own** certificate fingerprint from Deskflow. If needed, use the certificate path shown in its security settings with `openssl x509 -in /path/to/certificate.pem -noout -fingerprint -sha256`. Transfer only the 64 hex digits, optionally separated by colons. Keep the PEM file private.
3. On the Mac choose **Devices → Network**, paste the Linux fingerprint and click **Start Listening**. Allow Local Network and incoming connections for Conflux if prompted. No SSH account, root access, Accessibility permission or Input Monitoring is required.
4. On Linux connect to the Mac address shown in Conflux on TCP port **24800**. If the local name fails, use the Mac's LAN IP. Compare **all** digits of the Mac fingerprint shown by Conflux with the prompt on Linux before accepting. Stop on a mismatch.
5. Try **Send to Linux** in PBP first so both screens are visible. In Single mode, **Linux + Input** or **⌃⌥⌘2** requests HDMI 1 and starts forwarding after the display checks. Wait for the checks before typing. The LG cannot confirm the visible input.
6. Press **Control + Escape** or the Mac shortcut to end forwarding. In Single mode Conflux requests USB-C. **Devices → Network → Stop** closes the listener. Choose **Forget** to remove the saved Linux fingerprint.

Only events delivered to Conflux's focused Linux window are forwarded, including input from the Mac's built-in keyboard and trackpad. System-reserved shortcuts, media keys and some layouts may differ. Losing focus or the receiver ends forwarding. Sleep stops listening. A reconnect requires a new send action. The listener uses TLS 1.3, checks one pinned client certificate and disables clipboard exchange. The Mac identity stays in `~/Library/Application Support/Conflux/Sharing/`. Keep that folder private.

## Keyboard Shortcuts

In the standard profile, the two input shortcuts target this Mac and the verified second source. Only the local shortcut is available in arrival mode. The LG profile uses the following defaults.

| Shortcut | Action |
|---|---|
| ⌃⌥⌘1 | Switch to USB-C |
| ⌃⌥⌘2 | Switch to HDMI 1, or send input when the network receiver is connected |
| ⌃⌥⌘P | Toggle Single and 50/50 PBP |
| ⌃⌥⌘I | Close PIP |

Click **Shortcuts** to change the final key or select **Off**. The modifiers are Control, Option and Command. Choose **Help** and expand **Linux Resolution** or **Return to This Mac**. Click the active button again or choose **Done** to return. **Quit** or ⌘Q exits Conflux and releases its shortcuts.

| Configure Shortcuts | Monitor Help |
|:---:|:---:|
| ![Shortcut settings with key pickers for both ports, PBP and Close PIP](Previews/shortcuts.png) | ![Help panel with Linux HDMI timings, PIP instructions and USB-C recovery](Previews/help.png) |

## Command Line

With Homebrew, use `conflux` in place of `./conflux` in the examples below. For a ZIP installation, run the commands from the extracted folder. If you have never opened the app, run `status` first to pair the monitor.

```sh
./conflux status
./conflux --help
```

| Command | Action |
|---|---|
| `./conflux usb-c` or `./conflux hdmi-1` | Request an input in Single mode |
| `./conflux single` | Exit PBP or PIP |
| `./conflux pbp` or `./conflux toggle-pbp` | Enable or toggle the equal split |
| `./conflux pip-off` | Close an active inset |
| `./conflux brightness 55` or `./conflux contrast 70` | Set a level from 0 to 100 |
| `./conflux capabilities`, `./conflux probe`, `./conflux layout-probe` | Read monitor capabilities or diagnostic values |

For Apple Shortcuts, use **Run Shell Script** with the full path to the executable and one command. For example, if you put the CLI in `~/bin`, use `"$HOME/bin/conflux" usb-c`. An input command returning zero means the request was sent and the monitor responded. It cannot confirm the picture.

## Troubleshooting

- **Lost the Mac Picture?** Wait for the switch to finish and press ⌃⌥⌘1 on the Mac keyboard. If the USB-C link disappeared, use the LG joystick to select **Input → USB-C**.
- **No Connection?** Wake the display, reconnect USB-C directly, quit other DDC utilities and refresh. Docks can interrupt DDC. The app uses private macOS IOAVService APIs, so macOS updates can affect compatibility.
- **Replacing the Monitor?** Quit Conflux, move the local pairing file aside, connect just the replacement 34U640B and reopen the app.
- **Linux Resolution Warning?** In Linux display settings choose an advertised timing for the current layout. The Mac cannot see the timing selected by Linux.

| Layout | Recommended Linux Timing |
|---|---|
| Full screen, HDMI compatibility 2.1 | 3440 × 1440 at 100 Hz |
| Full screen, HDMI compatibility 1.4 | 3440 × 1440 at 50 Hz |
| 50/50 PBP | 1720 × 1440 near 60 Hz |
| PIP secondary picture | 1920 × 1080 near 60 Hz |

See [LG’s timing tables](https://gscs-b2c.lge.com/open/downloadFile?fileId=gqnvVQCCrPYVUqkuHZ5HQ) and [LG’s resolution reminder guide](https://www.lg.com/us/support/help-library/lg-monitor-the-message-says-it-is-not-set-to-the-recommended-resolution-CT30017683-20154861533414).
