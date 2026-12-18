# Conflux for Stream Deck

Put **Work** and **Personal** side by side, or give each computer a dedicated key. Each press requests a destination through Conflux on the computer running Stream Deck. Your Bluetooth devices stay on their current connections.

## Install

1. Use Stream Deck 7.1 or later on an Apple Silicon Mac running macOS 13 or later, or on Windows 10 or 11. Stream Deck provides the plugin runtime.
2. Set up Conflux on that computer. Confirm that the monitor switches **both ways** before you depend on a key. Leave the Stream Deck connected to that computer and keep it awake.
3. Download [Conflux-1.7.0.streamDeckPlugin](https://github.com/codelikeabhi/conflux/releases/download/v1.7.0/Conflux-1.7.0.streamDeckPlugin). Double-click it and follow the Stream Deck installation prompt.
4. In the Stream Deck app, drag **Conflux → Switch Display** onto a key. Choose a **Destination**. Repeat for the return key.

### Mac

Use [Homebrew](Mac.md#homebrew-setup) to install the app and command-line tool. Check that `/opt/homebrew/bin/conflux --help` runs without changing your display. The plugin uses this exact location. Opening the app alone does not install the command-line tool.

Choose **This Mac** and **Other** for saved standard monitor inputs. If you use the dedicated LG 34U640B profile, choose the destinations prefixed with **LG 34U640B** instead.

### Windows

Extract the [Windows ZIP](Setup.md#windows-10-and-11) to a permanent local folder. Complete display setup first. In the property inspector for any Conflux key, paste the full path to your trusted copy of `conflux-switch.exe`, for example `C:\Apps\Conflux\conflux-switch.exe`. Click **Save Path**. The path applies to every Conflux key on this installation. Clear the field and save again to remove it.

Use the command-line executable. The desktop launcher opens a window and cannot process these commands. Network paths, relative paths and other executable names are rejected.

## Choose Your Keys

| Setup | Destination | What the Key Requests |
|---|---|---|
| Mac or Windows | This Mac / This PC | Show this computer on the saved displays. |
| Mac or Windows | Other | Show the other computer. |
| Mac workspaces | Work / Personal | Use the assignment saved in Conflux. |
| Mac workspaces | Mixed | Show Work on the first display and Personal on the rest. |
| Windows dual displays | Mixed / Reverse Mixed | Show this PC on display one or display two respectively, with the other computer on the remaining display. |
| LG 34U640B on Mac | USB-C / HDMI 1 | Request that input in Single mode. |
| LG 34U640B on Mac | Single / PBP / Close PIP | Return to Single, enter 50/50 PBP, or close an existing inset. Enable PIP on the monitor. |

Arrival Mode only permits returning to this computer. Follow the saved display order for Mixed layouts. The plugin supports individual keypad actions. Multi Actions and dials are disabled.

## Understand the Result

- **Set Up** means the key needs a destination. No command runs on startup or when editing a key.
- **Green check** means the command finished successfully. The LG can report a stale input, so check the picture. The key label always describes the destination.
- **Yellow warning** means the setup, executable or display may be unavailable, or a command is still running. Wait for the first request to finish. Check your CLI path and saved inputs, then verify DDC/CI and the cable in Conflux. The plugin ignores overlapping presses and times out after 90 seconds.
- **Unable to return** — use the monitor’s Input menu to select the original port. Some displays reject commands while showing the other computer. For multi-monitor failures, check each display separately.

The plugin uses Stream Deck’s local WebSocket connection. It launches only fixed Conflux commands without a shell. A key stores a destination identifier. On Windows, the executable path lives separately in plugin settings. No monitor identifiers, serial numbers or command output go into key settings.

## Build and Verify

With Node.js 24 or later and npm, run these commands from the repository root.

```sh
node --test StreamDeck/plugin.test.js
./build-streamdeck.sh
```

The script reruns the simulated host tests, then uses an installed `streamdeck` CLI or fetches Elgato CLI 1.10.7 with npm. [Elgato’s pack command](https://docs.elgato.com/streamdeck/cli/commands/pack/) validates the [manifest](https://docs.elgato.com/streamdeck/sdk/references/manifest/) and builds the installer in `dist/`. Packaging needs network access to check the project URL. It does not install the plugin or change existing Stream Deck profiles.

The tests exercise [plugin registration and events](https://docs.elgato.com/streamdeck/sdk/references/websocket/plugin/) and the [property inspector](https://docs.elgato.com/streamdeck/sdk/references/websocket/ui/) with a simulated host and process runner. Physical key presses and Windows execution still need testing on a real desk.
