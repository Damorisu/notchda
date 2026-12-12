# Home sky visibility audit

2026-12-12 · 16 home renders: dawn, day, dusk, night × clear/rain × dark/white desktop.
Each render has a matching content-free underlay. Compare [all variants](comparison.jpg);
the full measurements are in [contrast.json](contrast.json).

| Time | Representative source sRGB | Layer opacity |
| --- | --- | --- |
| Dawn | #532B56 | 0.68 |
| Day | #13466B | 0.68 |
| Dusk | #552A56 → #67301C | 0.68 |
| Night | #223D67 | 0.68 |

These are palette anchors before composition, with Oklab L 0.34–0.38 and
chroma 0.07–0.09. Rain lowers L by 0.015 and scales chroma by 0.8.
The header remains black; opacity increases toward the bottom. Night has faint
deterministic grain. The comparison visibly separates deep blue day, warm
purple/orange dusk, and indigo night on both desktops.

Contrast uses WCAG sRGB relative luminance and the actual primary white alpha
of 0.95, composited over every pixel of the rendered header/body underlays.
The slider bound additionally composites its 0.10 normal or 0.18 selected
white track over the entire body region; this conservatively includes brighter
pixels outside the slider's actual position. The minimum is **5.027:1**, above
4.5:1. This checks primary white weather text and slider symbols, rather than
antialiased edge pixels or intentionally subdued secondary labels.
The audit uses the existing deterministic 50% black glass surrogate; desktop
material appearance can vary in a live window.

Reproduce with:

    .build/debug/Notchda --visual-audit /tmp/home-sky-audit
    python3 scripts/audit-home-sky.py /tmp/home-sky-audit

Controls, calendar, and interaction demos use fixed clear weather and dusk.
Validation: build warnings 0; SELF-CHECK PASSED; parallel suite 94 tests passed.
