<p align="center">
  <a name="conflux"></a>
  <img src="Docs/Previews/mark.png" width="68" alt="Conflux logo"><br>
  <strong>Conflux</strong>
</p>

<h1 align="center">One Desk. Any&nbsp;Computer.</h1>

<p align="center">
  <strong>Switch your Keyboard and Mouse. Your&nbsp;Screens&nbsp;follow.</strong><br>
  Keep your existing hardware. Skip the expensive KVM.
</p>

<p align="center">
  <strong>Download</strong> <a href="#macos">Mac</a> ·
  <a href="#linux">Linux</a> ·
  <a href="#windows">Windows&nbsp;Preview</a>
</p>

<p align="center">
  <img src="Docs/Previews/desk.svg" width="100%" alt="Two laptops connected to one ultrawide monitor over USB-C and HDMI, sharing a keyboard and mouse">
</p>

**Go from work to personal without reaching behind your monitor.** When your keyboard and mouse switch computers, Conflux changes the input on each compatible screen over the video cable you already use.

<p align="center">
  <strong>Free and open source</strong> · No account · Works offline for screen switching<br>
  <a href="#compatibility">Check my setup</a> ·
  <a href="#new-in-18">New in 1.8</a> ·
  <a href="#compare-apps">Compare apps</a>
</p>

## Choose Your Setup

| Bluetooth Follow | USB Switch Follow |
|:---:|:---:|
| <img src="Docs/Previews/bluetooth.png" width="310" alt="Bluetooth Follow with a Kreo keyboard and an Amkette mouse connected to the same Mac"> | <img src="Docs/Previews/usbGroup.png" width="310" alt="Conflux recognizing the keyboard, mouse and hub on a USB switch"> |
| Switch the keyboard, then the mouse. Use different brands, as long as both devices have a Bluetooth slot for each computer. | Teach Conflux which devices share a USB switch. One press moves the devices and the picture. **Experimental.** |

**Locked-down work laptop?** Install Conflux on your personal computer and keep it awake. If your monitor accepts commands while showing the other input, that single installation handles both directions. The computers can even be on different networks.

