# Notchda Design

Notchda should read as part of the hardware: a pure black shape that grows out of the notch, shows one thing clearly, and gets out of the way.

## Principles

- **One surface, one job.** Each tab shows the controls for its job and nothing that repeats another tab.
- **Use the ears.** The strips left and right of the camera are the header. Nothing is stacked under the notch to hold tabs.
- **Context first.** The island opens on what is happening: a dragged file opens the shelf, playback opens media, otherwise home.
- **Black notch, fading glass body.** `#000000` on the collapsed shell and header ears. Expanded bodies use a uniform behind-window backdrop clipped to the animated island outline, with a black scrim at positions 0/0.22/0.52/0.80/1 and opacities 1/0.68/0.42/0.24/0.14 from the header edge to the bottom. Regular glass uses black tint 0.50, a 0.5 pt top refraction rim (white 0.16/0.06/0), and deterministic 64 pt tiled grain at 0.035 overlay opacity. A 0.5 pt edge highlight fades from zero to 12%. Media may carry a subtle artwork-derived Oklab gradient inside the body, with white text contrast above 4.5:1. Artwork retains its image treatment; media transitions may briefly blur artwork and text.
- **Home sky.** Keep the header black and concentrate the sky mesh in the lower body and corners. Dawn (05–07), day (07–17), dusk (17–20), and night use Oklab anchors at L 0.34–0.38 and chroma 0.07–0.09, with 0.68 layer opacity and an increasing lower-body mask. Precipitation preserves the time of day, reducing L by 0.015 and chroma to 80%. Night adds deterministic screen grain at 0.025 before layer opacity. Controls, calendar, and interaction README scenes use clear dusk. [Audit renders and contrast measurements](audits/home-sky/REPORT.md).
- **Color means state.** The track accent appears only on the scrubber and the waveform. Controls and text otherwise use white at fixed opacities, except calendar event/date colors, timer state colors and hardware error indicators. Artwork, source icons and collapsed artwork presentation retain their colors.

## Tokens

| Token | Value |
|---|---|
| Shell bottom radius | 28 pt |
| Card radius | 14 pt (continuous) |
| Inner element radius | 10 pt |
| Controls | Capsule |
| Hairline | 0.5 pt, white 9% |
| Text | white 95% / 60% / 38% (primary / secondary / tertiary) |
| Fill | white 6% (card), white 10% (control), white 18% (selected) |
| Type | SF Pro. Title 16 semibold, body 12, label 11, caption 10. Numbers use `monospacedDigit` |
| Motion | spring response 0.26, damping 0.86; content crossfade with a 4 pt rise |

## Header ears

The header occupies the band beside the camera: the physical notch height, or 30 pt on displays without a notch. The camera area in the middle stays empty.

- **Right ear:** one capsule of three symbols: home `house.fill`, media `play.fill`, shelf `tray.fill`. The selected tab gets a white 18% capsule that slides between symbols. A two-finger horizontal swipe anywhere in the panel moves to the adjacent tab.
- **Left ear:** at most one status, chosen per tab:
  - Home: weather (symbol and temperature).
  - Media: the active timer (running, paused or completed), as `mm:ss` or `완료` when completed; empty when inactive.
  - Shelf: the text toggle `파일 · 클립` with the active mode's count.
- **Volume HUD:** scrolling vertically over the media surface changes the system volume. While it changes, the right ear shows a speaker symbol and a level bar instead of the tabs, for 1.2 s after the last change.

## Surfaces

Heights are the body below the ears.

**Media, 156 pt.**
- Left: 96 pt artwork with an 18 pt source app badge. Clicking either opens the source app.
- Right column:
  - Title in 16 pt with a four-bar waveform, then the artist in 12 pt.
  - Previous, play/pause, and next.
- Bottom: a full-width scrubber, 3 pt and 5 pt on hover, with elapsed and remaining time in monospaced digits.

**Home, 264 pt.**
- Left column:
  - The week strip and the next two events.
  - A compact timer row: a 64 pt dial, start, and three presets.
- Right column: volume and brightness as two vertical capsules, with the keyboard backlight bar beneath them.

**Shelf, 214 pt.**
- Files: a four-column grid ending in a drop tile. `비우기` appears only when there are files.
- Clipboard:
  - A search capsule with pause and clear icons inside its trailing edge.
  - The history list on the left and a preview with copy and paste on the right.

## Removed, and why

