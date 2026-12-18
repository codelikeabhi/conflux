# Will Conflux Work on Your Desk?

[Overview](../README.md) · [Mac Guide](Mac.md) · [Windows & Linux Guide](Setup.md) · [Report a Setup](https://github.com/codelikeabhi/conflux/issues/new?template=compatibility.yml)

The most useful test is whether you can **switch back**. A monitor may accept an input command only while the computer sending it is visible. A dock can also interrupt that path. Check the combination of monitor, video cable, adapter and controller you plan to use.

## Start Without Switching

1. Connect each computer to a different video input, enable DDC/CI and show the controller full screen. Wake both computers.
2. On Mac, choose **Help → Check Compatibility**. On Windows or Linux, choose **Compatibility Report**. The check reads the display and leaves the picture alone. Standard profiles need an advertised input list and a reliable current input.
3. Check port names against the monitor menu. A USB-C cable may carry a signal labeled DisplayPort. If discovery fails, try a direct cable before changing any settings.

## Verify Both Directions

Keep the monitor's Input menu within reach. Leave the peripherals on the controller for this test. Run **Test Both Inputs** in standard Mac setup or enter `TEST` in the console setup. Confirm only after you see the second picture and the first returns. If the link stops responding, manually select the original input. Check each display separately before trying a workspace.

| Your Result | What to Do |
|---|---|
| Both directions work | Keep one controller awake. Try Bluetooth Follow, a USB switch or a shortcut. |
| Only the first switch works | Keep a physical return option. Check the cable path. A one-way test cannot qualify the standard profile. |
| The monitor reports the wrong input | Avoid relying on a toggle. Report the model, ports and what appeared on screen. |
| The devices stay connected to both computers | Use verified manual controls. Follow needs visible connection changes. |

## Hardware Results

Results apply to the tested connection. Reports from new desks should include successful and failed directions separately.

| Monitor | Controller and Path | Other Input | Observed Result |
|---|---|---|---|
| [LG 34U640B](Mac.md#lg-34u640b) | Apple Silicon Mac, direct USB-C | HDMI 1, Arch Linux | Visually confirmed both directions with the dedicated profile, including the 1.6 CLI round trip. Bluetooth Follow worked with a Kreo Swarm and Amkette XS Flow. Standard input readings stayed stale. Product code `GSM787E`. |
| LG 34U640B | Arch Linux, HDMI 1 in PBP 50/50 | USB-C, Mac | Read only. Product code `GSM787C`, first advertised timing 1720 × 1440. Capabilities listed 11, 12, 0F and 10 in hex. VCP 60 returned 0F (DP 1) on the HDMI link. Neither direction was attempted from Linux. |

The dedicated Mac profile uses separate controls. Its **Last Request** is command history. It cannot detect which picture is visible. Choose the actual result under **What You Saw** when copying a report.

## Preview Test Coverage

- **Standard inputs and workspaces** have automated tests with simulated monitors, including incomplete switches. Physical two-display testing is pending.
- **USB Switch Follow** has simulated connection, reset and return tests plus read-only USB enumeration on a Mac. A physical USB switch is still needed for a live trial.
- **Windows and Linux** builds cover x64 and ARM64. Linux binaries ran in containers. Windows execution, desktop tray integration on a real desktop and physical switching on both platforms still need verification.

[Browse community reports](https://github.com/codelikeabhi/conflux/issues?q=is%3Aissue+%22%5BCompatibility%5D%22+in%3Atitle) or [share your result](https://github.com/codelikeabhi/conflux/issues/new?template=compatibility.yml). Conflux uploads nothing automatically. Review the summary and leave out serial numbers, pairing information, raw device output and identifying screenshots.
