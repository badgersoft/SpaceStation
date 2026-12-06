"""Move a GLB's textures out into files beside it, so each is stored once.

    python3 tools/art/split_textures.py IN.glb [OUT.glb]

Godot unpacks the textures inside a GLB into files next to it, and a project
that keeps both keeps every texture twice. After this the GLB holds only the
mesh and names its textures by file. A texture already lying beside OUT.glb
with the same bytes is reused under the name it has; a new one is called
OUT_<name or number>.<ext>, as Godot would have called it. Without OUT.glb the
model is rewritten in place.
"""
import json, os, struct, sys

EXT = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}


def read(path):
    with open(path, "rb") as f:
        f.read(12)
        size, _ = struct.unpack("<II", f.read(8)); doc = json.loads(f.read(size))
        head = f.read(8)
        blob = f.read(struct.unpack("<II", head)[0]) if head else b""
    return doc, blob


def write(path, doc, chunks):
    """chunks: the bytes of each buffer view, in order."""
    blob = bytearray()
    for view, data in zip(doc["bufferViews"], chunks):
        blob += b"\0" * (-len(blob) % 4)
        view["byteOffset"] = len(blob); view["byteLength"] = len(data)
        blob += data
    blob += b"\0" * (-len(blob) % 4)
    doc["buffers"] = [{"byteLength": len(blob)}]
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as o:
        o.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(text) + 8 + len(blob)))
        o.write(struct.pack("<II", len(text), 0x4E4F534A)); o.write(text)
        o.write(struct.pack("<II", len(blob), 0x004E4942)); o.write(blob)


def split(src, out=None):
    out = out or src
    doc, blob = read(src)
    folder = os.path.dirname(os.path.abspath(out))
    stem = os.path.splitext(os.path.basename(out))[0]
    beside = {}
    for name in sorted(os.listdir(folder)):
        if name.startswith(stem + "_") and name.rsplit(".", 1)[-1] in EXT.values():
            with open(os.path.join(folder, name), "rb") as f:
                beside[f.read()] = name

    views = doc["bufferViews"]
    data = [blob[v.get("byteOffset", 0): v.get("byteOffset", 0) + v["byteLength"]] for v in views]
    moved = set()
    for i, image in enumerate(doc.get("images", [])):
        if "bufferView" not in image:
            continue
        view = image.pop("bufferView")
        name = beside.get(data[view])
        if name is None:
            name = "%s_%s.%s" % (stem, image.get("name", i), EXT[image.pop("mimeType")])
            with open(os.path.join(folder, name), "wb") as f:
                f.write(data[view])
        image.pop("mimeType", None)
        image["uri"] = name
        moved.add(view)

    # Drop the emptied buffer views and renumber the rest.
    number = {}
    for i in range(len(views)):
        if i not in moved:
            number[i] = len(number)
    for accessor in doc.get("accessors", []):
        if "bufferView" in accessor:
            accessor["bufferView"] = number[accessor["bufferView"]]
    doc["bufferViews"] = [v for i, v in enumerate(views) if i not in moved]
    write(out, doc, [d for i, d in enumerate(data) if i not in moved])
    return sorted(image["uri"] for image in doc.get("images", []))


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    for name in split(*sys.argv[1:]):
        print(name)
