# Notchda Design

Notchda should read as part of the hardware: a pure black shape that grows out of the notch, shows one thing clearly, and gets out of the way.

## Principles

- **One surface, one job.** Each tab shows the controls for its job and nothing that repeats another tab.
- **Use the ears.** The strips left and right of the camera are the header. Nothing is stacked under the notch to hold tabs.
- **Context first.** The island opens on what is happening: a dragged file opens the shelf, playback opens media, otherwise home.
- **Black notch, fading glass body.** The single native glass shell uses an always-active Dark Aqua popover material. An elliptical scrim centered below the camera uses distance stops 0/0.22/0.48/0.75/1 and alpha 1/0.50/0.22/0.08/0.00, with an 18 pt header feather. Increased contrast uses 1/0.78/0.62/0.50/0.44. There is no procedural shell grain. Text cards use local black wells at 0.36–0.56; reduced transparency replaces the body and cards with opaque #0B0C0F and #181A1F. A 18 pt side and 26 pt bottom window margin preserves contact and floating shadows.
- **Desktop light.** Home and shelf margins reveal desktop color through the distance scrim. No fixed home mesh or clipboard slate is applied. Drop targeting adds only a restrained blue outline. Album colors and waveform geometry remain unchanged; a local metadata well protects media text.
- **Color means state.** The track accent appears only on the scrubber and the waveform. Controls and text otherwise use white at fixed opacities, except calendar event/date colors, timer state colors and hardware error indicators. Artwork, source icons and collapsed artwork presentation retain their colors.

## Tokens

| Token | Value |
|---|---|
| Shell bottom radius | 28 pt |
| Card radius | 14 pt (continuous) |
| Inner element radius | 10 pt |
| Controls | Capsule |
| Hairline | 0.5 pt, white 9% |
| Text | white 96% / 78% / 66% (primary / secondary / tertiary) |
| Fill | black 52% (card), white 11% (control), white 22% (selected), white 92% (prominent) |
| Type | SF Pro. Title 16 semibold, body 12, label 11, caption 10. Numbers use `monospacedDigit` |
| Motion | spring response 0.22, damping 0.90; content crossfade with a 4 pt rise |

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

The body uses one `NSVisualEffectView` with `.popover`, `.behindWindow`, `.active` and `.darkAqua` on every supported system. The panel stays clear and nonopaque without a native shadow. `NSGlassEffectView` remains a comparison backend (`--glass-backdrop glass`): its appearance changes in an inactive panel, and making this utility panel key merely to preserve its material would steal keyboard focus from the current app. The fixed active material keeps key and non-key rendering consistent.

From back to front: native blurred desktop, notch-centered elliptical black scrim, local content wells, controls and text, then shell rims. Scrim distances are 0/0.22/0.48/0.75/1 with normal alpha 1/0.50/0.22/0.08/0 and increased-contrast alpha 1/0.78/0.62/0.50/0.44. Ellipse axes use (shell width − twice the shoulder inset) × 0.68 and body height × 0.92 with an 18 pt ear feather. The outer rim is 0.75 pt black at 28%; the inset rim is 1 pt with directional white stops 46/18/40% at a 0.75 pt inset. Cards add a white 30% upper specular edge. The shell has no procedural grain or fixed Home/Clipboard color layer.

Reduce Transparency uses opaque #0B0C0F for the body and #181A1F for local wells. Increase Contrast strengthens scrim and control edges. Validate ordinary text at WCAG AA ≥4.5:1 and large text and essential control boundaries at ≥3:1 over white, dark and real desktop backgrounds, including placeholder and secondary labels. Offscreen rendering validates composition but cannot prove native blur or key/non-key pixel equality; use window captures for those checks. Preserve local dark wells when relaxing the outer scrim.

Keyboard focus appears only during keyboard navigation. Mouse clicks clear keyboard navigation state and native focus effects stay disabled. Adjustable dials use automatic focus interactions so default Tab traversal reaches them; activation controls retain activation interactions. Custom rings follow control geometry with an outer 3.5 pt black 45% stroke and inner 2 pt white 85% stroke, expanded 2 pt. The dial center opens time entry on double-click, keyboard Return or its accessibility action; an outside click cancels the draft and releases key status. Hover adds an 8% white center disc and 0.75 pt white 22% rim over 120 ms, disabled by Reduce Motion.

