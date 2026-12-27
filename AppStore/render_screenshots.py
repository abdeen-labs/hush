#!/usr/bin/env python3
"""Compose the App Store screenshots from captures of the app.

Each capture is a full-screen picture from the simulator (or a window picture
from MacRenderTests) at the device's own size. It's put in a plain device
frame and set on a sea that runs through the whole row.

The devices that the search art and the website show on their own are also saved
in Devices/.

Usage: ~/.venvs/tools/bin/python AppStore/render_screenshots.py <captures> [set ...]
  <captures>/<set>/<shot>.png, with the sets and shots named as below. The Mac's
  come from MacRenderTests.storeShots; its menubar shot is made from panel.png
  and icon.png.
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

from seascape import INK, cast_shadow, rounded, sans, sea, serif

HERE = Path(__file__).parent

# Shown on their own by render_search.py and the website's images.sh
CUTOUTS = {"iphone-mix", "iphone-scenes", "iphone-shape", "iphone-sounds", "mac-library", "mac-window"}

# shot: file name, headline, line under it, mood
SETS = {
    "iphone": dict(
        folder="iPhone 6.3in (1206x2622)", size=(1206, 2622), screen=862, radius=178, bezel=20,
        head=104, sub=48, top=118, device_top=590,
        shots=[
            ("mix", "01-build-your-own-quiet", ["Build your", "own quiet"], "Layer up to six sounds. The sea moves with your mix.", "rain"),
            ("sounds", "02-114-sounds-to-layer", ["114 sounds", "to layer"], "94 recordings, and 20 more made live on your device.", "ocean"),
            ("scenes", "03-sixteen-scenes", ["Sixteen scenes,", "one tap each"], "Play one as it is, change it, or save your own.", "ember"),
            ("shape", "04-shape-every-sound", ["Shape", "every sound"], "Drizzle to downpour. Hold it still, or let it orbit.", "aurora"),
            ("timer", "05-the-moon-sets-with-your-timer", ["The moon sets", "with your timer"], "From 1 to 180 minutes, with a gentle fade at the end.", "dusk"),
            ("light", "06-light-or-dark", ["Bright by day,", "dark by night"], "Follows your iPhone, or stays the way you like it.", "dawn"),
        ],
    ),
    "ipad": dict(
        folder="iPad 13in (2064x2752)", size=(2064, 2752), screen=1560, radius=46, bezel=30,
        head=124, sub=60, top=124, device_top=500,
        shots=[
            ("mix", "01-build-your-own-quiet", ["Build your own quiet"], "Layer up to six sounds. The sea moves with your mix.", "rain"),
            ("sounds", "02-114-sounds-to-layer", ["114 sounds to layer"], "94 recordings, and 20 more made live on your device.", "ocean"),
            ("shape", "03-shape-every-sound", ["Shape every sound"], "Drizzle to downpour. Hold it still, or let it orbit.", "aurora"),
            ("timer", "04-the-moon-sets-with-your-timer", ["The moon sets with your timer"], "From 1 to 180 minutes, with a gentle fade at the end.", "dusk"),
            ("light", "05-light-or-dark", ["Bright by day, dark by night"], "Follows your iPad, or stays the way you like it.", "dawn"),
        ],
    ),
    "duo-open": dict(
        folder="iPhone Duo", size=(2853, 2007), screen=2060, radius=110, bezel=26,
        head=112, sub=54, top=84, device_top=380,
        shots=[
            ("mix", "01-unfolded-build-your-own-quiet", ["Build your own quiet"], "Layer up to six sounds. The sea moves with your mix.", "rain"),
            ("sounds", "03-unfolded-114-sounds-to-layer", ["114 sounds to layer"], "94 recordings, and 20 more made live on your device.", "ocean"),
            ("timer", "05-unfolded-the-moon-sets-with-your-timer", ["The moon sets with your timer"], "From 1 to 180 minutes, with a gentle fade at the end.", "dusk"),
        ],
    ),
    "duo-closed": dict(
        folder="iPhone Duo", size=(1398, 2034), screen=1010, radius=120, bezel=22,
        head=100, sub=46, top=96, device_top=400,
        shots=[
            ("mix", "02-folded-close-it-keep-listening", ["Close it, keep listening"], "Your mix and timer are right on the outer screen.", "ember"),
            ("shape", "04-folded-shape-every-sound", ["Shape every sound"], "Drizzle to downpour. Hold it still, or let it orbit.", "aurora"),
        ],
    ),
    "mac": dict(
        folder="Mac (2880x1800)", size=(2880, 1800), screen=2140, radius=None, bezel=0,
        head=118, sub=56, top=90, device_top=390,
        shots=[
            ("window", "01-build-your-own-quiet", ["Build your own quiet, now on the Mac"], "Layer up to six sounds. The sea moves with your mix.", "rain"),
            ("library", "02-114-sounds-to-layer", ["114 sounds to layer"], "94 recordings, and 20 more made live. Search with \u2318F.", "dusk"),
            ("menubar", "03-right-in-the-menu-bar", ["Right in the menu bar"], "Close the window and keep listening.", "aurora"),
            ("timer", "04-the-moon-sets-with-your-timer", ["The moon sets with your timer"], "From 1 to 180 minutes, with a gentle fade at the end.", "ocean"),
            ("light", "05-light-or-dark", ["Bright by day, dark by night"], "Follows your Mac, or stays the way you like it.", "dawn"),
        ],
    ),
}


def mac_menu_bar(panel, icon):
    """The menu bar panel, open at the top of a desktop."""
    width, height, bar, right = 1700, 1066, 62, 60
    desktop = sea(width, height, ["still"], [(width * 0.3, 560, 130)], horizon=0.56, unit=1500, seed=5)
    desktop = Image.blend(desktop, Image.new("RGB", desktop.size), 0.25).convert("RGBA")
    desktop.alpha_composite(Image.new("RGBA", (width, bar), (0, 0, 0, 90)))
    draw = ImageDraw.Draw(desktop)
    clock = "Sat Nov 7  9:41 AM"
    font = sans(28, 550)
    clock_x = width - 36 - round(draw.textlength(clock, font=font))
    draw.text((clock_x, bar / 2), clock, font=font, fill=INK, anchor="lm")
    glyph = Image.open(icon).convert("RGBA").getchannel("A").resize((40, 40), Image.LANCZOS)
    icon_x = clock_x - 84
    desktop.paste((110, 118, 116), (icon_x - 14, 7), rounded((68, bar - 14), 12))
    desktop.paste(INK, (icon_x, (bar - 40) // 2), glyph)
    panel = Image.open(panel).convert("RGBA")
    panel = panel.resize((round(panel.width * 1.3), round(panel.height * 1.3)), Image.LANCZOS)
    panel.putalpha(rounded(panel.size, 34))
    at = (width - panel.width - right, bar + 14)
    cast_shadow(desktop, panel, at, 30)
    edge = Image.new("RGBA", (panel.width + 4, panel.height + 4), (150, 155, 165, 255))
    desktop.paste(edge, (at[0] - 2, at[1] - 2), rounded(edge.size, 36))
    desktop.paste(panel, at, panel)
    desktop.putalpha(rounded(desktop.size, 40))
    return desktop


def framed(captures, name, shot, spec):
    """The capture behind rounded corners, in a thin dark frame with a lit edge."""
    folder = Path(captures) / name
    if name == "mac":
        image = mac_menu_bar(folder / "panel.png", folder / "icon.png") if shot == "menubar" else Image.open(folder / f"{shot}.png").convert("RGBA")
    else:
        image = Image.open(folder / f"{shot}.png").convert("RGBA")
    width = spec["screen"]
    image = image.resize((width, round(image.height * width / image.width)), Image.LANCZOS)
    if spec["radius"] is None:
        return image  # a Mac window brings its own corners
    radius = round(spec["radius"] * width / spec["size"][0])
    image.putalpha(rounded(image.size, radius))
    bezel = spec["bezel"]
    size = (image.width + 2 * bezel, image.height + 2 * bezel)
    device = Image.new("RGBA", size, (0, 0, 0, 0))
    device.paste((92, 98, 100, 255), (0, 0), rounded(size, radius + bezel))
    inner = (size[0] - 6, size[1] - 6)
    device.paste((8, 9, 11, 255), (3, 3), rounded(inner, radius + bezel - 3))
    device.alpha_composite(image, (bezel, bezel))
    return device


def balanced(line, font, limit):
    """The line, broken in two where the halves come out most alike when it
    doesn't fit on one, so no word is left on its own."""
    if font.getlength(line) <= limit:
        return [line]
    split = line.split()
    pairs = [(" ".join(split[:i]), " ".join(split[i:])) for i in range(1, len(split))]
    # A sentence keeps to its own row where there are two.
    pairs = [p for p in pairs if p[0].endswith(".")] or pairs
    best = min(pairs, key=lambda pair: max(map(font.getlength, pair)))
    if max(map(font.getlength, best)) > limit:
        raise SystemExit(f"too long for two rows: {line}")
    return list(best)


