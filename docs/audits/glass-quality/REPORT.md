# Glass quality revision

2026-12-12 · feature/glass-quality

The revision addresses focus, material consistency, text readability and interaction quality.

- Focus feedback follows keyboard navigation and control geometry. Mouse input clears navigation state; text editing retains its responder. Non-text hosting views do not request panel activation.
- The shell uses a single Dark Aqua backdrop, always-active popover vibrancy without tint, and elliptical alpha stops 1.00/0.50/0.22/0.08/0.00. Fixed home and shelf color fields and procedural grain are removed. Native corner radius follows the shell's actual 12/19 pt collapsed radius and 28 pt expanded radius.
- Home and shelf text surfaces use local wells; media metadata uses a black shadow. Primary, secondary and tertiary text use 96%, 78% and 66% white; increased contrast resolves secondary and tertiary to 88% and 80%. Prominent, selected and standard controls have separate fills. Content controls use continuous inner corners, and the artwork badge is smaller.
- Window margins preserve both shadow layers. The shell's layout size remains unchanged, and audit layout uses that size rather than the padded window size.
- Reduced transparency replaces the shell and cards with opaque surfaces and disables ambient layers. System and application reduced-motion preferences are combined. Tabs crossfade, timer primary controls share transition geometry, and the output selector belongs to the transport group.

## Deliberate differences from the review

The slider's white fill and icon inversion mask are preserved as requested. Icons move to the bottom or leading edge so the 50% boundary does not bisect them.

The album field's global luminance ceiling stays at 0.18 to preserve its approved appearance. Only the text-zone veil is 0.48, with a black 32% metadata shadow. Waveform geometry is unchanged.

Timer wells use 0.36; clipboard wells use 0.48 or 0.56 when selected. Calendar wells fade from 0.48 to 0.36. These local wells preserve the shell distance falloff.

Shadow margins are stable in compact and expanded window frames to avoid changing the hosting origin during the spring; visible shell dimensions and top anchoring remain unchanged. Inner timer and preview buttons use 8 pt continuous corners inside 14 pt cards with 6 pt padding.

## Validation

Build: zero compiler warnings. SelfCheck passed. Parallel suite: 106 tests in 21 suites passed, including all five QA scene fixtures, exact scrim stops, shadow margin geometry, first-click hosting policy, and accessibility overrides in both directions.

The visual audit includes bright/dark home and shelf fixtures, media, opaque surfaces, increased contrast, reduced motion, hover and pressed states. Audit-only rendering omits native pulse layers and substitutes directly rasterized ambient color and visible clipboard rows; live rendering retains native layers and lazy scrolling.

Direct launches of all five QA scenes failed to reach READY within 15 seconds in this execution environment, alongside LaunchServices notification errors. Native pointer, keyboard and live glass optics still require the requested interactive recapture. No system accessibility setting or live hardware control was changed.
