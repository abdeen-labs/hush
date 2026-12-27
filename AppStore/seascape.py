"""Hush's sea as still art for the store: the app's dark palettes, a moon, and
waves wide enough to run through a whole row of screenshots.

Colors are SeascapePalette's dark ones; keep them the same.
"""
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

SERIF = "/System/Library/Fonts/NewYork.ttf"
SANS = "/System/Library/Fonts/SFNS.ttf"
INK = (246, 244, 238)

# mood: sky top, sky bottom, glow, moon, waves back to front
PALETTES = {
    "still": (0x0B1210, 0x24312C, 0x5A6054, 0xEEE5D3, (0x8FA69D, 0x4F6F64, 0x263B34, 0x101A17)),
    "rain": (0x0A1018, 0x233243, 0x50657A, 0xDCE4EA, (0x7F97AD, 0x456079, 0x213347, 0x0D1621)),
    "ocean": (0x061319, 0x12383F, 0x3F7472, 0xF0EAD6, (0x6FB0AC, 0x2F7378, 0x15404A, 0x081C23)),
    "storm": (0x0C0C17, 0x2A2B45, 0x5C5C86, 0xD9D8E8, (0x8585AC, 0x4B4C74, 0x272844, 0x10101E)),
    "ember": (0x140B09, 0x43231A, 0xA35A32, 0xF6C98C, (0xC07B53, 0x7F4431, 0x42231C, 0x1B0F0D)),
    "dawn": (0x141626, 0x5A4152, 0xC98A78, 0xFBE3C8, (0xC79A98, 0x74657F, 0x37405A, 0x151A28)),
    "dusk": (0x120D18, 0x44293F, 0xA0605F, 0xF7DDB8, (0xA87B8E, 0x64455F, 0x34243A, 0x150F1A)),
    "aurora": (0x070B17, 0x172B45, 0x3D8E86, 0xE6F0EA, (0x6A9FB0, 0x3A5C8A, 0x222F57, 0x0D1226)),
}


def rgb(value):
    return np.array([value >> 16, value >> 8 & 255, value & 255], np.float32)


def serif(size):
    font = ImageFont.truetype(SERIF, size)
    font.set_variation_by_axes([min(256, max(12, size / 3)), 600, 0])  # optical size, weight, grade
    return font


def sans(size, weight=400):
    font = ImageFont.truetype(SANS, size)
    font.set_variation_by_axes([100, 28, 400, weight])  # width, optical size, grade, weight
    return font


def _columns(moods, width):
    """Each palette color for every column, easing from one mood to the next."""
    at = (np.arange(width) + 0.5) / width * len(moods) - 0.5
    first = np.clip(np.floor(at).astype(int), 0, len(moods) - 1)
    second = np.minimum(first + 1, len(moods) - 1)
    t = np.clip(at - first, 0, 1)
    t = (t * t * (3 - 2 * t))[:, None].astype(np.float32)

    def color(pick):
        table = np.stack([rgb(pick(PALETTES[m])) for m in moods])
        return table[first] * (1 - t) + table[second] * t

    return [color(lambda p: p[0]), color(lambda p: p[1]), color(lambda p: p[2])], [
        color(lambda p, i=i: p[4][i]) for i in range(4)
    ]


