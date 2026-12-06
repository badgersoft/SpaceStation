"""Write a game-sized GLB: 2K JPEG textures and, optionally, another colour map.

    python3 tools/art/pack_glb.py IN.glb OUT.glb [COLOUR_TEXTURE]

IN.glb is a single-material model whose mesh has already been reduced.
COLOUR_TEXTURE, if given, replaces the base colour map.
"""
import io, json, struct, sys
from PIL import Image

Image.MAX_IMAGE_PIXELS = None


def pack(src, out, base_path=None, size=2048):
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
            swap = base_path is not None and role[idx] == "base"
            img = Image.open(base_path if swap else io.BytesIO(data)).convert("RGB")
            img = img.resize((size, size), Image.LANCZOS)
            buf = io.BytesIO()
            img.save(buf, "JPEG", quality=95 if role[idx] == "normal" else 90, subsampling=0 if role[idx] == "normal" else 2)
            data = buf.getvalue()
            j["images"][idx]["mimeType"] = "image/jpeg"
        chunks.append(data)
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


if __name__ == "__main__":
    pack(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
