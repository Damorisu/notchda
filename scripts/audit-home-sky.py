#!/usr/bin/env python3
"""Measure rendered home underlays and build a comparison sheet (requires Pillow)."""
import json
import sys
from pathlib import Path
from PIL import Image, ImageDraw

directory = Path(sys.argv[1])
palettes = ("dawn", "day", "dusk", "night")


def luminance(rgb):
    linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
    return sum(c * weight for c, weight in zip(linear, (0.2126, 0.7152, 0.0722)))


def measure(image, box, fill_alpha=0):
    scale = image.width / 560
    crop = image.crop(tuple(round(v * scale) for v in box))
    worst = 100
    for pixel in crop.get_flattened_data():
        bg = tuple(fill_alpha + (1 - fill_alpha) * c / 255 for c in pixel[:3])
        # primaryText is white at 0.95 opacity; measure its composited foreground.
        fg = tuple(0.95 + 0.05 * c for c in bg)
        worst = min(worst, (luminance(fg) + 0.05) / (luminance(bg) + 0.05))
    return round(worst, 3)


report = {
    "foreground": "sRGB white, alpha 0.95",
    "method": "WCAG relative luminance on rendered underlays; minimum across every pixel in each region",
    "regions_points": {
        "header": [70, 5, 175, 30],
        "body": [70, 40, 490, 285],
    },
    "variants": {},
}
sheet = Image.new("RGB", (1120, 4 * 2 * 380), "#17191f")
draw = ImageDraw.Draw(sheet)
for row, palette in enumerate(palettes):
    for weather_index, weather in enumerate(("clear", "rain")):
        for col, backdrop in enumerate(("dark", "bright")):
            stem = f"background_home_{palette}_{weather}_{backdrop}"
            image = Image.open(directory / f"{stem}.png").convert("RGB")
            underlay = Image.open(directory / f"{stem}_underlay.png").convert("RGB")
            values = {name: measure(underlay, box) for name, box in report["regions_points"].items()}
            # Bound white slider symbols over both normal and selected unfilled tracks.
            values["slider_normal_bound"] = measure(underlay, report["regions_points"]["body"], 0.10)
            values["slider_selected_bound"] = measure(underlay, report["regions_points"]["body"], 0.18)
            report["variants"][stem] = values
            assert min(values.values()) >= 4.5, (stem, values)
            x, y = col * 560, (row * 2 + weather_index) * 380
            sheet.paste(image.resize((560, 360)), (x, y))
            draw.text((x + 12, y + 358), f"{palette} / {weather} / {backdrop}", fill="white")
report["minimum_contrast"] = min(v for values in report["variants"].values() for v in values.values())
(directory / "contrast.json").write_text(json.dumps(report, indent=2) + "\n")
sheet.save(directory / "comparison.jpg", quality=90)
print(f"Minimum primary text contrast: {report['minimum_contrast']}:1")
