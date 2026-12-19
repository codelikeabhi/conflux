<p align="center">
  <img src="Docs/Previews/mark.png" width="88" height="88" alt="Conflux logo">
</p>

<h1 align="center"><a name="conflux"></a>Conflux</h1>

<p align="center">
  <strong>One Desk. Any Computer.</strong><br>
  Switch your Keyboard and Mouse. Your Screens follow.<br>
  Keep your existing hardware. Skip the expensive KVM.
</p>

<p align="center">
  <a href="#installation"><strong>Get Conflux 1.8 Preview</strong></a> ·
  <a href="#compatibility">Will It Work on My Desk?</a> ·
  <a href="#compare-apps">Compare Apps</a> ·
  <a href="#new-in-18">New in 1.8</a>
</p>

Conflux is a free, open-source app for **macOS, Windows and Linux**. Switch your Bluetooth devices or press your USB switch. Conflux changes the input on each [compatible monitor](#compatibility) over the video cables you already use.

https://github.com/user-attachments/assets/2a42da42-62e8-4eac-a191-f11f7e0cc135

<p align="center">
  <strong>One Desk</strong> · 30 seconds · Unmute for music ·
  <a href="https://github.com/codelikeabhi/conflux/releases/download/v1.6.0/Conflux-One-Desk.mp4">Download MP4 (1080p)</a>
</p>

## Choose Your Setup

Your hardware moves the keyboard and mouse between computers. Conflux handles the screens.

| Bluetooth Follow | USB Switch Follow · Experimental |
|:---|:---|
| Use a multi-device keyboard and mouse, even from different brands. Change their Bluetooth slots one at a time. | Teach Conflux which devices move together. One press on your existing USB switch moves the devices and changes the picture. |
| <img src="Docs/Previews/bluetooth.png" width="330" alt="Conflux on Mac with a Kreo keyboard and an Amkette mouse ready to switch"> | <img src="Docs/Previews/usbGroup.png" width="330" alt="Review a keyboard, mouse and hub before enabling USB Switch Follow"> |

- **Two monitors?** Switch both together or keep one computer on each screen with [Mixed](#two-monitors). Multi-monitor switching is experimental.
- **Can’t install apps on your work laptop?** Run Conflux on your personal computer and keep it awake. If your monitors can [switch back](#compatibility), that’s the only installation you need. The computers can even be on separate networks.
- **Three or more computers?** Use [Arrival Mode](Docs/Mac.md#arrival-mode) on each computer. Each one selects its own input when your devices connect.
- **Only switching the picture?** Use a [keyboard shortcut](#keyboard-shortcuts), the menu bar, the system tray or a command.

## Compatibility

**Can your monitor switch back?** Some monitors stop accepting commands from a computer as soon as its picture disappears. Test the return trip with the cables and dock you plan to use.

1. Connect both computers to separate video inputs. Enable **DDC/CI** in the monitor menu so Conflux can send commands over the video cable.
2. [Check compatibility](Docs/Compatibility.md#start-without-switching) without changing the picture. Standard displays need to list their inputs and report the current one reliably. If detection fails through a dock, try a direct cable.
3. [Test both directions](#your-first-switch) before enabling Follow. If only the first switch works, keep a way to return using the monitor’s **Input** menu.

<details>
<summary><strong>What’s been tested on real hardware?</strong></summary>

Bluetooth Follow switched an LG 34U640B from a Mac on USB-C to an Arch Linux laptop on HDMI 1 and back. The keyboard and mouse came from different brands. This monitor needs a [dedicated Mac profile](Docs/Mac.md#lg-34u640b) because its input reading stays stale. **Last Request** shows the command Conflux sent. [Split-screen controls](Docs/Mac.md#use-two-inputs) are specific to this profile.

USB Switch Follow and multi-monitor workspaces have automated tests with simulated hardware. Physical testing is still pending. File transfers passed in both directions between a Mac and Arch Linux over Wi-Fi. Linux packages also ran in containers. Windows builds are cross-compiled and still need desktop testing.

[Browse Hardware Results](Docs/Compatibility.md#hardware-results) · [Share Your Result](https://github.com/codelikeabhi/conflux/issues/new?template=compatibility.yml)

</details>

## Installation

[**Download the 1.8 preview**](https://github.com/codelikeabhi/conflux/releases/tag/v1.8.0) · [macOS](#macos) · [Linux](#linux) · [Windows](#windows) · [Build From Source](#build-from-source)

Start with the computer you can keep awake. Follow the guide for [Mac](Docs/Mac.md) or [Windows and Linux](Docs/Setup.md). [Verify downloads with SHA-256](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/Conflux-1.8.0-SHA256SUMS).

### macOS

On an **Apple Silicon Mac running macOS 13 or later**, install the menu bar app and command-line tool with [Homebrew](https://brew.sh/).

```sh
brew tap codelikeabhi/conflux https://github.com/codelikeabhi/conflux.git
brew install --cask codelikeabhi/conflux/conflux
```

Or extract the [Mac ZIP](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/Conflux-1.8.0-macOS-arm64.zip) and move **Conflux.app** to Applications. Open Conflux and click its menu bar icon. The preview is ad hoc signed and unnotarized. If macOS blocks it, [build locally](#build-from-source). See [Homebrew Setup](Docs/Mac.md#homebrew-setup) for updates and removal.

### Linux

Run `uname -m`. For **x86_64**, download the package for your distribution and run the corresponding command from your download folder. See [ARM64 and portable builds](Docs/Setup.md#linux) for other options.

| Distribution | Install |
|---|---|
| [Debian / Ubuntu](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/conflux-switch_1.8.0-1_amd64.deb) | `sudo apt install ./conflux-switch_1.8.0-1_amd64.deb` |
| [Fedora](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/conflux-switch-1.8.0-1.x86_64.rpm) | `sudo dnf install ./conflux-switch-1.8.0-1.x86_64.rpm` |
| [Arch Linux](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/conflux-switch-1.8.0-1-x86_64.pkg.tar.zst) | `sudo pacman -U ./conflux-switch-1.8.0-1-x86_64.pkg.tar.zst` |

Open **Conflux Switch** from your application menu or run `conflux-switch desktop` as your regular user. The preview packages are unsigned.

### Windows

On **Windows 10 or 11**, extract the [x64 ZIP](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/Conflux-1.8.0-windows-x64.zip) or [ARM64 ZIP](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/Conflux-1.8.0-windows-arm64.zip) and open **Conflux.exe**. Keep **conflux-switch.exe** for terminal commands. Bluetooth discovery uses built-in Windows PowerShell.

On Windows and Linux, use [Graphical Setup](Docs/Setup.md#graphical-setup), then choose **Minimize to Tray** to keep the controls available. Linux requires a [compatible tray host](Docs/Setup.md#tray-menu).

## Your First Switch

> [!IMPORTANT]
> Wake both computers and leave the keyboard and mouse connected to the computer running Conflux. If the picture doesn’t return, use the monitor’s **Input** menu to select the original port.

1. **Start full screen.** On Mac, open **Help → Check Compatibility**. On Windows or Linux, choose **Compatibility Report**, then select Bluetooth, USB switch or monitor-only setup.
2. **Choose the other input.** Match the cable to the port on your monitor. USB-C may appear as DisplayPort.
3. **Watch the round trip.** Choose **Test Both Inputs** in standard Mac setup or **Run Test** on Windows and Linux. Save only if you see the second computer and then the original picture.

### Keyboard & Mouse

- **Bluetooth** · Pair both devices to each computer using separate slots. On Mac choose **Devices → Bluetooth**. On Windows or Linux choose **Background Controls → Follow Devices** after setup. Switch the keyboard first, wait about three seconds on Mac or five seconds on Windows and Linux, then switch the mouse. Switch both back to return.
- **USB** · Eject storage on the switch first. Choose **Devices → USB → Learn Switch** on Mac or **Set Up USB Switch** on Windows and Linux. Press the switch, wait eight seconds and press again. Confirm the group before enabling Follow.

Conflux sees connections and disconnections. It cannot select Bluetooth slots or tell which computer a device joined. Sleeping peripherals or an unplugged USB hub can resemble a switch.

### Keyboard Shortcuts

| Platform | This Computer | Other Computer |
|---|---|---|
| macOS | ⌃⌥⌘1 | ⌃⌥⌘2 |
| Windows | Ctrl + Alt + Shift + 1 | Ctrl + Alt + Shift + 2 |
| Linux | Ctrl + Super + 1 | Ctrl + Super + 2 |

Enable shortcuts on the computer receiving your keystrokes. Arrival Mode offers only the local shortcut. Linux desktops may assign different keys. [Mac Shortcuts](Docs/Mac.md#keyboard-shortcuts) · [Windows & Linux Shortcuts](Docs/Setup.md#keyboard-shortcuts)

### Two Monitors

Test each monitor separately before switching them together. Each needs a distinct identity. A failed switch can leave one screen on the original input.

| Verify Each Display | Choose a Workspace |
|:---:|:---:|
| <img src="Docs/Previews/workspaceSetup.png" width="330" alt="Configure a monitor and test its inputs"> | <img src="Docs/Previews/workspace.png" width="330" alt="Choose Work, Personal or Mixed across two displays"> |

Choose **Work** or **Personal** on Mac to put the same computer on both displays. Choose **Mixed** to keep one screen on each computer. For a verified two-screen setup, try `conflux workspace mixed` on Mac, `conflux-switch mixed` on Linux or `.\conflux-switch.exe mixed` on Windows. [Mac Commands](Docs/Mac.md#command-line) · [Windows & Linux Commands](Docs/Setup.md#automation-and-recovery)

## New in 1.8

**Move a file, share one copy or get a screen back.** Choose what to share each time, even if only one computer can accept connections.

| Feature | What You Can Do |
|---|---|
| [Send & Receive](Docs/Transfers.md) | Send one file up to 256 MiB or one clipboard copy. Either computer can host. Compare the code and approve on both screens. |
| [Nearby Computers](Docs/Preview18.md#nearby-computers) | Find a host on your local network. If Wi-Fi filters announcements, use a saved address or enter it manually. |
| [Desk Diagnostics](Docs/Diagnostics.md) | Check each connection and return an individual display when the other screen stops responding. |
| [Monitor Database](Docs/CompatibilityDatabase.md) | See which setups have been tested and what still needs a local check. |
| [Switch Pair](Docs/Preview18.md#switch-pair) | Try moving a compatible Logitech Bluetooth pair to another slot. Experimental, with limited hardware coverage. |
| [Software Updates](Docs/Updates.md) | Check for new versions and verify a download before installing it yourself. Enable previews to see prereleases. |

## More Ways to Use Conflux

Clipboard Sync and Linked Mouse need Conflux on **both computers** and a trusted local network. You approve each feature separately.

| Feature | What You Can Do |
|---|---|
| [Clipboard Sync](Docs/Setup.md#clipboard-sync) | Copy on one computer and paste on the other. Choose which computer hosts. Pair once or share text for 30 minutes. Pause before copying secrets. |
| [Linked Mouse](Docs/Linked.md) | Switch only your keyboard. Share the mouse for one trip with your permission. |
| [Apple Shortcuts](Docs/Mac.md#shortcuts-and-sharing) | Switch a display or check compatibility. Ad hoc builds may require the **Run Shell Script** fallback. |
| [Stream Deck](Docs/StreamDeck.md) | [Download the plugin](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/Conflux-1.8.0.streamDeckPlugin) and assign a display or workspace to a key on Mac or Windows. |
| [Desktop Setup](Docs/Setup.md#graphical-setup) | Open **Conflux.exe** on Windows or **Conflux Switch** on Linux. Minimize to the tray without keeping a console open. |
| [Restore Windows](Docs/Setup.md#restore-windows) | Restore eligible windows on [Mac](Docs/WindowsOnMac.md), Windows or Linux X11 when you return. |

We tested Clipboard Sync between a Mac and an Arch Linux desktop. [See results for each OS pairing](Docs/Setup.md#which-combinations-have-been-tested). Linked Mouse has passed encrypted loopback and virtual desktop tests. We still need live tests for mouse handoff, Stream Deck and restoring third-party windows.

## Compare Apps

Choose Conflux if your keyboard and mouse already switch computers and you want the monitor to follow. If you want to move the pointer across separate screens and type on either computer over the network, start with Deskflow or Synergy.

| App | Main Workflow | Platforms | Price |
|---|---|---|---|
| **Conflux 1.8 Preview** | Guided Bluetooth or USB switching, input tests and workspaces | macOS, Windows, Linux | Free |
| [display-switch](https://github.com/haimgel/display-switch) | USB device rules switch multiple monitor inputs | macOS, Windows, Linux | Free |
| [SimpleKVM](https://github.com/fiddyschmitt/SimpleKVM) | USB-triggered switching across monitors | macOS, Windows, Linux | Free |
| [Mac Screen Switcher](https://github.com/freeyy/mac-screen-switcher) | A Bluetooth device reconnects and brings the Mac back | macOS | Source build |
| [Lunar](https://lunar.fyi/shortcuts) | Hotkeys and Apple Shortcuts for display settings | macOS | [Free tier · Pro $23](https://lunar.fyi/) |
| [DisplayBuddy](https://displaybuddy.app/press) | Monitor controls, hotkeys and presets | macOS, Windows | [Personal $24.99 for one Mac](https://displaybuddy.app/pricing) |
| [Deskflow](https://github.com/deskflow/deskflow) | Share a keyboard and mouse over the network | macOS, Windows, Linux | Free |
| [Synergy 3 Lite](https://symless.com/synergy/purchase?sku=S3P) | Share input and clipboard across computers | macOS, Windows, Linux | [$49 for up to three computers](https://symless.com/synergy/purchase?sku=S3P) |

Each row highlights one workflow. Platform support varies by hardware and OS version. Prices in USD checked December 18, 2026.

## Help Improve Conflux

**Did your screen switch back?** [Share your setup](https://github.com/codelikeabhi/conflux/issues/new?template=compatibility.yml) so the next person with your monitor knows what to expect. Include the cable, dock and what happened in each direction. Failed switches help too.

If Conflux saves you a trip to the monitor buttons, **star the project on GitHub** to help others find it.

- [Report a Bug](https://github.com/codelikeabhi/conflux/issues/new?title=%5BBug%5D%20) · Include your OS, Conflux version, steps and what appeared on screen. Remove serial numbers, pairing codes and device addresses.
- [Suggest an Improvement](https://github.com/codelikeabhi/conflux/issues/new?title=%5BImprovement%5D%20) · Describe your desk and the action you wish were easier.
- [Contribute a Change](https://github.com/codelikeabhi/conflux/fork) · Check [existing issues](https://github.com/codelikeabhi/conflux/issues), open a focused pull request against `main` and include your test results.

## Build From Source

[Explore the 1.8 guide and test results](Docs/Preview18.md) before trying experimental features.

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

For a live Mac network test, open the built **Conflux.app** and start sharing from its menu. Keep standalone test programs on loopback. Running a separate listener can trigger a firewall prompt under the test program’s name.

Run the simulated Bluetooth slot tests with `(cd Switch && python3 -B -m unittest slots_test.py)`. To test discovery and file transfers on two isolated Linux hosts after a portable build, use `python3 Tests/NetworkTransfer.py dist/portable/linux-x64/conflux-switch LOCAL_IMAGE`. Choose a local Docker image with standard shell utilities and use `linux-arm64` for an ARM host.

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
  <a href="#help-improve-conflux">Contribute</a> ·
  <a href="LICENSE">Apache 2.0 License</a> ·
  <a href="#conflux">Back to Top</a>
</p>
