# Hardware test matrix

Results of end-to-end tests on a real keyboard. Please add a row when you test on different
hardware, a different macOS version, or a feature that isn't covered yet. See
[CONTRIBUTING.md](CONTRIBUTING.md#testing-on-hardware).

**Test rig:** AULA F75, ANSI, firmware as shipped · macOS 26 (Tahoe) · Apple Silicon

## Keyboard (written to the F75, cable connected)

| ID | Feature | Result | Notes |
|---|---|---|---|
| T1 | Detect the keyboard and load settings | ✅ Pass | Sidebar shows *F75 connected · Wired*, settings in sync |
| T2 | Switch lighting effects live | ⚠️ Partial | Most effects work. **Storm, Scanner, Flash away, Color wheel** don't change the keyboard (see Known issues) |
| T3 | Brightness and speed sliders, live | ✅ Pass | Keyboard follows the sliders |
| T4 | Sleep timer saved and read back | ✅ Pass | 1 min 30 s round trip |
| T8 | Keyboard-memory remap, base layer | ✅ Pass | Del → A saved, then reverted |
| T16 | Per-key colors | ⏳ Not run | |
| T17 | Restore a backup | ⏳ Not run | |
| T20 | Keyboard-memory remap, Fn layer | ⏳ Not run | |

## Mac-side features

| ID | Feature | Wired | 2.4 GHz | Bluetooth | Notes |
|---|---|---|---|---|---|
| T5 | Profiles: create, activate, lighting preset | ✅ | n/a | n/a | Lighting presets need the cable |
| T6 | Macros: add, record, re-record, delete | ✅ | | | Re-recording replaces the old take |
| T7 | Macro fired from an F75 key | ✅ | | | |
| T9 | Tap and hold (tap = key, hold = layer) | ✅ | ✅ | ✅ | Pressing another key during the hold switches to the hold straight away |
| T12 | Actions: type text, open app, open URL, shell, send shortcut (Esc), layer toggle | ✅ | | | Shortcut triggers, so connection doesn't matter |
| T13 | Per-app profile switching | ✅ | | | |
| T14 | Export and import profiles | ✅ | | | Round trip restores deleted actions and profiles |
| — | Heatmap: count, show, reset | ✅ | | | |
| T10 | Hyper key and hold-for-modifiers on shortcut triggers | ⏳ Not run | | | Fix for stuck modifiers landed in 1.0 |
| T15 | Macro playback modes (once, repeat, while held, toggle) | ⏳ Not run | | | |
| T18 | Menu bar controls | ⏳ Not run | | | |
| T19 | "This Mac" remaps | ⏳ Not run | | | |
| — | Text expansion | ⏳ Not run | | | Matching logic covered by 50 offline checks |

## Device IDs seen by macOS

| Connection | Vendor | Product | Name |
|---|---|---|---|
| Cable | `0x258A` | `0x010C` | Gaming Keyboard |
| 2.4 GHz receiver | `0x3554` | `0xFA09` | 2.4G Wireless Receiver |
| Bluetooth LE | `0x3554` | `0xFA07` | AULA-F75 5.0 KB |

## Bugs found by testing and fixed for 1.0

- **Deleting the open macro brought it back.** The editor saved its copy as it closed.
- **Modifiers could stay stuck on.** A Hyper or hold-for-modifiers action on a shortcut trigger missed its key release.
- **Cards could overlap** when the window was resized, and the on-screen keyboard grew to fill a full-screen window.
- **Lighting stopped responding after switching Bluetooth / 2.4 GHz / cable.** The keyboard changes some of its own settings when it switches modes, and the all-or-nothing safety check then refused every write. Writes now keep the keyboard's own changes and apply only yours on top.
- **Changes could be dropped silently** when settings weren't loaded. They now show a message.
- **Lag and stutter:** the animated lighting preview redrew constantly, even in the background. It now pauses when the window isn't active.
- **Permissions looked granted but weren't.** The banner now shows each permission separately and explains how to re-grant after an update.
