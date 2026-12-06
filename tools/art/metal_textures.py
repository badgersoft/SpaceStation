"""Paint the station's metal: tiling colour, normal and surface maps.

    python3 tools/art/metal_textures.py [OUT_DIR]

Writes NAME_albedo.png, NAME_normal.png and NAME_orm.png for each of the
station's surfaces (wall, floor, ceiling, trim) into OUT_DIR, by default
assets/station/materials. The orm map holds occlusion in red, roughness in
green and metalness in blue. Everything tiles, and the same seed gives the
same pixels, so the textures can be regenerated instead of hand-edited.
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter


def rng(seed):
    return np.random.default_rng(seed)


def blur(a, sx, sy=None):
    """Gaussian blur that wraps round the edges, so the result still tiles."""
    sy = sx if sy is None else sy
    fy = np.fft.fftfreq(a.shape[0])[:, None]
    fx = np.fft.fftfreq(a.shape[1])[None, :]
    g = np.exp(-2.0 * np.pi ** 2 * ((sx * fx) ** 2 + (sy * fy) ** 2))
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g))


def unit(a):
    a = a - a.min()
    return a / max(float(a.max()), 1e-9)


def noise(n, seed, sx, sy=None):
    return unit(blur(rng(seed).standard_normal((n, n)), sx, sy))


def cloud(n, seed):
    """Blotchy noise at several sizes: grime, wear, discolouration."""
    return unit(sum(w * noise(n, seed + i, s) for i, (s, w) in enumerate([(90, 0.5), (30, 0.25), (10, 0.15), (3, 0.1)])))


def smooth(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def cuts(fractions, n):
    edges = np.round(np.cumsum([0.0] + list(fractions)) / sum(fractions) * n).astype(int)
    return list(zip(edges[:-1], edges[1:]))


def lay_panels(n, rows):
    """rows is a list of (height share, [width shares]). Returns each pixel's
    distance to the edge of its own panel, its panel number, and the panels."""
    dist = np.zeros((n, n))
    which = np.zeros((n, n), dtype=int)
    rects = []
    yy, xx = np.mgrid[0:n, 0:n]
    for (y0, y1), (_, widths) in zip(cuts([r[0] for r in rows], n), rows):
        for x0, x1 in cuts(widths, n):
            m = (slice(y0, y1), slice(x0, x1))
            dist[m] = np.minimum(np.minimum(xx[m] - x0, x1 - 1 - xx[m]), np.minimum(yy[m] - y0, y1 - 1 - yy[m]))
            which[m] = len(rects)
            rects.append((x0, y0, x1, y1))
    return dist, which, rects


def disc(n, cx, cy, r):
    yy, xx = np.mgrid[0:n, 0:n]
    return 1.0 - smooth(r - 1.5, r + 1.5, np.hypot(xx - cx, yy - cy))


def scratches(n, seed, count, long):
    r = rng(seed)
    img = Image.new("L", (n, n), 0)
    draw = ImageDraw.Draw(img)
    for _ in range(count):
        length = r.uniform(long * 0.2, long)
        angle = r.normal(0.0, 0.5) + (np.pi / 2 if r.random() < 0.3 else 0.0)
        x, y = r.uniform(long, n - long, 2)
        draw.line([x, y, x + np.cos(angle) * length, y + np.sin(angle) * length], fill=int(r.uniform(90, 255)), width=1)
    return np.asarray(img.filter(ImageFilter.GaussianBlur(0.6))).astype(np.float64) / 255.0


def checker_plate(n, cell):
    """Raised lozenges, each at right angles to its neighbours: tread plate."""
    yy, xx = np.mgrid[0:n, 0:n]
    lx = (xx % cell) / cell - 0.5
    ly = (yy % cell) / cell - 0.5
    flip = ((xx // cell + yy // cell) % 2) * 2.0 - 1.0
    u = (lx + ly * flip) * 0.7071
    v = (lx - ly * flip) * 0.7071
    return 1.0 - smooth(0.7, 1.15, np.hypot(u / 0.44, v / 0.11))


def normal_map(height, strength):
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5 * strength
    # Green points up the image, as Godot expects.
    v = np.stack([-dx, dy, np.ones_like(height)], -1)
    v /= np.linalg.norm(v, axis=-1, keepdims=True)
    return v * 0.5 + 0.5


def save(out, name, albedo, height, strength, occlusion, roughness, metal):
    def png(a, path):
        Image.fromarray((np.clip(a, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)).save(path, optimize=True)
    png(albedo, os.path.join(out, name + "_albedo.png"))
    png(normal_map(height, strength), os.path.join(out, name + "_normal.png"))
    png(np.stack([occlusion, roughness, metal], -1), os.path.join(out, name + "_orm.png"))
    print("%-8s %dx%d" % (name, albedo.shape[1], albedo.shape[0]))


def plated(n, seed, rows, colour, fittings, bevel=5.0, bolt_inset=18, tone=0.07, brush=(70.0, 0.7), dirt=1.0):
    """A surface made of bolted panels. fittings maps a panel number to
    "vent", "hatch" or "ribs"; every other panel is plain."""
    r = rng(seed)
    dist, which, rects = lay_panels(n, rows)
    height = smooth(0.0, bevel, dist)
    dark = np.zeros((n, n))      # openings: slots and gaps with no metal in them
    yy, xx = np.mgrid[0:n, 0:n]

    for i, (x0, y0, x1, y1) in enumerate(rects):
        w, h = x1 - x0, y1 - y0
        inside = (which == i)
        kind = fittings.get(i, "")
        if min(w, h) > bolt_inset * 4:
            for bx in (x0 + bolt_inset, x1 - bolt_inset):
                for by in (y0 + bolt_inset, y1 - bolt_inset):
                    height += 0.45 * disc(n, bx, by, 5.0)
        if kind == "vent":
            band = inside & (xx > x0 + w * 0.18) & (xx < x1 - w * 0.18) & (yy > y0 + h * 0.25) & (yy < y1 - h * 0.25)
            slots = band & (((yy - y0) % 16) < 6)
            cut = blur(slots.astype(float), 1.0)
            height -= 0.9 * cut
            dark = np.maximum(dark, cut)
        elif kind == "hatch":
            mx, my = w * 0.2, h * 0.2
            edge = np.minimum(np.minimum(xx - (x0 + mx), (x1 - mx) - xx), np.minimum(yy - (y0 + my), (y1 - my) - yy))
            groove = np.exp(-(edge / 2.2) ** 2) * inside
            height -= 0.7 * groove
            dark = np.maximum(dark, groove * 0.7)
            height += 0.12 * smooth(0.0, 4.0, edge) * inside
        elif kind == "ribs":
            band = inside & (dist > bevel * 3)
            height += 0.3 * (0.5 + 0.5 * np.cos((xx - x0) * 2.0 * np.pi / 28.0)) * blur(band.astype(float), 3.0)

    brushed = noise(n, seed + 11, brush[0], brush[1]) - 0.5
    grime = cloud(n, seed + 20) * dirt
    seam = np.exp(-dist / 5.0)
    rub = np.exp(-((dist - 6.0) / 3.0) ** 2) * smooth(0.45, 0.7, cloud(n, seed + 30))
    drips = smooth(0.62, 0.9, noise(n, seed + 40, 1.6, 46.0)) * smooth(0.3, 0.8, grime)
    marks = scratches(n, seed + 50, 46, n * 0.12)
    tones = r.uniform(-tone, tone, len(rects))[which]

    shade = (1.0 + tones) * (1.0 + 0.16 * brushed) * (1.0 - 0.22 * grime ** 2) * (1.0 - 0.5 * seam) * (1.0 - 0.14 * drips)
    shade = shade + 0.10 * rub + 0.14 * marks
    shade = shade * (1.0 - 0.85 * dark)
    albedo = np.asarray(colour)[None, None, :] * shade[..., None]
    # Grime is warm and wear is cold: a little colour, so it does not read as grey card.
    albedo += (np.asarray([0.035, 0.02, -0.01]) * (grime ** 2 + 0.6 * drips)[..., None]) * (1.0 - dark[..., None])

    height = height + 0.05 * brushed - 0.06 * marks
    occlusion = np.clip(1.0 - 0.55 * seam - 0.6 * dark, 0.0, 1.0)
    roughness = np.clip(0.42 + 0.22 * brushed + 0.28 * grime ** 2 + 0.3 * seam + 0.18 * drips - 0.16 * rub - 0.12 * marks + 0.4 * dark, 0.05, 1.0)
    metal = np.clip(0.95 - 0.35 * grime ** 2 - 0.45 * seam - 0.9 * dark, 0.0, 1.0)
    return albedo, height, occlusion, roughness, metal


def wall(out):
    n = 1024
    rows = [
        (0.36, [0.5, 0.5]),            # upper panels
        (0.06, [1.0]),                 # a rail
        (0.40, [0.3, 0.4, 0.3]),       # main panels
        (0.18, [0.62, 0.38]),          # skirting, with a vent in it
    ]
    albedo, height, occ, rough, metal = plated(n, 7, rows, (0.50, 0.53, 0.58), {1: "hatch", 4: "ribs", 7: "vent"})
    save(out, "wall", albedo, height, 5.0, occ, rough, metal)


def floor(out):
    n = 1024
    rows = [(0.5, [0.5, 0.5]), (0.5, [0.5, 0.5])]
    albedo, height, occ, rough, metal = plated(n, 19, rows, (0.30, 0.315, 0.35), {}, bevel=4.0, bolt_inset=22, tone=0.05, brush=(40.0, 40.0), dirt=0.6)
    _, which, _ = lay_panels(n, rows)
    tread = checker_plate(n, 32) * blur(((which == 0) | (which == 3)).astype(float), 6.0) ** 4
    worn = smooth(0.35, 0.75, cloud(n, 77))
    albedo = albedo * (1.0 + 0.22 * tread * worn)[..., None]
    height = height + 0.5 * tread
    rough = np.clip(rough - 0.12 - 0.15 * tread * worn, 0.05, 1.0)
    save(out, "floor", albedo, height, 4.0, occ, rough, metal)


def ceiling(out):
    n = 512
    rows = [(0.42, [1.0]), (0.16, [0.5, 0.5]), (0.42, [1.0])]
    albedo, height, occ, rough, metal = plated(n, 31, rows, (0.24, 0.25, 0.28), {0: "ribs", 2: "vent", 3: "ribs"}, bevel=4.0, bolt_inset=14)
    save(out, "ceiling", albedo, height, 5.0, occ, np.clip(rough + 0.15, 0.0, 1.0), metal)


def trim(out):
    """Plain brushed steel for furniture and frames, which come in every size."""
    n = 512
    brushed = noise(n, 43, 80.0, 0.6) - 0.5
    grime = cloud(n, 44)
    marks = scratches(n, 45, 60, n * 0.2)
    shade = (1.0 + 0.2 * brushed) * (1.0 - 0.16 * grime ** 2) + 0.12 * marks
    albedo = np.asarray((0.56, 0.58, 0.62))[None, None, :] * shade[..., None]
    height = 0.08 * brushed - 0.06 * marks
    rough = np.clip(0.36 + 0.3 * brushed + 0.25 * grime ** 2 - 0.1 * marks, 0.05, 1.0)
    metal = np.clip(0.97 - 0.3 * grime ** 2, 0.0, 1.0)
    save(out, "trim", albedo, height, 4.0, np.ones((n, n)), rough, metal)


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "..", "..", "assets", "station", "materials")
    os.makedirs(out_dir, exist_ok=True)
    for make in (wall, floor, ceiling, trim):
        make(out_dir)
