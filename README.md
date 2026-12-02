# qmk-now-playing

Shows what Apple Music is playing on a QMK keyboard's OLED. The helper follows Music, draws
"title — artist" as pixels (any font, Japanese included) and sends them to the keyboard over
USB. Pause, stop or quit Music and the keyboard goes back to its usual screen.

<p align="center"><img src="docs/preview.gif" width="176" alt="The keyboard's left OLED: 夜に駆ける — YOASOBI sweeps down the screen, then scrolls as a small ticker above the layer number"></p>

<p align="center"><sub>A 128x32 OLED, mounted upright, playing 夜に駆ける — YOASOBI: the title sweeps the screen,
then scrolls as a ticker. How it's shown is up to the keyboard's firmware.</sub></p>

It's a small command-line program for macOS (about 130 KB). It runs in the background, starts
at login and uses no network.

Tested with a Boardsource Unicorne (RP2040, split, 128x32 OLEDs).

## Requirements

- macOS with Apple's Swift compiler. Run `swiftc --version` to check. If it's missing, run
  `xcode-select --install`.
- Apple Music (the Music app).
- A QMK keyboard with an OLED, running firmware that understands the messages below (see
  [Keyboard firmware](#keyboard-firmware)).

## Install

    git clone https://github.com/RandolfTjandra/qmk-now-playing.git
    cd qmk-now-playing
    make install

This builds the program and copies it to `~/.local/bin/qmk-now-playing`. It also adds a
login item (`~/Library/LaunchAgents/local.qmk-now-playing.plist`), so it starts right away
and at every login. If it ever crashes, macOS restarts it.

**The first time it runs, macOS asks to let `qmk-now-playing` control Music.** Click
**Allow**. It only uses this once at start-up, to ask Music what's already playing. If you
click Don't Allow, everything still works, but the keyboard shows nothing until the next
track starts. To change your answer later, go to System Settings > Privacy & Security >
Automation.

Check it:

    make status   # state = running
    make logs     # follow the log (Ctrl-C to stop following)

The log is `~/Library/Logs/qmk-now-playing.log`. It looks like this:

    2026-12-02 11:43:37  qmk-now-playing started
    2026-12-02 11:43:37  keyboard connected
    2026-12-02 11:43:37  playing: Stress (WWW) — Justice
    2026-12-02 11:43:37  sent to keyboard (44 messages, 94 ms)
    2026-12-02 11:43:53  paused / stopped

## Update

After pulling or editing the code, run `make install` again. It stops the old copy first.

## Uninstall

    make uninstall

This stops it and removes the program and the login item. The log stays; delete
`~/Library/Logs/qmk-now-playing.log` if you want it gone. The Music permission is listed
under System Settings > Privacy & Security > Automation.

## Commands

Handy for testing. Stop the installed copy first (`make uninstall`), or the two will
both talk to the keyboard.

    qmk-now-playing run               # what the login item runs: follow Music (Ctrl-C to stop)
    qmk-now-playing ping              # is the keyboard there and running the right firmware?
    qmk-now-playing send "some text"  # show any text (holds it 60 s; --hold 10 for less)
    qmk-now-playing clear             # take the title off the keyboard
    qmk-now-playing render "text" --height 16 --out strip.png   # see the pixels it would send

Inside this folder, after `make`, the program is `./build/qmk-now-playing`.

## How it works

- **What's playing:** Music broadcasts a notification (`com.apple.Music.playerInfo`) on every
  play, pause, stop and track change, with the title, artist and album. Listening needs no
  permission. These broadcasts only announce changes, so at start-up the helper asks Music
  once via AppleScript. That step needs the Automation permission, and it's skipped if Music
  isn't open, so the helper never launches Music.
- **Drawing:** the helper draws "title — artist" itself with Hiragino Sans, anti-aliasing
  off, as two 1-bit strips: 23 px tall for the sweep and 16 px for the ticker. Japanese,
  accents and symbols all work, and the keyboard stores no fonts. A strip takes about 7 ms.
  Titles longer than about 1,000 px are cut off.
- **Sending:** over QMK's Raw HID (USB usage page 0xFF60), which needs no driver or
  permission. Messages are 32 bytes, and the keyboard answers each one. A track is 40–90
  messages, about 0.1–0.25 s. See [Keyboard firmware](#keyboard-firmware).
- **Heartbeat:** while something's playing, the helper pings every 3 s. If the pings stop
  for 10 s (helper quit, or the keyboard is plugged into another computer), the keyboard goes
  back to its usual screen by itself.
- **Reconnects:** if the keyboard is unplugged, restarted or reflashed, the helper finds it
  again within a few seconds and resends the current track.

## Troubleshooting

| What you see | What to try |
|---|---|
| `make status` says not installed | `make install` |
| Log says `keyboard not found` / no `keyboard connected` line | `qmk-now-playing ping`. If the keyboard isn't found, flash a build with `RAW_ENABLE = yes`. |
| `keyboard didn't accept the update` repeating | The keyboard answers pings but not the other messages: its firmware doesn't implement the full protocol yet. |
| Nothing until the next song after logging in | The Music permission was refused. Allow it under Privacy & Security > Automation, then `make install`. |
| Title shows, then disappears after ~10 s | The helper stopped. Check `make logs`. |
| Two programs fighting (flickering titles) | One copy running by hand plus the installed one. Stop the one in the terminal. |

## Keyboard firmware

The keyboard needs QMK's Raw HID (`RAW_ENABLE = yes` in `rules.mk`) and a
`raw_hid_receive()` that understands these messages. Every message is 32 bytes, byte 0 is
the command, and the keyboard answers each one with 32 bytes.

| Byte 0 | Message | Rest of the message | Answer |
|---|---|---|---|
| `0x01` | ping / heartbeat | nothing | `01 'N' 'P' <protocol = 1> <uptime ms, 4 bytes LE>` |
| `0x02` | begin a strip | `<kind> <width, 2 bytes LE> <height>`; kind 0 = big (23 px), 1 = small (16 px) | `02 <status>` |
| `0x03` | strip data | `<kind> <byte offset, 2 bytes LE> <n> <n bytes, n ≤ 27>` | `03 <status>` |
| `0x04` | show | nothing: both strips are in, show the new track | `04 <status>` |
| `0x05` | clear | nothing: paused or stopped | `05 <status>` |

Status 0 = ok, anything else = refused. Strips are 1-bit, sent column by column: each column
is `ceil(height / 8)` bytes and bit `y` is pixel row `y`, top row first. A strip is at most
3,072 bytes. Any message counts as a heartbeat: if none arrives for 10 s, the keyboard should
go back to its usual screen.

What the keyboard does with the strips is up to its firmware. The preview above sweeps the
big strip across the whole screen once (turned 180°), then scrolls the small one in a ticker,
holds still after 30 s without typing so the OLED can time out, and lets the sweep finish
even if you change layers.

The keyboard is found by USB vendor/product ID (`0x4273` / `0x7563`, the Unicorne) plus QMK's
Raw HID usage page (`0xFF60`). For another board, change the IDs at the top of
`Sources/HID.swift`.

## Files

    Sources/main.swift       command line (run, ping, send, clear, render)
    Sources/Daemon.swift     follows Music, keeps the keyboard up to date
    Sources/Render.swift     text to 1-bit strips (and PNG previews)
    Sources/Protocol.swift   the keyboard's messages
    Sources/HID.swift        finding and talking to the keyboard
    launchd/                 the login item template
    Makefile                 build / install / uninstall / status / logs
