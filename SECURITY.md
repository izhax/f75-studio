# Security policy

F75 Studio watches keystrokes (for actions, macros and text expansion) and writes to keyboard
firmware settings, so security reports matter to us.

## Supported versions

| Version | Supported |
|---|---|
| 1.0.x | ✅ |
| Older | ❌ |

## Reporting a problem

**Please don't open a public issue.** Report it privately through
[GitHub's private vulnerability reporting](https://github.com/izhax/f75-studio/security/advisories/new).

Include what you found, how to reproduce it, and what an attacker could do with it. You'll get a
reply within a week. Once a fix is released, we'll credit you in the release notes, unless you'd
rather stay anonymous.

## What we consider in scope

- Typed text leaving memory: being written to disk, logs or the network. Only per-key totals (when the
  heatmap is on) and your own settings are ever saved.
- Ways for another app or a crafted import file to make F75 Studio run commands, type text or write to
  the keyboard without the user setting that up.
- Writes that can leave the keyboard unusable despite the backup and verification steps.

Shell-command actions run whatever the user configured. That's intended, so a command you added
yourself isn't a vulnerability. Importing a profile file from someone else counts as adding their
commands, so only import files you trust.
