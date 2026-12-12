# Notchda

A native macOS app that turns the MacBook notch into a quiet island with a black notch band and a fading glass body for media, your day, and a drop shelf.

The app UI is in Korean.

Album art and its ambient gradient blend smoothly as tracks change. The notch-ear header stays pure black while the expanded glass body fades toward its lower edge.

## Demos

<table>
<tr>
<td><img src="docs/images/media.gif" width="360" alt="Seamless track changes"><br>Seamless track changes</td>
<td><img src="docs/images/viz.gif" width="360" alt="Three sound-responsive graphs"><br>Three sound-responsive graphs</td>
</tr>
<tr>
<td><img src="docs/images/devices.gif" width="360" alt="Audio output selection"><br>Audio output selection</td>
<td><img src="docs/images/volume.gif" width="360" alt="Scroll volume and ear HUD"><br>Scroll volume and ear HUD</td>
</tr>
<tr>
<td><img src="docs/images/tabs.gif" width="360" alt="Swipe between tabs"><br>Swipe between tabs</td>
<td><img src="docs/images/controls.gif" width="360" alt="Home controls"><br>Home controls</td>
</tr>
<tr>
<td><img src="docs/images/calendar.gif" width="360" alt="Weekly calendar"><br>Weekly calendar</td>
<td><img src="docs/images/shelf.gif" width="360" alt="Files and clipboard shelf"><br>Files and clipboard shelf</td>
</tr>
</table>

## Features

The shell uses an always-active native vibrancy background on every supported macOS version. An elliptical falloff centered on the notch reveals more of the desktop with distance; a double rim and directional specular edge give it depth. Its appearance stays consistent whether the panel is key or inactive.

### Media

Apple Music, Spotify and YouTube Music have dedicated source badges and music wings. Click the artwork or badge to open the source app; use the transport controls and seekable progress bar to stay in the island.

| Source | Controls |
| --- | --- |
| Apple Music · Spotify · YouTube Music (including Chrome PWA and tabs) | Music badges, collapsed artwork and waveform, previous / play / next |
| YouTube in Chrome · Safari · Arc and other browsers | Playback and 15-second skips; collapsed visibility is configurable per app |
| Podcasts, including Apple Podcasts | Playback and 15-second skips |
| Other Now Playing apps | App icon and controls based on the reported content type |

Album art and its gradient blend across track changes without interrupting the media view. Click the audio graph to cycle through Mirror Peak, Dot Matrix and Jelly Wave; the selected style is saved. Graphs use synthetic rhythms by default. Optional live sound response requires macOS 14.2 or later and System Audio Recording permission.

Choose an audio output device inside the media view, or open the AirPlay picker for wireless routes. Scrolling the device list never changes volume.

Swipe vertically with two fingers over media to change volume. A temporary HUD replaces the tabs in the right ear.

### Notch ears and tabs

Swipe horizontally with two fingers to switch tabs. The right ear holds three tab symbols; the left shows weather, an active timer, or the Files · Clipboard switch. Idle stays at the physical notch size; playback adds artwork and waveform wings. Displays without a notch use a 30 pt header band.

### Home

Volume and brightness icons smoothly change from white to black as the fill passes them. Home also has keyboard brightness, weather, a week calendar and a dial timer with 5, 10 and 25 minute presets. The Home background becomes more transparent farther from the notch.

Drag the dial with minute snaps (Shift for five-second snaps), scroll in 15-second steps (five seconds below one minute), or double-click the center to type `5:00`, `10m` or `45s` (Return also opens editing when the dial has keyboard focus). Click outside to cancel the draft; a running timer appears as a countdown when collapsed.

### Shelf

Files and Clipboard share the notch-distance transparency falloff; the file target glows during a drop. Drop files onto the notch to park them, then drag them into another app. Switch Files · Clipboard in the left ear. Local encrypted clipboard history supports search, pinning and `⌥↩` to paste into the previous app.

## Install

Requires macOS 14 Sonoma or later (Apple silicon or Intel). Live sound response requires macOS 14.2 or later.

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

Hover the notch to open it, move away to close it. Buttons accept the first click in an inactive panel and show hover and press feedback. Focus rings appear only during keyboard navigation; Tab reaches the timer dial and sliders. A two-finger horizontal swipe switches tabs; vertical scrolling on media changes volume with a HUD in the right ear. Right-click the island for settings. macOS asks for Calendar and Location (weather) access at launch, and for Accessibility the first time you paste back from the clipboard. Weather can be turned off in settings.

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

Live sound response is off by default. When enabled, audio is analyzed locally; it is never saved or transmitted. Only six band levels stay in memory. Capture stops when playback pauses, the media body closes or becomes hidden, or motion/power settings suspend it. Silence or capture failure returns the graph to synthetic rhythms; collapsed ears always use synthesis.

Clipboard history is opt-in and encrypted locally. Weather sends the selected location to Open-Meteo.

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
    AUDIO["AudioVisualizationService (process capture · FFT)"] --> GRAPH["Native audio graph layers"]
    MPC --> AS["AppState"]
    AS --> PC["NotchPanelController (NSPanel · spring frame)"]
    AS --> UI["SwiftUI island (Collapsed · Home · Media · Shelf)"]
    PC --> UI
    UI --> GRAPH
    WX --> BG["Notch falloff · vibrancy backdrop"]
    BG --> UI
```

Models are `@Observable`. AppKit owns the panel frame and is the only animation clock for the shell size; SwiftUI reads the current bounds, so content never jumps ahead of the frame.

## Development

See [development and recording instructions](docs/DEVELOPMENT.md).
