# Desk Diagnostics and Display Recovery

[Overview](https://github.com/codelikeabhi/conflux) · [Monitor Compatibility](https://github.com/codelikeabhi/conflux/blob/main/Docs/Compatibility.md) · [Community Database](CompatibilityDatabase.md)

If a monitor stays on the other computer, **pause Follow first**. Wake the controller and reconnect its video cable. Keep the monitor’s physical Input menu within reach. When the controller has no visible screen or working input device, select its original input directly on the monitor.

## Check Without Switching

On Mac, open **Help → Desk Diagnostics** and choose **Checks**, **Models** or **Recovery**. On Windows and Linux, open **Tools → Desk Diagnostics**. **Tools → Monitor Database** shows published hardware results. **Tools → Recover Displays** checks saved routes. You can cancel before requesting a change.

These commands leave the picture alone. On Windows, replace `conflux-switch` with `.\conflux-switch.exe` when working from the extracted folder.

| Check | Mac | Windows and Linux |
|---|---|---|
| Inspect the current setup | `conflux diagnostics` | `conflux-switch diagnostics` |
| View recovery options | `conflux recover` | `conflux-switch recover` |
| Browse the bundled database | `conflux compatibility` | `conflux-switch compatibility` |
| Look up a monitor | `conflux compatibility LG 34U640B` | `conflux-switch compatibility LG 34U640B` |

A monitor reading is a report from its firmware. Always check the actual picture. The database describes other people's tested connections and cannot authorize a command on your hardware.

## Request a Local Return

Choose a display from the recovery options and select **Return Here** on Windows or Linux. The following commands also request a change.

| Destination | Mac | Windows and Linux |
|---|---|---|
| First saved display | `conflux recover 1` | `conflux-switch recover 1` |
| Second saved display | `conflux recover 2` | `conflux-switch recover 2` |
| All eligible displays | Request each separately | `conflux-switch recover all` |

Numbers refer to setup order. To recover one screen after a partial switch, choose only that display. Wait for the checks to finish before trying another command.

Windows and Linux require a saved two-way route and a unique monitor identity. Conflux checks the advertised inputs and current source again. A screen already reporting the local input receives no write. A screen reporting the saved other input may receive one request to return, followed by a fresh reading. Arrival Mode lacks a saved second source, so use the monitor Input menu for recovery.

With `recover all`, an unavailable or ambiguous screen is skipped. The other screen can still return. An unconfirmed write stops further attempts. Review the result for each display and restore any remaining picture manually. Recovery never runs automatically after a failure.

The [dedicated LG profile on Mac](https://github.com/codelikeabhi/conflux/blob/main/Docs/Mac.md#lg-34u640b) has one display. In Single mode, recovery requests USB-C. That model's input reading can remain unchanged even when the picture switches. Confirm the picture visually.

## Hand Back From the Active Computer

If a monitor stops answering the original computer after a switch, use the computer that still has a picture. It needs its **own verified two-way standard profile** with the correct opposite input. Pause Follow. Open Recovery and choose **Hand Back** for the affected display. Check the destination before confirming. The active computer may lose its picture.

From that same computer, `conflux handback 1` on Mac or `conflux-switch handback 1` on Windows and Linux requests the opposite saved input of display 1. Use `2` for the second display. These commands take effect immediately. There is no all-display handback. The dedicated Mac LG profile and arrival-only routes do not offer this action.

Hand Back uses a local DDC connection. It does not give another computer permission to issue commands over the network. If neither computer has a verified, responsive route, use the monitor’s physical Input menu.

## Return With a Keyboard Shortcut

For a saved, two-way standard setup, these per-display keys are optional. Set them before a screen goes dark. The keyboard must still reach the controller.

- On Mac, open **Shortcuts**. Assign a key to **Return Display 1** or **Return Display 2**. Both default to Off and remain available if a different screen disappears. For the dedicated single-screen LG profile, use the existing USB-C shortcut.
- On Linux, run `CONFLUX_KEYS=1234 conflux-switch shortcuts` for a two-screen desk. Use `123` for one screen. The desktop portal can change or deny the requested Ctrl+Super combinations.
- On Windows, set `$env:CONFLUX_KEYS = "1234"` in PowerShell and run `.\conflux-switch.exe shortcuts`. Use `123` for one screen. The modifiers are Ctrl+Alt+Shift.

The first two digits select the whole desk as before. The third and fourth return only the first and second display respectively. Use unique digits. On Windows and Linux, a failed group switch with these extra keys enabled leaves only recovery keys active. Using a recovery key pauses Follow. Restart the controls after checking the picture.

## Interpret the Report

| Finding | What to Check |
|---|---|
| No standard display or DDC read failed | Wake the monitor and enable DDC/CI. Try a direct cable. On Linux check that `ddcutil detect` works without root. |
| Duplicate or missing monitor | Reconnect the original cable and remove any indistinguishable duplicate before setup. |
| Unmapped input or changed route | Check which port is active. Return manually, then repeat setup for the new wiring. |
| Write unconfirmed, lost readback or readback mismatch | The picture may already have changed. Check it before acting. If the controller disappeared, restore its input manually. |
| Incomplete USB group or only one Bluetooth device here | Reconnect the full group and check power. A disconnection alone does not tell Conflux which machine received the devices. |

## Local Data

Windows and Linux keep one short summary of the latest preset or recovery operation in `last-switch.json` alongside the [saved setup](https://github.com/codelikeabhi/conflux/blob/main/Docs/Setup.md#automation-and-recovery). Each new request replaces this summary. It contains the requested operation and per-screen outcome labels. The summary is informational and is ignored after a newer setup is saved.

Diagnostics omit raw device output, addresses, serial numbers and clipboard content. Reports can still identify your platform, monitor model, inputs and connection state. Review the text before [sharing a result](https://github.com/codelikeabhi/conflux/issues/new?template=compatibility.yml). Keep configuration files, raw logs and screenshots containing private information to yourself.
