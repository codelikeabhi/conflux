# Linked Mouse Preview

Switch your keyboard to the other computer and leave the mouse connected to the first. Conflux sends mouse movement, clicks and scrolling for one trip. The keyboard switches using its own Bluetooth slots. To move both devices using their hardware controls, use Bluetooth Follow instead.

## Choose the Sender and Receiver

The **sender** keeps the mouse. The **receiver** gets pointer input when the keyboard arrives. Pick either role on each platform, including pairs running the same OS. Use a trusted local network. Allow TCP 24800 on the sender only for that network.

| Platform | Sender | Receiver |
|---|---|---|
| macOS | **Devices → Network**. Set up a verified two-way display route for Link Mouse. | **Devices → Network → Options → Receive Mouse**. Select the keyboard. Allow Accessibility access for mouse control. |
| Linux | Run `conflux-switch send-pointer` in a desktop terminal. Requires Python 3, PyGObject and GTK 3. | Run `conflux-switch receive-pointer`. Select the paired keyboard in BlueZ and approve the Remote Desktop portal’s pointer request. |
| Windows | Run `conflux-switch.exe send-pointer` in a desktop terminal. | Run `conflux-switch.exe receive-pointer` and approve the selected keyboard. Use the normal interactive desktop. Elevated or protected windows may block input. |

On Linux and Windows, the default sender leaves the monitor alone. To also switch a verified two-way display route, pause any other controller and add `--switch` to `send-pointer`. Start with the keyboard connected to the sender. The receiver must first report it absent, then present. Keep the monitor Input menu accessible in case a return fails.

## Link for One Trip

1. Start the receiver and select the keyboard paired to both computers. Keep its fingerprint visible.
2. On the sender, enter the receiver’s full SHA-256 fingerprint. On Mac choose **Start Listening**. In a terminal, type **SHARE** to approve this trip.
3. Enter the sender’s local hostname or IP address and fingerprint on the receiver. Compare all 64 digits on both screens. Stop on a mismatch. Approve only the intended sender.
4. Start with both devices on the sender. On Mac, check both device names and choose **Link Mouse**. Change **only the keyboard** to the receiver. Wait for the forwarding window and confirm the picture before clicking.
5. Switch the keyboard back to stop. Losing focus in the forwarding window or disconnecting the receiver also stops forwarding. On a Mac sender, press **Control + Escape** to return. On a Linux or Windows sender press **Escape** in the forwarding window or use **Ctrl+C** in the terminal. If the picture stays away, use the monitor’s Input menu.
6. Stop listening or close the session when finished. For the next trip, verify any new fingerprint and approve the link again.

## Scope and Testing

Conflux uses mutually pinned TLS 1.3. Any pointing device that controls the focused forwarding window, including a trackpad, can send input. The pointer receiver rejects keystrokes. Clipboard access requires separate pairing. No SSH account is required.

The Mac sender checks local keyboard departure, mouse presence and receiver arrival. Linux and Windows senders use the receiver’s keyboard status and foreground capture. Desktop support varies. A missing portal or denied permission prevents control.

Automated checks cover protocol frames, encrypted local connections, simulated keyboards and virtual Linux desktops. Physical handoff between every pair and operation on Windows remain unverified.
