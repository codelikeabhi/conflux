<p align="center">
  <img src="Sources/ConfluxMenu/Assets/Conflux.png" width="88" height="88" alt="Conflux logo">
</p>

<h1 align="center"><a name="conflux"></a>Conflux</h1>

<p align="center">
  <strong>Switch your Keyboard and Mouse. Your Screen follows.</strong><br>
  One monitor, two computers, and no more reaching for the joystick.
</p>

<p align="center">
  <a href="#installation"><strong>Get Started</strong></a> ·
  <a href="#compare-apps">Compare Apps</a> ·
  <a href="Docs/Mac.md">Mac Guide</a> ·
  <a href="Docs/Setup.md">Linux &amp; Windows Guide</a> ·
  <a href="#help-improve-conflux">Contribute</a>
</p>

![A Mac on USB-C and a second laptop on HDMI share an ultrawide monitor, keyboard and mouse](Docs/Previews/desk.svg)

Leave your editor open on the Mac. Switch your Keyboard and Mouse to the Linux laptop to check a build. The monitor moves to HDMI. Switch both devices back and your editor fills the screen again.

With **Bluetooth Follow**, one computer can handle both directions. The other computer can run any OS. Your keystrokes stay on the Bluetooth connection you chose. No network or second app is needed for this setup.

## Choose Your Setup