| Removed | Reason |
|---|---|
| 38 pt header bar under the notch | Duplicated the ears and pushed content down |
| Source app pill in the media header | Same information as the artwork badge |
| Volume pill in the media header | Replaced by scroll-to-change with the ear HUD |
| Timer badge in the home header | The timer is already in the home body |
| Segmented control in the shelf header | Second tab bar under the first; now a text toggle in the ear |
| Full-shell media shader | Replaced by a bounded body gradient; the header and shell outside the media body stay black. Flow pauses for stopped playback, Reduce Motion, occlusion and closed panels. Palette and artwork blend together over 0.8 seconds. |

## References

- Apple HIG, Live Activities: compact leading/trailing regions, one activity at a time.
- WWDC25 "Meet Liquid Glass": capsules and concentric shapes for controls only, no glass on content.
- Alcove: swipe between surfaces, transient HUD for volume and brightness.
- boring.notch and Atoll: header in the notch ears; ongoing activities shown in the ears of other surfaces.
- NotchDrop and Droppy: drag-first entry and one shelf for files and clipboard.

## Liquid Glass

The body uses `NSGlassEffectView` on macOS 26 and `NSVisualEffectView` with `.hudWindow`, `.behindWindow`, `.active` on macOS 14–15. `--glass-backdrop visual|glass` selects the backend for inactive-panel comparison; the default is `glass`, with an automatic older-system fallback. The panel remains clear, nonopaque and without a native shadow. One animated shell clip owns the silhouette throughout expansion.

Reduce Transparency replaces the body with opaque black and restores existing control fills. Increase Contrast strengthens the scrim and edge. The regular glass backdrop has a dark tint to support white text; the 14% bottom overlay works together with the 50% glass tint. Increase Contrast raises the bottom scrim to 48%. Validate contrast over bright and dark real windows as well as the offscreen audit, which cannot sample behind-window glass.

Artwork colors keep their existing interpolation and fade downward above the backdrop. Glass belongs only to controls: media transport and output buttons, timer and quick actions, clipboard search and copy/paste, and the header selection. Home sliders retain opaque fills so their masked fill and inverted icons composite correctly. Calendar cards remain opaque dark; artwork, lists and previews never receive glass effects. Adjacent controls share a container, with no nested control glass. macOS 14–15 retain their existing control fills.

