#!/usr/bin/env python3
"""打包 p67 (小米手环 10 Pro) 零风险 Lua 适配探针表盘 (.bin)"""
import struct
import json
from pathlib import Path

MAGIC = 0x1234A55A
VERSION = (1 << 16) | (0 << 8) | 0  # 1.0.0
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
    base = Path("/working_dir/c_dba44d4b9df420f2/artifacts/file_generation/ttl=63d")
    inter = base / "intermediate" / "p67_probe"
    out_dir = base / "output"
    out_dir.mkdir(parents=True, exist_ok=True)

    # 从已验证的 p67 参考容器提取合法的 336x480 预览块
    ref = (inter / "ref.bin").read_bytes()
    pairs_ref = [struct.unpack_from("<II", ref, PAIR_OFF + i * 8) for i in range(11)]
    _, script_off_ref = pairs_ref[6]
    preview_off_ref = struct.unpack_from("<I", ref, 0x20)[0]
    first_blk_off_ref = struct.unpack_from("<I", ref, script_off_ref + 8)[0]
    preview = ref[preview_off_ref:first_blk_off_ref]

    lua_bytes = (inter / "main.lua").read_bytes()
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
    buf[0x28:0x34] = _pad(b"979820261225", 12)
    buf[0x68:0xA4] = _pad("p67 048 探针".encode("utf-8"), 60)
    buf[0x100:0x148] = _pad("p67 048 探针".encode("utf-8"), 72)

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

    out_bin = out_dir / "p67_048_probe.bin"
    out_bin.write_bytes(buf)

    # 同时打一个 zip，防止某些前端不直接支持 .bin 文件芯片展示
    import zipfile
    out_zip = out_dir / "p67_048_probe.zip"
    with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.write(out_bin, arcname="p67_048_probe.bin")
        zf.write(inter / "main.lua", arcname="main.lua")

    # 校验生成的 .bin
    w, h = struct.unpack_from("<HH", buf, preview_off + 4)
    print(json.dumps({
        "out_bin": str(out_bin),
        "out_zip": str(out_zip),
        "size": len(buf),
        "magic": hex(struct.unpack_from("<I", buf, 0)[0]),
        "preview": [w, h],
        "lua_len": len(lua_bytes),
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