def sea(width, height, moods, moons=(), horizon=0.72, spread=0.085, swell=0.016, unit=None, seed=7, clear=()):
    """An RGB image. `moons` are (x, y, radius) in pixels; `unit` is the width
    a wave is scaled to, one screenshot in a row of them. No star falls on the
    words, whose boxes (x0, y0, x1, y1) are in `clear`."""
    unit = unit or width
    (top, bottom, glow), waves = _columns(moods, width)
    y = np.linspace(0, 1, height, dtype=np.float32)[:, None, None]
    depth = np.clip(y / horizon, 0, 1)
    canvas = top[None] * (1 - depth) + bottom[None] * depth

    yy, xx = np.mgrid[0:height, 0:width].astype(np.float32)
    rng = np.random.default_rng(seed)
    for _ in range(int(70 * width / unit)):  # stars, thinning toward the water
        sx, sy = rng.integers(0, width), int(rng.beta(1, 2.2) * horizon * height * 0.95)
        size, light = rng.uniform(0.7, 1.9) * unit / 1200, rng.uniform(0.15, 0.55)
        if any(x0 - 14 < sx < x1 + 14 and y0 - 14 < sy < y1 + 14 for x0, y0, x1, y1 in clear):
            continue
        box = np.s_[max(0, sy - 8):sy + 9, max(0, sx - 8):sx + 9]
        dot = np.exp(-((xx[box] - sx) ** 2 + (yy[box] - sy) ** 2) / (2 * size ** 2))[..., None] * light
        canvas[box] += dot * (np.array(INK, np.float32) - canvas[box])

    for x, my, radius in moons:
        mood = moods[min(len(moods) - 1, int(x / width * len(moods)))]
        halo = np.exp(-((xx - x) ** 2 + (yy - my) ** 2) / (radius * 2.3) ** 2)[..., None] * 0.62
        canvas += halo * (glow[None] - canvas)
        distance = np.sqrt((xx - x) ** 2 + (yy - my) ** 2)
        shade = 1 - 0.1 * np.clip((xx - x) * 0.5 + (yy - my) * 0.6, 0, None)[..., None] / radius
        disc = np.clip(radius - distance + 0.5, 0, 1)[..., None]
        canvas += disc * (rgb(PALETTES[mood][3]) * shade - canvas)

    xs = np.arange(width) / unit * 2 * np.pi
    phases = rng.uniform(0, 2 * np.pi, (4, 3))
    for layer in range(4):
        a, b, c = phases[layer]
        edge = (horizon + layer * spread) * height + swell * unit * (
            np.sin(xs * 0.72 + a) + 0.55 * np.sin(xs * 1.27 + b) + 0.25 * np.sin(xs * 2.6 + c))
        cover = np.clip(yy - edge[None] + 0.5, 0, 1)[..., None]
        fall = np.clip((yy - edge[None]) / (spread * height * 2.2), 0, 1)[..., None]
        below = waves[min(3, layer + 1)]
        canvas += cover * (waves[layer][None] * (1 - fall * 0.42) + below[None] * fall * 0.42 - canvas)

    grain = rng.normal(0, 1.5, (height, width, 1)).astype(np.float32)
    return Image.fromarray(np.clip(canvas + grain, 0, 255).astype(np.uint8), "RGB")


def rounded(size, radius, scale=3):
    mask = Image.new("L", (size[0] * scale, size[1] * scale), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size[0] * scale - 1, size[1] * scale - 1], radius * scale, fill=255)
    return mask.resize(size, Image.LANCZOS)


def fitted_serif(text, width):
    """The serif, sized so the ink of `text` is `width` pixels wide."""
    box = serif(400).getbbox(text)
    return serif(round(400 * width / (box[2] - box[0])))


def cast_shadow(canvas, sprite, at, blur):
    pad = blur * 3
    shadow = Image.new("L", (sprite.width + 2 * pad, sprite.height + 2 * pad), 0)
    shadow.paste(sprite.getchannel("A"), (pad, pad + blur // 2))
    shadow = shadow.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * 0.55))
    canvas.paste((0, 0, 0), (at[0] - pad, at[1] - pad), shadow)


def check_safe(name, safe, boxes):
    """Stop if any of the boxes (x0, y0, x1, y1) leaves the art safe area."""
    sx, sy, sw, sh = safe
    for label, (x0, y0, x1, y1) in boxes.items():
        inside = x0 >= sx and y0 >= sy and x1 <= sx + sw and y1 <= sy + sh
        print(f"{name}: {label} {round(x0)},{round(y0)} to {round(x1)},{round(y1)} "
              f"{'inside' if inside else 'OUTSIDE'} safe area {sx},{sy} to {sx + sw},{sy + sh}")
        if not inside:
            raise SystemExit(f"{name}: {label} leaves the art safe area")


def save_guides(image, safe, path):
    sx, sy, sw, sh = safe
    layer = Image.new("RGBA", image.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).rectangle([sx, sy, sx + sw, sy + sh], fill=(0, 255, 0, 60), outline=(0, 255, 0, 255), width=6)
    Image.alpha_composite(image.convert("RGBA"), layer).convert("RGB").save(path)
