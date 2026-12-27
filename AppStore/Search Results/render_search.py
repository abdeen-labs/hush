#!/usr/bin/env python3
"""Render the App Store search results asset (3:2).

The headline, the line under it and the iPhone's mix are composed inside
Apple's Art Safe Area; the Mac window and the sea are auxiliary art that may be
cropped. Size and safe area come from Apple's creative asset templates:
https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications

Render the screenshots first: the devices come from AppStore/Devices/.

Usage: ~/.venvs/tools/bin/python "AppStore/Search Results/render_search.py" [out_dir] [--guides]
  --guides also writes a *-guides.png with the safe area drawn on top (never upload that).
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE.parent))
from seascape import INK, cast_shadow, check_safe, fitted_serif, sans, save_guides, sea

NAME = "search-3x2-3840x2560"
SIZE = (3840, 2560)
SAFE = (836, 765, 2168, 1030)  # x, y, w, h

HEADLINE = ["Mix your own", "focus sounds"]
SUBHEAD = ["Rain, noise, beats and more:", "114 sounds, layered your way."]
SUBHEAD_SIZE = 68
TEXT_LEFT, TEXT_WIDTH, TEXT_CENTER = 884, 1060, 1280

PHONE_WIDTH, PHONE_AT = 780, (2170, 430)
# The part of the phone that has to be seen, from the scene's name to the last
# fader, as fractions of the device's height.
PHONE_KEY = (0.25, 0.79)
WINDOW_WIDTH, WINDOW_AT = 2100, (2560, 560)


def device(name, width):
    image = Image.open(HERE.parent / "Devices" / f"{name}.png")
    return image.resize((width, round(image.height * width / image.width)), Image.LANCZOS)


def render(out_dir, guides=False):
    width, height = SIZE
    image = sea(width, height, ["rain"], [(1960, 640, 330)], horizon=0.64, unit=2300, seed=11,
                clear=[(TEXT_LEFT, SAFE[1], TEXT_LEFT + TEXT_WIDTH, SAFE[1] + SAFE[3])])

    phone = device("iphone-mix", PHONE_WIDTH)
    for sprite, at in ((device("mac-library", WINDOW_WIDTH), WINDOW_AT), (phone, PHONE_AT)):
        cast_shadow(image, sprite, at, 48)
        image.paste(sprite, at, sprite)

    draw = ImageDraw.Draw(image)
    head = fitted_serif(max(HEADLINE, key=lambda line: fitted_serif("x", 100).getlength(line)), TEXT_WIDTH)
    sub = sans(SUBHEAD_SIZE)
    head_step, sub_step, gap = round(head.size * 1.1), round(SUBHEAD_SIZE * 1.4), round(head.size * 0.42)
    y = TEXT_CENTER - (head_step * len(HEADLINE) + gap + sub_step * len(SUBHEAD)) // 2
    boxes = []
    for lines, font, step, color in ((HEADLINE, head, head_step, INK), (SUBHEAD, sub, sub_step, (205, 210, 212))):
        for line in lines:
            at = (TEXT_LEFT - font.getbbox(line)[0], y)  # align the ink, not the side bearing
            draw.text(at, line, font=font, fill=color)
            boxes.append(draw.textbbox(at, line, font=font))
            y += step
        y += gap

    out = Path(out_dir) / f"{NAME}.png"
    image.save(out, optimize=True)
    check_safe(NAME, SAFE, {
        "text": (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes)),
        "the phone's mix": (PHONE_AT[0], PHONE_AT[1] + phone.height * PHONE_KEY[0],
                            PHONE_AT[0] + phone.width, PHONE_AT[1] + phone.height * PHONE_KEY[1]),
    })
    if guides:
        save_guides(image, SAFE, Path(out_dir) / f"{NAME}-guides.png")
    return out


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    print("wrote", render(args[0] if args else str(HERE), guides="--guides" in sys.argv))
