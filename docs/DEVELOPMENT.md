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
| `--glass-backdrop visual\|glass` | Select the expanded-body backdrop (default `glass`; macOS 14–15 use visual) |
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
hardware. Weather is clear and the Home palette stays at dusk. `--backdrop
none|light|dark|art` selects desktop, document, dark or blurred colour backgrounds;
each preserves the hardware notch silhouette. `--duration SECONDS` defaults to 60;
closing stdin also exits. Keep stdin open for a manual review. After expansion,
stdout emits `READY` and `CONTROL <id> x y w h` in global top-left screen points.
Control rectangles update as the layout changes.

```bash
./scripts/ux-capture.sh --out /tmp/ux-review --dry-run
./scripts/ux-capture.sh --out /tmp/ux-review --app .build/debug/Notchda home media
./scripts/ux-capture.sh --out /tmp/ux-review --backdrop light,dark,art,none shelf-clips devices
```

The default is all five scenes on `light,dark,none`, using the recorder's centered
800×360pt region. Eight step types cover baseline, hover, held press, 0.3 s after
release, 1.5 s after release, outside click, tab transition and list scrolling.
Each visible primary control gets its own reset scene; scrolling applies to clips
and devices. PNG names and expected results are listed in `manifest.md`.
The cursor is restored on completion or interruption. Actual capture requires a
graphical login, Screen Recording and Accessibility permissions, Python 3 and the
command line compiler. `--dry-run` opens no GUI and creates no output files.

Validate without capture with `swift test --parallel` and
`python3 -m unittest discover -s scripts/tests`.

### Transition measurements

Time-limited `xctrace` recordings can leave 5–10 GB `instruments*.ktrace` files in `$TMPDIR`; `measure.sh` removes them on exit only when no `xctrace record` is running.

Build with `scripts/build-app.sh`, then run the exact binary:

```sh
build/Notchda.app/Contents/MacOS/Notchda --motion-audit
scripts/perf/measure.sh build/Notchda.app/Contents/MacOS/Notchda /tmp/notchda-motion.trace 40 -- --motion-audit
python3 scripts/perf/hitch.py /tmp/notchda-motion.trace --seconds 40
python3 scripts/perf/stages.py /tmp/notchda-motion.trace
python3 scripts/perf/motion.py /tmp/notchda-motion.trace transitions 3 3.95 4.9
```

`--motion-audit` uses memory-only fixtures, mock hardware, and no live media,
clipboard history, or keychain. It repeats expansion, animated tab changes,
files/clips, output devices, and collapse three times. Each transition samples
main-run-loop display callbacks for 0.8 seconds; `r1-expand-home` identifies the
first expansion. `late` exceeds 1.5 times the requested display interval; `long`
exceeds 33 ms. `prepare` measures action to animation start; `first` measures
animation start to its first display callback.
These callbacks measure app delivery stalls, not proof of compositor presentation.
Compare identical display/refresh/pointer conditions and use attached Animation
Hitches traces for compositor/GPU costs. Continuous glass rendering while the
pointer is stationary is separate from moving-transition results.

The script runs the specified binary directly and uses `--attach`: `--launch`
can resolve the bundle ID to a different installed build. Keep other instances
closed before measuring. Trace destinations must be new. `hitch.py --seconds`
uses recording duration for ms/s; no ratio is inferred from sparse hitch events.
`motion.py` takes offsets from trace start and reports hitch events, not frames;
replace example offsets with measured transition starts. App logs are beside the
trace. Add `--motion-body-changes` to `--motion-audit` to inspect expanded-body
invalidation with `_printChanges`; collect timing separately without this logging.
Real display access is required for this audit and pixel comparisons. Preserve
glass, grain, and shadow appearance unless paired captures demonstrate equivalence.