References: [AppKit glass](https://developer.apple.com/documentation/appkit/nsglasseffectview), [custom control glass](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views).

## Audio visualization and privacy

The default synthetic engine hashes track identity into a stable 96–128 BPM rhythm, with low-band kicks, high-band hats and asymmetric envelopes. Mirror peaks use attack smoothing, held white caps and accelerating gravity; the expanded LED matrix uses 14 columns and eight rows, faint inactive cells and white held peak dots; three translucent, independently phased jelly ribbons brighten where they overlap. All three use the album accent gradient. The 160×40 pt media graph occupies the right side above transport/progress, replacing the title ornament. Its native button cycles styles by click or keyboard and announces the selected name, with a one-second label. Expanded mirror peaks have 14 bars. A shared edge mask fades into glass, and the accent glow responds subtly to bass.

Rendering updates CALayer paths at 30 Hz using the view's display link. Hidden, detached, occluded, sleeping, paused, reduced-motion and low-power surfaces stop. The album halo and ambient brightness consume the same low band through native layers, with at most 3% halo scaling and no SwiftUI frame invalidation. Performance targets are ≤1.0% CPU collapsed and ≤4% expanded; these require hardware measurement. The performance check reports each style and presentation with mock media only, process-wide monotonic rendered frame deltas and observed FPS (surviving native view replacement); a stopped or under-rate display link now invalidates the sample instead of reporting deceptively cheap animation. Performance fixtures remain pinned like readme demos: the previous diagnostic setup disabled that protection, allowing automatic collapse during an expanded measurement. Attachment retries motion activation after window visibility commits, and layout rechecks eligibility. Jelly uses an explicit 30 Hz phase instead of depending solely on envelope changes. The viz demo shows each ear for 0.7 seconds and each expanded graph for 3.3 seconds.

Local release audit (2026-12-12, synthetic fixture, eight-second samples): mirror peak 0.93% collapsed / 3.80% expanded; dot matrix 0.89% / 3.79%; jelly wave 0.98% / 3.89%. All six samples were valid at 30.0–30.1 FPS. These are local measurements, not a guarantee on other hardware. Inactive LED geometry is cached; moving expanded LEDs use simple rectangular paths, and the bass glow follows the current graph path with a five-point shadow, while the album halo uses a radial gradient layer.

Live sound response is opt-in and requires macOS 14.2 and audio capture permission. The usage text is “재생 중인 소리에 음향 그래프를 반응시킵니다. 오디오는 저장하거나 전송하지 않습니다.” Core Audio process objects are matched by source bundle ID, including helper suffixes, with a global tap excluding our PID as fallback. A private aggregate and dedicated serial IOProc queue feed a 1024-point Hann/vDSP FFT, six logarithmic bands and EMA. Only band snapshots reach the main thread at 30 Hz. No audio is saved or transmitted. Capture is destroyed on pause, collapse, hiding, occlusion, setting disable, reduced motion or power policy. Two seconds of silence or a start failure releases capture and falls back to synthesis for the current visible session, until the track or opt-in changes. Collapsed ears always synthesize. Diagnostic and test entry points block tap creation and clipboard keychain access and default to mock hardware.


### Interaction surfaces

Buttons and clickable rows reserve at least 28 × 28 pt. Hover adds a 7% white
highlight over 120 ms; pressing scales the surface to 0.96 and brightens it.
Native control glass remains noninteractive so it does not duplicate feedback.
The inactive panel accepts the first click. Timer ring dragging uses minute
snaps and five-minute alignment haptics; wheel and arrow keys adjust minutes.
The ring uses an open-hand cursor and supports accessibility adjustment.

Nested scroll views and slider wheel catchers own both scroll axes for the
entire gesture, including momentum and document edges. The output device
surface additionally blocks panel volume writes and the volume HUD. Active
presses, timer edits/drags, menus and sheets prevent automatic collapse, with
at least 450 ms of pointer-exit grace.

The isolated `interaction` scene shows mock hover, press, dial dragging, start
and pause. Visual audit images `01c_home_hover.png`, `01d_home_pressed.png` and
`01e_home_dial_drag.png` cover the corresponding states.


### Home and shelf context backgrounds

Home uses a static 3×3 mesh on macOS 15+, with a two-color radial fallback on macOS 14. Layer opacity is 0.48; the header and following 22 pt remain masked out, followed by a 0/0.9/0.55/0.18 ramp at 0/0.18/0.72/1. Day colors are #070C16/#142642/#0A1626, dusk #100B14/#2B1828/#1F1418, and night or precipitation #050810/#0E1C2E/#08111C. Local hours 07–16 use day, 06 and 17–19 dusk, and 20–05 night; rain, drizzle, sleet and snow select night at any hour. The existing weather snapshot and hourly boundary update the palette, with a 1.2 s crossfade disabled by Reduce Motion. A separate view observes weather and its hourly clock without reading timer countdown state. No new location request is introduced.

Shelf files use top-center radial depth (#1C2433 at 0.42 to #0F141D at 0.24 to clear). A file drop target changes the inner glow to #25436B at 0.45. Clipboard uses an upper-left center (#1A1F29 at 0.38 to #0E1118 at 0.20 to clear). Mode changes crossfade over 0.35 s and drop feedback over 0.15 s; Reduce Motion disables both. Shelf grain uses 0.03 overlay opacity.

Interaction review: first-mouse acceptance, 28 pt button hit areas, hover/press feedback, nested scroll ownership, continuous signed-angle dial wrapping, inline time editing, keyboard/accessibility adjustments and collapse locks were already present. Hover entry now waits 150 ms; exit preserves the existing minimum 450 ms grace and configured collapse delay. Shift selects 5-second dial snapping instead of 1-minute snapping. macOS 15+ links and the dial use native link/grab pointer styles, with balanced cursor push/pop on older systems. Space changes and screen lock cancel pending hover, dial and text editing, clear interaction locks, dismiss audio output selection and release first responder before collapsing.

The visual audit includes white-background home day/dusk/night and shelf files/clipboard/drop fixtures. Offscreen rendering models the glass tint as black at 0.50; it does not reproduce live behind-window material. README controls, calendar and shelf timeline states are also rendered. Native drop handling and search fields use static equivalents only in the offscreen audit. Performance audit includes expanded home with a zero waveform-frame expectation, alongside existing media cases.


Validation (2026-12-12): warning-free debug and app builds, SelfCheck passed, and 93 parallel tests passed. Bright-background audit lower-body samples measured primary white-at-95% contrast at approximately 7.9:1 or greater across all six context fixtures; these samples do not certify live glass over every window or secondary text. Home day/dusk/night and shelf files/clipboard/drop renders were inspected directly. The performance command was attempted as both a standalone executable and an app-bundle executable: this restricted session stalled before reporting measurements or exited at GUI startup, so no CPU result is claimed. Run `--performance-check` in a desktop session to obtain expanded-home and media measurements.
