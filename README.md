# Krylo

*English · [Русский](README.ru.md)*

The MacBook notch as a working tool. A native SwiftUI/AppKit app: invisible at
rest, it unfolds on hover into a panel with a player, a file shelf, the
clipboard, the calendar, a timer and small tools. While music plays, the
folded notch widens to show the cover and an equalizer.

> **Krylo is a fork of [Cyclop](https://github.com/akalikbergenov/cyclop) by
> akalikbergenov, renamed, modified and extended by prspkn.** The foundation
> — the panel, shelf, clipboard, snippets, translation, currency, notes,
> teleprompter and the way Now Playing is read — is the original author's
> work. The MIT licence and his copyright are kept — see [LICENSE](LICENSE).

![The panel (screenshot from the original Cyclop)](docs/panel.png)

```
0 % CPU at rest  ·  ≈40 MB + 14 MB helper  ·  no analytics, no auto-update
```

## What it does

| Tab | What it does |
|---|---|
| **Music** | Artwork, track, artist, a scrubber that seeks, prev / play-pause / next. The source is **anything** macOS itself can see: a player, a browser tab, any app |
| **Shelf** | Drag files into the notch and they stay until needed; drag a card out and the file goes wherever it is dropped. A screenshot taken to the clipboard is saved as a file and lands here too |
| **Clipboard** | The last 40 copies, in memory only; a click puts one back. Pin an entry to keep it on top and across restarts (pins alone are saved, to `clipboard-pins.json`). Password managers' entries are never kept |
| **Snippets** | Your own list of things you are tired of typing. A click copies one. Kept in `snippets.json`, editable by hand |
| **Calendar** | The next meeting with a countdown and a join button (Meet, Zoom, Teams and others). On the right, the whole of today (past ones dimmed, the current one marked) and the week ahead, by day. An account switcher (every Google account, iCloud, …) with names of your own, a calendar picker and a refresh button |
| **Mail** | The Inbox of Apple Mail: the last three days and anything still unread, newest first, in two columns; unread count, account chips, Recent / Unread. A click opens the message in Mail. Read through Mail's scripting (macOS asks once); no passwords or tokens in Krylo. Accounts are turned on under System Settings → Internet Accounts → Mail |
| **Power** | Scheduled power cuts for your Prykarpattyaoblenergo queue (2.2 by default): a ring counting down to the next switch (green to the cut, red to the return), today as a timeline with hours, the past dimmed and the next cut picked out, tomorrow in a line under it. A changed schedule is flagged with what it was before. Optional macOS notification before each cut, and at once when the schedule changes at the last minute (a cut added minutes before it starts, one under way extended). Refreshed every 5 minutes |
| **Translate** | Type on the left, the translation appears on the right — offline, using macOS. Russian, Ukrainian and English: the source is told by its letters, the target is a click on the right column's header |
| **Currency** | An amount on one side, another currency on the other; daily rates over the network, hourly and only while the tab is on |
| **Notes** | Quick notes with a bit of Apple Notes: title / heading / body / mono, bold, italic, underline, strikethrough, checklists you tick with a click, bullet and numbered lists that continue on Return, links that open on a click. Each note can have a colour, a status (idea, in progress, important, done) and a pin; done ones sink to the bottom. Blank ones sweep themselves out |
| **Timer** | Countdown with 1–60 min presets and ±1 min, stopwatch with laps. A running countdown shows in the folded notch; a finished one rings three times and shows a bell |
| **System** | CPU with a one-minute graph, memory, network speed, battery and time left, the four heaviest processes. Sampled only while the tab is open |
| **Teleprompter** | A script scrolling under the camera at the speed you set, so the recording looks into the lens. One-button clear |
| **Utilities** | Keyboard and trackpad lock for wiping; **text from screen** (select an area, its text lands on the clipboard; offline, uk/ru/en); **colour picker** (HEX of any pixel); **QR from the clipboard** (a link opens on the phone, plain text opens a page with a Copy button) |

**The folded notch.** While music plays the notch widens: on the left the
cover or a dancing penguin, on the right an
equalizer in the cover's colour. Around it, a pulsing glow — the cover's
colour, a rainbow or a random one, with its own speed and strength. A running
timer or stopwatch takes the wings instead of the music. Ten minutes (or 5, 15,
30) before a scheduled power cut, an orange bolt and the time it goes take
them over everything. With nothing going on, the date and the time (the
penguin, if picked, stands in for the date). It is drawing only: clicks on
menu bar items next to the notch go through as usual.

**Appearance.** Panel background — black, the cover's colours or gradients
(Aurora, Ocean, Sunset, Forest, Graphite). Menu bar icon — the feather,
another symbol, or a picture of your own. Interface language — Russian,
Ukrainian, English, or as in the system (Settings → General, then a restart).

Any tab can be switched off in **Settings → Show in Panel**, and its
background work stops with it. Tabs are dragged there to reorder them or to
move them to the other rail.

**Keyboard.** ⌥Space opens and closes the panel from anywhere, ⌥1…⌥9, ⌥0 open
the tabs in rail order; Esc closes. Both are set in **Settings → Keyboard
Shortcuts** — through the system's hot keys, no Accessibility permission.

## Requirements

- macOS 15 or later
- Swift 6 (Command Line Tools are enough: `xcode-select --install`)

Macs without a notch work too: the app draws one at the centre of the top edge.

## Building

```bash
git clone https://github.com/wbsenderer/krylo.git
cd krylo
./Scripts/bundle.sh
mv build/Krylo.app /Applications/ && open /Applications/Krylo.app
```

Update and rebuild:

```bash
cd ~/krylo && git pull && pkill -x Krylo; ./Scripts/bundle.sh && rm -rf /Applications/Krylo.app && mv build/Krylo.app /Applications/ && open /Applications/Krylo.app
```

### A stable signature (once)

Without one, every build is signed afresh and macOS treats it as a new app:
Screen Recording, Accessibility and Calendar have to be granted again. A
personal code-signing certificate named `Krylo Local` fixes that —
`bundle.sh` finds it by itself and says `signing with the local certificate`.

In Keychain Access: Keychain Access menu → Certificate Assistant → Create a
Certificate… → name `Krylo Local`, Self Signed Root, Code Signing. Or in
Terminal:

```bash
cd /tmp && printf '[req]\ndistinguished_name=dn\nprompt=no\n[dn]\nCN=Krylo Local\n[ext]\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\nbasicConstraints=critical,CA:false\n' > krylo.cnf \
&& /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout krylo.key -out krylo.crt -config krylo.cnf -extensions ext \
&& /usr/bin/openssl pkcs12 -export -inkey krylo.key -in krylo.crt -name "Krylo Local" -out krylo.p12 -passout pass:krylo \
&& security import krylo.p12 -k ~/Library/Keychains/login.keychain-db -P krylo -T /usr/bin/codesign; \
rm -f krylo.key krylo.crt krylo.p12 krylo.cnf
```

It is free and lasts ten years. `CSSMERR_TP_NOT_TRUSTED` next to it is
expected: the certificate is your own, not Apple's.

The app icon is `Resources/AppIcon.svg`; after editing it run
`./Scripts/make-icon.sh`.

## Giving it to someone else

```bash
ditto -c -k --keepParent /Applications/Krylo.app ~/Desktop/Krylo.zip
```

Send the archive any way you like. On the other Mac: unzip, drag to
Applications, open — macOS says it cannot verify the developer — then
**System Settings → Privacy & Security → Open Anyway**. Once only: the app is
not notarised by Apple (that needs a paid Developer ID). Fallback:
`xattr -dr com.apple.quarantine /Applications/Krylo.app`.

There is no auto-update. A new version is a new archive replacing the app in
Applications; settings, notes and permissions survive. The version number is
the first line of the menu bar menu and lives in `Scripts/version`.

The original author's scripts for signed, notarised releases
(`Scripts/dmg.sh`, `Scripts/release.sh`, `docs/signing.md`) are still here and
work with a Developer ID certificate.

## Permissions

Each one only when its feature is used:

- **Calendar** — the Calendar tab, on a button press after an explanation.
- **Screen Recording** — text from screen.
- **Accessibility** — the keyboard lock.
- **Files in Downloads, Documents, Desktop** — previews of such files on the shelf.

Until then the app runs with none.

## Network and data

Krylo goes online in four cases:

- **Currency rates** — a public table of daily rates, while the tab is on.
- **Spotify covers** — when the player itself did not provide one.
- **Power cut schedule** — `be-svitlo.oe.if.ua`, Prykarpattyaoblenergo's
  public schedule for the queue picked in Settings, every 5 minutes while
  the Power tab is on the rail. Only the queue number is sent.
- **QR codes of plain text** — the phone opens `wbsenderer.github.io/krylo`
  (the `gh-pages` branch). The text travels after `#` in the address, which
  browsers never send to the server, and the page wipes it from the address
  as soon as it opens.

No analytics, telemetry or auto-update.

Data stays local:

- `~/Library/Application Support/Krylo/` — `config.json` (settings),
  `snippets.json`, `notes.json`, your own icon;
- `~/Pictures/Krylo/` — clipboard screenshots. Never deleted automatically:
  Settings → Clear Screenshots Folder, or switch off saving them.

On the first launch after the rename, Cyclop's folders and settings move over
to Krylo by themselves.

## How it works

Why the window is shaped the way it is, why the pointer is polled, why Now
Playing is read from inside `/usr/bin/perl`, what idling costs — the original
author's notes: **[docs/architecture.md](docs/architecture.md)** (where the app
is still called Cyclop).

