<div align="center">

<img src="docs/images/icon.png" width="128" height="128" alt="Notchda app icon">

# Notchda

**Control playback, check your calendar, and drop files at the MacBook notch.**

![macOS 14+ on Apple silicon](https://img.shields.io/badge/macOS-14%2B%20on%20Apple%20silicon-000000?logo=apple&logoColor=white)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![UI Korean](https://img.shields.io/badge/UI-Korean-4A6CF7)

[Install](#install) · [Features](#features) · [Shortcuts](#shortcuts) · [Permissions](#permissions) · [Architecture](#architecture)

</div>

## Demos

<table>
<tr>
<td><img src="docs/images/media.gif" width="360" alt="The panel expands and the artwork changes with each track"><br><sub>Track and artwork changes</sub></td>
<td><img src="docs/images/viz.gif" width="360" alt="The same track shown with four graph styles"><br><sub>Four graph styles</sub></td>
</tr>
<tr>
<td><img src="docs/images/devices.gif" width="360" alt="The selected output changes from speakers to headphones and back"><br><sub>Switching audio outputs</sub></td>
<td><img src="docs/images/volume.gif" width="360" alt="Volume indicator in the right ear"><br><sub>Volume indicator in the right ear</sub></td>
</tr>
<tr>
<td><img src="docs/images/tabs.gif" width="360" alt="The panel switches from Home to Media to Shelf and back to Home"><br><sub>Home, Media, and Shelf tabs</sub></td>
<td><img src="docs/images/controls.gif" width="360" alt="Volume and display brightness"><br><sub>Volume and display brightness</sub></td>
</tr>
<tr>
<td><img src="docs/images/calendar.gif" width="360" alt="The event list changes as different days of the week are selected"><br><sub>Events by day</sub></td>
<td><img src="docs/images/shelf.gif" width="360" alt="Three files appear on Shelf, followed by previews of copied text"><br><sub>Files and clipboard previews</sub></td>
</tr>
</table>

## Features

### Panel and ears

- Hover over the notch to expand it. Move away while the controls are idle to let it collapse.
- Click a tab in the right ear, or swipe horizontally with two fingers on the expanded panel.
- The left ear shows weather on Home when enabled, an active timer on Media, or the Files and Clipboard switch on Shelf.

### Media

- Shows what apps report to macOS Now Playing. Click the artwork to open the playing app.
- Play, pause, or go to the previous or next track. Drag the progress bar to seek when the track reports a duration.
- Select an audio output or open the AirPlay picker.
- Click the graph to cycle through four styles. Live audio response is off by default.

### Home

- Browse by week, jump to today, or select a day to see its events.
- Adjust volume, display brightness, and keyboard backlighting on supported hardware.
- Drag the timer dial or click its center to type a duration. Presets start a timer for 5, 10, or 25 minutes.

### Shelf

- Drop files or folders onto the notch, then drag them into another app.
- Double-click a file to open it or use its context menu to reveal it in Finder.
- Enable clipboard history to preview, search, and pin copied text. Notchda encrypts saved history on disk.

## Install

Requires macOS 14 or later on Apple silicon.

1. Download `Notchda.dmg` from the [latest release](https://github.com/Damorisu/notchda/releases/latest).
2. Open the disk image and drag `Notchda.app` into `Applications`.
3. Open `Notchda.app` from `Applications`.

The app is not notarized. If macOS blocks it, run the following command.

```bash
xattr -cr /Applications/Notchda.app
```

### Build from source

Run these commands from the repository root with Swift 6.2 or later.

```bash
./scripts/build-app.sh
open build/Notchda.app
```

## Shortcuts

| Where | Input | Action |
| --- | --- | --- |
| Media player | Scroll vertically | Adjust volume; the level shows in the right ear |
| Timer dial | Drag / Shift-drag | Adjust in 1-minute / 5-second steps |
| Timer input | `↩` / `Esc` | Apply / cancel the edit |
| Clipboard | `↑` / `↓` | Move the selection |
| Clipboard | `↩` | Copy the selected text |
| Clipboard | `⌥↩` or `⌘↩` | Paste into the previously active app |

## Permissions

| Access | Purpose |
| --- | --- |
| Calendars (full access) | Show the week's events |
| Location | Send current coordinates to Open-Meteo for local weather |
| Accessibility | Paste clipboard text into the previously active app |
| System Audio Recording (macOS 14.2+) | Let the graph react to playing audio (optional, off by default) |
| Automation | Bring a YouTube Music tab to the front in Chrome |

## Architecture

```mermaid
flowchart TD
    MediaRemoteStream -->|tracks| NowPlayingService
    EKEventStore -->|events| CalendarService
    URLSession -->|Open-Meteo forecast| WeatherService
    LiveHardwareControlBackend -->|device state| HardwareControlService
    NSPasteboard -->|copied text| ClipboardService

    NowPlayingService & CalendarService & WeatherService & HardwareControlService & ClipboardService & ShelfService & TimerService -->|held by| AppState
    AppState -->|observed by| NotchPanelController
    NotchPanelController -->|hosts| IslandRootView
    AppState -->|model| IslandRootView

    IslandRootView --> CollapsedView & ExpandedIslandView
    ExpandedIslandView --> IslandHeaderView & PreparedIslandContent
    PreparedIslandContent --> StableTabContent
    StableTabContent --> HomeTabCardView & MediaView & ShelfTabView
    CollapsedView & MediaView --> AudioWaveformView
    AudioWaveformView -.->|optional on Media via WaveformLayerView| ProcessAudioCapture
```
