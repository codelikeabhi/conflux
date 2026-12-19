# Software Updates

Conflux checks for updates only when you ask or turn on automatic checks. Stable releases are the default. **You always choose when to install.**

| Platform | Open | Install a verified download |
| --- | --- | --- |
| macOS | Help → Software Updates | Open the ZIP in Finder. Quit Conflux and replace the app in Applications. If you installed with Homebrew, use `brew update && brew upgrade --cask codelikeabhi/conflux/conflux`. |
| Windows | Tools → Software Updates | Quit Conflux. Extract the ZIP into a new folder, keep both executables together and launch `Conflux.exe`. Update any shortcuts pointing to the old folder. |
| Linux | Tools → Software Updates | Quit Conflux. Open the matching local package in your package manager. For a portable install, extract the archive and replace the old binary. |

**Release channels in 1.8.** [macOS and Linux](https://github.com/codelikeabhi/conflux/releases/tag/v1.8.0) are stable. Use the [Windows preview page](https://github.com/codelikeabhi/conflux/releases/tag/v1.8.0-windows-preview) for Windows downloads. The 1.8 updater recognizes numeric version tags and skips platform-specific tags such as `v1.8.0-windows-preview`.

## Choose a Schedule

Use a one-time check to see whether a newer release is available. To include GitHub prereleases, opt into previews. This applies to manual and automatic checks.

Automatic checks run at most once per day while the desktop app is running. Automatic downloads are optional. Conflux leaves downloaded files in your user cache and never starts an installer. On Windows and Linux, open **Update Status** for the last automatic attempt and any staged file. The app checks whether an attempt is due when it starts and hourly while open. A failed automatic attempt also counts toward the daily limit. To retry sooner, choose **Check Now**.

## Windows and Linux Commands

Run `conflux-switch.exe` on Windows or `conflux-switch` on Linux. The status command stays offline.

```sh
conflux-switch update status
conflux-switch update check
conflux-switch update download
```

To change preferences, choose one setting from each row.

| Preference | Commands |
| --- | --- |
| Automatic checks | `conflux-switch update auto off` · `conflux-switch update auto check` · `conflux-switch update auto download` |
| Releases | `conflux-switch update channel stable` · `conflux-switch update channel preview` |

The command line saves preferences for the desktop app. It does not create a scheduled task or start a service. Turning off checks leaves existing downloads in place. You can remove those files from `Conflux/Updates` in your user cache.

## Verification and Troubleshooting

Conflux reads the official [GitHub releases](https://github.com/codelikeabhi/conflux/releases) over HTTPS. It compares numeric version tags such as `v1.8.0`, skips drafts, and ignores prereleases unless enabled. The updater checks the expected filename, size and [SHA-256 digest reported by GitHub](https://docs.github.com/en/rest/releases/assets#get-a-release-asset). Windows downloads retain an Internet zone marker for system security checks. These checks detect a damaged or mismatched file. They rely on the security of the GitHub release account.

- **No newer release** means the selected channel has no higher version. Switching from preview to stable never downgrades an installation.
- **Missing file or digest** can occur while a release is being uploaded. Try again later. If verification fails, discard the suspect cached copy and request a fresh download.
- **Package format unknown** can occur with a Linux system installation whose package owner cannot be identified. Use the original package manager. Conflux checks for Debian, RPM and Arch package ownership under `/usr/bin` and `/bin`. Other locations use a portable archive.
- **Connection failed** can mean the computer is offline, GitHub is rate limiting requests, or a firewall blocks the release API or download host. A failed update does not alter your installed copy, monitor profile or pairing.
