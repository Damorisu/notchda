# Notchda

A native macOS app that turns the MacBook notch into a quiet, pure-black island for media, your day, and a drop shelf.

The app UI is in Korean.

<img src="docs/images/media.png" alt="Media tab with album art, transport controls, and progress">

| Home | Shelf |
| :---: | :---: |
| <img src="docs/images/home.png" width="420" alt="Home tab"> | <img src="docs/images/clipboard.png" width="420" alt="Clipboard history"> |
| Weather, week calendar, timer presets, volume and brightness | Clipboard history with search, pinning, and the Files · Clipboard switch in the left ear |

| Collapsed |
| :---: |
| <img src="docs/images/collapsed.png" width="420" alt="Collapsed notch while music plays"> |
| While music plays: album art on the left wing, live waveform on the right |

## Features

- **Media**: Album art, title, transport controls, and a seekable progress bar for whatever is playing (Apple Music, Spotify, YouTube Music, browsers). Click the artwork or its app badge to jump to the app. Podcasts and video add 15-second skips; music keeps only previous / play / next.
- **Collapsed wings**: The notch stays its real size when idle. Music opens a small artwork wing and waveform; a running timer shows a countdown, turning urgent in the last ten seconds.
- **Home**: Current weather, a week calendar with the selected day's events, a dial timer (drag, tap to type `5:00`, `10m`, `45s`), 5, 10 and 25 minute presets, and volume, display, and keyboard brightness sliders.
- **Shelf**: Drag files onto the notch to park them, then drag them out to any app. Switch Files · Clipboard from the left ear; clipboard keeps a local, encrypted clipboard history with search, pinning, and `⌥↩` to paste back into the previous app.
- **Fits the hardware**: The shell is pure black, follows the physical notch outline with soft shoulders, and animates with a critically damped spring. The header lives in the notch ears: one status on the left and three tab symbols on the right. Macs without a notch get a 30 pt header band.

## Install

Requires macOS 14 Sonoma or later (Apple silicon or Intel).

