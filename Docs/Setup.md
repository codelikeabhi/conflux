# Set Up Conflux Switch

Set up your desk from the Windows or Linux app. You can switch from the system tray, follow your devices, or use keyboard shortcuts without an open terminal. You can also use the command-line tools.

[Install](#start-the-client) · [Graphical Setup](#graphical-setup) · [Tray Menu](#tray-menu) · [Keyboard Shortcuts](#keyboard-shortcuts) · [Recovery](#automation-and-recovery)

For a tour of 1.8, see [New Tools and Test Coverage](Preview18.md). To [send a file or one copy](Transfers.md), choose **Host Here** on the computer that can accept incoming connections. Either computer can send.

## Clipboard Sync

Copy on one computer and paste on the other. Pick **one host** on your trusted local network. Either computer can copy text. You can use this independently of monitor switching and Linked Mouse.

**Pause before copying secrets.** Unmarked passwords can sync. Clipboard managers may keep copies. Clearing one clipboard does not clear the other.

### Pair Two Computers

1. Install the same build on both computers. Open **Clipboard Sync** using the clipboard icon on Mac or the desktop app on Linux and Windows.
2. Choose **Automatic** on both computers to reconnect later, or **30 Minutes** on both for a temporary session without a saved pairing.
3. Choose **Host** on the computer that can accept incoming connections. Choose **Join** on the other. Select its address from Nearby Computers in 1.8 or enter the local address without a port.
4. Compare **all six groups** on both screens. Cancel on any difference. Confirm on both computers, wait for **Syncing**, then copy a fresh line of text and paste on the other computer. Repeat in reverse.

| Platform | Automatic Startup | Requirements |
|---|---|---|
| Mac | Turn on **Launch at Login** in Sync Settings | Allow Local Network and incoming connections when hosting. |
| Linux | **Start at Login** creates the user service `conflux-clipboard` | Use a graphical systemd user session for automatic sync. Install `wl-clipboard` on Wayland or `xclip` on X11. |
| Windows | **Start at Sign-In** registers Conflux for your account | Keep the executable in its chosen location. Approve incoming connections only on a trusted private network. |

For command-line control on Linux and Windows, use `conflux-switch clipboard host` on the host and `conflux-switch clipboard pair HOST` on the joining computer. Substitute the host address for HOST. For a temporary session use `clipboard temporary` and `clipboard temporary HOST`. The same command supports `status`, `pause`, `resume`, `address HOST` and `forget`. Use `conflux-switch.exe` on Windows.

### Troubleshooting

- If no code appears, check the address, matching session types and incoming TCP **24802** on the host. Sync uses TCP **24801**. Do not expose either port to the internet. If one computer blocks incoming connections, try hosting on the other instead.
- Resume on the computer where you paused. If the host moved, update its address on the joining computer. To change roles or replace a computer, forget the saved pairing on both and pair again.
- On Linux, check `systemctl --user status conflux-clipboard` from your desktop. Clipboard access requires the desktop session and the appropriate watcher. On X11, use Copy rather than selection highlighting.
- Sync sends new plain UTF-8 text up to 64 KiB. It skips the initial clipboard, empty copies and recognized privacy markers. Very rapid changes can merge and repeated identical text may be skipped. The host wins simultaneous changes. Lock detection varies by desktop. Pause manually before sensitive work.
- Pairing compares certificates, and subsequent transfers use mutually pinned TLS 1.3. The Mac uses its Conflux identity, Linux saves pairing material in the user’s private configuration directory, and Windows uses per-user DPAPI. Conflux keeps no text history.

### Which Combinations Have Been Tested?

The table shows **Clipboard Sync** coverage since 1.7. A protocol test uses isolated clipboards. A build check alone does not verify a desktop, login service or firewall.

| Host ↓ / Join → | macOS | Linux | Windows |
|---|---|---|---|
| **macOS** | Two local endpoints | Live Mac and Arch KDE Wayland, including Arch reboot | Windows build only |
| **Linux** | Arch and Mac via a temporary test tunnel. Direct TCP timed out on the test network. | Go protocol tests and virtual desktop backends | Windows build only |
| **Windows** | Windows build only | Windows build only | Windows build only |

The ordinary Mac-hosted connection runs directly over the LAN without SSH. The tested Arch firewall blocks new inbound connections. Using Arch as the joining computer works for both directions. Linked Mouse has separate permissions and testing requirements. Monitor controls and window restoration run locally on the controlling computer.

## Linked Mouse

See [Linked Mouse](Linked.md) to send or receive pointer input for one trip. The other computer needs its own paired keyboard slot. Clipboard pairing never grants pointer access.

## Restore Windows

With a verified two-way setup, pause background controls and choose **Background Controls → Enable Window Restoration**. Conflux saves eligible window positions when switching away and tries to restore them when you switch home. Positions expire after eight hours. Closed windows stay closed.

Windows uses native window APIs. Linux requires X11 with `xprop`, `xdotool` and `wmctrl`. Wayland desktops do not offer the same window placement interface, so this option stays hidden there. On Mac, enable **Restore Windows** under **Help** and grant Accessibility access.

## Check the Hardware

- Use a monitor with DDC/CI input selection. Enable DDC/CI in its settings and start with full-screen input. A second socket alone does not guarantee software control. The cable, graphics driver and any dock must pass DDC even while another input is visible.
- Keep the monitor's physical Input menu within reach for the first test. Connect every computer and wake it before you start.
- For USB Switch Follow, use a physical USB switch that connects a group of peripherals to one computer at a time. Keep each computer’s video cable connected directly to the monitor. Safely eject storage before moving a USB switch.
- For Bluetooth Follow, pair your keyboard and mouse with each computer using separate hardware slots. Check that they type and point on each computer. Leave both connected to the computer you are setting up.
- Conflux follows the switches you press on the keyboard and mouse. It cannot remotely select a Bluetooth slot. Some receivers and devices stay connected to multiple computers simultaneously, so their switch is invisible to the OS.

## Start the Client

Run Conflux as your regular desktop user. It starts no system service. Bluetooth and USB Follow work locally. If a different computer already handles both directions for your desk, you can leave this computer as it is. For the LG 34U640B use the Mac controller.

### Linux

Run `uname -m` to check your CPU. Pick one command for your distribution from the folder containing the downloaded file.

| System | x86_64 | aarch64 |
|---|---|---|
| Debian / Ubuntu | `sudo apt install ./conflux-switch_1.8.0-1_amd64.deb` | `sudo apt install ./conflux-switch_1.8.0-1_arm64.deb` |
| Fedora | `sudo dnf install ./conflux-switch-1.8.0-1.x86_64.rpm` | `sudo dnf install ./conflux-switch-1.8.0-1.aarch64.rpm` |
| Arch / Arch Linux ARM | `sudo pacman -U ./conflux-switch-1.8.0-1-x86_64.pkg.tar.zst` | `sudo pacman -U ./conflux-switch-1.8.0-1-aarch64.pkg.tar.zst` |

These Linux packages are unsigned. If you have the checksum list, run `sha256sum --ignore-missing -c Conflux-1.8.0-linux-SHA256SUMS` in your download folder and check for the name of your file and `OK`. They depend on BlueZ, ddcutil and Zenity. Open **Conflux Switch** in your application menu. The launcher runs `conflux-switch desktop` without opening a terminal. This guide is installed at `/usr/share/doc/conflux-switch/Setup.md`. To remove the package use `sudo apt remove conflux-switch`, `sudo dnf remove conflux-switch` or `sudo pacman -R conflux-switch`.

**Portable Option** — Extract the Linux `.tar.gz` or ZIP for x64 or ARM64. Install BlueZ with `bluetoothctl` and `ddcutil` separately. On Arch use `bluez`, `bluez-utils` and `ddcutil`. Install Zenity for the graphical interface, then run `./conflux-switch desktop` from the extracted folder. For a terminal menu use `./conflux-switch` without arguments. If your ZIP tool dropped the executable bit, run `chmod +x conflux-switch` first.

**Check Access** — Confirm that `ddcutil detect` sees the display as your regular user. For Bluetooth Follow, also check that `bluetoothctl devices Connected` lists the two devices. USB discovery reads the Linux USB device tree under `/sys/bus/usb/devices`. See [ddcutil permissions](https://www.ddcutil.com/i2c_permissions/). The client needs an external DRM connector with readable EDID and a DDC bus link. It works independently of X11 or Wayland.

### Windows 10 and 11

**Windows is in preview.** Download the [Windows ZIP for x64 or ARM64](https://github.com/codelikeabhi/conflux/releases/tag/v1.8.0-windows-preview) and extract it. Both builds are unsigned. Open **Conflux.exe** for the graphical app. Keep **conflux-switch.exe** for scripts and the terminal menu. Both use the Windows monitor configuration API. Bluetooth discovery uses built-in Windows PowerShell. USB Switch Follow uses Windows SetupAPI and can run without Bluetooth or PowerShell. Device policies may block PowerShell or Windows Runtime access. Leave security settings intact.

## Graphical Setup

1. Open **Conflux.exe** on Windows or **Conflux Switch** on Linux. Choose **Compatibility Report** to check the monitor without changing inputs.
2. On a configured desk, open **Monitor Setup** first. Choose **Set Up Monitor Only** for manual control and shortcuts, **Set Up Bluetooth Follow** for a keyboard and mouse, or **Set Up USB Switch** for shared USB peripherals. Select a monitor. Follow the device prompts if shown.
3. Keep this computer full screen. For a two-computer setup, choose **Two Computers** when asked. Map the other input. USB-C may be listed as DisplayPort.
4. Choose **Run Test** to switch away and back. Keep your peripherals here. If the original picture does not return, select its input using the monitor controls.
5. Choose **Save Setup** only if you saw both pictures in order. A canceled or failed test leaves the existing setup unchanged. To add another display, use **Monitor Setup → Set Up Second Monitor** after the first round trip.
6. Choose an input to switch manually. For automatic switching select **Follow Devices**, **Keyboard Shortcuts** or the combined option and click **Enable**. Choose **Minimize to Tray** to keep the controls available in the background.

Open **Background Controls** to start following devices or enable shortcuts. **Check Background Status** shows the latest device state or error. Choose **Pause Follow and Shortcuts** to edit your setup. Closing the main window quits Conflux. Re-enable background controls the next time you launch it.

The Windows interface uses native Win32 dialogs. Linux uses GTK dialogs through Zenity. If startup fails on Linux, run `conflux-switch desktop` in a terminal to check for a missing Zenity installation or desktop session. You can use the [terminal setup](#connect-the-monitor) even without graphical tools.

USB Switch Follow and two-monitor workspaces are experimental. Linux graphical setup has been exercised in a virtual desktop with a simulated monitor. The Windows app has been cross-compiled and awaits a live Windows desktop test.

## Connect the Monitor

These steps cover the optional terminal menu. Open `conflux-switch.exe` on Windows or run `conflux-switch` on Linux.

**Manual Switching** · If you only want shortcuts or commands, choose **Set Up Monitor Only**. Select the monitor and second input, then follow steps 4 and 5 below. This skips Bluetooth discovery.

**Bluetooth Follow**

1. Choose **Check Compatibility**. Conflux looks for a valid input list and a readable current input. Check the input number against the monitor's menu. USB-C often shares DisplayPort signaling. Labels are hints.
2. Choose **Set Up Devices and Monitor**. Select your monitor, then the keyboard and mouse. The short suffixes distinguish devices with similar names.
3. Choose **Two Computers** to let one computer handle both directions. Keep this computer awake. For three or more computers choose **Arrival Mode** on **every** participating computer. Only the destination requests its own input after it sees both devices arrive. Avoid mixing these two modes.
4. Choose a second connected input for the test. Type `TEST` if ready. The test requests the second picture, checks the reply and requests the original input after a pause. Keep the devices on the original computer. If you lose the picture and the link fails, restore the original input using the monitor menu.
5. Type `YES` only after seeing both pictures. This saves a profile for this user. An incomplete test leaves the previous profile intact.
6. Choose **Follow Devices**. Leave the console running. Switch the keyboard, wait about five seconds, then switch the mouse. When both return, expect a brief delay for connection checks and monitor readback. Use Ctrl+C to stop.

## USB Switch Follow

The physical switch moves your USB peripherals. Conflux changes the video input when the learned devices leave or return.

1. Connect the switch to this computer. Choose **Set Up USB Switch**, select the monitor and click **Start Learning** or type `LEARN` in the console. Keep other USB connections unchanged.
2. When prompted, press the physical switch once. Wait eight seconds and press it again. Keep the monitor on this computer during learning. Conflux waits up to 35 seconds and displays the group that moved. Choose **Use This Group** or type `YES` in the console only if the list matches your switch.
3. Choose **Two Computers** for one awake controller or **Arrival Mode** on each participating computer. Choose the second connected input. Select **Run Test** and **Save Setup** only after seeing both pictures. In the console use `TEST` followed by `YES`. Recover with the monitor’s Input menu if needed.
4. Choose **Follow Devices**. Wait for **USB here**. Press the switch, wait for the new picture and let Conflux finish its readback before pressing again.

Conflux checks the USB group every 1.5 seconds while following and waits for three seconds of stable presence or absence. Startup, long gaps, scan errors and unrelated device changes reset detection. A full disconnect or prolonged power loss can look like a button press. Choose Arrival Mode on both hosts to avoid switching away on a disconnect. Pause Follow or press Ctrl+C in the console before unplugging the switch. Moving ports or changing peripherals may require learning again. Setup saves hashes of USB identities locally, without reading key presses.

## Two Monitors

Start with a verified two-way setup. Choose **Monitor Setup → Set Up Second Monitor**. Select the second screen, map the same two computers and confirm a second round trip. Both monitors must be distinguishable. Linux rejects duplicate EDIDs. In Arrival Mode, only one screen is available.

| Action | Screen 1 | Screen 2 |
|---|---|---|
| This Computer | Local | Local |
| Other Computer | Other | Other |
| Mixed | Local | Other |
| Reverse Mixed | Other | Local |

If Conflux runs on your personal laptop, **This Computer** shows your personal workspace and **Other Computer** shows work. The first two actions also run from Follow Devices and keyboard shortcuts. Mixed presets are available from the menu or commands. They change monitor inputs only. A later Follow event will select the same computer on both screens.

Conflux checks both routes before switching and verifies each screen separately. If one fails, the first screen may already have switched. No automatic rollback occurs. Use the Input menu on the affected screen, check the cable and repeat setup if necessary. Running any first-monitor setup again replaces the entire profile when confirmed.

## Compatibility Report

Choose **Compatibility Report** or run `conflux-switch report` for a read-only check. It lists advertised inputs, the monitor’s current reading and any stored visual confirmation from setup. It omits device names, IDs, raw errors and serial numbers. Nothing is uploaded. Review the output before sharing it and add the monitor model, cable, dock, and whether each direction worked. Keep `scan`, `status` and the saved configuration private because these can contain identifying information.

## Tray Menu

Choose **Minimize to Tray** in the graphical app after verifying a monitor. Right-click the Conflux icon to select a destination or a mixed preset. Active Follow and shortcut controls keep running. Choose **Open Conflux** to return to your settings or **Quit Conflux** to exit.

Windows uses the [notification area](https://learn.microsoft.com/en-us/windows/win32/shell/notification-area). Check hidden icons if needed. Linux requires a desktop with [StatusNotifierItem](https://specifications.freedesktop.org/status-notifier-item/latest-single/) and D-Bus menu support. If your desktop lacks a compatible host, keep the app window open.

The separate `conflux-switch tray` command provides a manual tray menu for terminal users. Keep its console open and choose **Quit Tray** when finished. Close terminal listeners before starting the graphical app.

## Keyboard Shortcuts

For optional keys to return just one screen in 1.8, see [Display Recovery](Diagnostics.md#return-with-a-keyboard-shortcut).

After setup, choose **Keyboard Shortcuts**. Choose **Follow Devices + Keyboard Shortcuts** to enable both modes. If using the terminal menu, leave the console open and press Ctrl+C to stop. The keyboard must send keys to the computer running Conflux.

| Platform | This Computer | Other Computer |
|---|---|---|
| Windows | Ctrl + Alt + Shift + 1 | Ctrl + Alt + Shift + 2 |
| Linux | Ctrl + Super + 1 | Ctrl + Super + 2 |

**Windows** · Conflux uses [RegisterHotKey](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-registerhotkey). If another application owns a shortcut, set different digits before launching Conflux in PowerShell.

```powershell
$env:CONFLUX_KEYS = "78"
.\conflux-switch.exe shortcuts
```

**Linux** · Approve the [desktop shortcut request](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html) if prompted. Your desktop decides which keys to assign. Check the desktop shortcut settings for the approved combinations. To suggest 7 and 8, run `CONFLUX_KEYS=78 conflux-switch shortcuts`.

If your desktop lacks the portal, bind `/usr/bin/conflux-switch home` and `/usr/bin/conflux-switch other` as custom keyboard shortcuts in the desktop settings. For a portable installation use the absolute path to the executable. In Arrival Mode only bind `home`.

## Automation and Recovery

Run with a single argument instead of using the menu. For a portable Linux build use `./conflux-switch`. On Windows use `.\conflux-switch.exe` as the command name.

| Command | Purpose |
|---|---|
| `conflux-switch desktop` | Open the graphical desktop controls |
| `conflux-switch scan` | Read-only compatibility check |
| `conflux-switch report` | Print a compatibility report without identifiers |
| `conflux-switch setup --usb` | Learn a USB switch and test the monitor |
| `conflux-switch setup --second` | Verify a second monitor for a two-way setup |
| `conflux-switch mixed` | Select local on screen 1 and other on screen 2 |
| `conflux-switch reverse-mixed` | Select other on screen 1 and local on screen 2 |
| `conflux-switch setup` | Interactive selection and test |
| `conflux-switch setup --manual` | Test the monitor without Bluetooth |
| `conflux-switch tray` | Show verified destinations in the system tray |
| `conflux-switch shortcuts` | Enable platform shortcuts |
| `conflux-switch watch --shortcuts` | Enable shortcuts and the configured Follow mode together |
| `conflux-switch status` | Show the selected devices and monitor reading |
| `conflux-switch watch` | Follow until stopped |
| `conflux-switch home` | Select the saved local input |
| `conflux-switch other` | Select the verified second input in two-computer mode |

Run one listener per computer. Pause in the app or press Ctrl+C in the terminal before changing your setup. If the monitor is busy, wait for the current switch to finish. The profile is stored under `Conflux/switch.json` in the user configuration directory, typically `~/.config` on Linux or `%AppData%` on Windows. Run setup again after re-pairing, moving cables or replacing a monitor.

If Bluetooth Follow misses a transfer, return both devices to the controller, wait for **Both here**, and switch them individually within 20 seconds. Switching both at the same instant resembles turning Bluetooth off. If both peripherals go to sleep, a false switch is also possible. In Arrival Mode, leave both devices on the other computer long enough for the local watcher to see **Both away**.

If the screen stays dark, use the monitor's Input menu. A failed or stale readback stops automatic control. Standard switching requires working MCCS VCP 0x60 in both directions. This client excludes the LG 34U640B with stale input readings. Use the Mac app for that model. PBP, PIP and vendor extensions are outside this client.
