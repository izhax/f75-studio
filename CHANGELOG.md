# Changelog

All notable changes are listed here. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

## [1.0.1] - 2026-12-14

### Fixed
- The Text expansion page could ask for a window thousands of points tall, which pushed its
  Add expansion button, the sidebar and the status bar off screen, so no expansion could be added.
- Text expansion could stay paused after closing the expansion editor, so abbreviations stopped
  expanding until the app was restarted.

### Added
- A status line on the Text expansion page that says whether expansion is on, paused, or waiting
  for permissions.

### Changed
- The license and About box now credit "F75 Studio contributors".

## [1.0.0] - 2026-12-13

First public release.

### Keyboard (stored on the F75)
- Lighting: 19 effects with an animated preview, brightness, speed, color and rainbow mode.
- Per-key colors with Fill, Gradient, Rainbow rows and WASD presets.
- Keyboard-memory key remaps on the base and Fn layers, plus a Mac modifier order preset.
- Sleep timer.
- A backup before every write, read-back verification, and restore from any backup.

### Mac features (no equivalent in the official app)
- Tap-and-hold keys: tap for one key, hold for modifiers or a layer.
- Software layers, on while held or toggled, with an I J K L arrows preset.
- Hyper key.
- Actions: send a shortcut, type text, open an app or URL, run a shell command or macro.
- Macros: recorded with real timing, editable steps, played once, N times, while held, or toggled.
- Text expansion that works in every app.
- "This Mac" remaps that affect only the F75, including Caps Lock and modifiers.
- Per-app profiles that switch automatically, with import and export.
- Opt-in key-press heatmap that stores totals only.
- Menu bar control of profile, effect and brightness.
- A "Try it here" box on the Actions and Text expansion pages for testing without leaving the app.
- Everything on the Mac works over the cable, Bluetooth and the 2.4 GHz receiver.

### Known issues
- Storm, Scanner, Flash away and Color wheel don't change the keyboard.
- Battery level isn't shown over Bluetooth.
- Debounce, polling rate and onboard macros aren't supported yet.
- The app isn't notarized, so the first launch needs right-click → Open.

[Unreleased]: https://github.com/izhax/f75-studio/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/izhax/f75-studio/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/izhax/f75-studio/releases/tag/v1.0.0
