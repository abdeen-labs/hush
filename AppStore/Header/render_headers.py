#!/usr/bin/env python3
"""Render the App Store product page header (21:9) and universal asset (16:9).

Everything a visitor has to see (the tagline and the moon) is composed inside
Apple's Art Safe Area; the sky and the waves are auxiliary art that may be
cropped. Sizes and safe areas come from Apple's creative asset templates:
https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications

Usage: ~/.venvs/tools/bin/python AppStore/Header/render_headers.py [out_dir] [--guides]
  --guides also writes *-guides.png with the safe area drawn on top (never upload those).
"""
import sys
from pathlib import Path

from PIL import ImageDraw

sys.path.insert(0, str(Path(__file__).parent.parent))
from seascape import INK, check_safe, fitted_serif, save_guides, sea

TAGLINE = "Build your own quiet."
MOOD = "ocean"
SWELL = 0.016

# name -> canvas, Apple's art safe area (x, y, w, h), and the composition:
# the tagline's ink width and top edge, the moon's diameter and top edge, the
# back wave's mean height, how far apart the waves are, and a wave's length.
LAYOUTS = {
    "header-21x9-3840x1646": dict(
        size=(3840, 1646), safe=(1097, 493, 1646, 661),
        text_width=1380, text_top=528, moon_d=520, moon_top=738, horizon=1085, spread=0.1, unit=2000, seed=7,
    ),
    "header-16x9-5244x2950": dict(
        size=(5244, 2950), safe=(1921, 660, 1402, 962),
        text_width=1300, text_top=764, moon_d=660, moon_top=990, horizon=1470, spread=0.13, unit=2800, seed=7,
    ),
}


def render(name, out_dir, guides=False):
    spec = LAYOUTS[name]
    width, height = spec["size"]
    radius = spec["moon_d"] / 2
    font = fitted_serif(TAGLINE, spec["text_width"])
    box = font.getbbox(TAGLINE)
    x, y = round((width - box[2] + box[0]) / 2), spec["text_top"]
    words = (x, y, x + box[2] - box[0], y + box[3] - box[1])
    image = sea(width, height, [MOOD], [(width / 2, spec["moon_top"] + radius, radius)],
                horizon=spec["horizon"] / height, spread=spec["spread"], swell=SWELL, unit=spec["unit"], seed=spec["seed"], clear=[words])
    ImageDraw.Draw(image).text((x - box[0], y - box[1]), TAGLINE, font=font, fill=INK)

    out = Path(out_dir) / f"{name}.png"
    image.save(out, optimize=True)

    # The moon counts down to the lowest the back wave can be.
    water = spec["horizon"] + 1.8 * SWELL * spec["unit"]
    check_safe(name, spec["safe"], {
        "tagline": words,
        "moon": (width / 2 - radius, spec["moon_top"], width / 2 + radius, min(spec["moon_top"] + 2 * radius, water)),
    })
    if guides:
        save_guides(image, spec["safe"], Path(out_dir) / f"{name}-guides.png")
    return out


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    for layout in LAYOUTS:
        print("wrote", render(layout, args[0] if args else str(Path(__file__).parent), guides="--guides" in sys.argv))
