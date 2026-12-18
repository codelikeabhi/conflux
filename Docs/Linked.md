# Linked Mouse Preview

Switch your keyboard to Linux and leave the mouse paired to your Mac. Conflux requests the other monitor input and sends pointer movement, clicks and scrolling to Linux. Switch the keyboard back to end the session and request the Mac input.

This is a **one-trip link** in 1.7. The keyboard changes Bluetooth slots using its own switch. Conflux never changes a hardware pairing slot. For ordinary two-device switching without a network, use [Bluetooth Follow](Mac.md#keyboard--mouse) instead.

## Before You Start

- Run Conflux on an awake Mac with both Bluetooth devices connected. Pair the same keyboard to a separate slot on Linux. Set up a two-computer monitor route that works in both directions, in full-screen mode. Use only one automatic controller.
- On Linux, use a graphical session with BlueZ and a working [Remote Desktop portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.RemoteDesktop.html) that permits pointer-only access. Desktop support varies. A permission refusal or missing portal stops setup.
- Put both computers on the same trusted LAN. Keep a way to reach the monitor's Input menu if the return command fails. The Linux laptop screen is useful during setup.

## Link for One Trip

1. On the Linux desktop, run `conflux-switch receive-pointer` in a terminal. Choose your paired keyboard. Leave this terminal running.
2. On the Mac open **Devices → Network**. Enter the 64 digits shown on Linux and choose **Start Listening**. This replaces the current receiver fingerprint and turns off local Follow. Allow Local Network and incoming connections if prompted.
3. Enter the Mac hostname or LAN IP without a port on Linux, then the Mac fingerprint. Compare every digit directly on both machines. Approve pointer access on Linux. Stop if the devices or fingerprints differ.
4. Return both peripherals to the Mac. In **Devices → Network**, check the keyboard and mouse names, choose **Link Mouse** and dismiss the menu. Change **only the keyboard** to Linux. Wait for the picture before clicking.
5. To return, switch the keyboard to the Mac. A lost keyboard link on Linux, focus loss in the forwarding window or receiver disconnection also ends forwarding. If needed, use **Control + Escape** on a local Mac keyboard, the Mac return shortcut or the monitor's Input menu.
6. Choose **Link Mouse** again for another trip while connected. To finish, choose **Stop**, close the Linux terminal with Ctrl+C and reselect **Bluetooth** if you want ordinary Bluetooth Follow. Restarting the receiver generates a new fingerprint.

## What Crosses the Network

Conflux uses a mutually pinned TLS 1.3 connection on TCP 24800. The Linux receiver opens an outbound connection. It reports whether the chosen keyboard is connected. The Mac requires a local departure, the mouse still present and a stable arrival on Linux within 15 seconds. A missed or ambiguous handoff requires a new link.

While the Conflux forwarding window is focused, any local pointing device, including the trackpad, can move the Linux pointer. The pointer receiver rejects key events and has no clipboard or command channel. No shell access or input monitoring permission is required. A separate Deskflow session, if explicitly selected instead, can also forward keys.

The Swift and Go endpoints were tested together on loopback. Automated Linux tests use private D-Bus services. A live desktop and physical handoff are separate checks.