Download `Notchda.dmg` from [Releases](https://github.com/Damorisu/notchda/releases/latest), open it, and drag `Notchda.app` into `Applications`.

The app is not notarized. On first launch, right-click `Notchda.app` → **Open** → **Open**, or run:

```bash
xattr -cr /Applications/Notchda.app
```

### Build from source

Requires Xcode 26 or later (Swift 6.2).

```bash
./scripts/build-app.sh      # build, package, and sign build/Notchda.app
open build/Notchda.app

./scripts/build-dmg.sh      # build/Notchda.dmg for distribution
```

## Usage

Hover the notch to open it, move away to close it. A two-finger horizontal swipe switches tabs; vertical scrolling on media changes volume with a HUD in the right ear. Right-click the island for settings. macOS asks for Calendar and Location (weather) access at launch, and for Accessibility the first time you paste back from the clipboard. Weather can be turned off in settings.

| Key | Scope | Action |
| --- | --- | --- |
| `Esc` | Open island | Close |
| `↑` / `↓` | Clipboard | Move selection |
| `↩` | Clipboard | Copy the selected item |
| `⌥↩` / `⌘↩` | Clipboard | Paste into the previously active app |
| `↩` | Timer text | Set the typed duration |

### Diagnostic flags

Run the binary directly, for example `build/Notchda.app/Contents/MacOS/Notchda --self-check`.

| Flag | Description |
| --- | --- |
| `--self-check` | Deterministic regression checks; prints `SELF-CHECK PASSED` |
| `--media-check` | Verify the bundled MediaRemote adapter |
| `--now-playing-info` | Print the current now-playing snapshot |
| `--screen-info` | Print notch geometry for every screen |
| `--spaces-check` | Verify the panel stays in its own Space across resizes, without showing a window |
| `--performance-check` | Measure CPU for the collapsed and expanded media states (8 s each), then exit |
| `--animation-demo` | Cycle notch, track-change, and seek animations with synthetic tracks |
| `--visual-audit <DIR>` | Render every tab and state to PNG plus a motion clip |

## Architecture

```mermaid
flowchart TD
    MR["MediaRemote adapter (vendored Perl bridge)"] -->|JSON stream| NP["NowPlayingService"]
    NP --> MPC["MediaPresentationCoordinator (debounce · artwork)"]
    CAL["CalendarService (EventKit)"] --> AS
    WX["WeatherService (Open-Meteo)"] --> AS
    HW["HardwareControlService (CoreAudio · DisplayServices · CoreBrightness)"] --> AS
    CB["ClipboardService · ShelfService · TimerService"] --> AS
    MPC --> AS["AppState"]
    AS --> PC["NotchPanelController (NSPanel · spring frame)"]
    AS --> UI["SwiftUI island (Collapsed · Home · Media · Shelf)"]
    PC --> UI
```

Models are `@Observable`. AppKit owns the panel frame and is the only animation clock for the shell size; SwiftUI reads the current bounds, so content never jumps ahead of the frame.

## Layout

| Path | Role |
| --- | --- |
| `Sources/Notchda/App/` | Application lifecycle, settings and menu bar |
| `Sources/Notchda/Panel/` | Panel lifecycle, geometry and spring animation |
| `Sources/Notchda/Island/` | Root shell, design tokens, header and surface views |
| `Sources/Notchda/Media/` | Playback, track models, parsing, artwork and presentation |
| `Sources/Notchda/Services/` | Calendar, weather, timer, clipboard and shelf |
| `Sources/Notchda/Hardware/` | Hardware controls, state models and system adapters |
| `Sources/Notchda/Support/` | Observation helpers, file drops and desktop context |
| `Sources/Notchda/Diagnostics/` | Domain-specific self-checks and visual/performance audits |
| `Tests/NotchdaTests/` | Swift Testing suite (`swift test`) |
| `Vendor/MediaRemoteAdapter/` | Pinned MediaRemote bridge with its BSD license and `UPSTREAM.md` |
| `scripts/` | App, DMG, and adapter build scripts; `check.sh` builds and runs the self-check |

## Development

See [docs/DESIGN.md](docs/DESIGN.md) for the design rationale.

```bash
./scripts/check.sh   # debug build + self-check
swift test           # Swift Testing (needs Xcode 26+)
```

The panel is placed in an app-owned Space through SkyLight private API loaded at runtime, so it does not duplicate during desktop switches. It does not touch other apps' windows and falls back to plain AppKit placement if the API is missing. After a macOS update, re-run `--spaces-check` and try a real Spaces switch.

아이콘 크기별 비교 미리보기: `ICON_REFERENCE_PATH=/tmp/music.png ICON_PREVIEW_PATH=/tmp/notchda-icon.png swift scripts/render-icon.swift /tmp/Notchda.icns` (1024·128·32 px; `/tmp/music.png`는 Music 아이콘 PNG).


## README demo recording

`Notchda --readme-demo <scene>` plays one deterministic scene and exits. It uses
synthetic media, in-memory preferences, shelf and clips, and a mock hardware backend.
It ignores pointer hover and holds the opening frame for one second. No live
media, hardware, clipboard history or user files are changed.

| Scene | Seconds | Sequence |
| --- | ---: | --- |
| `media` | 10 | Collapsed → expanded → ambient playback → two track changes |
| `volume` | 8 | Media with rising/falling volume and the right-ear HUD |
| `tabs` | 7 | Home → media → shelf, using the swipe transition animation |
| `controls` | 9 | Home volume and brightness sweep between 15% and 95% |
| `shelf` | 7 | Synthetic file drop opens shelf → test clips |

From a graphical login session, build the app and run:

```bash
./scripts/build-app.sh
./scripts/record-readme-gifs.sh                  # all scenes → docs/images/*.gif
./scripts/record-readme-gifs.sh media controls   # selected scenes
./scripts/record-readme-gifs.sh --dry-run        # validate arguments without GUI
```

The recorder requires Screen Recording permission and the Xcode command line tools.
It calculates the notch crop from `--screen-info`, captures MOV with `screencapture`,
and uses AVFoundation and ImageIO to export 720px, 15fps looping GIFs. The opening
one-second hold is preserved. Files above the 5 MB target are reported.

To convert existing recordings without capturing the screen:

```bash
./scripts/record-readme-gifs.sh --recordings /path/to/movs
```

`--app EXECUTABLE` and `--output DIR` override paths; `--screen-width POINTS` sets
the display width for dry runs. The converter also accepts custom width and fps:

```bash
swift scripts/make-gif.swift input.mov output.gif 640 12
```
