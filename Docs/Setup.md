# Set up Conflux Switch

Use this guide for the Windows and Linux preview. The Mac app has a separate native setup panel. You can mix operating systems on the same monitor.

## Check the hardware

- Use a monitor with DDC/CI input selection. Enable DDC/CI in its settings and start with full-screen input. A second socket alone does not guarantee software control. The cable, graphics driver and any dock must pass DDC even while another input is visible.
- Keep the monitor's physical Input menu within reach for the first test. Connect every computer and wake it before you start.
- Pair your keyboard and mouse with each computer using separate hardware slots. Check that they type and point on each computer. Leave both connected to the computer you are setting up.
- Conflux follows the switches you press on the keyboard and mouse. It cannot remotely select a Bluetooth slot. Some receivers and devices stay connected to multiple computers simultaneously, so their switch is invisible to the OS.

## Start the client

Conflux Switch runs in a terminal under your normal user account. It starts no background service and opens no network listener. Use the Mac app as the controller for the LG 34U640B. Its Linux laptop needs no package for Bluetooth follow.

### Linux

Run `uname -m` to check your CPU. Pick one command for your distribution from the folder containing the downloaded file.

| System | x86_64 | aarch64 |
|---|---|---|
| Debian / Ubuntu | `sudo apt install ./conflux-switch_1.5.0-1_amd64.deb` | `sudo apt install ./conflux-switch_1.5.0-1_arm64.deb` |
| Fedora | `sudo dnf install ./conflux-switch-1.5.0-1.x86_64.rpm` | `sudo dnf install ./conflux-switch-1.5.0-1.aarch64.rpm` |
| Arch / Arch Linux ARM | `sudo pacman -U ./conflux-switch-1.5.0-1-x86_64.pkg.tar.zst` | `sudo pacman -U ./conflux-switch-1.5.0-1-aarch64.pkg.tar.zst` |

These local preview packages are unsigned. They declare BlueZ and ddcutil dependencies. Open **Conflux Switch** in your application menu or run `conflux-switch`. This guide is installed at `/usr/share/doc/conflux-switch/Setup.md`. To remove the package use `sudo apt remove conflux-switch`, `sudo dnf remove conflux-switch` or `sudo pacman -R conflux-switch`.

**Portable option** — Extract the Linux `.tar.gz` or ZIP for x64 or ARM64. Install BlueZ with `bluetoothctl` and `ddcutil` separately. On Arch use `bluez`, `bluez-utils` and `ddcutil`. Run `./conflux-switch` in the extracted folder. If your ZIP tool dropped the executable bit, run `chmod +x conflux-switch` first.

**Check access** — Confirm that `bluetoothctl devices Connected` lists the two devices and `ddcutil detect` sees the display as your regular user. See [ddcutil permissions](https://www.ddcutil.com/i2c_permissions/). The client needs an external DRM connector with readable EDID and a DDC bus link. It works independently of X11 or Wayland.

### Windows 10 and 11

Extract the Windows ZIP for x64 or ARM64. Open `conflux-switch.exe` from the extracted folder. It uses the Windows monitor configuration API and built-in Windows PowerShell to query paired Bluetooth and Bluetooth LE endpoints. Device policies may block PowerShell or Windows Runtime access. Leave security settings intact.

## Connect the monitor

1. Choose **Check compatibility**. Conflux looks for a valid input list and a readable current input. Check the input number against the monitor's menu. USB-C often shares DisplayPort signaling. Labels are hints.
2. Choose **Set up devices and monitor**. Select your monitor, then the keyboard and mouse. The short suffixes distinguish devices with similar names.
3. Choose **Two computers** to let one computer handle both directions. Keep this computer awake. For three or more computers choose **Arrival mode** on **every** participating computer. Only the destination requests its own input after it sees both devices arrive. Avoid mixing these two modes.
4. Choose a second connected input for the test. Type `TEST` if ready. The test requests the second picture, checks the reply and requests the original input after a pause. Keep the devices on the original computer. If you lose the picture and the link fails, restore the original input using the monitor menu.
5. Type `YES` only after seeing both pictures. This saves a profile for this user. An incomplete test leaves the previous profile intact.
6. Choose **Follow devices**. Leave the console running. Switch the keyboard, wait about five seconds, then switch the mouse. When both return, expect a brief delay for connection checks and monitor readback. Use Ctrl+C to stop.

## Automation and recovery

Run with a single argument instead of using the menu. For a portable Linux build use `./conflux-switch`. On Windows use `.\conflux-switch.exe` as the command name.

| Command | Purpose |
|---|---|
| `conflux-switch scan` | Read-only compatibility check |
| `conflux-switch setup` | Interactive selection and test |
| `conflux-switch status` | Show the selected devices and monitor reading |
| `conflux-switch watch` | Follow until stopped |
| `conflux-switch home` | Select the saved local input |
| `conflux-switch other` | Select the verified second input in two-computer mode |

Run one instance at a time per computer. The profile is stored under `Conflux/switch.json` in the user configuration directory, typically `~/.config` on Linux or `%AppData%` on Windows. Run setup again after re-pairing, moving cables or replacing a monitor.

If Conflux misses a transfer, return both devices to the controller, wait for **Both here**, and switch them individually within 20 seconds. Switching both at the same instant resembles turning Bluetooth off. If both peripherals go to sleep, a false switch is also possible. In arrival mode, leave both devices on the other computer long enough for the local watcher to see **Both away**.

If the screen stays dark, use the monitor's Input menu. A failed or stale readback stops automatic control. Standard switching requires working MCCS VCP 0x60 in both directions. This client excludes the LG 34U640B with stale input readings. Use the Mac app for that model. PBP, PIP and vendor extensions are outside this client.
