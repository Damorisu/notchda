<div align="center">

# Notchda

**Turn the MacBook notch into a quiet island for media, your day, and a drop shelf.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)
![Apple silicon · Intel](https://img.shields.io/badge/Apple%20silicon%20%C2%B7%20Intel-supported-555555)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![UI Korean](https://img.shields.io/badge/UI-Korean-4A6CF7)

[Install](#install) · [Features](#features) · [Usage](#usage) · [Privacy](#privacy) · [Development](docs/DEVELOPMENT.md)

</div>

Notchda is a native macOS app. Hover the notch and a panel opens from it: a pure black header around the notch, then a translucent body that fades smoothly toward its lower edge. Move away and it folds back into the notch.

- **Media**: source badges, album art blending, four sound-responsive graphs, and audio output selection.
- **Home**: volume and brightness sliders, weather, a week calendar, and a dial timer.
- **Shelf**: park dropped files, plus a local encrypted clipboard history.
- **Smooth transitions**: the next view is prepared before it moves, so opening the panel and switching tabs stay fluid.

## Demos

<table>
<tr>
<td><img src="docs/images/media.gif" width="360" alt="Seamless track changes"><br><sub>Seamless track changes</sub></td>
<td><img src="docs/images/viz.gif" width="360" alt="Sound-responsive graphs"><br><sub>Sound-responsive graphs</sub></td>
</tr>
<tr>
<td><img src="docs/images/devices.gif" width="360" alt="Audio output selection"><br><sub>Audio output selection</sub></td>
<td><img src="docs/images/volume.gif" width="360" alt="Scroll volume and ear HUD"><br><sub>Scroll volume and ear HUD</sub></td>
</tr>
<tr>
<td><img src="docs/images/tabs.gif" width="360" alt="Swipe between tabs"><br><sub>Swipe between tabs</sub></td>
<td><img src="docs/images/controls.gif" width="360" alt="Home controls and dusk sky"><br><sub>Home controls and dusk sky</sub></td>
</tr>
<tr>
<td><img src="docs/images/calendar.gif" width="360" alt="Weekly calendar"><br><sub>Weekly calendar</sub></td>
<td><img src="docs/images/shelf.gif" width="360" alt="Files and clipboard shelf"><br><sub>Files and clipboard shelf</sub></td>
</tr>
</table>

## Features

### Panel

The body is one continuous gradient. It is most opaque at the notch and becomes more transparent toward the far edge, with no visible seam between header and body. The body uses system vibrancy. Clicking controls keeps the same translucency, and the top edge meets the display edge without a light line. Controls use the system glass material on macOS 26 and a matching solid fill on macOS 14–15.

### Media

| Source | Controls |
| --- | --- |
| Apple Music · Spotify · YouTube Music (including Chrome PWA and tabs) | Music badges, collapsed artwork and waveform, previous / play / next |
| YouTube in Chrome · Safari · Arc and other browsers | Playback and 15-second skips; collapsed visibility is configurable per app |
| Podcasts, including Apple Podcasts | Playback and 15-second skips |
| Other Now Playing apps | App icon and controls based on the reported content type |

Click the artwork or badge to open the source app. The transport controls and seekable progress bar keep you in the island. Album art and its gradient blend across track changes without interrupting the media view.

Click the audio graph to cycle through four styles. The selected style is saved.

| Style | Look |
| --- | --- |
| Mirror Peak | Mirrored bars with peak caps |
| Dot Matrix | A grid of dots with peak markers |
| Jelly Wave | Soft, layered ribbons |
| Wave Line | A smooth flowing line that follows loudness, dynamic range and tempo |

Graphs use synthetic rhythms by default. Optional live sound response requires macOS 14.2 or later and System Audio Recording permission.

Choose an audio output device inside the media view, or open the AirPlay picker for wireless routes. Scrolling the device list never changes volume. Swipe vertically with two fingers over media to change volume; a temporary HUD replaces the tabs in the right ear.

### Notch ears and tabs

The right ear holds the three tab symbols. A selection capsule stretches toward the new tab and settles there. The left ear shows weather, an active timer, or the Files · Clipboard switch. Swipe horizontally with two fingers, or click a tab symbol, to switch tabs.

Idle stays at the physical notch size; playback adds artwork and waveform wings. Displays without a notch use a 30 pt header band.

### Home

- Volume and brightness sliders. Their icons turn from white to black as the fill passes them.
- Keyboard brightness, weather, and a week calendar.
- A dial timer with 5, 10 and 25 minute presets.
  - Drag the dial for one-minute snaps, or hold Shift for five-second snaps.
  - Scroll for 15-second steps, or five-second steps below one minute.
  - Type `5:00`, `10m` or `45s`.
  - A running timer shows as a countdown when collapsed.
- The lower body follows local dawn, day, dusk and night; precipitation softens the palette.

### Shelf

Drop files onto the notch to park them, then drag them into another app; the file target glows during a drop. Switch Files · Clipboard in the left ear. The local encrypted clipboard history supports search, pinning, and `⌥↩` to paste into the previous app.

## Install

Requires macOS 14 Sonoma or later (Apple silicon or Intel). Live sound response requires macOS 14.2 or later.

1. Download `Notchda.dmg` from [Releases](https://github.com/Damorisu/notchda/releases/latest).
2. Open it and drag `Notchda.app` into `Applications`.
3. The app is not notarized. On first launch, right-click `Notchda.app` → **Open** → **Open**, or run:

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

Hover the notch to open it, move away to close it. Buttons accept the first click even when another app is active, and show hover and press feedback. Right-click the island for settings.

macOS asks for Calendar and Location (weather) access at launch, and for Accessibility the first time you paste back from the clipboard. Weather can be turned off in settings.

| Key / gesture | Scope | Action |
| --- | --- | --- |
| Two-finger horizontal swipe | Island | Switch tabs |
| Two-finger vertical scroll | Media | Change volume; device lists keep their own scrolling |
| Drag / Shift-drag | Timer dial | Minute / five-second snaps |
| Scroll / arrow keys | Timer dial | Adjust duration |
| `Esc` | Open island | Close |
| `↑` / `↓` | Clipboard | Move selection |
| `↩` | Clipboard | Copy the selected item |
| `⌥↩` / `⌘↩` | Clipboard | Paste into the previously active app |
| `↩` | Timer text | Set the typed duration |

## Privacy

- **Live sound response** is off by default.
  - When enabled, audio is analyzed locally and is never saved or transmitted. Only six band levels and a few loudness and tempo values stay in memory.
  - Capture stops when playback pauses, the media body closes or is hidden, or motion and power settings suspend it.
  - Silence or a capture failure returns the graph to synthetic rhythms. Collapsed ears always use synthesis.
- **Clipboard history** is opt-in and encrypted locally.
- **Weather** sends the selected location to Open-Meteo.

| Permission | Purpose |
| --- | --- |
| Calendar | Show upcoming events |
| Location | Local weather; a manual city can be used instead |
| Accessibility | Paste clipboard items into the previous app |
| System Audio Recording (macOS 14.2+) | Optional live sound response |

## Architecture

```mermaid
flowchart TD
    MR["MediaRemote adapter (vendored Perl bridge)"] -->|JSON stream| NP["NowPlayingService"]
    NP --> MPC["MediaPresentationCoordinator (debounce · artwork)"]
    CAL["CalendarService (EventKit)"] --> AS
    WX["WeatherService (Open-Meteo)"] --> AS
    HW["HardwareControlService (CoreAudio · DisplayServices · CoreBrightness)"] --> AS
    CB["ClipboardService · ShelfService · TimerService"] --> AS
    AUDIO["AudioVisualizationService (process capture · FFT · tempo)"] --> GRAPH["Native audio graph layers"]
    MPC --> AS["AppState"]
    AS --> PC["NotchPanelController (fixed-size panel · pointer routing)"]
    AS --> UI["SwiftUI island (Collapsed · Home · Media · Shelf)"]
    PC --> UI
    UI --> GRAPH
    WX --> BG["Home sky · shelf depth · gradient backdrop"]
    BG --> UI
```

Models are `@Observable`. The panel is a fixed-size, non-activating `NSPanel`. SwiftUI morphs the island shape inside it with springs. Pointer routing passes clicks through everywhere outside the visible shape. A new tab or view is mounted first and animated on the next run-loop turn, so creating a view never stalls a moving frame.

## Development

See [development and measurement instructions](docs/DEVELOPMENT.md), including `--motion-audit` for repeatable transition timing.
