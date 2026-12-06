"""Write a game-sized GLB: 2K JPEG textures, and optionally another colour map
and an emission map.

    python3 tools/art/pack_glb.py IN.glb OUT.glb [--colour TEXTURE] [--emission TEXTURE] [--glow 3.0] [--size 2048]

IN.glb is a single-material model whose mesh has already been reduced.
--colour replaces the base colour map. --emission adds a map of the parts that
give off light; --glow is how strongly they do. The textures are written as
files beside OUT.glb, which only names them: see split_textures.py.
"""
import argparse, io, json, os, struct, sys
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from split_textures import split

Image.MAX_IMAGE_PIXELS = None


def _jpeg(img, size, quality, subsampling):
    buf = io.BytesIO()
    img.convert("RGB").resize((size, size), Image.LANCZOS).save(buf, "JPEG", quality=quality, subsampling=subsampling)
    return buf.getvalue()


def pack(src, out, colour=None, emission=None, glow=3.0, size=2048):
    f = open(src, "rb"); f.read(12)
    clen, _ = struct.unpack("<II", f.read(8)); j = json.loads(f.read(clen))
    blen, _ = struct.unpack("<II", f.read(8)); blob = f.read(blen)
    mat = j["materials"][0]; pbr = mat["pbrMetallicRoughness"]
    role = {
        j["textures"][pbr["baseColorTexture"]["index"]]["source"]: "base",
        j["textures"][pbr["metallicRoughnessTexture"]["index"]]["source"]: "mr",
        j["textures"][mat["normalTexture"]["index"]]["source"]: "normal",
    }
    image_views = {im["bufferView"]: i for i, im in enumerate(j["images"])}
    chunks = []
    for vi, bv in enumerate(j["bufferViews"]):
        data = blob[bv.get("byteOffset", 0): bv.get("byteOffset", 0) + bv["byteLength"]]
        if vi in image_views:
            idx = image_views[vi]
            kind = role.get(idx, "other")   # an emission map the model came with, say
            swap = colour is not None and kind == "base"
            img = Image.open(colour if swap else io.BytesIO(data))
            # Normal maps get gentler compression: blocking there shows as dents.
            data = _jpeg(img, size, 95, 0) if kind == "normal" else _jpeg(img, size, 90, 2)
            j["images"][idx]["mimeType"] = "image/jpeg"
        chunks.append(data)

    if emission is not None:
        j["bufferViews"].append({"buffer": 0})
        chunks.append(_jpeg(Image.open(emission), size, 90, 2))
        j["images"].append({"bufferView": len(j["bufferViews"]) - 1, "mimeType": "image/jpeg"})
        j["textures"].append({"source": len(j["images"]) - 1})
        mat["emissiveTexture"] = {"index": len(j["textures"]) - 1}
        mat["emissiveFactor"] = [1.0, 1.0, 1.0]
        mat.setdefault("extensions", {})["KHR_materials_emissive_strength"] = {"emissiveStrength": glow}
        used = j.setdefault("extensionsUsed", [])
        if "KHR_materials_emissive_strength" not in used:
            used.append("KHR_materials_emissive_strength")

    out_blob = bytearray()
    for bv, data in zip(j["bufferViews"], chunks):
        while len(out_blob) % 4:
            out_blob.append(0)
        bv["byteOffset"] = len(out_blob); bv["byteLength"] = len(data)
        out_blob += data
    while len(out_blob) % 4:
        out_blob.append(0)
    j["buffers"] = [{"byteLength": len(out_blob)}]
    j["asset"]["generator"] = "meshy + local reduction"
    js = json.dumps(j, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    with open(out, "wb") as o:
        o.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(out_blob)))
        o.write(struct.pack("<II", len(js), 0x4E4F534A)); o.write(js)
        o.write(struct.pack("<II", len(out_blob), 0x004E4942)); o.write(out_blob)
    split(out)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("out")
    ap.add_argument("--colour")
    ap.add_argument("--emission")
    ap.add_argument("--glow", type=float, default=3.0)
    ap.add_argument("--size", type=int, default=2048, help="texture width and height")
    a = ap.parse_args()
    pack(a.src, a.out, a.colour, a.emission, a.glow, a.size)
