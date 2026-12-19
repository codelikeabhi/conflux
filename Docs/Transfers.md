# Send a File or a Single Copy

Move a PDF to your work laptop or paste a snippet on another computer. Each transfer needs approval on both screens. You can use different operating systems or the same one, and you can leave Clipboard Sync turned off.

## Send & Receive

Use Conflux 1.8 or later on both computers and connect them to the same trusted local network. On macOS, open **Help & Settings → Send & Receive**. On Linux and Windows, choose **Send or Receive…** from the main menu.

**Pick one host for both directions.** Start with the computer that already hosts Clipboard Sync, or the one that accepts incoming connections. You can send or receive on either computer. No SSH, cloud account or router changes are required.

| Where the item starts | On the computer that accepts connections | On the other computer |
| --- | --- | --- |
| Host | **Host Here → Send a File** or **Send Clipboard Once** | **Join a Host → Receive** |
| Other computer | **Host Here → Receive** | **Join a Host → Send a File** or **Send Clipboard Once** |

1. Start on the host and choose the action in the table. Leave its address visible. If the Mac menu closes after you choose a file, reopen Conflux.
2. Within three minutes, join from the other computer. Select the address shown by the host or type it in. If you've already joined a clipboard host, Conflux suggests that address. Check it even when the app remembers it.
3. **Compare all six groups** on both screens. Cancel if they differ or the request is unexpected. Approve on the sender first. This shares the file name and byte count, or the size of the text.
4. Review the item and code on the receiver. Approve saving a new file in **Downloads** or replacing your clipboard with plain text. Choose **Cancel** to decline.
5. Wait for delivery confirmation. Open the file yourself or paste the text. Start a new session for each item.

**For text**, pause automatic Clipboard Sync or stop any temporary session on both computers first. Copy the intended text after pausing. Conflux skips known private clipboard markers, but some applications leave passwords unmarked. Review what you copied before sending.

## Terminal on Linux and Windows

Run one command on each computer, starting on the host. Replace `192.168.1.42` with the host’s local address. On Windows use `conflux-switch.exe`.

| Task | Host | Joining computer |
| --- | --- | --- |
| Send a file to the host | `conflux-switch transfer receive` | `conflux-switch transfer send 192.168.1.42 "Design Brief.pdf"` |
| Send a file from the host | `conflux-switch transfer offer "Design Brief.pdf"` | `conflux-switch transfer fetch 192.168.1.42` |
| Send text to the host | `conflux-switch transfer receive` | `conflux-switch transfer text 192.168.1.42` |
| Send text from the host | `conflux-switch transfer offer-text` | `conflux-switch transfer fetch 192.168.1.42` |

Append an existing destination folder to `receive` or `fetch HOST` to save outside Downloads. To list hosts waiting to receive, use `conflux-switch nearby transfer`. For hosts ready to send, use `conflux-switch nearby offer`. Both lookups accept an optional known private IPv4 address, for example `conflux-switch nearby offer 192.168.1.42`.

Compare the groups and type `MATCH` on the sender, then on the receiver after checking the offer. Press Enter at a prompt to decline, or Ctrl+C during a transfer to cancel.

## Limits and Troubleshooting

| Symptom | What to check |
| --- | --- |
| No nearby computers | Start **Host Here** first. Choose one sender and one receiver. Discovery uses UDP 24804. If the network filters announcements, use the saved address or enter the host’s local address. |
| No code after joining | Check Local Network access and permission for Conflux to accept incoming connections on the host. Only the host needs incoming TCP 24803. If blocked, swap **Host Here** and **Join a Host**, keeping the same sender and receiver. |
| Neither computer can host | Some guest networks isolate devices. Use a trusted LAN where at least one computer accepts connections. Keep both firewalls enabled and never forward these ports from the internet. |
| Command missing or “Pass one command at a time” | Check `conflux-switch --help` for `transfer`. On Linux, `type -a conflux-switch` shows which copy your shell starts. A desktop service can be running a different version. Use the full path to the 1.8 binary. |
| A code differs or a request was unexpected | Cancel on both computers and start a fresh transfer. Never approve based on a nearby address alone. |
| The file is unavailable | Choose one regular file up to 256 MiB. Folders and symlinks are excluded. Keep the file unchanged until delivery. |
| Name rejected | Use up to 128 UTF-8 bytes. Letters, decimal digits, spaces and `- _ . , ( ) + [ ]` are supported. Avoid hidden names, leading or trailing spaces, a trailing period and Windows device names. |
| Cannot save | Use an existing writable local Downloads folder with free space. Rename the sender’s file if the name is taken. Conflux never overwrites an existing file. The filesystem must support hard links and, on Mac or Windows, download security metadata. |
| Clipboard unavailable | Copy one plain-text item up to 64 KiB. On Linux, use a desktop session with `wl-clipboard` on Wayland or `xclip` on X11. |
| Interrupted or unconfirmed | Start approvals within three minutes and allow up to ten minutes for the payload. Check the receiver before retrying since delivery may have finished before the acknowledgment arrived. Closing the Mac menu leaves a transfer running. Use **Cancel** to stop it. |

<details>
<summary>How a single transfer works</summary>

The host opens a temporary listener for one transfer. The two endpoints create fresh certificates and use TLS 1.3. Their comparison code binds both certificate fingerprints to the receiver and sender roles. Conflux uses the same authenticated channel for one item and saves no transfer pairing. Existing clipboard or pointer pairings grant no access.

The joining computer sends `XFR1` when sending or `GET1` when receiving. The host requires the complementary role before replying `RDY1`. Both sides display the first 12 bytes of SHA-256 over `Conflux Transfer 1|RECEIVER|SENDER`, grouped into six four-digit hexadecimal strings. Each placeholder is the uppercase hexadecimal SHA-256 digest of its certificate’s DER bytes.

After the sender confirms, the offer consists of `FILE` or `TEXT`, a big-endian 32-bit size, a big-endian 16-bit name length, and the UTF-8 base name. Text has no name. Only the receiver chooses the destination folder. The receiver sends `TAKE` after approval, accepts exactly the declared byte count, then replies `DONE` after saving or copying. Closing the connection cancels pending work.

Files are written to a temporary item and published only when complete. macOS adds quarantine metadata and Windows adds Mark of the Web. Conflux never launches a received file. Only accept files from people you trust.

</details>