def words(name, spec, shot, headline, line):
    """Every line of text over a device: its position, font, color and words."""
    width = spec["size"][0]
    head, sub = serif(spec["head"]), sans(spec["sub"])
    y, laid = spec["top"], []
    for text in headline:
        if head.getlength(text) > width * 0.92:
            raise SystemExit(f"{name}/{shot}: the headline is too wide")
        laid.append((y, head, INK, text))
        y += round(spec["head"] * 1.12)
    y += round(spec["sub"] * 0.55)
    for text in balanced(line, sub, width * 0.8):
        laid.append((y, sub, (205, 210, 212), text))
        y += round(spec["sub"] * 1.34)
    if y > spec["device_top"]:
        raise SystemExit(f"{name}/{shot}: the text runs into the device")
    return laid


def render(name, captures):
    spec = SETS[name]
    width, height = spec["size"]
    shots = spec["shots"]
    # The moon stands behind each device's shoulder, on alternating sides. A
    # Mac window is mostly moon and sea already, so there the sky stays empty.
    radius = round(min(width, height) * 0.15)
    # Whole within its own picture: neighbors here aren't always neighbors in the store.
    inset = max(width * 0.13, radius * 1.12)
    moons = [(width * i + (width - inset if i % 2 == 0 else inset), spec["device_top"] + radius * 1.05, radius)
             for i in range(len(shots)) if name != "mac"]
    laid = [words(name, spec, shot, headline, line) for shot, _, headline, line, _ in shots]
    clear = [(width * (i + 0.5) - font.getlength(text) / 2, y, width * (i + 0.5) + font.getlength(text) / 2, y + font.size * 1.15)
             for i, lines in enumerate(laid) for y, font, _, text in lines]
    row = sea(width * len(shots), height, [shot[4] for shot in shots], moons, horizon=0.62, unit=width, clear=clear)
    folder = HERE / spec["folder"]
    folder.mkdir(exist_ok=True)
    (HERE / "Devices").mkdir(exist_ok=True)
    for i, (shot, file, *_) in enumerate(shots):
        canvas = row.crop((width * i, 0, width * (i + 1), height))
        draw = ImageDraw.Draw(canvas)
        for y, font, color, text in laid[i]:
            draw.text((width / 2, y), text, font=font, fill=color, anchor="ma")
        device = framed(captures, name, shot, spec)
        at = ((width - device.width) // 2, spec["device_top"])
        cast_shadow(canvas, device, at, 44)
        canvas.paste(device, at, device)
        out = folder / f"{file}.png"
        canvas.save(out, optimize=True)
        if f"{name}-{shot}" in CUTOUTS:
            device.save(HERE / "Devices" / f"{name}-{shot}.png", optimize=True)
        print(out.relative_to(HERE), canvas.size, canvas.mode)


if __name__ == "__main__":
    for chosen in sys.argv[2:] or SETS:
        render(chosen, sys.argv[1])
