"""Repaint a ship's colour texture into other liveries.

    python3 tools/art/livery.py COLOUR_TEXTURE.png OUT_DIR

Written for the tramp freighter, whose paint sits in three well-separated hue
bands (red, yellow, teal). Each livery gives every band a new hue and scales
its saturation and brightness, so the chips, soot and panel lines painted into
the texture carry over unchanged. Rust and bare steel are left alone.

Another model needs its own BANDS: measure where its paint sits first.
"""
import sys
import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None

# band: (centre hue in degrees, half-width, soft edge, strength where paint
# starts, strength where it is full, brightness bias)
# "Strength" is saturation minus bias x (brightness - 0.3). The teal band needs
# the bias: the bare steel of the tank and engines is a pale blue in the same
# hue range as the container paint, but lighter and weaker, and steel must stay
# steel.
BANDS = {
    "red": (0.0, 14.0, 4.0, 0.16, 0.32, 0.0),
    "yellow": (37.0, 9.0, 3.5, 0.16, 0.32, 0.0),
    "teal": (182.0, 22.0, 6.0, 0.24, 0.36, 0.8),
}

# livery -> band -> (new hue, saturation scale, brightness scale, saturation floor)
LIVERIES = {
    "sable": {      # Sable Lines tender: ivory hull, gilded upper works, navy cargo
        "yellow": (48.0, 0.14, 1.12, 0.0),
        "red": (40.0, 0.6, 0.82, 0.0),
        "teal": (222.0, 0.95, 0.62, 0.0),
    },
    "compact": {    # Meridian Compact auxiliary: grey hull, navy upper works, red cargo
        "yellow": (212.0, 0.12, 0.6, 0.0),
        "red": (219.0, 0.85, 0.4, 0.0),
        "teal": (2.0, 0.95, 1.15, 0.0),
    },
    "vanta": {      # Vantablack Salvage: black hull, hazard-yellow upper works, grey cargo
        "yellow": (40.0, 0.25, 0.2, 0.0),
        "red": (44.0, 1.0, 1.02, 0.0),
        "teal": (205.0, 0.22, 0.75, 0.0),
    },
}


def rgb_to_hsv(rgb):
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    mx = rgb.max(-1); mn = rgb.min(-1); d = mx - mn
    h = np.zeros_like(mx)
    nz = d > 1e-6
    rc = nz & (mx == r); gc = nz & (mx == g) & ~rc; bc = nz & ~rc & ~gc
    h[rc] = ((g - b)[rc] / d[rc]) % 6.0
    h[gc] = (b - r)[gc] / d[gc] + 2.0
    h[bc] = (r - g)[bc] / d[bc] + 4.0
    s = np.where(mx > 1e-6, d / np.maximum(mx, 1e-6), 0.0)
    return h * 60.0, s, mx


def hsv_to_rgb(h, s, v):
    h6 = (h % 360.0) / 60.0
    c = v * s
    x = c * (1.0 - np.abs(h6 % 2.0 - 1.0))
    z = np.zeros_like(c)
    i = np.floor(h6).astype(np.int32) % 6
    r = np.choose(i, [c, x, z, z, x, c]); g = np.choose(i, [x, c, c, x, z, z]); b = np.choose(i, [z, z, x, c, c, x])
    m = (v - c)[..., None]
    return np.stack([r, g, b], -1) + m


def smooth(edge0, edge1, x):
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def repaint(rgb, scheme):
    h, s, v = rgb_to_hsv(rgb)
    out = rgb.copy()
    lit = smooth(0.08, 0.2, v)
    for band, (centre, half, soft, s_from, s_full, bias) in BANDS.items():
        dist = np.abs((h - centre + 180.0) % 360.0 - 180.0)
        strength = s - bias * (v - 0.3)
        w = (1.0 - smooth(half, half + soft, dist)) * smooth(s_from, s_full, strength) * lit
        new_h, s_scale, v_scale, s_floor = scheme[band]
        new = hsv_to_rgb(np.full_like(h, new_h), np.clip(np.maximum(s * s_scale, s_floor), 0, 1), np.clip(v * v_scale, 0, 1))
        out = out * (1.0 - w[..., None]) + new * w[..., None]
    return out


if __name__ == "__main__":
    src, out_dir = sys.argv[1], sys.argv[2]
    base = np.asarray(Image.open(src).convert("RGB")).astype(np.float32) / 255.0
    for name, scheme in LIVERIES.items():
        img = Image.fromarray((np.clip(repaint(base, scheme), 0, 1) * 255.0 + 0.5).astype(np.uint8))
        img.save(f"{out_dir}/livery_{name}_4k.png")
        print("painted", name)
