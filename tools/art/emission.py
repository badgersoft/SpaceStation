"""Make an emission map from the brightly painted lines in a colour texture.

    python3 tools/art/emission.py COLOUR_TEXTURE OUT.png [--hue 182] [--width 20]

Everything that is strongly coloured, bright and within WIDTH degrees of HUE
keeps its colour; the rest goes black. Packed into the model as its emission
map, those lines then give off their own light.
"""
import argparse
import importlib.util
import os

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None

_spec = importlib.util.spec_from_file_location("livery", os.path.join(os.path.dirname(__file__), "livery.py"))
livery = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(livery)


def emission(rgb, hue, width):
    h, s, v = livery.rgb_to_hsv(rgb)
    dist = np.abs((h - hue + 180.0) % 360.0 - 180.0)
    mask = (1.0 - livery.smooth(width, width + 6.0, dist)) * livery.smooth(0.4, 0.6, s) * livery.smooth(0.45, 0.7, v)
    return rgb * mask[..., None]


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("colour")
    ap.add_argument("out")
    ap.add_argument("--hue", type=float, default=182.0)
    ap.add_argument("--width", type=float, default=20.0)
    a = ap.parse_args()
    rgb = np.asarray(Image.open(a.colour).convert("RGB")).astype(np.float32) / 255.0
    lit = emission(rgb, a.hue, a.width)
    Image.fromarray((np.clip(lit, 0, 1) * 255.0 + 0.5).astype(np.uint8)).save(a.out)
    print("lit share of texture: %.2f%%" % (100.0 * (lit.max(-1) > 0.2).mean()))