**Just want to switch the screen?** Use the menu bar, system tray or a [keyboard shortcut](#keyboard-shortcuts). Your keyboard and mouse stay where they are.

**Two monitors?** Switch both together or [keep one computer on each screen](#two-monitors).

**More than two computers?** Set up [Arrival Mode](Docs/Mac.md#arrival-mode) on each one. The computer that receives your devices selects its own input.

### See It in 30 Seconds

https://github.com/user-attachments/assets/2a42da42-62e8-4eac-a191-f11f7e0cc135

<p align="center">
  <em>One Desk</em> &nbsp; · &nbsp; Unmute for music &nbsp; · &nbsp;
  <a href="https://github.com/codelikeabhi/conflux/releases/download/v1.6.0/Conflux-One-Desk.mp4">Download the film in 1080p</a>
</p>

## New in 1.8

### Copy Here. Paste There.

Copy a link on one computer and paste it on the other. Send a PDF across the desk without emailing it to yourself.

| [Clipboard Sync](Docs/Setup.md#clipboard-sync) | [Send & Receive](Docs/Transfers.md) |
|:---:|:---:|
| <img src="Docs/Previews/clipboard.png" width="310" alt="Clipboard Sync with Automatic and 30 Minutes options"> | <img src="Docs/Previews/transfer.png" width="310" alt="Send and Receive lets either computer host a file or one-time clipboard transfer"> |
| Pair once for everyday copy and paste, or share plain text for 30 minutes. Pause before copying passwords. | Send one copy or a file up to 256 MiB. Compare the code on both screens and approve the transfer. |

For sharing, install Conflux on both computers on a trusted local network. Either computer can send. For a one-time transfer, choose **Host Here** on one and **Join a Host** on the other. [Nearby Computers](Docs/Preview18.md#nearby-computers) helps you find it.

### Get a Screen Back

If one display stops responding, [Desk Diagnostics](Docs/Diagnostics.md) checks the connections and lets you bring back a reachable screen on its own. The [Monitor Database](Docs/CompatibilityDatabase.md) shows what’s worked on other desks.

Also in 1.8 &nbsp; · &nbsp; [Verified update downloads](Docs/Updates.md) &nbsp; · &nbsp; [Experimental Logitech Switch Pair](Docs/Preview18.md#switch-pair) &nbsp; · &nbsp; [Test coverage](Docs/Preview18.md#what-has-been-tested)

## Compatibility

**The most important test is switching back.** Some monitors accept commands only from the computer currently on screen.

1. Connect each computer to a different monitor input. Enable **DDC/CI** in the monitor menu.
2. [Check compatibility](Docs/Compatibility.md#start-without-switching) without changing the picture. If the monitor doesn’t respond through a dock, try a direct cable.
3. [Test both directions](#your-first-switch) before enabling Follow. If the picture stays on the other computer, return using the monitor’s **Input** menu.

<details>
<summary><strong>What’s been tested on real hardware?</strong></summary>

Bluetooth Follow switched an LG 34U640B between a Mac on USB-C and an Arch Linux laptop on HDMI 1. The keyboard and mouse came from different brands. This monitor uses a [dedicated Mac profile](Docs/Mac.md#lg-34u640b) because its input reading stays stale. **Last Request** shows the command sent. [Split-screen controls](Docs/Mac.md#use-two-inputs) are specific to that profile.

The installed Mac and Linux apps synced text both ways over Wi-Fi. Direct file transfers passed with the Mac hosting. USB Switch Follow and multi-monitor workspaces have automated tests with simulated hardware. Windows builds still need desktop testing.

[Browse hardware results](Docs/Compatibility.md#hardware-results) · [Share your result](https://github.com/codelikeabhi/conflux/issues/new?template=compatibility.yml)

</details>

## Installation

[**Conflux 1.8 · Stable for macOS and Linux**](https://github.com/codelikeabhi/conflux/releases/tag/v1.8.0) &nbsp; · &nbsp; [Windows Preview](https://github.com/codelikeabhi/conflux/releases/tag/v1.8.0-windows-preview) &nbsp; · &nbsp; [Build From Source](#build-from-source)

### macOS

On an **Apple Silicon Mac running macOS 13 or later**, install the menu bar app and command-line tool with [Homebrew](https://brew.sh/).

```sh
brew tap codelikeabhi/conflux https://github.com/codelikeabhi/conflux.git
brew install --cask codelikeabhi/conflux/conflux
```

Or extract the [Mac ZIP](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/Conflux-1.8.0-macOS-arm64.zip) and move **Conflux.app** to Applications. Open Conflux and click its menu bar icon. The Mac app is ad hoc signed and unnotarized. If macOS blocks it, [build locally](#build-from-source). See [Homebrew Setup](Docs/Mac.md#homebrew-setup) for updates and removal.

### Linux

Run `uname -m`. For **x86_64**, download the package for your distribution and run the corresponding command from your download folder. See [ARM64 and portable builds](Docs/Setup.md#linux) for other options.

| Distribution | Install |
|---|---|
| [Debian / Ubuntu](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/conflux-switch_1.8.0-1_amd64.deb) | `sudo apt install ./conflux-switch_1.8.0-1_amd64.deb` |
| [Fedora](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/conflux-switch-1.8.0-1.x86_64.rpm) | `sudo dnf install ./conflux-switch-1.8.0-1.x86_64.rpm` |
| [Arch Linux](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/conflux-switch-1.8.0-1-x86_64.pkg.tar.zst) | `sudo pacman -U ./conflux-switch-1.8.0-1-x86_64.pkg.tar.zst` |

Open **Conflux Switch** from your application menu or run `conflux-switch desktop` as your regular user. Linux packages are unsigned.

[Mac and Linux checksums](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/Conflux-1.8.0-SHA256SUMS) · [Mac setup](Docs/Mac.md) · [Linux setup](Docs/Setup.md#linux)

### Windows

**[Windows Preview](https://github.com/codelikeabhi/conflux/releases/tag/v1.8.0-windows-preview)** · [Windows checksums](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0-windows-preview/Conflux-1.8.0-windows-SHA256SUMS)

On **Windows 10 or 11**, extract the [x64 ZIP](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0-windows-preview/Conflux-1.8.0-windows-x64.zip) or [ARM64 ZIP](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0-windows-preview/Conflux-1.8.0-windows-arm64.zip) and open **Conflux.exe**. Keep **conflux-switch.exe** for terminal commands. These builds are unsigned and awaiting live Windows testing.

On Windows and Linux, use [Graphical Setup](Docs/Setup.md#graphical-setup), then choose **Minimize to Tray** to keep the controls available. Linux requires a [compatible tray host](Docs/Setup.md#tray-menu).

## Your First Switch

> [!IMPORTANT]
> Wake both computers and leave the keyboard and mouse connected to the computer running Conflux. If the picture doesn’t return, use the monitor’s **Input** menu to select the original port.

1. **Start full screen.** On Mac, open **Help → Compatibility**. On Windows or Linux, choose **Compatibility Report**, then select Bluetooth, USB switch or monitor-only setup.
2. **Choose the other input.** Match the cable to the port on your monitor. USB-C may appear as DisplayPort.
3. **Watch the round trip.** Choose **Test Both Inputs** in standard Mac setup or **Run Test** on Windows and Linux. Save only if you see the second computer and then the original picture.

### Keyboard & Mouse

- **Bluetooth** · Pair both devices to each computer using separate slots. On Mac choose **Devices → Bluetooth**. On Windows or Linux choose **Background Controls → Follow Devices** after setup. Switch the keyboard first, wait about three seconds on Mac or five seconds on Windows and Linux, then switch the mouse. Switch both back to return.
- **USB** · Eject storage on the switch first. Choose **Devices → USB → Learn Switch** on Mac or **Set Up USB Switch** on Windows and Linux. Press the switch, wait eight seconds and press again. Confirm the group before enabling Follow.

Bluetooth Follow uses connection changes. It cannot tell which computer a device joined. Sleeping peripherals or an unplugged USB hub can resemble a switch.

### Keyboard Shortcuts

| Platform | This Computer | Other Computer |
|---|---|---|
| macOS | ⌃⌥⌘1 | ⌃⌥⌘2 |
| Windows | Ctrl + Alt + Shift + 1 | Ctrl + Alt + Shift + 2 |
| Linux | Ctrl + Super + 1 | Ctrl + Super + 2 |

Enable shortcuts on the computer receiving your keystrokes. Arrival Mode offers only the local shortcut. Linux desktops may assign different keys. [Mac Shortcuts](Docs/Mac.md#keyboard-shortcuts) · [Windows & Linux Shortcuts](Docs/Setup.md#keyboard-shortcuts)

### Two Monitors

**Experimental.** Test each monitor separately before switching them together. Each needs a distinct identity. A failed switch can leave one screen on the original input.

| Verify Each Display | Choose a Workspace |
|:---:|:---:|
| <img src="Docs/Previews/workspaceSetup.png" width="330" alt="Configure a monitor and test its inputs"> | <img src="Docs/Previews/workspace.png" width="330" alt="Choose Work, Personal or Mixed across two displays"> |

Choose **Work** or **Personal** on Mac to put the same computer on both displays. Choose **Mixed** to keep one screen on each computer. For a verified two-screen setup, try `conflux workspace mixed` on Mac, `conflux-switch mixed` on Linux or `.\conflux-switch.exe mixed` on Windows. [Mac Commands](Docs/Mac.md#command-line) · [Windows & Linux Commands](Docs/Setup.md#automation-and-recovery)

## More Ways to Use Conflux

- **Keep your mouse on one computer.** [Linked Mouse](Docs/Linked.md) lets you switch just the keyboard and share the pointer for one trip. Both computers need Conflux and a trusted local network.
- **Give each computer a key.** Assign a display or workspace in [Stream Deck](Docs/StreamDeck.md) on Mac or Windows. [Download the plugin](https://github.com/codelikeabhi/conflux/releases/download/v1.8.0/Conflux-1.8.0.streamDeckPlugin).
- **Automate your setup.** Use [Apple Shortcuts](Docs/Mac.md#shortcuts-and-sharing) or the [command line](Docs/Setup.md#automation-and-recovery). Ad hoc Mac builds may need the **Run Shell Script** fallback.
- **Put your windows back.** Restore eligible windows on [Mac](Docs/WindowsOnMac.md), [Windows or Linux X11](Docs/Setup.md#restore-windows) when you return.

[See what’s been tested](Docs/Preview18.md#what-has-been-tested) before relying on experimental features.

## Compare Apps

Conflux is for desks where two computers share a monitor. If you want to move the pointer across separate screens and type on either computer over the network, start with Deskflow or Synergy.

| App | Main Workflow | Platforms | Price |
|---|---|---|---|
| **Conflux 1.8** | Make your screens follow your keyboard and mouse | macOS, Linux, Windows (preview) | Free |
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

If Conflux earned a spot on your desk, **[star the project on GitHub](https://github.com/codelikeabhi/conflux)** to help others find it.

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
