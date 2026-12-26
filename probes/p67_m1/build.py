"""Build the p67 .060 diagnostic watchfaces with Python 3.11+."""
import hashlib
from pathlib import Path
import struct
import sys
import tempfile
import tomllib

if __package__:
    from .replay import records
else:
    from replay import records

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PACKER = HERE.parent / "p67_probe"
sys.path.insert(0, str(PACKER))
import p67_pack as pack

TARGET = ROOT / "canopus/ports/xiaomi-band-10-pro-4.103.060/target.toml"
OUTPUT = ROOT / "watchfaces/built/p67_060_m1_preflight.bin"
ABI_OUTPUT = OUTPUT.with_name("p67_060_m1_abi.bin")
FILES_OUTPUT = OUTPUT.with_name("p67_060_m1_files.bin")
REPLAY_OUTPUT = OUTPUT.with_name("p67_060_m1_replay.bin")
PACKAGE_OUTPUT = OUTPUT.with_name("p67_060_m1_package.bin")
LOADLIB_OUTPUT = OUTPUT.with_name("p67_060_m1_loadlib.bin")
PRELOAD_OUTPUT = OUTPUT.with_name("p67_060_m1_preload.bin")
TIMING_OUTPUT = OUTPUT.with_name("p67_060_m1_lvgl_timing.bin")
ENTRY = "_lua/xiaomi-band-10-pro/main.lua"
SAMPLE = ENTRY.removesuffix("main.lua") + "sample.bin"
# Mirror the SDK's p67.probe record with its descriptor cleared. Data only.
FRAME = struct.pack("<4sI32s", b"CMR1", 0, b"p67.probe")
PLAIN = SAMPLE.removesuffix("sample.bin") + "plain.bin"
FACES = {
    "timing": (TIMING_OUTPUT, "979826040608", "Canopus Timing", "lvgl_timing.lua", {}),
    "preload": (PRELOAD_OUTPUT, "979826040607", "Canopus Libs", "preload.lua", {}),
    "loadlib": (LOADLIB_OUTPUT, "979826040606", "Canopus Link", "loadlib.lua", {}),
    "package": (PACKAGE_OUTPUT, "979826040605", "Canopus Lua", "package.lua", {}),
    "replay": (REPLAY_OUTPUT, "979826040604", "Canopus Replay", "replay.lua", {}),
    "preflight": (OUTPUT, "979826040601", "Canopus M1", "main.lua", {}),
    "abi": (ABI_OUTPUT, "979826040602", "Canopus ABI", "abi.lua", {SAMPLE: FRAME}),
    "files": (FILES_OUTPUT, "979826040603", "Canopus Files", "files.lua",
              {SAMPLE: FRAME, PLAIN: b"0123456789" * 4}),
}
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


def contents(path):
    raw = path.read_bytes()
    count, table = struct.unpack_from("<II", raw, pack.PAIR_OFF + 6 * 8)
    result = {}
    start = struct.unpack_from("<I", raw, 0x20)[0]
    image = preview()
    if not raw.startswith(image, start):
        raise ValueError("Unexpected preview data")
    cursor = start + len(image)
    for index in range(count):
        offset, length = struct.unpack_from("<II", raw, table + index * pack.DEF_SIZE + 8)
        block = pack.read_block(raw, offset)
        if offset != cursor or length != block["length"] or block["name"] in result:
            raise ValueError("Invalid watchface resource table")
        result[block["name"]] = block["data"]
        cursor += length
    if cursor != len(raw):
        raise ValueError("Unexpected trailing or missing bytes")
    return result


def build(out, variant="preflight"):
    _, face_id, name, script_name, assets = FACES[variant]
    target = tomllib.loads(TARGET.read_text())
    script = (HERE / script_name).read_text()
    for key in ("firmware_version", "firmware_build"):
        script = script.replace("@" + key + "@", target[key])
    if variant == "replay":
        script = script.replace("@target_id@", target["target_id"])
        for label, data in records(target["target_id"]).items():
            # Fixed-width Lua decimal escapes preserve embedded zeroes and signed fields.
            literal = "".join(f"\\{byte:03d}" for byte in data)
            token = f"@{label}@"
            if script.count(token) != 1:
                raise ValueError(f"Expected one {label} literal")
            script = script.replace(token, literal)
    resources = {ENTRY: script.encode(), **assets}
    with tempfile.TemporaryDirectory() as tmp:
        image = Path(tmp, "preview.bin")
        image.write_bytes(preview())
        files = []
        for key, data in resources.items():
            source = Path(tmp, Path(key).name)
            source.write_bytes(data)
            files.append(dict(name=key, path=source))
        pack.build(dict(id=face_id, version=VERSION, name=name, styleName=name,
                        preview=image, files=files), out)
    info = pack.inspect(out)
    actual = contents(out)
    if (info["magic"] != pack.MAGIC or info["version"] != VERSION or info["name"] != name
            or info["id"] != face_id.encode() or info["preview"] != (336, 480)
            or list(actual) != list(resources) or actual != resources):
        raise ValueError("Diagnostic package failed readback")
    return actual[ENTRY]


if __name__ == "__main__":
    for key, (output, *_) in FACES.items():
        build(output, key)
        print(hashlib.sha256(output.read_bytes()).hexdigest(), output)
