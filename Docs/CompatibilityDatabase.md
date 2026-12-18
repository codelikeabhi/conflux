# Community Monitor Database

[Hardware Results](https://github.com/codelikeabhi/conflux/blob/main/Docs/Compatibility.md) · [Desk Diagnostics](Diagnostics.md) · [Machine-Readable Records](https://github.com/codelikeabhi/conflux/blob/main/Switch/compatibility.json)

Conflux ships a snapshot of reviewed hardware reports for offline use. The Mac app and the Windows and Linux clients use the same [JSON file](https://github.com/codelikeabhi/conflux/blob/main/Switch/compatibility.json). Updating the app refreshes the snapshot. Looking up a model makes no network request and never creates a verified profile.

## Find a Setup

On Mac, open **Help → Desk Diagnostics → Models** to search. On Windows and Linux, choose **Tools → Monitor Database** and select your controller and cable.

Use `conflux compatibility` on Mac, `conflux-switch compatibility` on Linux or `.\conflux-switch.exe compatibility` on Windows. Add a search term such as `LG 34U640B`, `GSM787E` or `HDMI 1`. Search ignores casing and punctuation. Every term must match the catalog entry.

Compare the controller platform, profile, connection and both inputs. A successful return through one cable says little about a different dock or controller. An absent model means nobody has published a matching observation here yet.

## Submit Evidence

[Share a Compatibility Report](https://github.com/codelikeabhi/conflux/issues/new?template=compatibility.yml) with the exact monitor model, controller OS, input path and what appeared in each direction. Failed and read-only checks are useful. Omit serial numbers, complete EDIDs, device addresses, certificates and account names. Conflux never submits results for you.

Only add reviewed observations with a public source. Keep conflicting conditions in separate records. Do not infer success from a capabilities string, a preset label or simulated monitor tests. If the model code is unavailable, leave the observation in the issue until the code can be confirmed.

## Schema Version 1

The UTF-8 file contains an integer `schemaVersion` of `1` and a `records` array. Keep the complete file under 1 MiB. Each observation requires all of the following nonempty, single-line string fields.

| Fields | Meaning |
|---|---|
| `vendor`, `model` | Public product name as printed on the monitor |
| `edid` | Manufacturer and product code only, three uppercase letters followed by four uppercase hexadecimal digits. Example `GSM787E`. Never include a serial number. |
| `controller` | OS that issued the commands |
| `controllerInput`, `otherInput` | Physical monitor input labels |
| `connection` | Tested cable, adapter and dock path |
| `profile` | Conflux profile used for this observation |
| `switchAway`, `returnHome` | Each direction is `confirmed`, `failed` or `unknown`. Use `confirmed` only after visually checking that direction. |
| `inputReadback` | `accurate`, `stale`, `unavailable` or `unknown`. A stale reading can coexist with a successful switch. |
| `notes` | Observed conditions, limitations and optional public peripheral models |
| `evidence` | Repository-relative documentation link or public Conflux issue URL supporting the observation |

Run `(cd Switch && go test -run TestCatalog ./...)` to validate records and search behavior. On macOS, run `swift test` as well to check the shared loader.
