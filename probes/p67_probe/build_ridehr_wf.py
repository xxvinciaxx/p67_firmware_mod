#!/usr/bin/env python3
"""打包小米手环 10 Pro 一键骑行表盘 (.bin) 并与 ridehr 打包为多文件 zip"""
import argparse
import json
import tomllib
import tarfile
import struct
import zipfile
from pathlib import Path

MAGIC = 0x1234A55A
VERSION = (1 << 16) | (0 << 8) | 0
PAIR_OFF = 0xA8
BASE_OFF = 0x148
SCRIPT_OFF = 0x158
DEF_SIZE = 16


def _u32(v: int) -> bytes:
    return struct.pack("<I", v & 0xFFFFFFFF)


def _u16(v: int) -> bytes:
    return struct.pack("<H", v & 0xFFFF)


def _pad(data: bytes, n: int) -> bytes:
    return data[:n].ljust(n, b"\0")


def _def(index: int, typ: int, offset: int, length: int) -> bytes:
    b = bytearray(DEF_SIZE)
    b[0:2] = _u16(index)
    b[3] = typ
    b[8:12] = _u32(offset)
    b[12:16] = _u32(length)
    return bytes(b)


def main() -> None:
    inter = Path(__file__).resolve().parent
    root = inter.parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--module", type=Path, required=True)
    parser.add_argument("--output", type=Path, default=root / "canopus/modules/ridehr/build/suite")
    args = parser.parse_args()
    out_dir = args.output
    with tarfile.open(args.module) as pkg:
        manifest = json.load(pkg.extractfile("manifest.json"))
    version = tomllib.loads((root / "canopus/modules/ridehr/Canopus.toml").read_text())["module"]["version"]
    target = "xiaomi-band-10-pro-3.101.048"
    legacy = tomllib.loads((root / "canopus/targets" / target / "target.toml").read_text())
    if (manifest["module_id"] != "ridehr" or manifest["version"] != version or
            len(manifest["artifacts"]) != 1 or manifest["artifacts"][0]["target_id"] != target or
            manifest["artifacts"][0]["firmware_sha256"] != legacy["firmware_sha256"] or
            manifest["target_pack_revision"] != legacy["revision"]):
        raise ValueError("Expected the current RideHR module for the legacy .048 supervisor")
    out_dir.mkdir(parents=True, exist_ok=True)

    ref = (inter / "ref.bin").read_bytes()
    pairs_ref = [struct.unpack_from("<II", ref, PAIR_OFF + i * 8) for i in range(11)]
    _, script_off_ref = pairs_ref[6]
    preview_off_ref = struct.unpack_from("<I", ref, 0x20)[0]
    first_blk_off_ref = struct.unpack_from("<I", ref, script_off_ref + 8)[0]
    preview = ref[preview_off_ref:first_blk_off_ref]

    lua_path = inter / "ridehr_wf_main.lua"
    lua_bytes = lua_path.read_bytes()
    entries = [(b"_lua/xiaomi-band-10-pro/main.lua", lua_bytes)]

    n = len(entries)
    props_off = SCRIPT_OFF + n * DEF_SIZE
    preview_off = props_off + DEF_SIZE
    cursor = preview_off + len(preview)

    blocks = []
    for name, data in entries:
        block = _u32(len(data) | (len(name) << 24)) + b"\0" * 16 + name + data
        blocks.append((name, block, cursor))
        cursor += len(block)

    buf = bytearray(cursor)
    struct.pack_into("<II", buf, 0, MAGIC, VERSION)
    struct.pack_into("<I", buf, 0x10, 0x00000800)
    struct.pack_into("<I", buf, 0x14, 0x00010000)
    struct.pack_into("<H", buf, 0x1C, 1)
    struct.pack_into("<H", buf, 0x1E, 0)
    struct.pack_into("<I", buf, 0x20, preview_off)
    buf[0x28:0x34] = _pad(b"979820261231", 12)
    title = "一键骑行表盘".encode("utf-8")
    buf[0x68:0xA4] = _pad(title, 60)
    buf[0x100:0x148] = _pad(title, 72)

    pairs = [
        (0x80000000, preview_off),
        (1, BASE_OFF),
        (0, SCRIPT_OFF),
        (0, SCRIPT_OFF),
        (0, SCRIPT_OFF),
        (0, SCRIPT_OFF),
        (n, SCRIPT_OFF),
        (0, props_off),
        (0, props_off),
        (0, props_off),
        (0, props_off),
    ]
    for i, (cnt, off) in enumerate(pairs):
        struct.pack_into("<II", buf, PAIR_OFF + i * 8, cnt, off)

    buf[BASE_OFF : BASE_OFF + DEF_SIZE] = _def(0, 0, props_off, DEF_SIZE)
    for i, (_, block, off) in enumerate(blocks):
        buf[SCRIPT_OFF + i * DEF_SIZE : SCRIPT_OFF + (i + 1) * DEF_SIZE] = _def(i, 5, off, len(block))

    struct.pack_into("<H", buf, props_off, 0)
    buf[props_off + 2] = 0
    buf[props_off + 3] = 5

    buf[preview_off : preview_off + len(preview)] = preview
    for _, block, off in blocks:
        buf[off : off + len(block)] = block

    out_bin = out_dir / "p67_048_ridehr_wf.bin"
    out_bin.write_bytes(buf)

    out_zip = out_dir / f"p67_048_ridehr-{version}-legacy.zip"
    with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.write(args.module, arcname=f"ridehr-{version}.canopus")
        zf.write(out_bin, arcname=out_bin.name)
        zf.write(inter / "ridehr_suite_README.txt", arcname="README.txt")

    w, h = struct.unpack_from("<HH", buf, preview_off + 4)
    print(json.dumps({
        "out_bin": str(out_bin),
        "bin_size": len(buf),
        "magic": hex(struct.unpack_from("<I", buf, 0)[0]),
        "preview": [w, h],
        "lua_len": len(lua_bytes),
        "canopus_size": args.module.stat().st_size,
        "out_zip": str(out_zip),
        "zip_size": out_zip.stat().st_size,
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
