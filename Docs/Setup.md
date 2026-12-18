# Set Up Conflux Switch

Use this guide for the Windows and Linux preview. The Mac app has a separate native setup panel. You can mix operating systems on the same monitor.

## Check the Hardware

- Use a monitor with DDC/CI input selection. Enable DDC/CI in its settings and start with full-screen input. A second socket alone does not guarantee software control. The cable, graphics driver and any dock must pass DDC even while another input is visible.
- Keep the monitor's physical Input menu within reach for the first test. Connect every computer and wake it before you start.
- For Bluetooth Follow, pair your keyboard and mouse with each computer using separate hardware slots. Check that they type and point on each computer. Leave both connected to the computer you are setting up.
- Conflux follows the switches you press on the keyboard and mouse. It cannot remotely select a Bluetooth slot. Some receivers and devices stay connected to multiple computers simultaneously, so their switch is invisible to the OS.

## Start the Client

Conflux Switch runs in a terminal under your normal user account. It starts no background service and opens no network listener. Use the Mac app as the controller for the LG 34U640B. Its Linux laptop needs no package for Bluetooth follow.

### Linux

Run `uname -m` to check your CPU. Pick one command for your distribution from the folder containing the downloaded file.

| System | x86_64 | aarch64 |
|---|---|---|
| Debian / Ubuntu | `sudo apt install ./conflux-switch_1.5.0-1_amd64.deb` | `sudo apt install ./conflux-switch_1.5.0-1_arm64.deb` |
| Fedora | `sudo dnf install ./conflux-switch-1.5.0-1.x86_64.rpm` | `sudo dnf install ./conflux-switch-1.5.0-1.aarch64.rpm` |
| Arch / Arch Linux ARM | `sudo pacman -U ./conflux-switch-1.5.0-1-x86_64.pkg.tar.zst` | `sudo pacman -U ./conflux-switch-1.5.0-1-aarch64.pkg.tar.zst` |

These local preview packages are unsigned. If you have the checksum list, run `sha256sum --ignore-missing -c Conflux-1.5.0-linux-SHA256SUMS` in your download folder and check for the name of your file and `OK`. They declare BlueZ and ddcutil dependencies. Open **Conflux Switch** in your application menu or run `conflux-switch`. This guide is installed at `/usr/share/doc/conflux-switch/Setup.md`. To remove the package use `sudo apt remove conflux-switch`, `sudo dnf remove conflux-switch` or `sudo pacman -R conflux-switch`.

**Portable Option** — Extract the Linux `.tar.gz` or ZIP for x64 or ARM64. Install BlueZ with `bluetoothctl` and `ddcutil` separately. On Arch use `bluez`, `bluez-utils` and `ddcutil`. Run `./conflux-switch` in the extracted folder. If your ZIP tool dropped the executable bit, run `chmod +x conflux-switch` first.

