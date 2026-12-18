<p align="center">
  <img src="Docs/Previews/mark.png" width="88" height="88" alt="Conflux logo">
</p>

<h1 align="center"><a name="conflux"></a>Conflux</h1>

<p align="center">
  <strong>One Desk. Any Computer.</strong><br>
  Switch your Keyboard and Mouse. Your Screen follows.
</p>

<p align="center">
  <a href="#installation"><strong>Get Conflux</strong></a> ·
  <a href="Docs/Compatibility.md">Check Compatibility</a> ·
  <a href="#compare-apps">Compare Apps</a> ·
  <a href="#help-improve-conflux">Contribute</a>
</p>

https://github.com/user-attachments/assets/2a42da42-62e8-4eac-a191-f11f7e0cc135

<p align="center">
  <strong>One Desk</strong> · 30 seconds · Unmute for music ·
  <a href="https://github.com/codelikeabhi/conflux/releases/download/v1.6.0/Conflux-One-Desk.mp4">Download MP4 (1080p)</a>
</p>

Go from your work laptop to your personal computer without reaching for the monitor buttons. Conflux follows your Bluetooth devices or USB switch and selects the matching video input. Keep the keyboard, mouse and video cables you already use.

**One installation can cover both computers.** Run Conflux on the computer you control and keep it awake. If the monitor accepts commands while showing the other input, your second computer can run any OS with nothing installed. Both Follow modes work locally without sending keystrokes over the network.

## Choose Your Setup

| At Your Desk | How to Switch |
|---|---|
| **Bluetooth Follow** | Choose a multi-device keyboard and mouse, even from different brands. Change their Bluetooth slots one at a time. Conflux follows when both move. |
| **USB Switch Follow** | Teach Conflux which devices move together. Press the physical USB switch to move your peripherals and let Conflux switch the picture. |
| **Keyboard Shortcuts** | Change just the picture from a shortcut, the Mac menu bar, the Windows or Linux tray, or a command. |
| **Workspaces** | Show work on both monitors, put your personal computer on both, or keep one screen on each computer with **Mixed**. |
| **Arrival Mode** | For three or more computers, run Conflux on each. Each computer selects its own input when your devices arrive. |

| Bluetooth Follow | USB Switch Follow |
|:---:|:---:|
| <img src="Docs/Previews/bluetooth.png" width="330" alt="Choose a Bluetooth keyboard and mouse in Conflux"> | <img src="Docs/Previews/usbGroup.png" width="330" alt="Review the devices detected on a USB switch"> |

## Try the 1.7 Source Preview