## Limitations

- Now Playing rests on a private framework and on `/usr/bin/perl` being a
  platform binary without library validation. Apple may close that in any
  macOS update — the fallback through Music and Spotify then takes over. For
  the same reason the app cannot go to the App Store.
- The shelf points at files rather than copying them; a moved original drops
  off the shelf on the next launch. Clipboard screenshots are the exception,
  copied to `~/Pictures/Krylo`.
- The join button appears only if the call link is in the event itself.
- macOS does not always pass on a renamed calendar account — name it in Krylo
  instead, under the gear on the Calendar tab.
- The glow pulses at a set tempo, not to the actual sound: following the sound
  would mean recording system audio all the time.
- The GitHub Actions build runs on demand only: free Mac runners are rarely
  available.

## Layout

```
Sources/Krylo
├── main.swift                    entry point; moving data over from Cyclop
├── App/
│   ├── AppDelegate.swift         menu bar icon, launch at login
│   ├── MenuBarIcon.swift         feather, symbols or a picture of your own
│   ├── InterfaceLanguage.swift   language picked in Settings
│   ├── Migration.swift           once: Cyclop's folders and settings → Krylo
│   └── Strings.swift             string lookup, current language
├── Notch/                        the window over the notch, geometry, pointer, screens
├── Model/                        tabs, privacy mode
├── Services/
│   ├── MediaController.swift, NowPlayingFeed.swift, PlayerBridge.swift
│   ├── ShelfStore.swift, ClipboardStore.swift, ScreenshotVault.swift
│   ├── SnippetStore.swift, NoteStore.swift, ConfigStore.swift
│   ├── CalendarStore.swift       meetings, accounts and their names
│   ├── TimerStore.swift          countdown and stopwatch
│   ├── SystemMonitor.swift       CPU, memory, network, battery, processes
│   ├── ScreenTools.swift         text from screen, colour picker, QR
│   └── Translator.swift, CurrencyStore.swift, TeleprompterStore.swift, …
└── UI/
    ├── NotchContentView.swift, the tab panes; Settings*.swift — settings by section
    ├── PanelBackground.swift     panel background and cover colours
    ├── LiveActivity.swift        the widened notch and the glow
    └── NotchCompanion.swift      the penguin

Sources/KryloMediaHelper/helper.m dylib for /usr/bin/perl: MediaRemote → JSON
```

## The original author

[Cyclop](https://github.com/akalikbergenov/cyclop) was made by akalikbergenov.
Support him: **[☕ Buy Me a Coffee](https://buymeacoffee.com/akalikbergenov)**.
Contributors to the original: @DontTrustMexD, @a58becde, @ispy4you, @iFuzYs,
@zhd-dm, @komekovars, @superkai-sdk1, @Ariet2003.

[CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md) are the
original project's rules and security notes.

## Licence

MIT — © 2026 akalikbergenov; Krylo's changes and additions — © 2026 prspkn.
See [LICENSE](LICENSE).