| At Your Desk | How It Works |
|---|---|
| **Two Computers** | Run Conflux on one computer that stays awake. It requests the other input when both devices leave and the original input when both return. |
| **Three or More Computers** | Enable **Arrival Mode** on each computer. Each selects its own input when both devices arrive. Use the standard monitor profile on every computer. |
| **Manual Switching** | Pick an input from the Mac menu bar, use a shortcut or run a command. The keyboard and mouse keep their current connections. |
| **Network Sharing** | Keep the devices paired to the Mac and send input to a Linux receiver. This experimental option requires the [Mac LG profile and Deskflow](Docs/Mac.md#network-sharing-with-linux). |

**What You Need** · A monitor that accepts input changes over DDC/CI. For Bluetooth Follow, use a keyboard and mouse with separate pairing slots for each computer. Conflux watches the two connections locally. You press the device buttons to change slots.

## Compare Apps

Choose by what you want to happen when you move between computers.

| App | What Starts the Switch | What Changes | Platforms | Price |
|---|---|---|---|---|
| **Conflux 1.5 Preview** | Both Bluetooth devices move | The monitor follows in either direction | macOS, Linux, Windows | No charge |
| [Mac Screen Switcher](https://github.com/freeyy/mac-screen-switcher) | One selected Bluetooth device reconnects | The monitor returns to that Mac | macOS | Source build |
| [Lunar](https://lunar.fyi/shortcuts) | Hotkey or Apple Shortcut | Monitor inputs and display settings | macOS | [Free tier · Pro $23](https://lunar.fyi/) |
| [DisplayBuddy](https://displaybuddy.app/press) | App controls or hotkeys | Monitor inputs, brightness and presets | macOS, Windows | [Personal $24.99 for one Mac](https://displaybuddy.app/pricing) |
| [Deskflow](https://github.com/deskflow/deskflow) | Move the pointer between screens | Keyboard and mouse control over the network | macOS, Linux, Windows | Free |
| [Synergy 3 Lite](https://symless.com/synergy/purchase?sku=S3P) | Move between connected computers | Keyboard, mouse and clipboard over the network | macOS, Linux, Windows | [$49 for up to three computers](https://symless.com/synergy/purchase?sku=S3P) |

Listed US dollar prices checked December 18, 2026. Paid examples are one-time personal purchases. Each row describes one workflow. Monitor switching depends on the display and cable.

## Installation

This guide covers the **1.5 preview**. Check the version on [GitHub Releases](https://github.com/codelikeabhi/conflux/releases) or [build the preview from source](#build-from-source). Earlier releases have fewer controls.

### macOS

On an **Apple Silicon Mac with macOS 13 or later**, install the menu bar app and LG command-line tool with [Homebrew](https://brew.sh/).

```sh
brew tap codelikeabhi/conflux https://github.com/codelikeabhi/conflux.git && brew install --cask codelikeabhi/conflux/conflux
```

Open **Conflux** from Applications and click its menu bar icon. See [Homebrew Setup](Docs/Mac.md#homebrew-setup) for upgrades, removal or switching from a ZIP installation.

**Prefer a ZIP?** Extract [Conflux for Mac](https://github.com/codelikeabhi/conflux/releases/download/v1.5.0/Conflux-1.5.0-macOS-arm64.zip) and move **Conflux.app** to Applications. Keep the separate `conflux` executable for [Apple Shortcuts or shell commands](Docs/Mac.md#command-line).

The preview is ad hoc signed and unnotarized. If macOS blocks it, build locally. Liquid Glass is available on macOS 26 and later.

### Linux

Run `uname -m` to find your architecture. Use **one** of these commands from your download folder on x86_64. For aarch64, see the [ARM64 package commands](Docs/Setup.md#linux).

| Distribution | Install |
|---|---|
| Debian / Ubuntu | `sudo apt install ./conflux-switch_1.5.0-1_amd64.deb` |
| Fedora | `sudo dnf install ./conflux-switch-1.5.0-1.x86_64.rpm` |
| Arch Linux | `sudo pacman -U ./conflux-switch-1.5.0-1-x86_64.pkg.tar.zst` |

Open **Conflux Switch** from your application menu or run `conflux-switch` as your regular user. The packages open a terminal menu. Prefer a portable copy? Extract the Linux `.tar.gz` or ZIP and follow the [BlueZ and ddcutil setup](Docs/Setup.md#linux).

### Windows

On Windows 10 or 11, extract the **Windows x64 or ARM64 ZIP** and open **conflux-switch.exe**. The interactive menu uses built-in Windows PowerShell for Bluetooth discovery. Leave your security settings in place.

## Your First Switch

Connect both computers and wake them. Start with one input full screen. For Bluetooth Follow, pair each device to a spare slot on the second computer and check that both work there. Return both to the computer running Conflux.

> [!IMPORTANT]
> Keep the monitor’s Input menu within reach for setup. Some docks and displays stop carrying commands when another input is visible. If the picture stays on the other computer, select the original input on the monitor.

### Check Your Monitor

- **LG 34U640B** · Use the Mac app over USB-C with the other computer on HDMI 1. Look for **DDC Connected** and select **Single**. The second computer needs no Conflux installation.
- **Other Monitors on Mac** · Open **Help → Set Up Another Monitor**, choose **Other Input** and click **Test Both Inputs**. Choose **Save Inputs** only if you saw both pictures and the Mac returned.
- **Linux & Windows** · Choose **Check Compatibility**, then **Set Up Devices and Monitor** for Bluetooth Follow or **Set Up Monitor Only** for manual control. Type `TEST` to try the switch and `YES` only after seeing both pictures.

### Keyboard & Mouse

On Mac, choose **Devices → Bluetooth** and look for both devices **On Mac**. On Linux or Windows, choose **Follow Devices** and keep the terminal open.

| Choose an Input | Enable Bluetooth Follow |
|:---:|:---:|
| ![Mac menu showing the last USB-C request and both input buttons](Docs/Previews/dark.png) | ![Keyboard and Mouse panel with two selected Bluetooth devices on the Mac](Docs/Previews/bluetooth.png) |

Switch the keyboard first. Wait about **three seconds on Mac** or **five seconds on Linux and Windows**, then switch the mouse. Wait for the picture to settle before typing. Switch both back to return.

Conflux sees a disconnect, but cannot tell which computer a device joined. Sleeping devices can look like a switch. If you miss a transfer, reconnect both devices to the original computer before trying again.

### Keyboard Shortcuts

| Platform | This Computer | Other Computer | Where to Enable |
|---|---|---|---|
| **macOS** | ⌃⌥⌘1 | ⌃⌥⌘2 | **Shortcuts** in the menu bar |
| **Windows** | Ctrl + Alt + Shift + 1 | Ctrl + Alt + Shift + 2 | **Keyboard Shortcuts** in the console |
| **Linux** | Ctrl + Super + 1 | Ctrl + Super + 2 | **Keyboard Shortcuts** and the desktop approval dialog |

Use the keyboard on the computer running Conflux. **Arrival Mode** enables only the local shortcut. Linux shows the keys your desktop approved. See [custom bindings and fallback options](Docs/Setup.md#keyboard-shortcuts).

On Mac, ⌃⌥⌘ means Control, Option and Command. Change the final key or choose **Off** in **Shortcuts**. The LG profile adds **⌃⌥⌘P** for the equal split and **⌃⌥⌘I** to close Picture in Picture.

For terminal access, start with `conflux-switch scan` on Linux, `.\conflux-switch.exe scan` on Windows or `./conflux status` for the Mac LG profile. These commands leave the picture unchanged.

## Compatibility

| Controller | Tested So Far |
|---|---|
| **Mac · LG 34U640B** | USB-C ↔ HDMI 1, Bluetooth Follow, brightness, contrast, equal split and closing PIP on real hardware. Start PIP from the LG menu. |
| **Mac · Standard DDC/CI** | Tested with simulated monitor responses. |
| **Linux · x64 and ARM64** | Packaged clients launched in a container. Bluetooth, DDC and desktop shortcut tests used simulated devices and a mock portal. |
| **Windows · x64 and ARM64** | Cross-compiled. Physical testing is pending. |

The standard profile requires an advertised input list and reliable [DDC/CI input readings](https://www.ddcutil.com/command_capabilities/) on VCP `0x60`. The LG 34U640B returned identical readings with both pictures visible. Its Mac profile shows **Last Request** after a successful command. [See the LG readings](Docs/Mac.md#switch-computers).

## Help Improve Conflux

Start by [searching existing issues](https://github.com/codelikeabhi/conflux/issues?q=is%3Aissue). If someone has reported the same problem, add your setup and observations to that thread.

| How to Help | What to Share |
|---|---|
| [**Report a Bug**](https://github.com/codelikeabhi/conflux/issues/new?title=%5BBug%5D%20&body=Conflux%20version%20and%20OS%3A%0ASetup%20and%20switching%20mode%3A%0ASteps%20to%20reproduce%3A%0AExpected%20result%3A%0AActual%20result%3A) | Include your Conflux and OS versions, steps to reproduce, and expected and actual results. For switching issues, list the monitor, ports, dock and which picture appeared. |
| [**Suggest an Improvement**](https://github.com/codelikeabhi/conflux/issues/new?title=%5BImprovement%5D%20&body=What%20I%20want%20to%20do%3A%0AWhat%20gets%20in%20the%20way%3A%0AHow%20Conflux%20could%20help%3A) | Describe what you’re trying to do, where you get stuck and how you’d like Conflux to behave. |
| [**Contribute a Change**](https://github.com/codelikeabhi/conflux/fork) | Fork the repository, make a focused change on a branch and open a pull request against `main`. For code changes, [run the relevant tests](#build-from-source) and share which platforms you tested. |

You can also help by improving the guides or sharing results from your hardware. Before posting, remove serial numbers, Bluetooth addresses, pairing codes and other private details from logs and screenshots.

## Build From Source

<details>
<summary><strong>Mac, Linux &amp; Windows Build Commands</strong></summary>

Run these commands from the project root. Local builds go into `dist/`.

**Mac** · Use Xcode or Command Line Tools with the macOS 26 SDK or later. Quit Conflux before rebuilding.

```sh
swift test
./build.sh
open dist/Conflux.app
```

**Linux & Windows** · Use Go 1.23 or later, Bash, zip and tar. The script cross-compiles both architectures. For native Linux packages and checksums, install [nFPM](https://nfpm.goreleaser.com/docs/configuration/) and run `./build-switch.sh --packages` in place of the last command.

```sh
(cd Switch && go test ./...)
./build-switch.sh
```

</details>

---

<p align="center">
  <a href="Docs/Mac.md#use-two-inputs">Split Screen</a> ·
  <a href="Docs/Mac.md#troubleshooting">LG Troubleshooting</a> ·
  <a href="Docs/Setup.md#automation-and-recovery">Linux &amp; Windows Commands</a> ·
  <a href="#conflux">Back to Top</a>
</p>
