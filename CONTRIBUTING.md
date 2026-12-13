# Contributing to F75 Studio

Thanks for helping. Bug reports, hardware test reports, documentation fixes and code are all welcome.
This guide covers how to get set up, how changes get into `main`, and the rules for code that talks
to the keyboard.

By taking part you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).

## Ways to help

- **Report a bug:** [open a bug report](https://github.com/izhax/f75-studio/issues/new?template=bug_report.yml).
  Include your macOS version, how the keyboard is connected, and, for keyboard problems, the output
  of **Keyboard → Diagnostics → Copy keyboard data**.
- **Suggest a feature:** [open a feature request](https://github.com/izhax/f75-studio/issues/new?template=feature_request.yml).
  Say what you're trying to do, not only the feature you have in mind.
- **Test on your hardware:** run the tests in [TESTING.md](TESTING.md) and open an issue or pull
  request with your results. ISO and other regional F75s are especially useful.
- **Ask a question:** use [Discussions](https://github.com/izhax/f75-studio/discussions) rather than issues.
- **Security problems:** don't open a public issue. See [SECURITY.md](SECURITY.md).

## Development setup

You need macOS 13 or later and Xcode or its command-line tools (`xcode-select --install`). There are no
other dependencies.

```bash
git clone https://github.com/<you>/f75-studio.git
cd f75-studio
swift build                 # debug build, quickest check that everything compiles
./build_app.sh              # release app bundle in build/F75 Studio.app
```

You can also open `Package.swift` in Xcode to edit and run.

Things to know:

- **Permissions reset on every build.** Each build is signed ad hoc, so macOS sees it as a new app.
  Remove F75 Studio from Input Monitoring and Accessibility and add it again when actions stop
  working. Lighting and key maps don't need any permissions.
- **Strange errors in files you didn't touch** usually mean a stale build cache. Run `swift package clean`.
- **Your real settings** live in `~/Library/Application Support/F75Studio/`. Export a copy from
  **Profiles** before experimenting.

## How changes reach `main`

`main` is protected. Nobody pushes to it directly, maintainers included. Every change goes through a
pull request that passes CI and is approved by a maintainer.

1. **Open or find an issue first** for anything bigger than a small fix, so we can agree on the
   approach before you write code.
2. **Fork** the repository and create a branch from `main`:
   - `fix/short-description` for bug fixes
   - `feat/short-description` for new features
   - `docs/short-description` for documentation
3. **Make focused commits** with messages in the imperative mood that say what changed and why, for
   example `Fix stuck modifiers when a Hyper key is released`. Keep unrelated changes in separate
   pull requests.
4. **Check your work:**
   - `swift build -c release` passes with no new warnings.
   - You tested the change in the app. For anything that touches the keyboard, test on real hardware
     and say so in the pull request.
   - README.md, TESTING.md and CHANGELOG.md (under *Unreleased*) are updated if behavior changed.
5. **Open a pull request** against `main` and fill in the template. Link the issue with `Fixes #123`.
6. **Review:** CI must pass and a maintainer must approve. Reply to comments with new commits rather
   than force-pushing, so the conversation stays readable. Pull requests are squash-merged, so the
   pull request title becomes the commit message on `main`.

## Rules for code that writes to the keyboard

A bad write can leave someone's keyboard in a broken state, so changes to `Protocol/` and
`Device/KeyboardService.swift` get extra scrutiny.

- **Every write goes through `KeyboardService.apply`.** It checks the model identity, rereads the
  keyboard, saves a backup, writes only changed banks and verifies them by reading back. Don't add a
  path that skips any of these.
- **No guessed bytes.** New fields need evidence: a USB capture of the official app plus a decoded
  explanation. See [REVERSE_ENGINEERING_PLAN.md](REVERSE_ENGINEERING_PLAN.md). Whitelist the allowed
  values, the way the sleep timer does.
- **Test on hardware**, including a power cycle, and attach the before and after backups from
  `~/Library/Application Support/F75Studio/Backups/` to the pull request.
- **Never commit vendor binaries or decompiler output.** Describe findings in your own words.

## Code style

- Follow the style of the surrounding code: SwiftUI views in `UI/`, logic outside views, small types.
- Prefer clear names over comments. Write a comment when the reason for something isn't obvious from
  the code.
- UI text is plain and short. Say what a control does, not how clever it is.
- Keep logic that can be tested without hardware (parsers, matching, merging) free of IOKit and
  CGEvent so it can be checked in isolation.

## Releases

Maintainers cut releases from `main`:

1. Move the *Unreleased* notes in CHANGELOG.md under the new version and update
   `CFBundleShortVersionString` in `Resources/Info.plist`.
2. Merge that through a pull request.
3. Tag the merge commit `vX.Y.Z`, run `scripts/package_release.sh`, and publish a GitHub release with
   the zip and its SHA-256 checksum.

Versions follow [Semantic Versioning](https://semver.org).