**Check Access** — Confirm that `bluetoothctl devices Connected` lists the two devices and `ddcutil detect` sees the display as your regular user. See [ddcutil permissions](https://www.ddcutil.com/i2c_permissions/). The client needs an external DRM connector with readable EDID and a DDC bus link. It works independently of X11 or Wayland.

### Windows 10 and 11

Extract the Windows ZIP for x64 or ARM64. Open `conflux-switch.exe` from the extracted folder. It uses the Windows monitor configuration API and built-in Windows PowerShell to query paired Bluetooth and Bluetooth LE endpoints. Device policies may block PowerShell or Windows Runtime access. Leave security settings intact.

## Connect the Monitor

**Manual Switching** · If you only want shortcuts or commands, choose **Set Up Monitor Only**. Select the monitor and second input, then follow steps 4 and 5 below. This skips Bluetooth discovery.

**Bluetooth Follow**

1. Choose **Check Compatibility**. Conflux looks for a valid input list and a readable current input. Check the input number against the monitor's menu. USB-C often shares DisplayPort signaling. Labels are hints.
2. Choose **Set Up Devices and Monitor**. Select your monitor, then the keyboard and mouse. The short suffixes distinguish devices with similar names.
3. Choose **Two Computers** to let one computer handle both directions. Keep this computer awake. For three or more computers choose **Arrival Mode** on **every** participating computer. Only the destination requests its own input after it sees both devices arrive. Avoid mixing these two modes.
4. Choose a second connected input for the test. Type `TEST` if ready. The test requests the second picture, checks the reply and requests the original input after a pause. Keep the devices on the original computer. If you lose the picture and the link fails, restore the original input using the monitor menu.
5. Type `YES` only after seeing both pictures. This saves a profile for this user. An incomplete test leaves the previous profile intact.
6. Choose **Follow Devices**. Leave the console running. Switch the keyboard, wait about five seconds, then switch the mouse. When both return, expect a brief delay for connection checks and monitor readback. Use Ctrl+C to stop.

## Keyboard Shortcuts

After setup, choose **Keyboard Shortcuts**. With paired devices, choose **Shortcuts Only** or **Shortcuts + Bluetooth Follow**. Keep the window open. Press Ctrl+C to stop. The keyboard must send keys to the computer running Conflux.

| Platform | This Computer | Other Computer |
|---|---|---|
| Windows | Ctrl + Alt + Shift + 1 | Ctrl + Alt + Shift + 2 |
| Linux | Ctrl + Super + 1 | Ctrl + Super + 2 |

**Windows** · Conflux uses [RegisterHotKey](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-registerhotkey). If another application owns a shortcut, set different digits before launching Conflux in PowerShell.

```powershell
$env:CONFLUX_KEYS = "78"
.\conflux-switch.exe shortcuts
```

**Linux** · Approve the [desktop shortcut request](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html) if prompted. Your desktop decides which keys to assign. Check the terminal for the approved combinations. To suggest 7 and 8, run `CONFLUX_KEYS=78 conflux-switch shortcuts`.

If your desktop lacks the portal, bind `/usr/bin/conflux-switch home` and `/usr/bin/conflux-switch other` as custom keyboard shortcuts in the desktop settings. For a portable installation use the absolute path to the executable. In Arrival Mode only bind `home`.

## Automation and Recovery

Run with a single argument instead of using the menu. For a portable Linux build use `./conflux-switch`. On Windows use `.\conflux-switch.exe` as the command name.

| Command | Purpose |
|---|---|
| `conflux-switch scan` | Read-only compatibility check |
| `conflux-switch setup` | Interactive selection and test |
| `conflux-switch setup --manual` | Test the monitor without Bluetooth |
| `conflux-switch shortcuts` | Enable platform shortcuts |
| `conflux-switch watch --shortcuts` | Enable shortcuts and Bluetooth Follow together |
| `conflux-switch status` | Show the selected devices and monitor reading |
| `conflux-switch watch` | Follow until stopped |
| `conflux-switch home` | Select the saved local input |
| `conflux-switch other` | Select the verified second input in two-computer mode |

Run one listener per computer. Stop it with Ctrl+C before changing your setup. If the monitor is busy, wait for the current switch to finish. The profile is stored under `Conflux/switch.json` in the user configuration directory, typically `~/.config` on Linux or `%AppData%` on Windows. Run setup again after re-pairing, moving cables or replacing a monitor.

If Conflux misses a transfer, return both devices to the controller, wait for **Both here**, and switch them individually within 20 seconds. Switching both at the same instant resembles turning Bluetooth off. If both peripherals go to sleep, a false switch is also possible. In Arrival Mode, leave both devices on the other computer long enough for the local watcher to see **Both away**.

If the screen stays dark, use the monitor's Input menu. A failed or stale readback stops automatic control. Standard switching requires working MCCS VCP 0x60 in both directions. This client excludes the LG 34U640B with stale input readings. Use the Mac app for that model. PBP, PIP and vendor extensions are outside this client.