References: [AppKit glass](https://developer.apple.com/documentation/appkit/nsglasseffectview), [custom control glass](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views).

## Audio visualization and privacy

The default synthetic engine hashes track identity into a stable 96–128 BPM rhythm, with low-band kicks, high-band hats and asymmetric envelopes. Mirror peaks use attack smoothing, held white caps and accelerating gravity; the expanded LED matrix uses 14 columns and eight rows, faint inactive cells and white held peak dots; three translucent, independently phased jelly ribbons brighten where they overlap. All three use the album accent gradient. The 160×40 pt media graph occupies the right side above transport/progress, replacing the title ornament. Its native button cycles styles by click or keyboard and announces the selected name, with a one-second label. Expanded mirror peaks have 14 bars. A shared edge mask fades into glass, and the accent glow responds subtly to bass.

Rendering updates CALayer paths at 30 Hz using the view's display link. Hidden, detached, occluded, sleeping, paused, reduced-motion and low-power surfaces stop. The album halo and ambient brightness consume the same low band through native layers, with at most 3% halo scaling and no SwiftUI frame invalidation. Performance targets are ≤1.0% CPU collapsed and ≤4% expanded; these require hardware measurement. The performance check reports each style and presentation with mock media only, process-wide monotonic rendered frame deltas and observed FPS (surviving native view replacement); a stopped or under-rate display link now invalidates the sample instead of reporting deceptively cheap animation. Performance fixtures remain pinned like readme demos: the previous diagnostic setup disabled that protection, allowing automatic collapse during an expanded measurement. Attachment retries motion activation after window visibility commits, and layout rechecks eligibility. Jelly uses an explicit 30 Hz phase instead of depending solely on envelope changes. The viz demo shows each ear for 0.7 seconds and each expanded graph for 3.3 seconds.

Local release audit (2026-12-12, synthetic fixture, eight-second samples): mirror peak 0.93% collapsed / 3.80% expanded; dot matrix 0.89% / 3.79%; jelly wave 0.98% / 3.89%. All six samples were valid at 30.0–30.1 FPS. These are local measurements, not a guarantee on other hardware. Inactive LED geometry is cached; moving expanded LEDs use simple rectangular paths, and the bass glow follows the current graph path with a five-point shadow, while the album halo uses a radial gradient layer.

Live sound response is opt-in and requires macOS 14.2 and audio capture permission. The usage text is “재생 중인 소리에 음향 그래프를 반응시킵니다. 오디오는 저장하거나 전송하지 않습니다.” Core Audio process objects are matched by source bundle ID, including helper suffixes, with a global tap excluding our PID as fallback. A private aggregate and dedicated serial IOProc queue feed a 1024-point Hann/vDSP FFT, six logarithmic bands and EMA. Only band snapshots reach the main thread at 30 Hz. No audio is saved or transmitted. Capture is destroyed on pause, collapse, hiding, occlusion, setting disable, reduced motion or power policy. Two seconds of silence or a start failure releases capture and falls back to synthesis for the current visible session, until the track or opt-in changes. Collapsed ears always synthesize. Diagnostic and test entry points block tap creation and clipboard keychain access and default to mock hardware.


## Interaction surfaces

Buttons and clickable rows reserve at least 28 × 28 pt. Hover adds a 7% white
highlight over 120 ms; pressing scales the surface to 0.96 and brightens it.
Native control glass remains noninteractive so it does not duplicate feedback.
The inactive panel accepts the first click. Timer ring dragging uses minute
snaps and five-minute alignment haptics; wheel and arrow keys adjust by 15 seconds (5 seconds below one minute).
The ring uses an open-hand cursor and supports accessibility adjustment.

Nested scroll views and slider wheel catchers own both scroll axes for the
entire gesture, including momentum and document edges. The output device
surface additionally blocks panel volume writes and the volume HUD. Active
presses, timer edits/drags, menus and sheets prevent automatic collapse, with
at least 450 ms of pointer-exit grace.

The isolated `interaction` scene shows mock hover, press, dial dragging, start
and pause. Visual audit images `01c_home_hover.png`, `01d_home_pressed.png` and
`01e_home_dial_drag.png` cover the corresponding states.


## Home and shelf context backgrounds

Home, Files and Clipboard reveal desktop colors through the shared notch-distance scrim. No time-of-day mesh, clipboard slate or procedural grain is added. File drop feedback adds a restrained blue outline. Media retains its artwork palette and bounded gradient above the common backdrop.

The visual audit retains deterministic palette fixtures for regression coverage and uses a 38% black surrogate for native blur. Native key/non-key equality, behind-window blur, keyboard traversal and timer editing require interactive window captures. Use `--qa-scene` and `scripts/ux-capture.sh` as described in [Development](DEVELOPMENT.md).
