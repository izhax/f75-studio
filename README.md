<p align="center">
  <img src="docs/banner.svg" alt="F75 Studio: the Mac app for the AULA F75 keyboard" width="100%">
</p>

<p align="center">
  <a href="https://github.com/izhax/f75-studio/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/izhax/f75-studio?color=5eead4&label=release"></a>
  <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple">
  <img alt="Swift 5.9" src="https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-blue"></a>
  <a href="https://github.com/izhax/f75-studio/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/izhax/f75-studio/actions/workflows/ci.yml/badge.svg"></a>
</p>

# F75 Studio

A native macOS app for the **AULA F75** keyboard. It covers what the official
(Windows-only) AULA software does: lighting, key mapping and sleep settings. It
also adds Mac-only features the official app doesn't have, such as tap-and-hold
keys, layers, per-app profiles and macros that run on your Mac.

Built with SwiftUI. No account, no telemetry, and no network access.

> **Version 1.0.** Tested end to end on an ANSI F75 under macOS 26, over cable, Bluetooth and the
> 2.4 GHz receiver (see [TESTING.md](TESTING.md)). If something doesn't work on your keyboard,
> please [open an issue](https://github.com/izhax/f75-studio/issues/new/choose).

<p align="center">
  <img src="docs/screenshot-lighting.png" alt="The Lighting screen with an animated preview of the keyboard" width="90%">
</p>

---

## Contents

- [What it can do](#what-it-can-do)
- [What the official app doesn't do](#what-the-official-app-doesnt-do)
- [Install](#install)
- [First launch and permissions](#first-launch-and-permissions)
- [Using the app](#using-the-app)
  - [Lighting](#lighting)
  - [Key mapping](#key-mapping)
  - [Layers](#layers)
  - [Actions (tap and hold, Hyper, launchers)](#actions)
  - [Macros](#macros)
  - [Text expansion](#text-expansion)
  - [Profiles](#profiles)
  - [Insights (heatmap)](#insights-heatmap)
  - [Keyboard (sleep, backups, hold time)](#keyboard-sleep-backups-hold-time)
  - [Menu bar](#menu-bar)
- [Where settings live](#where-settings-live)
- [Safety](#safety)
- [Known issues and limits](#known-issues-and-limits)
- [Troubleshooting](#troubleshooting)
- [Building from source](#building-from-source)
- [Project layout](#project-layout)
- [Contributing](#contributing)
- [Credits](#credits)

---

## What it can do

| Feature | Saved on | Needs the app running | Needs the cable |
|---|---|---|---|
| Lighting: 19 effects, brightness, speed, color, per-key colors | Keyboard | No | To change it |
| Sleep timer | Keyboard | No | To change it |
| Keyboard-memory remaps (base and Fn layers) | Keyboard | No | To change it |
| "This Mac" remaps (only the F75, Caps Lock and modifiers too) | macOS | Yes | No* |
| Software layers | App | Yes | No* |
| Actions: tap and hold, Hyper key, shortcuts, text, apps, URLs, shell | App | Yes | No* |
| Macros with recorded timing | App | Yes | No* |
| Text expansion (type "slm" and a space to get "salam") | App | Yes | No (any keyboard) |
| Per-app profiles | App | Yes | Only for lighting |
| Key-press heatmap (opt-in) | Your Mac | Yes | No |

\* Works wired, over Bluetooth and over the 2.4 GHz receiver. Only *changing* hardware settings needs the cable.
Shortcut-triggered actions work from any keyboard.

## What the official app doesn't do

As far as we know, AULA's own software doesn't offer these:

- **Tap and hold:** one key does two things. For example, tap Caps Lock for Escape and hold it for Control.
- **Software layers:** hold or toggle a key to turn I J K L into arrow keys, or any other layout you build.
- **Hyper key:** hold a key to add ⌃⌥⇧⌘ to everything else, so your shortcuts never clash with app shortcuts.
- **Launchers:** a key can open an app or URL, type a snippet, or run a shell command.
- **Per-app profiles:** remaps, actions, layers and lighting switch automatically with the app in front.
- **Mac-side remaps** that affect only the F75. Your laptop keyboard stays untouched. These also work for Caps Lock and modifiers.
- **Text expansion:** type a short abbreviation and a space, and it becomes longer text, in every app.
- **Macros without onboard memory limits:** record with real timing, edit steps, then play once, repeat N times, repeat while held, or toggle.
- **Heatmap:** see which keys you use. Only per-key totals are stored, never what you type.
- **Safety net:** an identity check, a backup before every write, and read-back verification after it.
- **Menu bar** control of profile, effect and brightness.

---

## Install

**Download:** get `F75-Studio-<version>.zip` from the
[latest release](https://github.com/izhax/f75-studio/releases/latest), unzip it, and move
**F75 Studio** to `/Applications`. Each release lists the file's SHA-256 checksum, so you can check
your download with `shasum -a 256 F75-Studio-<version>.zip`.

**Or build it yourself** in about a minute:

```bash
xcode-select --install          # once, if you don't have Xcode or its command-line tools
git clone https://github.com/izhax/f75-studio.git
cd f75-studio
./build_app.sh
```

Then move `build/F75 Studio.app` to `/Applications` and open it.

Requires **macOS 13 Ventura or later**, on Apple Silicon or Intel.

## First launch and permissions

**"Unidentified developer" warning.** The app is open source and signed ad hoc, not with a paid Apple
Developer ID, so the first time macOS may refuse to open it. Right-click it, choose **Open**, then
click **Open** again. On recent macOS versions you may instead need
**System Settings → Privacy & Security → Open Anyway**.

**Connect the keyboard by cable** with the switch on the back in the **middle (wired)** position.
The sidebar shows *F75 connected · Wired* when it's found. Hardware settings stay on the keyboard
after you switch back to wireless.

**Permissions.** Lighting, keyboard-memory remaps and "This Mac" remaps need **no permissions**.
Actions, layers, macros, text expansion and the heatmap watch keystrokes, so they need two:

1. **System Settings → Privacy & Security → Input Monitoring:** turn on F75 Studio.
2. **System Settings → Privacy & Security → Accessibility:** turn on F75 Studio.

The app notices the grants within a couple of seconds. If it still says *Needs permissions*, quit
and reopen it.

> **After updating or rebuilding:** each build gets a new ad-hoc signature, and macOS treats it as a
> new app. If actions stop working after an update, **remove** F75 Studio from both lists with the
> − button, reopen the app and allow it again. The banner on the Actions page shows which
> permission is missing.

---

## Using the app

The sidebar has eight screens. The **?** button in the toolbar shows a short guide to each one.

### Lighting

- Pick one of **19 hardware effects** (Solid, Breathing, Rainbow, Ripples, Reactive, Waterfall and more).
  The on-screen keyboard shows an animated preview.
- Adjust **brightness**, **speed** and **color** (or **Rainbow colors**). With **Apply changes instantly**
  on, changes are sent about 0.3 s after you stop dragging. Otherwise use **Save to keyboard** or **Revert**.
- **Paint keys:** per-key colors, with **Fill all**, **Gradient**, **Rainbow rows** and **WASD** presets.
- **Use this lighting in profile …** saves the current look as the active profile's lighting preset.

### Key mapping

A switch at the top picks **where a remap lives**:

| Mode | What it does | When to use |
|---|---|---|
| **Keyboard memory** | Written to the F75. Works on any computer, even without the app. Has base and Fn layers. | Permanent changes, such as the *Mac modifier order* preset that swaps Win/Alt so Command sits next to the space bar. |
| **This Mac** | macOS remaps only the F75 (via `hidutil`). Applies immediately and follows the active profile. Supports Caps Lock, modifiers and media keys. | Changes you want per profile, or keys the firmware won't remap. |
| **Layers** | Software layers. See below. | Arrow clusters, numpads, symbol layers. |

For keyboard memory: click a key, choose a new output, then **Save to keyboard**. An
*Unsaved changes* pill shows until you save or **Revert**. **Reset to …** restores a single key.
F1 to F12 and Fn are reserved by the firmware and can't be changed here.

### Layers

A layer changes what some keys send while it's on. Keys you don't set keep working as normal.

1. **Key mapping → Layers**, then **+** to create a layer (you can rename or delete it later).
2. Click a key, choose what it **Sends** (a key plus optional modifiers), then click **Set**.
   Or use the **Arrow keys on I J K L** preset.
3. Turn the layer on with an action (next section): **Layer** (on while held, or press to toggle)
   or **Tap and hold** (tap sends a key, hold turns on the layer).

While a layer is on, the sidebar shows a **Holding: Layer name** pill. The **Try it here** box at the
bottom of the Actions page shows it too, along with the last action that fired, so you can test
without leaving the app.

### Actions

**Actions → Add action.** Each action has a **trigger** and an **action**.

**Triggers**
- **A key on the F75:** only the F75 fires it, never your laptop keyboard. Up to 18 keys per profile.
- **A shortcut:** a key combination from any keyboard, such as ⌃⌥J.

**Action types**

| Action | What it does |
|---|---|
| **Tap and hold** | A quick tap sends one shortcut. Holding past the hold time acts as **modifiers** or turns on a **layer**. Example: tap Caps Lock = Escape, hold = Control. Pressing another key while holding switches to the hold action straight away, so fast typing works. |
| **Layer** | Turns a layer on while held, or toggles it on each press. |
| **Hyper key** | While held, every other key gets ⌃⌥⇧⌘ added. |
| **Shortcut** | Sends a key combination. |
| **Macro** | Runs a macro: once, N times, while held, or press to start and press again to stop. |
| **Type text** | Types a snippet. Works with any characters, including emoji. |
| **Open app / Open URL** | Launches an app or opens a link. |
| **Run shell command** | Runs a command in `zsh` with your login environment. **Only add commands you trust.** |

Delete an action with its trash button (you'll be asked to confirm). The hold time (default
200 ms, range 120 to 400 ms) is on the **Keyboard** screen.

> **How F75-key triggers work:** the app tells macOS to send F13 to F20 (and then keypad
> keys) for those F75 keys, then catches those codes. That's how it tells the F75 apart from other
> keyboards. If you also use a separate numpad, its keys can clash with slots 9 to 18. The
> routing is removed when the app quits, so the keys go back to normal.

### Macros

1. **Macros → New** to create one.
2. **Record**, then type. Keystrokes are captured with their real timing and aren't passed on to
   other apps while recording. **Stop** when you're done. Recording again replaces the old take.
3. Edit the steps: drag to reorder, add **Tap / Press / Release** keys, **Add wait** or **Add text**.
   Turn off **Keep real timing** to record fixed 20 ms gaps instead.
4. **Test** to play it, then bind it to a key under **Actions**.

Macros run on your Mac, not from the keyboard's memory, so their length isn't limited. Any keys
a macro holds down are released when it stops.

### Text expansion

Type a short abbreviation, then a space, and it's replaced with longer text. For example, `slm`
then space becomes `salam `.

1. **Text expansion → Add expansion.** Enter the **abbreviation** (no spaces) and what it
   **expands to** (several lines are fine).
2. Type the abbreviation in any app, then a space, Return, Tab or punctuation
   (`. , ; : ! ? ) ] } " '`). The abbreviation is deleted, the expansion is typed, and the key you
   pressed is kept.

- It only fires at the start of a word, so `xslm` stays as it is. Matching is case-sensitive.
- If two abbreviations both match, the longer one wins.
- Turn an expansion off with its switch, or delete it with its trash button.
- It works in every app, including ones that ignore macOS's own Text Replacements (terminals,
  Electron apps, many editors). It works with any keyboard, not just the F75.
- It needs the same two permissions as actions. macOS hides password fields from the app, so they
  never expand.
- Use the **Try it here** box on the page to test without leaving the app.

**Privacy:** to spot abbreviations, the app keeps the last few dozen characters you typed in memory
only. That text is cleared when you click, use arrow keys or shortcuts, or switch apps. It's never
saved, logged or sent anywhere. Only your list of expansions is saved, with your profiles.

### Profiles

- Each profile has its own **This Mac remaps, actions, layers** and, if you choose, a **lighting
  preset** that's written to the keyboard when it activates (cable needed).
- Add **apps** to a profile. When one of those apps comes to the front, the profile switches
  automatically. Apps without a profile use the **default** profile. You can turn auto-switching off.
- **Import / Export** saves everything (profiles, macros and text expansions) as one JSON file, so you can back it up or share it.
  On import, broken references (an action pointing at a missing macro or layer) and unusable
  expansions (empty or repeated abbreviations) are removed and reported.

### Insights (heatmap)

This is off by default. When turned on, it counts presses per key and shows a heatmap and your
most-used and never-pressed keys. **It never records what you type**, only a total per key.
**Reset counts** clears them.

### Keyboard (sleep, backups, hold time)

- **Sleep timer:** how long before the keyboard's lights turn off. Saved to the keyboard.
- **Backups:** a full backup is taken automatically before every write. You can also click **Back up now**,
  **Restore** any backup, or **Show in Finder**.
- **Actions engine:** tap-and-hold time, **Ask for permissions**, **Restart engine**.
- **Diagnostics:** **Copy keyboard data** copies the raw settings, which is useful for bug reports.
- **Reload from keyboard** rereads everything.
- **Factory reset:** hold **Fn + Esc for about 5 seconds** on the keyboard.

### Menu bar

The keyboard icon in the menu bar shows the connection and battery level. From there you can
switch profiles, change the effect and adjust brightness without opening the window.

---

## Where settings live

| What | Location |
|---|---|
| Profiles, actions, layers, macros, text expansions | `~/Library/Application Support/F75Studio/profiles.json` |
| Backups of the keyboard | `~/Library/Application Support/F75Studio/Backups/` |
| Heatmap counts | `~/Library/Application Support/F75Studio/heatmap.json` |
| Hold time, onboarding state | the app's user defaults (`io.github.izhax.f75studio`) |

To remove the app completely, delete it from `/Applications`, delete the folder above, and remove it
from Input Monitoring and Accessibility.

## Safety

The write protocol comes from the open-source [AULA Studio](https://github.com/Dahuum/aula-studio)
project (MIT). Before every write, F75 Studio:

1. Checks the keyboard's model identity, and refuses ISO and other regional layouts for key-map and per-key writes.
2. Rereads all settings. Anything the keyboard changed by itself since the last read (for example
   when switching between cable, Bluetooth and 2.4 GHz) is kept, and only your edits are applied on
   top. If key maps changed on both sides, it stops instead of guessing.
3. Saves a full backup to `~/Library/Application Support/F75Studio/Backups`.
4. Writes only the changed parts, then reads them back and compares.

Nothing can disable a key, and F1 to F12 and Fn can't be remapped in keyboard memory. If something
goes wrong, restore a backup from the **Keyboard** screen, or factory reset with **Fn + Esc (5 s)**.

## Known issues and limits

- **Storm, Scanner, Flash away and Color wheel don't change the keyboard** on the tested F75. Every
  other effect works. The firmware probably uses different values for these. Help decoding them is
  welcome.
- **Hardware settings can only be changed over the cable.** Once saved they work in every mode.
  Everything that runs on the Mac (actions, tap and hold, layers, macros, "This Mac" remaps) works
  wired and over Bluetooth, both tested. 2.4 GHz uses the receiver ID `3554:FA09`.
- **Battery level isn't shown over Bluetooth.** macOS shows it in its Bluetooth settings but doesn't
  publish it where the app can read it.
- **Debounce and polling rate** aren't decoded yet. See [REVERSE_ENGINEERING_PLAN.md](REVERSE_ENGINEERING_PLAN.md).
- **Onboard macros** (stored on the keyboard) aren't supported. Macros run on the Mac instead.
- **ISO and other regional F75 revisions** are detected, and key-map and per-key writes are blocked for safety.
- **Up to 18 F75-key actions per profile** (the number of spare key codes available). Shortcut triggers have no limit.
- **Not notarized.** There's no paid Apple Developer ID yet, so expect the first-launch warning, and
  re-grant the permissions after each update (see above).

## Troubleshooting

| Problem | Fix |
|---|---|
| *F75 not connected* | Use a data USB cable and set the back switch to the middle (wired) position. Try another port, preferably not through a hub. |
| Actions don't fire | Check both permissions. After a rebuild, remove and re-add the app in both lists, then restart the app. |
| A key stopped working after a crash | Unplug and replug the keyboard. This clears the macOS key routing. |
| Settings look wrong after a write | Restore the latest backup on the **Keyboard** screen. |
| Everything's messed up | Factory reset: hold Fn + Esc for 5 seconds. |
| Build errors | Run `swift build 2>&1 \| grep error`. If errors mention files you didn't touch, run `swift package clean` and build again. |

---

## Building from source

```bash
swift build                 # debug build
swift build -c release      # release build
./build_app.sh              # release build + app bundle + ad-hoc signature into build/
```

No dependencies beyond the macOS SDK. It links IOKit, AppKit and ApplicationServices.

## Project layout

```
Sources/F75Studio/
  App.swift                 App entry, AppModel (wires the parts together), menu bar
  Protocol/                 F75 USB protocol: packets, config/palette/keymap banks, layout
  Device/                   HID transport, KeyboardService (read/write/backup/verify), battery
  Software/                 ActionEngine (event tap, tap-hold, layers, macros), TextExpander
                            (abbreviation matching), MacRemapper (hidutil), Heatmap, LED color helpers
  Model/Profiles.swift      Profiles, actions, layers, macros, expansions, persistence, import/export
  UI/                       SwiftUI screens, one file per sidebar item
Resources/                  Info.plist, app icon
Tools/make_icon.swift       Icon generator
TESTING.md                  Hardware test matrix
CHANGELOG.md                Release notes
REVERSE_ENGINEERING_PLAN.md Plan for debounce, polling rate and onboard macros
```

## Contributing

Bug reports, test reports and pull requests are welcome. Read **[CONTRIBUTING.md](CONTRIBUTING.md)**
first: it covers setup, the branch and pull request process, and the safety rules for code that
writes to the keyboard. Everyone taking part agrees to the [Code of Conduct](CODE_OF_CONDUCT.md).
Report security problems privately, as described in [SECURITY.md](SECURITY.md).

These help most:

- Test reports from **other F75 revisions** (ISO, other regions), with the diagnostics from the Keyboard screen.
- USB captures that decode **debounce, polling rate or onboard macros** (see the plan file).
  Please keep vendor binaries and decompiler output out of the repo.
- A fix for the **Storm, Scanner, Flash away and Color wheel** effects.

## Credits

The keyboard protocol comes from [AULA Studio](https://github.com/Dahuum/aula-studio) by Dahuum and
contributors (MIT). This project is not affiliated with AULA.

## License

[MIT](LICENSE) © 2026 F75 Studio contributors
