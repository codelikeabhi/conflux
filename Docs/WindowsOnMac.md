# Restore Windows on Mac

[Mac Guide](Mac.md) · [Workspaces](Mac.md#workspaces) · [Troubleshooting](Mac.md#troubleshooting)

Some displays disconnect from macOS when you switch inputs. Your Mac may gather the open windows onto a laptop screen or a second monitor. In the 1.7 preview, Conflux can remember the original positions and sizes and try to put those windows back when you return.

**Restore Windows is off by default.** If your monitor stays connected and macOS leaves your windows in place, you can skip this feature.

## Turn It On

1. Confirm that you can switch away and back through Conflux before enabling window restoration.
2. Open **Help → Restore Windows** and turn on **Restore on Return**.
3. Review the [macOS Accessibility permission](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac). It grants broad control over other apps. Grant it only if you trust Conflux. To review it later, go to **System Settings → Privacy & Security → Accessibility**.
4. Return to Conflux and choose **Check Permission** if the permission message remains.
5. Place a regular app window fully inside an external monitor. Switch away and return using the Conflux menu, its keyboard shortcuts or automatic device switching. Wait for the displays to settle. Open **Help → Restore Windows** to see the latest result.

To stop, turn off **Restore on Return**. This discards any saved layout immediately. You can revoke the Accessibility permission separately in System Settings. Monitor switching works without that permission.

## When Windows Move

- Conflux remembers eligible external windows just before switching away. It waits for a successful return request and for macOS to report a change in the original display’s connection or geometry. An ordinary input change with no display change leaves the windows alone.
- It waits for 1.5 seconds of stable screen geometry, allowing up to 12 seconds for displays to return. The same window and the same external display must still exist. Conflux keeps the requested frame inside the usable desktop, avoiding the menu bar and Dock.
- Use an all-display round trip. **Mixed**, **Return** for an individual screen, monitor setup, manual changes on the monitor and standalone command-line actions do not initiate restoration. Arrival Mode has no departure event to save a layout.
- A window you deliberately moved while away may return to its earlier position. Turn the feature off if you want to keep those changes.

## Limits and Privacy

Conflux keeps window references and geometry in memory for one round trip, up to eight hours. Sleep, quitting, resetting inputs or turning restoration off discards that layout. Only the enabled setting persists. The feature does not request screenshots, window titles or document text.

Hidden apps, minimized and full-screen windows, windows spanning displays, mirrored displays and apps that do not expose the required Accessibility controls can be skipped. Keep the Mac awake and avoid dragging windows while displays reconnect. A different display identifier after reconnecting can prevent a match.

The preview limits capture to 60 windows and gives slow apps a short time to respond. An app may refuse a resize or enforce its own minimum size. Conflux checks the resulting frame and reports partial results. The original app must remain open. Conflux cannot reopen documents, recreate Spaces or launch closed apps.

Geometry, cancellation and matching checks have automated coverage, including a hidden test window owned by the test process. Restoring windows in third-party apps across a physical display disconnect still needs hardware validation.
