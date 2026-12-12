# Notchda

A native macOS app that turns the MacBook notch into a quiet island with a black notch band and a fading glass body for media, your day, and a drop shelf.

The app UI is in Korean.

Album art and its ambient gradient blend smoothly as tracks change. The notch-ear header stays pure black while the expanded glass body fades toward its lower edge.

## Demos

All scenes share one capture canvas and display at `width="360"`. Calendar and
output-device recordings are pending; their destination paths are reserved below.

| Media | Volume |
| --- | --- |
| <img src="docs/images/media.gif" width="360" alt="Artwork wings expand into media and tracks blend"> | <img src="docs/images/volume.gif" width="360" alt="Media volume and right-ear level HUD"> |
| **Tabs** | **Controls** |
| <img src="docs/images/tabs.gif" width="360" alt="Home, media and shelf transitions"> | <img src="docs/images/controls.gif" width="360" alt="Volume and brightness fills invert their icons"> |
| **Shelf** | **Calendar** |
| <img src="docs/images/shelf.gif" width="360" alt="File drop and clipboard history"> | [Calendar recording pending](docs/images/calendar.gif) <!-- <img src="docs/images/calendar.gif" width="360" alt="Weekly calendar and selected dates"> --> |
| **Output devices** | |
| [Devices recording pending](docs/images/devices.gif) <!-- <img src="docs/images/devices.gif" width="360" alt="Output selection and return to media"> --> | |

## Features

### Media

Apple Music, Spotify and YouTube Music have dedicated source badges and music wings. Click the artwork or badge to open the source app; use the transport controls and seekable progress bar to stay in the island.

| Source | Controls |
| --- | --- |
| Apple Music · Spotify · YouTube Music (including Chrome PWA and tabs) | Music badges, collapsed artwork and waveform, previous / play / next |
| YouTube in Chrome · Safari · Arc and other browsers | Playback and 15-second skips; collapsed visibility is configurable per app |
| Podcasts, including Apple Podcasts | Playback and 15-second skips |
| Other Now Playing apps | App icon and controls based on the reported content type |

Swipe vertically with two fingers over media to change volume. A temporary HUD replaces the tabs in the right ear.

### Notch ears and tabs

Swipe horizontally with two fingers to switch tabs. The right ear holds three tab symbols; the left shows weather, an active timer, or the Files · Clipboard switch. Idle stays at the physical notch size; playback adds artwork and waveform wings. Displays without a notch use a 30 pt header band.

### Home

Volume and brightness icons smoothly change from white to black as the fill passes them. Home also has keyboard brightness, weather, a week calendar and a dial timer with 5, 10 and 25 minute presets. Drag the dial or type `5:00`, `10m` or `45s`; a running timer appears as a countdown when collapsed.

### Shelf

Drop files onto the notch to park them, then drag them into another app. Switch Files · Clipboard in the left ear. Local encrypted clipboard history supports search, pinning and `⌥↩` to paste into the previous app.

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
| `--glass-backdrop visual\|glass` | Select the expanded-body backdrop (default `glass`; macOS 14–15 use visual) |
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

## README demo recording

`Notchda --readme-demo <scene>` plays one deterministic scene and exits. It uses
synthetic media, in-memory preferences, shelf and clips, and a mock hardware backend.
It ignores pointer hover; the calendar and devices scenes hold the opening frame before their first action. No live
media, hardware, clipboard history or user files are changed.

| Scene | Seconds | Sequence |
| --- | ---: | --- |
| `media` | 10 | Collapsed → expanded → ambient playback → two track changes |
| `volume` | 8 | Media with rising/falling volume and the right-ear HUD |
| `tabs` | 7 | Home → media → shelf, using the swipe transition animation |
| `controls` | 9 | Home volume and brightness sweep between 15% and 95% |
| `shelf` | 7 | Synthetic file drop opens shelf → test clips |
| `calendar` | 7 | Home weekly calendar → dates 2, 4, 6 with distinct test events |
| `devices` | 7 | Output list → Test Headphones → Test Speakers → media |

From a graphical login session, build the app and run:

```bash
./scripts/build-app.sh
./scripts/record-readme-gifs.sh                  # all scenes → docs/images/*.gif
./scripts/record-readme-gifs.sh media controls   # selected scenes
./scripts/record-readme-gifs.sh --dry-run        # validate arguments without GUI
```

The recorder requires Screen Recording permission and the Xcode command line tools.
It calculates the notch crop from `--screen-info`, captures MOV with `screencapture`,
and uses AVFoundation and ImageIO to export 720×324px, 15fps looping GIFs.
Every scene uses the same centered 800×360pt capture canvas, sized for the tallest
expanded Home body (238pt), the notch header and shadow clearance. Keep the same
display and scale for the entire recording session; never crop individual scenes.
The recorder rejects converted GIFs with a different pixel size, including imports. The opening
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

Inspect scene timing without opening windows:

```bash
.build/debug/Notchda --readme-demo calendar --dry-timeline
.build/debug/Notchda --readme-demo devices --dry-timeline
```

The devices scene uses mock outputs only and never displays the live AirPlay picker.
Media output selection opens inside the media body, marks the current device, and
reports a rejected switch without changing the checkmark. Live AirPlay discovery
is available through the route-picker row. See [refresh and rendering notes](docs/performance-output.md).

### 음향 그래프와 개인정보

설정에서 미러 피크(기본), 도트 매트릭스, 젤리 웨이브를 선택합니다. 미디어 제목 옆 그래프를 클릭해도 순환하며 선택은 저장됩니다. 기본은 트랙별 96–128 BPM 합성 밴드로, 권한이 필요 없습니다.

“실제 소리에 반응”은 기본 꺼짐입니다. macOS 14.2 이상에서 오디오 캡처 권한으로 재생 앱(브라우저 헬퍼 포함)의 소리를 분석하며, 앱을 찾지 못하면 자신을 제외한 시스템 소리를 분석합니다. 권한 안내: “재생 중인 소리에 음향 그래프를 반응시킵니다. 오디오는 저장하거나 전송하지 않습니다.” 원음은 FFT 처리 뒤 버리고 여섯 밴드만 메모리에 유지합니다. 정지·접힘·가림·설정 해제·움직임 줄이기·절전 시 캡처를 해제하고, 무음이 2초 지속되거나 캡처에 실패하면 합성으로 돌아갑니다. 접힌 귀는 합성만 사용합니다.

`--readme-demo viz`는 실제 소리 없이 세 스타일을 귀와 미디어 화면에서 각각 0.7초와 3.3초씩 보여줍니다. `--readme-demo <scene> --no-backdrop`은 실제 바탕화면 위에서 유리를 확인합니다. 데모·진단·테스트는 실제 오디오 캡처, 출력 기기 제어, 클립보드 키체인을 사용하지 않습니다.
