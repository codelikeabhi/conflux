# Conflux

Switch an **LG 34U640B** between USB-C and HDMI 1 from the macOS menu bar. Turn on a 50/50 split, close a Picture in Picture inset, or adjust brightness and contrast.

[Download for Apple Silicon](https://github.com/codelikeabhi/conflux/releases/latest) · [Keyboard shortcuts](#keyboard-shortcuts) · [Command line](#command-line) · [Troubleshooting](#troubleshooting)

| Light | Dark |
|:---:|:---:|
| ![Conflux in light mode with MacBook on USB-C and Linux on HDMI 1](Docs/Previews/light.png) | ![Conflux in dark mode with Single selected and both picture sliders visible](Docs/Previews/dark.png) |

## Install and pair

1. Connect the LG directly to an Apple Silicon Mac over **USB-C**. Connect the second computer to **HDMI 1**.
2. Download the macOS arm64 ZIP from [Releases](https://github.com/codelikeabhi/conflux/releases/latest), unzip it, and move **Conflux.app** to Applications. The separate `conflux` executable is optional.
3. Open Conflux and click the display icon in the menu bar. Look for the green dot and **DDC connected**. There is no Dock window.

Conflux targets macOS 13 or later. The release is ad hoc signed and has not been notarized by Apple. If macOS blocks the download, you can [build from source](#build-from-source).

The first status check pairs the app and CLI with one LG 34U640B. Connect only one matching display during setup. The monitor fingerprint stays in `~/Library/Application Support/Conflux/monitor.sha256`. Other models and ambiguous matches are blocked.

## User guide

### Switch computers

Select **Single**, then choose **MacBook** for USB-C or **Linux** for HDMI 1. The names describe the tested setup. The buttons select physical ports regardless of the computer attached.

Keep the Mac awake and use a keyboard connected to it. The quickest way back from HDMI 1 is **⌃⌥⌘1**. Allow about 7–9 seconds for each switch and its checks. Conflux ignores new commands while busy.

**Active input unknown** is expected. The tested LG returned identical input readings with either picture visible. Conflux checks that the monitor still responds and leaves the visible source unconfirmed.

### Use two inputs

| Picture by Picture | Picture in Picture |
|:---:|:---:|
| ![PBP 50/50 selected, with a reminder to select Single before switching inputs](Docs/Previews/pbp.png) | ![Picture in Picture detected with the Close PIP button available](Docs/Previews/pip.png) |

- **PBP** — Click **PBP 50/50** to split the display into two equal halves. Choose **Single** to return to full width. If the second half is blank, select the secondary input in the LG menu and enable the external output on that computer.
- **PIP** — Enable the inset on the monitor under **Input → PBP/PIP**. Click refresh in Conflux, then **Close PIP** to return to Single. Closing PIP leaves a PBP split intact.

PIP activation, inset size and position, source assignment, unequal splits, HDMI 2 and the standalone DisplayPort input have no verified controls in this release.

### Adjust the picture

Drag **Brightness** or **Contrast** and release to apply the level. Conflux reads back the result. Use the refresh button in the upper right to check the monitor after a manual change.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌃⌥⌘1 | Switch to USB-C |
| ⌃⌥⌘2 | Switch to HDMI 1 |
| ⌃⌥⌘P | Toggle Single and 50/50 PBP |
| ⌃⌥⌘I | Close PIP |

Click **Shortcuts** to change the final key or select **Off**. The modifiers are Control, Option and Command. Choose **Help** for display timings and recovery steps. Click the active button again or choose **Done** to return.

| Configure shortcuts | Find monitor help |
|:---:|:---:|
| ![Shortcut settings with key pickers for both ports, PBP and Close PIP](Docs/Previews/shortcuts.png) | ![Help panel with Linux HDMI timings, PIP instructions and USB-C recovery](Docs/Previews/help.png) |

## Command line

Run the optional CLI from the unzipped folder. If you have never opened the app, run `status` first to pair the monitor.

```sh
./conflux status
./conflux --help
```

| Command | Action |
|---|---|
| `./conflux usb-c` or `./conflux hdmi-1` | Request an input in Single mode |
| `./conflux single` | Exit PBP or PIP |
| `./conflux pbp` or `./conflux toggle-pbp` | Enable or toggle the equal split |
| `./conflux pip-off` | Close an active inset |
| `./conflux brightness 55` or `./conflux contrast 70` | Set a level from 0 to 100 |
| `./conflux capabilities`, `./conflux probe`, `./conflux layout-probe` | Read monitor capabilities or diagnostic values |

For Apple Shortcuts, use **Run Shell Script** with the full path to the executable and one command. For example, if you put the CLI in `~/bin`, use `"$HOME/bin/conflux" usb-c`. An input command returning zero means the request was sent and the monitor responded. It cannot confirm the picture.

## Troubleshooting

- **Lost the Mac picture?** Wait for the switch to finish and press ⌃⌥⌘1 on the Mac keyboard. If the USB-C link disappeared, use the LG joystick to select **Input → USB-C**.
- **No connection?** Wake the display, reconnect USB-C directly, quit other DDC utilities and refresh. Docks can interrupt DDC. The app uses private macOS IOAVService APIs, so macOS updates can affect compatibility.
- **Replacing the monitor?** Quit Conflux, move the local pairing file aside, connect just the replacement 34U640B and reopen the app.
- **Linux resolution warning?** In Linux display settings choose an advertised timing for the current layout. The Mac cannot see the timing selected by Linux.

| Layout | Recommended Linux timing |
|---|---|
| Full screen, HDMI compatibility 2.1 | 3440 × 1440 at 100 Hz |
| Full screen, HDMI compatibility 1.4 | 3440 × 1440 at 50 Hz |
| 50/50 PBP | 1720 × 1440 near 60 Hz |
| PIP secondary picture | 1920 × 1080 near 60 Hz |

See [LG’s timing tables](https://gscs-b2c.lge.com/open/downloadFile?fileId=gqnvVQCCrPYVUqkuHZ5HQ) and [LG’s resolution reminder guide](https://www.lg.com/us/support/help-library/lg-monitor-the-message-says-it-is-not-set-to-the-recommended-resolution-CT30017683-20154861533414).

## Build from source

Use a recent Xcode or Command Line Tools installation. Quit any running copy before rebuilding.

```sh
git clone https://github.com/codelikeabhi/conflux.git
cd conflux
swift test
./build.sh
open dist/Conflux.app
```

The build produces `dist/Conflux.app` and `dist/conflux`. No root access, Accessibility permission or additional drivers are required. The app communicates locally with the LG over DDC/CI. Testing used an M5 Pro on macOS 27.3 with a direct USB-C connection.
