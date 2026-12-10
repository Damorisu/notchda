# Notchda

A native macOS app that turns the MacBook notch into a quiet, pure-black island for media, your day, and a drop shelf.

The app UI is in Korean.

<img src="docs/images/media.png" alt="Media tab with album art, transport controls, and progress">

| Home | Shelf |
| :---: | :---: |
| <img src="docs/images/home.png" width="420" alt="Home tab"> | <img src="docs/images/clipboard.png" width="420" alt="Clipboard history"> |
| Weather, week calendar, timer dial, volume and brightness | Clipboard history with search, pinning, and paste back |

| Collapsed |
| :---: |
| <img src="docs/images/collapsed.png" width="420" alt="Collapsed notch while music plays"> |
| While music plays: album art on the left wing, live waveform on the right |

## Features

- **Media**: Album art, title, transport controls, and a seekable progress bar for whatever is playing (Apple Music, Spotify, YouTube Music, browsers). Click the art or the source pill to jump to the app. Podcasts and video add 15-second skips; music keeps only previous / play / next.
- **Collapsed wings**: The notch stays its real size when idle. Music opens a small artwork wing and waveform; a running timer shows a countdown, turning urgent in the last ten seconds.
- **Home**: Current weather, a week calendar with the selected day's events, a dial timer (drag, tap to type `5:00`, `10m`, `45s`), and volume, display, and keyboard brightness sliders.
- **Shelf**: Drag files onto the notch to park them, then drag them out to any app. A second tab keeps a local, encrypted clipboard history with search, pinning, and `⌥↩` to paste back into the previous app.
- **Fits the hardware**: The shell is pure black, follows the physical notch outline with soft shoulders, and animates with a critically damped spring. Macs without a notch get a floating capsule.

## Install

Requires macOS 14 Sonoma or later (Apple silicon or Intel).

Download `Notchda.dmg` from [Releases](https://github.com/jiyongma-1/notchda/releases/latest), open it, and drag `Notchda.app` into `Applications`.

The app is not notarized. On first launch, right-click `Notchda.app` → **Open** → **Open**, or run:

```bash
xattr -cr /Applications/Notchda.app
```

### Build from source

```bash
./scripts/build-app.sh      # build, package, and sign build/Notchda.app
open build/Notchda.app

./scripts/build-dmg.sh      # build/Notchda.dmg for distribution
```

## Usage

Hover the notch to open it, move away to close it. Right-click the island for settings. macOS asks for Calendar and Location (weather) access at launch, and for Accessibility the first time you paste back from the clipboard. Weather can be turned off in settings.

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

AppKit owns the panel frame and is the only animation clock for the shell size; SwiftUI reads the current bounds, so content never jumps ahead of the frame.

## Layout

| Path | Role |
| --- | --- |
| `Sources/Notchda/IslandView.swift` | Root view, shell shape, header, tab switcher |
| `Sources/Notchda/Island{Collapsed,Home,Media,Shelf}View.swift` | One file per island surface |
| `Sources/Notchda/NotchPanelController.swift` | Panel lifecycle, hover and key handling, spring animator |
| `Sources/Notchda/*Service.swift` | Media, calendar, weather, timer, clipboard, shelf, and hardware services |
| `Sources/Notchda/SelfCheck.swift`, `VisualAudit.swift`, `PerformanceAudit.swift` | Built-in checks behind the diagnostic flags |
| `Tests/NotchdaTests/` | XCTest suite (`swift test`) |
| `Vendor/MediaRemoteAdapter/` | Pinned MediaRemote bridge with its BSD license and `UPSTREAM.md` |
| `scripts/` | App, DMG, and adapter build scripts; `check.sh` builds and runs the self-check |

## Development

```bash
./scripts/check.sh   # debug build + self-check
swift test           # XCTest (needs an Xcode toolchain)
```

The panel is placed in an app-owned Space through SkyLight private API loaded at runtime, so it does not duplicate during desktop switches. It does not touch other apps' windows and falls back to plain AppKit placement if the API is missing. After a macOS update, re-run `--spaces-check` and try a real Spaces switch.
