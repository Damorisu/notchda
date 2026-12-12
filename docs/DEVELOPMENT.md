# Development

See [design rationale](DESIGN.md) and [rendering notes](performance-output.md).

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
| `--glass-backdrop visual\|glass` | Select the expanded-body backdrop (default `visual`; `glass` is a macOS 26 comparison option) |
| `--visual-audit <DIR>` | Render every tab and state to PNG plus a motion clip |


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


## Checks

See [docs/DESIGN.md](DESIGN.md) for the design rationale.

```bash
./scripts/check.sh   # debug build + self-check
swift test --parallel # Swift Testing (needs Xcode 26+)
```

The panel is placed in an app-owned Space through SkyLight private API loaded at runtime, so it does not duplicate during desktop switches. It does not touch other apps' windows and falls back to plain AppKit placement if the API is missing. After a macOS update, re-run `--spaces-check` and try a real Spaces switch.

## README demo recording

`Notchda --readme-demo <scene>` plays one deterministic scene and exits. It uses
synthetic media, in-memory preferences, shelf and clips, and a mock hardware backend.
It ignores pointer hover; the calendar and devices scenes hold the opening frame before their first action. No live
media, hardware, clipboard history or user files are changed.

| Scene | Seconds | Sequence |
| --- | ---: | --- |
| `interaction` | 9 | Mock hover, press, minute-snapped dial drag, start and pause |
| `viz` | 12 | Mirror Peak → Dot Matrix → Jelly Wave, in the ears and expanded media |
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

`--readme-demo <scene> --no-backdrop` shows glass over the real desktop.

The devices scene uses mock outputs only and never displays the live AirPlay picker.
Media output selection opens inside the media body, marks the current device, and
reports a rejected switch without changing the checkmark. Live AirPlay discovery
is available through the route-picker row. See [refresh and rendering notes](performance-output.md).

The recorder parks the cursor in the lower screen corner before capture and restores its original position on exit, including interrupted runs.

## Interactive quality captures

`Notchda --qa-scene <home|media|shelf-files|shelf-clips|devices>` holds the panel
expanded with working pointer input, synthetic fixtures, memory stores and mock
hardware. Weather fixtures are clear; Home uses the shared notch-distance glass falloff. `--backdrop
none|light|dark|art` selects desktop, document, dark or blurred colour backgrounds;
each preserves the hardware notch silhouette. `--duration SECONDS` defaults to 60;
closing stdin also exits. Keep stdin open for a manual review. After expansion,
stdout emits `READY` and `CONTROL <id> x y w h` in global top-left screen points.
Control rectangles update as the layout changes. `--accessibility normal|keyboard|contrast|opaque` selects a diagnostic mode without changing system settings.

```bash
.build/debug/Notchda --qa-scene home --backdrop none --duration 120 --accessibility keyboard
```

```bash
./scripts/ux-capture.sh --out /tmp/ux-review --dry-run
./scripts/ux-capture.sh --out /tmp/ux-review --app .build/debug/Notchda home media
./scripts/ux-capture.sh --out /tmp/ux-review --backdrop light,dark,art,none shelf-clips devices
```

The default is all five scenes on `light,dark,none`, using the recorder's centered
800×360pt region. Captures cover baseline, hover, held press, 0.3 s and 1.5 s after release,
outside click, transitions at 0.06/0.12/0.35 s, list scrolling, increased contrast
and reduced transparency. Home also captures double-click time entry and outside
click cancellation. Home and Clipboard each record 12 Tab steps; check that the
dial is reached with default keyboard settings and that its ring follows the circle.
Each selected primary control gets its own reset scene; scrolling applies to clips
and devices. PNG names and expected results are listed in `manifest.md`.
The cursor is restored on completion or interruption. Actual capture requires a
graphical login, Screen Recording and Accessibility permissions, Python 3 and the
command line compiler. `--dry-run` opens no GUI and creates no output files.

Validate without capture with `swift test --parallel` and
`python3 -m unittest discover -s scripts/tests`.

The image audit uses a deterministic black scrim at 0.38 opacity in place of the native backdrop, retaining the white-background target near RGB 158 before local wells. It validates content, masks, contrast and shape composition; native blur and key/non-key pixel equality require window captures. The timer center enters text editing on double-click or keyboard Return; an outside click cancels the draft before collapse and releases key status.
