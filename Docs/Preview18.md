# Conflux 1.8

[macOS and Linux · Stable](https://github.com/codelikeabhi/conflux/releases/tag/v1.8.0) · [Windows · Preview](https://github.com/codelikeabhi/conflux/releases/tag/v1.8.0-windows-preview)

**One Desk. Any Computer.**

Return a single screen, find a nearby computer or send one file without leaving sharing on. Install Conflux 1.8 on both computers to use Send & Receive.

## Where to Start

| I want to… | Mac | Windows and Linux |
| --- | --- | --- |
| [Check what went wrong](Diagnostics.md) | Help → Desk Diagnostics → Checks | Tools → Desk Diagnostics |
| [Get a display back](Diagnostics.md#return-with-a-keyboard-shortcut) | Help → Desk Diagnostics → Recovery | Tools → Recover Displays |
| [Find a tested monitor](CompatibilityDatabase.md) | Help → Desk Diagnostics → Models | Tools → Monitor Database |
| [Move both Bluetooth devices](#switch-pair) | Help → Switch Pair | Tools → Switch Pair |
| [Find the other computer](#nearby-computers) | Clipboard Sync → Join a Host | Clipboard Sync → Join |
| [Send a single copy or file](Transfers.md) | Help → Send & Receive | Send or Receive… |
| [Check for updates](Updates.md) | Help → Software Updates | Tools → Software Updates |

On Mac, the Help button opens **Help & Settings**. Monitor setup and troubleshooting are in **Monitor Help & Setup**. You can also get to Send & Receive from Clipboard Sync while paused or unpaired.

If one computer loses control of a screen, try [Hand Back from the active computer](Diagnostics.md#hand-back-from-the-active-computer). Each side needs its own verified input setup. With no working control link, return manually through the monitor’s Input menu.

## Choose How Much to Share

- **Automatic** keeps a trusted computer paired. New plain text syncs while both sides are connected.
- **30 Minutes** ends on its own and saves no pairing.
- **Send Clipboard Once** sends just one copy after both people approve. Pause automatic sharing or stop temporary sharing on both computers **before** copying the intended text.
- **Pause** keeps the pairing but stops automatic sync. Copying a secret while sync is running can send it to the other computer. Some password managers leave copies unmarked.

For one regular file up to 256 MiB, choose **Host Here** on the computer that can accept connections. Pick **Join a Host** on the other. Either can choose **Send a File** if the other chooses **Receive**. Compare all six code groups. Only the receiver can approve saving the item. Existing files are never replaced. [Transfer guide and safety limits](Transfers.md)

## Nearby Computers

Start hosting a new clipboard pairing, temporary session or transfer. The other computer looks for the matching session when you join and choose a matching action. Select the address shown by the host. You can enter it yourself if the list is empty.

A short announcement contains the session type. For one-off transfers, Conflux can also ask a saved clipboard host directly when its private IPv4 address is on the current subnet. This checks one address. Conflux never scans an address range. It does not include a computer name, certificate, file name or clipboard. The list uses the packet’s source address on a private IPv4 subnet. A nearby address is only a suggestion. Check the codes on both screens every time you pair or send an item.

| Operation | Local network traffic |
| --- | --- |
| Find a host | UDP 24804 for announcements and optional direct lookup during setup |
| Establish a clipboard session | TCP 24802 |
| Carry clipboard text during sync | TCP 24801 |
| Transfer a single item | TCP 24803 on the host, for either direction |

Keep these ports off the public internet. On a trusted network allow Local Network access when prompted. If the address works but discovery fails, the network may be filtering announcements. If the address also fails, check Wi-Fi client isolation and try hosting on the other computer. A working automatic clipboard session only proves its own connection.

## Switch Pair

**Experimental.** This adapter targets direct Bluetooth Logitech keyboards and mice that report both paired hosts and the ability to change hosts. It cannot program a Kreo Swarm or Amkette XS Flow. For hardware with physical channel buttons, use Bluetooth Follow or [Linked Mouse](Linked.md).

1. Pair both devices yourself and check that the same slot number points to the same destination on both. Keep the physical buttons accessible for recovery.
2. Install the optional dependencies below. Conflux never installs drivers or changes device permissions.
3. Choose **Switch Pair** and check the detected devices. The Windows and Linux terminal command is `conflux-switch slots`.
4. Choose **Move Both to Slot** for a shared destination. The keyboard moves first. Conflux waits for it to disappear locally before requesting the mouse. If only one moved, restore it manually. A departure cannot prove arrival on the other computer.

To move the picture as well, configure Bluetooth Follow separately with that same pair and test the monitor’s return path first.

| Platform | Optional dependencies |
| --- | --- |
| Apple Silicon Mac | Homebrew Python 3 and HIDAPI 0.14 or newer in the default prefix. Run `brew install python hidapi`. |
| Linux | Python 3, HIDAPI 0.14 or newer with `libhidapi-hidraw.so.0`, and existing access to the device. |
| Windows | Python 3 on PATH as `python3` and a matching HIDAPI 0.14 or newer DLL at `%ProgramFiles%\HIDAPI\hidapi.dll`. |

Conflux checks a single keyboard and mouse and rechecks both before a move. It uses the HID++ ChangeHost and HostsInfo feature reports. It skips USB receivers, ambiguous pairs, unknown device types and unpaired slots. Technical references include [Solaar’s feature definitions](https://github.com/pwr-Solaar/Solaar/blob/master/lib/logitech_receiver/hidpp20_constants.py), [host state handling](https://github.com/pwr-Solaar/Solaar/blob/master/lib/logitech_receiver/hidpp20.py#L1907-L1925), [mxswitch](https://github.com/marcocosta97/mxswitch) and the [HIDAPI interface](https://github.com/libusb/hidapi/blob/master/hidapi/hidapi.h).

## What Has Been Tested

| Area | Evidence | Still to verify |
| --- | --- | --- |
| Monitor recovery | Read-only LG 34U640B check in PBP. Simulations cover lost links, duplicate screens, stale inputs and returning only the second display. | A physical two-screen failure and return. No remote computer is allowed to trigger a display write. If DDC vanishes, use the monitor’s Input menu. |
| Monitor database | The database distinguishes the tested Mac USB-C route from a read-only Arch HDMI observation on the same LG. The Arch package ran without installation. | Additional models, docks and controllers need independent reports. A match never enables a command. |
| Switch Pair | Simulated HID++ reports exercise selection, stale data, unsupported devices and an interrupted move. | A real compatible Logitech pair, host arrival and a physical return. |
| Discovery | Two isolated Linux systems discovered each other. Arch found the Mac ready to send and ready to receive using a direct lookup on Wi-Fi. | Unsolicited announcements were filtered on the tested network. On a new desk you may need to enter the host address. |
| Files and single copies | Mac and Arch exchanged generated files and test text directly over Wi-Fi in both directions with the Mac hosting. Isolated pasteboards and test buffers kept personal clipboards untouched. Both host roles passed Swift and Go interoperability tests. | The tested Arch firewall blocks incoming connections on TCP 24803. Arch can join and still send or receive. Linux hosting on this physical pair remains unverified. |
| Updates | Both clients checked the public feed using a simulated older version. Actual Mac, Windows x64 and Arch x64 downloads passed digest verification. | Install and upgrade tests on clean desktops. Automatic downloads are opt-in. Installation is manual. |
| Platforms | Native Mac build, Linux x64 and ARM64 container tests, Windows x64 and ARM64 build and static checks. | Windows desktop testing and real same-OS laptop pairs. |

## Next Test Run

1. On two trusted desktops with direct local connectivity, try each computer as the host. Check discovery and manual address entry separately. Compare codes, decline one offer, then accept fresh text and a small file in each direction. Compare file hashes and check that a duplicate cannot replace the original.
2. With two verified displays and a fallback screen, disconnect one control path. Check that recovery can return the reachable display alone. Reconnect the missing display and refresh before resuming Follow.
3. With supported peripherals and an independent way to control both computers, try a shared slot. Verify both connections on the destination, check the picture separately and return with the hardware buttons.
4. Repeat on a real Windows desktop. Test each computer as host and client, including pairs running the same OS. Check that lock, sleep, cancellation, denied permissions and a dropped connection do not silently enable sharing.
