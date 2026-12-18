# Send a File or a Single Copy

Move a PDF to your work laptop or paste a snippet on another computer. Each transfer needs approval on both screens. You can use different operating systems or the same one, and you can leave Clipboard Sync turned off.

## Send & Receive

Use Conflux 1.8 or later on both computers and connect them to the same trusted local network. On macOS, open **Help & Settings → Send & Receive**. On Linux and Windows, choose **Send or Receive…** from the main menu.

1. On the destination computer, choose **Receive**. Leave its address visible.
2. On the sender, choose **Send a File** or **Send Clipboard Once**. Select the destination in **Nearby Computers** or enter the address you see on its screen. Choose a file or review your current text copy. If the Mac menu closes during file selection, reopen it to continue.
3. **Compare all six groups** on the two screens. If they match and you recognize the request, confirm on the sender first. This reveals the file name and byte count, or the size of the text, to the receiver.
4. On the receiver, check the item, destination and code. Approve saving a new file in **Downloads** or replacing the current clipboard with plain text. To decline, choose **Cancel**.
5. Wait for delivery confirmation. Open the saved file yourself or paste the text. For another item, start **Receive** again.

**For text**, pause automatic Clipboard Sync or stop any temporary session on both computers first. Copy the intended text after pausing. Conflux skips known private clipboard markers, but some applications leave passwords unmarked. Review what you copied before sending.

## Terminal on Linux and Windows

On the receiving computer, use the default Downloads folder or give the path to an existing folder.

```sh
conflux-switch transfer receive
```

```sh
conflux-switch transfer receive "./Incoming"
```

On the sender, choose one command and replace the sample address with the receiver’s address. The first command only lists nearby receivers.

```sh
conflux-switch nearby transfer
conflux-switch transfer send 192.168.1.42 "Design Brief.pdf"
conflux-switch transfer text 192.168.1.42
```

Compare the groups and type `MATCH` on the sender, then on the receiver after checking the offer. Press Enter at a prompt to decline, or Ctrl+C during a transfer to cancel.

## Limits and Troubleshooting

| Symptom | What to check |
| --- | --- |
| No nearby computers | Start Receive first. Allow Local Network access on macOS. Enter a private LAN address manually if multicast is blocked. The receiver needs TCP 24803. Nearby discovery uses UDP 24804. Keep these ports off the public internet. |
| A code differs or a request was unexpected | Cancel on both computers and start a fresh transfer. Never approve based on a nearby address alone. |
| The file is unavailable | Choose one regular file up to 256 MiB. Folders and symlinks are excluded. Keep the file unchanged until delivery. |
| Name rejected | Use up to 128 UTF-8 bytes. Letters, decimal digits, spaces and `- _ . , ( ) + [ ]` are supported. Avoid hidden names, leading or trailing spaces, a trailing period and Windows device names. |
| Cannot save | Use an existing writable local Downloads folder with free space. Rename the sender’s file if the name is taken. Conflux never overwrites an existing file. The filesystem must support hard links and, on Mac or Windows, download security metadata. |
| Clipboard unavailable | Copy one plain-text item up to 64 KiB. On Linux, use a desktop session with `wl-clipboard` on Wayland or `xclip` on X11. |
| Interrupted or unconfirmed | Start approvals within three minutes and allow up to ten minutes for the payload. Check the receiver before retrying since delivery may have finished before the acknowledgment arrived. Closing the Mac menu leaves a transfer running. Use **Cancel** to stop it. |

<details>
<summary>How a single transfer works</summary>

The receiver opens a temporary listener. The two endpoints create fresh certificates and use TLS 1.3. Their comparison code binds both certificate fingerprints to the receiver and sender roles. Conflux uses the same authenticated channel for one item and saves no transfer pairing. Existing clipboard or pointer pairings grant no access.

The sender sends `XFR1` and waits for `RDY1`. Both sides display the first 12 bytes of SHA-256 over `Conflux Transfer 1|RECEIVER|SENDER`, grouped into six four-digit hexadecimal strings. Each placeholder is the uppercase hexadecimal SHA-256 digest of its certificate’s DER bytes.

After the sender confirms, the offer consists of `FILE` or `TEXT`, a big-endian 32-bit size, a big-endian 16-bit name length, and the UTF-8 base name. Text has no name. Only the receiver chooses the destination folder. The receiver sends `TAKE` after approval, accepts exactly the declared byte count, then replies `DONE` after saving or copying. Closing the connection cancels pending work.

Files are written to a temporary item and published only when complete. macOS adds quarantine metadata and Windows adds Mark of the Web. Conflux never launches a received file. Only accept files from people you trust.

</details>