The GitHub downloads and Homebrew cask below still point to 1.6. [Build locally](#build-from-source) for the following additions.

| Feature | Where to Find It |
|---|---|
| [Clipboard Sync](Docs/Setup.md#clipboard-sync) | Copy on one computer and paste on the other. Choose which computer hosts. Pair once or share text for 30 minutes. |
| [Linked Mouse](Docs/Linked.md) | Switch only your keyboard. Share the mouse for one trip with your permission. |
| [Apple Shortcuts](Docs/Mac.md#new-in-the-local-17-build) | Switch a display or check compatibility. Ad hoc builds may require the **Run Shell Script** fallback. |
| [Stream Deck](Docs/StreamDeck.md) | Assign a display or workspace to a key on Mac or Windows. |
| [Desktop Setup](Docs/Setup.md#graphical-setup) | Open **Conflux.exe** on Windows or **Conflux Switch** on Linux. Minimize to the tray without keeping a console open. |
| [Restore Windows](Docs/Setup.md#restore-windows) | Restore eligible windows on [Mac](Docs/WindowsOnMac.md), Windows or Linux X11 when you return. |

See [tested computer combinations](Docs/Setup.md#which-combinations-have-been-tested). Clipboard Sync has run on a Mac and an Arch Linux desktop. Linked Mouse has encrypted loopback and virtual desktop tests. Hardware tests are still needed for Windows, Stream Deck, physical USB switches, multi-monitor desks, linked handoff and restoring third-party windows.

## Installation

[**Download the 1.6 preview**](https://github.com/codelikeabhi/conflux/releases/tag/v1.6.0) · [Mac Guide](Docs/Mac.md) · [Linux & Windows Guide](Docs/Setup.md) · [Build From Source](#build-from-source)

### macOS

On an **Apple Silicon Mac running macOS 13 or later**, install the menu bar app and command-line tool with [Homebrew](https://brew.sh/).

```sh
brew tap codelikeabhi/conflux https://github.com/codelikeabhi/conflux.git
brew install --cask codelikeabhi/conflux/conflux
```

Or extract the [Mac ZIP](https://github.com/codelikeabhi/conflux/releases/download/v1.6.0/Conflux-1.6.0-macOS-arm64.zip) and move **Conflux.app** to Applications. Open Conflux and click its menu bar icon. The preview is ad hoc signed and unnotarized. If macOS blocks it, [build locally](#build-from-source). See [Homebrew Setup](Docs/Mac.md#homebrew-setup) for updates and removal.

### Linux

Run `uname -m`. For **x86_64**, download the package for your distribution and run the corresponding command from your download folder. See [ARM64 and portable builds](Docs/Setup.md#linux) for other options.

| Distribution | Install |
|---|---|
| [Debian / Ubuntu](https://github.com/codelikeabhi/conflux/releases/download/v1.6.0/conflux-switch_1.6.0-1_amd64.deb) | `sudo apt install ./conflux-switch_1.6.0-1_amd64.deb` |
| [Fedora](https://github.com/codelikeabhi/conflux/releases/download/v1.6.0/conflux-switch-1.6.0-1.x86_64.rpm) | `sudo dnf install ./conflux-switch-1.6.0-1.x86_64.rpm` |
| [Arch Linux](https://github.com/codelikeabhi/conflux/releases/download/v1.6.0/conflux-switch-1.6.0-1-x86_64.pkg.tar.zst) | `sudo pacman -U ./conflux-switch-1.6.0-1-x86_64.pkg.tar.zst` |

Open **Conflux Switch** or run `conflux-switch` as your regular user. The preview packages are unsigned.

### Windows

On **Windows 10 or 11**, extract the [x64 ZIP](https://github.com/codelikeabhi/conflux/releases/download/v1.6.0/Conflux-1.6.0-windows-x64.zip) or [ARM64 ZIP](https://github.com/codelikeabhi/conflux/releases/download/v1.6.0/Conflux-1.6.0-windows-arm64.zip) and open **conflux-switch.exe**. Bluetooth discovery uses built-in Windows PowerShell.

On Windows and Linux, start with the terminal menu. After setup choose **Show Tray Menu** for manual switching. Keep the console open. Linux requires a [compatible tray host](Docs/Setup.md#tray-menu).

## Your First Switch

> [!IMPORTANT]
> Enable **DDC/CI** in the monitor settings and wake both computers. Some docks or monitors stop accepting commands when the other picture appears. Keep the physical **Input** menu within reach to restore the original input.

### Check Your Monitor

1. Show the computer running Conflux full screen. On Mac, Conflux detects standard displays at first launch. On Windows or Linux, choose **Check Compatibility**, then select Bluetooth, USB switch or monitor-only setup.
2. Choose the second connected input. USB-C may appear as DisplayPort. Select **Test Both Inputs** on Mac or type `TEST` in the console. Save only after seeing the other computer and the original picture return.
3. For a second monitor, test its inputs separately. Each screen needs a distinct identity. A failure can leave one screen switched, so check both pictures.

| Verify Each Display | Choose a Workspace |
|:---:|:---:|
| <img src="Docs/Previews/workspaceSetup.png" width="330" alt="Configure a monitor and test its inputs"> | <img src="Docs/Previews/workspace.png" width="330" alt="Choose Work, Personal or Mixed across two displays"> |

### Keyboard & Mouse

- **Bluetooth** · Pair both devices to each computer using separate slots. On Mac choose **Devices → Bluetooth**. On Windows or Linux choose **Follow Devices** after setup. Switch the keyboard first, wait about three seconds on Mac or five seconds on Windows and Linux, then switch the mouse. Switch both back to return.
- **USB** · Eject storage on the switch first. Choose **Devices → USB → Learn Switch** on Mac or **Set Up USB Switch** in the console. Press the switch, wait eight seconds and press again. Confirm the group before enabling Follow.

Conflux sees connections and disconnections. It cannot select Bluetooth slots or tell which computer a device joined. Sleeping peripherals or an unplugged USB hub can resemble a switch.

### Keyboard Shortcuts

| Platform | This Computer | Other Computer |
|---|---|---|
| macOS | ⌃⌥⌘1 | ⌃⌥⌘2 |
| Windows | Ctrl + Alt + Shift + 1 | Ctrl + Alt + Shift + 2 |
| Linux | Ctrl + Super + 1 | Ctrl + Super + 2 |

Enable shortcuts on the computer receiving your keystrokes. Arrival Mode offers only the local shortcut. Linux desktops may assign different keys. [Mac Shortcuts](Docs/Mac.md#keyboard-shortcuts) · [Windows & Linux Shortcuts](Docs/Setup.md#keyboard-shortcuts)

For a verified two-screen setup, try `conflux workspace mixed` on Mac, `conflux-switch mixed` on Linux or `.\conflux-switch.exe mixed` on Windows. [Mac Commands](Docs/Mac.md#command-line) · [Windows & Linux Commands](Docs/Setup.md#automation-and-recovery)

## Compatibility

Standard switching requires a monitor that advertises its inputs and reports changes reliably over DDC/CI. Check your cable and dock too. [Browse hardware results](Docs/Compatibility.md) or [share your own](https://github.com/codelikeabhi/conflux/issues/new?template=compatibility.yml).

**Preview coverage** · USB Follow and multi-monitor workspaces are experimental. Tests use simulated monitors and devices. Linux packages have run in containers. Windows builds are cross-compiled and await physical testing.

One real desk verified Bluetooth Follow in both directions between USB-C and HDMI 1 using the [LG 34U640B Mac profile](Docs/Mac.md#lg-34u640b). That display reports stale input values, so the app shows **Last Request**. [Split-screen controls](Docs/Mac.md#use-two-inputs) and [experimental network sharing](Docs/Mac.md#network-sharing-with-linux) are specific to that profile.

## Compare Apps

| App | Main Workflow | Platforms | Price |
|---|---|---|---|
| **Conflux 1.6 Preview** | Guided Bluetooth or USB switching, input tests and workspaces | macOS, Windows, Linux | Free |
| [display-switch](https://github.com/haimgel/display-switch) | USB device rules switch multiple monitor inputs | macOS, Windows, Linux | Free |
| [SimpleKVM](https://github.com/fiddyschmitt/SimpleKVM) | USB-triggered switching across monitors | macOS, Windows, Linux | Free |
| [Mac Screen Switcher](https://github.com/freeyy/mac-screen-switcher) | A Bluetooth device reconnects and brings the Mac back | macOS | Source build |
| [Lunar](https://lunar.fyi/shortcuts) | Hotkeys and Apple Shortcuts for display settings | macOS | [Free tier · Pro $23](https://lunar.fyi/) |
| [DisplayBuddy](https://displaybuddy.app/press) | Monitor controls, hotkeys and presets | macOS, Windows | [Personal $24.99 for one Mac](https://displaybuddy.app/pricing) |
| [Deskflow](https://github.com/deskflow/deskflow) | Share a keyboard and mouse over the network | macOS, Windows, Linux | Free |
| [Synergy 3 Lite](https://symless.com/synergy/purchase?sku=S3P) | Share input and clipboard across computers | macOS, Windows, Linux | [$49 for up to three computers](https://symless.com/synergy/purchase?sku=S3P) |

Each row highlights one workflow. Platform support varies by hardware and OS version. Prices in USD checked December 18, 2026.

## Help Improve Conflux

**Did your screen switch back?** Star Conflux to find it again, or [share a compatibility result](https://github.com/codelikeabhi/conflux/issues/new?template=compatibility.yml). Failed switches help too.

- [Report a Bug](https://github.com/codelikeabhi/conflux/issues/new?title=%5BBug%5D%20) · Include your OS, Conflux version, steps and what appeared on screen. Remove serial numbers, pairing codes and device addresses.
- [Suggest an Improvement](https://github.com/codelikeabhi/conflux/issues/new?title=%5BImprovement%5D%20) · Describe your desk and the action you wish were easier.
- [Contribute a Change](https://github.com/codelikeabhi/conflux/fork) · Check [existing issues](https://github.com/codelikeabhi/conflux/issues), open a focused pull request against `main` and include your test results.

## Build From Source

<details>
<summary><strong>Mac, Linux &amp; Windows Build Commands</strong></summary>

Run from the project root. Builds go into `dist/`.

**Mac** · Use full Xcode with Swift Build and the macOS 26 SDK or later. The app build extracts Shortcuts metadata with Xcode. Quit Conflux before rebuilding.

```sh
swift test
./build.sh
open dist/Conflux.app
```

For the optional encrypted loopback test, run `(cd Switch && go test -c -o ../.build/receiver-test .)` followed by `CONFLUX_TEST_GO="$PWD/.build/receiver-test" swift test`. Enable the read-only hardware test with `CONFLUX_HARDWARE=1` and the isolated window check with `CONFLUX_TEST_OWN_WINDOW=1`.

For the Stream Deck installer, see [plugin build instructions](Docs/StreamDeck.md).

**Linux & Windows** · Use Go 1.23 or later, Bash, zip and tar. For Linux packages and checksums, install [nFPM](https://nfpm.goreleaser.com/docs/configuration/) and run `./build-switch.sh --packages` in place of the last command.

```sh
(cd Switch && go test ./...)
./build-switch.sh
```

</details>

---

<p align="center">
  <a href="Docs/Mac.md#troubleshooting">Mac Troubleshooting</a> ·
  <a href="Docs/Setup.md#automation-and-recovery">Windows &amp; Linux Recovery</a> ·
  <a href="LICENSE">Apache 2.0 License</a> ·
  <a href="#conflux">Back to Top</a>
</p>
