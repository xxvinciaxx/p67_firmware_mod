#!/usr/bin/env python3
"""打包小米手环 10 Pro 一键骑行表盘 (.bin) 并与 ridehr v1.1.0 打包为多文件 zip"""
import json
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
    root = Path("/working_dir/c_dba44d4b9df420f2")
    inter = root / "artifacts/file_generation/ttl=63d/intermediate/p67_probe"
    out_dir = root / "artifacts/file_generation/ttl=63d/output"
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

    canopus_mod = root / "Canopus/modules/ridehr/dist/ridehr-1.1.0.canopus"
    assert canopus_mod.exists(), f"Missing {canopus_mod}"

    readme_txt = (
        "小米手环 10 Pro (3.101.048) 一键骑行表盘 + ridehr v1.1.0 套件\n"
        "=============================================================\n\n"
        "包含文件：\n"
        "1. ridehr-1.1.0.canopus\n"
        "   - 在 v1.0.4 稳定版基础上新增 /dev/ridehr 字符设备接口\n"
        "   - 支持从表盘直接触发：'1' 一键广播+户外骑行、'2' 仅开广播、'0' 关广播、'4' 广播+运动列表\n"
        "   - 保留 Canopus Manager 内原有界面，两种入口均可正常使用\n\n"
        "2. p67_048_ridehr_wf.bin\n"
        "   - 小米手环 10 Pro (336x480) 日用表盘，带时间/日期、Canopus 就绪指示灯与一键骑行按钮\n"
        "   - 零 Flash 修改，纯通过 /dev/ridehr 调用 ridehr 模块\n\n"
        "安装步骤：\n"
        "1. 先在 AstroBox 的 Canopus 中升级安装 ridehr-1.1.0.canopus（如手环重启过，请先启动 Canopus）。\n"
        "2. 通过 AstroBox 安装表盘 p67_048_ridehr_wf.bin 并切换到该表盘。\n"
        "3. 表盘顶部显示「● ridehr 已就绪」后，直接点击绿色「一键户外骑行」按钮即可。\n"
    )
    readme_path = inter / "ridehr_suite_README.txt"
    readme_path.write_text(readme_txt, encoding="utf-8")

    out_zip = out_dir / "p67_048_ridehr_suite.zip"
    with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.write(canopus_mod, arcname="ridehr-1.1.0.canopus")
        zf.write(out_bin, arcname="p67_048_ridehr_wf.bin")
        zf.write(readme_path, arcname="README.txt")

    w, h = struct.unpack_from("<HH", buf, preview_off + 4)
    print(json.dumps({
        "out_bin": str(out_bin),
        "bin_size": len(buf),
        "magic": hex(struct.unpack_from("<I", buf, 0)[0]),
        "preview": [w, h],
        "lua_len": len(lua_bytes),
        "canopus_size": canopus_mod.stat().st_size,
        "out_zip": str(out_zip),
        "zip_size": out_zip.stat().st_size,
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
