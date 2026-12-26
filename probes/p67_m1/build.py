"""Build the standalone p67 .060 preflight watchface with Python 3.11+."""
import hashlib
from pathlib import Path
import struct
import sys
import tempfile
import tomllib

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PACKER = HERE.parent / "p67_probe"
sys.path.insert(0, str(PACKER))
import p67_pack as pack

TARGET = ROOT / "canopus/ports/xiaomi-band-10-pro-4.103.060/target.toml"
OUTPUT = ROOT / "watchfaces/built/p67_060_m1_preflight.bin"
ENTRY = "_lua/xiaomi-band-10-pro/main.lua"
FACE_ID = "979826040601"
NAME = "Canopus M1"
VERSION = 0x010000


def preview():
    # Only the image block is reused. Exclude every reference resource.
    ref = (PACKER / "ref.bin").read_bytes()
    start = struct.unpack_from("<I", ref, 0x20)[0]
    table = struct.unpack_from("<I", ref, pack.PAIR_OFF + 6 * 8 + 4)[0]
    end = struct.unpack_from("<I", ref, table + 8)[0]
    width, height, size = struct.unpack_from("<HHI", ref, start + 4)
    if (width, height) != (336, 480) or start + 12 + size != end or end > len(ref):
        raise ValueError("Invalid reference preview")
    return ref[start:end]


def build(out):
    target = tomllib.loads(TARGET.read_text())
    script = (HERE / "main.lua").read_text()
    for key in ("firmware_version", "firmware_build"):
        script = script.replace("@" + key + "@", target[key])
    with tempfile.TemporaryDirectory() as tmp:
        image, source = Path(tmp, "preview.bin"), Path(tmp, "main.lua")
        image.write_bytes(preview())
        source.write_text(script, encoding="utf-8")
        pack.build(dict(id=FACE_ID, version=VERSION, name=NAME, styleName=NAME,
                        preview=image, files=[dict(name=ENTRY, path=source)]), out)
    info = pack.inspect(out)
    raw = out.read_bytes()
    block = pack.read_block(raw, struct.unpack_from("<I", raw, pack.SCRIPT_OFF + 8)[0])
    if (info["magic"] != pack.MAGIC or info["version"] != VERSION or info["name"] != NAME
            or info["id"] != FACE_ID.encode() or info["preview"] != (336, 480)
            or len(info["files"]) != 1 or block["name"] != ENTRY
            or block["data"] != script.encode() or block["offset"] + block["length"] != len(raw)):
        raise ValueError("Preflight package failed readback")
    return block["data"]


if __name__ == "__main__":
    build(OUTPUT)
    print(hashlib.sha256(OUTPUT.read_bytes()).hexdigest(), OUTPUT)
