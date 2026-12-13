# Reverse engineering plan: debounce, polling rate, onboard macros

Goal: add the three missing features with the same evidence standard as the rest of the app.
Nothing is written to the keyboard until static analysis and a USB capture agree.

## Head start from AULA Studio (MIT)

AULA Studio already analysed the official Windows app (`OemDrv.exe`, image base `0x400000`)
with REA (https://rea.tools) and Ghidra. Their notes: https://github.com/Dahuum/aula-studio/blob/main/docs/REVERSE_ENGINEERING.md

Useful addresses in that build:

| What | Address | Status |
|---|---|---|
| Standard config fill | `0x49bbf0` | Writes debounce-related state at payload byte 3, sleep at byte 24 |
| Low-delay config fill (other SubFw) | `0x49b910` | Debounce at 2, tap at 8, sleep at 9. Not our branch |
| Fill selector by SubFw | `0x49cb00` | F75 package uses SubFw 0, the standard fill |
| Macro event conversion | `0x49b000` | 4-byte events, 20-bit timing, flag 0x80 = release |
| Macro allocation and binding | `0x49b3d0` | Directory of [offset_le16, size_le16] then records |
| Macro apply sequence | `0x49c020`, `0x49c330`-`0x49c4d5` | Rebuilds layer matrices before writing the pool |
| Matrix macro binding record | `0x49ab32`-`0x49ab8f` | `[03, mode, repeat_count, slot]` |
| Macro write / read | `0x499850` (cmd 05), `0x4998a0` (cmd 85) | Chunked |

Polling rate is not mentioned anywhere upstream. It may not be configurable on the F75.

## Step 1: get the exact same build

Download the official F75 driver from AULA's site. Hash `OemDrv.exe` with `shasum -a 256` and
compare against the hashes in AULA Studio's notes. If it differs, addresses shift and every
step below must be redone against the new build.

Do not run the installer on your Mac. Extract it statically (7-Zip or `innoextract` if it is Inno Setup).

## Step 2: static analysis with REA

```
rea doctor
rea decompile OemDrv.exe 0x49bbf0 --provider ghidra --json > fill.json
```

Questions to answer:

1. Debounce: which UI control writes payload byte 3, what values the UI offers, and how a
   UI value maps to the byte (raw ms, or an index into a table like sleep's 30-second units).
   Trace from the KB.ini parser (`Debounce` key) to the fill routine.
2. Polling: search strings for `Polling`, `ReportRate`, `Hz`, `1000`, `500`, `125` in OemDrv
   and KB.ini. If no control exists for the F75 package, polling is fixed and we stop there.
3. Macros: confirm the pool size limit for the F75 and what `mode` values 1, 2 and 4 mean in
   the UI (likely once, repeat N, while held).

## Step 3: USB capture to confirm (Windows PC needed)

1. Install Wireshark with USBPcap.
2. Start capturing on the root hub the F75 is on, wired mode.
3. In AULA's app change only one thing at a time, and note the time:
   - Debounce to each available value
   - Polling rate if the option exists
   - Create a one-key macro "A", bind it to a key, apply
4. Filter `usb.bmRequestType == 0x21` (SET_REPORT) and export the 520-byte reports.

For each change, diff the config report against the previous one. Exactly one byte should move
for debounce. If more bytes move, stop and analyse before writing anything.

## Step 4: add to F75 Studio

Only after steps 2 and 3 agree:

- Add the field to `ConfigBank` with a whitelist of allowed values, same pattern as sleep.
- Test one value change with backup, readback and a power cycle.
- For macros: implement read (cmd 85) first and compare with what AULA's app wrote.
  Writing comes last, because macro bindings and layer matrices are written together.

## Legal note

Reverse engineering for interoperability with hardware you own is generally allowed in many
countries, but check AULA's licence terms and your local law. Keep extracted binaries and
decompiler output out of any public repo, as AULA Studio does.
