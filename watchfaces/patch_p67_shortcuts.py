#!/usr/bin/env python3
"""Patch official Xiaomi Band 10 Pro (p67) multi-shortcut watchfaces:
Replaces the Compass (0x11870001, app_id=0x18) shortcut with a native-style
circular badge + vibrant green bicycle icon ("Ride HR / 一键骑行 / 一鍵騎行")
and promotes it to the default slot in every style.

Works together with Canopus module ridehr v1.2.0 (RAM hook on router[2]).
"""
import json
import math
import struct
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, "/working_dir/c_dba44d4b9df420f2/o65m_repo/scripts")
from patch_watchface_cycling_hr import WF_MAGIC, rle_compress, rle_decompress

COMPASS_JUMP = 0x11870001
COMPASS_STR_UID = 0x0600001B


def _dist_seg(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    dx, dy = bx - ax, by - ay
    d2 = dx * dx + dy * dy
    if d2 <= 1e-12:
        return math.hypot(px - ax, py - ay)
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / d2))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def _cov(dist: float, half_w: float, aa: float = 0.016) -> float:
    if dist <= half_w - aa:
        return 1.0
    if dist >= half_w + aa:
        return 0.0
    return (half_w + aa - dist) / (2.0 * aa)


def _bicycle_cov(u: float, v: float) -> float:
    """Normalized [0,1]x[0,1] anti-aliased bicycle glyph coverage."""
    # Rear & front wheels
    rw_c = (0.28, 0.65)
    fw_c = (0.72, 0.65)
    wr = 0.145
    wt = 0.030

    d_rw = abs(math.hypot(u - rw_c[0], v - rw_c[1]) - wr)
    d_fw = abs(math.hypot(u - fw_c[0], v - fw_c[1]) - wr)
    cov = max(_cov(d_rw, wt), _cov(d_fw, wt))

    # Frame points
    bb = (0.47, 0.65)       # bottom bracket
    seat_top = (0.41, 0.42) # seat tube top
    head_top = (0.64, 0.40) # head tube top
    bar_end = (0.72, 0.37)  # handlebar

    st = 0.025
    segs = [
        (rw_c, bb),
        (rw_c, seat_top),
        (bb, seat_top),
        (seat_top, head_top),
        (bb, head_top),
        (head_top, fw_c),
        ((0.35, 0.39), (0.47, 0.39)),  # saddle
        (head_top, (0.62, 0.35)),      # stem
        ((0.62, 0.35), bar_end),       # handlebar
    ]
    for a, b in segs:
        cov = max(cov, _cov(_dist_seg(u, v, a[0], a[1], b[0], b[1]), st))

    # Wheel hubs
    cov = max(cov, _cov(math.hypot(u - rw_c[0], v - rw_c[1]), 0.032))
    cov = max(cov, _cov(math.hypot(u - fw_c[0], v - fw_c[1]), 0.032))
    return cov


def encode_badge_bicycle_i8_rle(w: int, h: int) -> bytes:
    """Encode a native-style dark circular badge + vibrant cycling-green bicycle
    into Xiaomi Vela cf=0x10 fl=0x04 (I8 RLE) format."""
    # Palette design (256 BGRA entries):
    #   0: transparent (0,0,0,0)
    #   1..127: dark circular badge edge anti-aliasing (#2E2E32, alpha 2..255)
    #   128..255: blend from badge (#2E2E32, a=255) to cycling green (#22C55E, a=255)
    bg_r, bg_g, bg_b = 46, 46, 50
    fg_r, fg_g, fg_b = 34, 197, 94

    pal = bytearray(1024)
    # idx 0 = transparent
    for idx in range(1, 128):
        a = int(round((idx / 127.0) * 255.0))
        struct.pack_into("<BBBB", pal, idx * 4, bg_b, bg_g, bg_r, a)
    for idx in range(128, 256):
        t = (idx - 128) / 127.0
        r = int(round(bg_r + (fg_r - bg_r) * t))
        g = int(round(bg_g + (fg_g - bg_g) * t))
        b = int(round(bg_b + (fg_b - bg_b) * t))
        struct.pack_into("<BBBB", pal, idx * 4, b, g, r, 255)

    cx = (w - 1) / 2.0
    cy = (h - 1) / 2.0
    rad = min(w, h) * 0.455
    scale = min(w, h) * 0.84

    pixels = bytearray(w * h)
    for y in range(h):
        for x in range(w):
            dist_c = math.hypot(x - cx, y - cy)
            # Outer circular badge AA (1.5 px feather)
            if dist_c >= rad + 1.0:
                pixels[y * w + x] = 0
                continue
            elif dist_c > rad - 1.0:
                a_frac = (rad + 1.0 - dist_c) / 2.0
                idx = max(1, min(127, int(round(a_frac * 127.0))))
                pixels[y * w + x] = idx
                continue

            # Inside badge: compute bicycle glyph coverage
            u = (x - cx) / scale + 0.5
            v = (y - cy) / scale + 0.5
            gcov = _bicycle_cov(u, v) if (0.0 <= u <= 1.0 and 0.0 <= v <= 1.0) else 0.0
            if gcov <= 0.001:
                pixels[y * w + x] = 128  # solid badge
            else:
                pixels[y * w + x] = 128 + min(127, int(round(gcov * 127.0)))

    raw = bytes(pal) + bytes(pixels)
    rle_payload = rle_compress(raw)
    assert rle_decompress(rle_payload) == raw
    hdr = struct.pack("<BBHHHI", 0x10, 0x04, 0, w, h, len(rle_payload))
    return hdr + rle_payload


def make_multilang_str(en: str, zh_cn: str, zh_tw: str) -> bytes:
    """Build Xiaomi Vela sec[6] multi-language string blob (matches 0x0600001b format)."""
    eb = en.encode("utf-8")
    cb = zh_cn.encode("utf-8")
    tb = zh_tw.encode("utf-8")
    return struct.pack("<IIIII", 7, 0, len(eb), len(cb), len(tb)) + eb + cb + tb


def align4(buf: bytearray) -> None:
    rem = len(buf) & 3
    if rem:
        buf.extend(b"\x00" * (4 - rem))


def patch_p67_watchface(
    src_path: Path,
    out_path: Path,
    new_id: str,
    new_title_en: str,
    new_title_cn: str,
    new_title_tw: str,
    promote_slot_policy: str = "last",
) -> dict:
    raw = src_path.read_bytes()
    assert struct.unpack_from("<I", raw, 0)[0] == WF_MAGIC
    buf = bytearray(raw)

    # 1. Update Watchface ID (0x28..0x68) so it installs alongside stock watchface without conflict
    id_b = new_id.encode("ascii")
    buf[0x28 : 0x28 + 64] = id_b.ljust(64, b"\x00")

    # Locate all 0x80000000 style headers
    markers = [
        o for o in range(0x60, min(len(buf), 0x4000), 4)
        if struct.unpack_from("<I", buf, o)[0] == 0x80000000
    ]
    assert markers, f"No style headers found in {src_path.name}"

    icon_cache: dict[tuple[int, int], bytes] = {}
    new_str_blob = make_multilang_str("Ride HR", "一键骑行", "一鍵騎行")
    new_title_blob = make_multilang_str(new_title_en, new_title_cn, new_title_tw)

    # Append shared multi-lang string for Compass -> Ride HR
    align4(buf)
    ride_str_off = len(buf)
    buf.extend(new_str_blob)
    ride_str_len = len(new_str_blob)

    # Append shared watchface title string if sec[6] has title at uid 0x06000000
    align4(buf)
    title_str_off = len(buf)
    buf.extend(new_title_blob)
    title_str_len = len(new_title_blob)

    # Cache appended image offsets by (w, h) so all styles share compact RLE icons
    img_appended: dict[tuple[int, int], tuple[int, int]] = {}

    def get_bike_img_off_len(w: int, h: int) -> tuple[int, int]:
        key = (w, h)
        if key not in img_appended:
            if key not in icon_cache:
                icon_cache[key] = encode_badge_bicycle_i8_rle(w, h)
            align4(buf)
            off = len(buf)
            buf.extend(icon_cache[key])
            img_appended[key] = (off, len(icon_cache[key]))
        return img_appended[key]

    patched_styles = 0
    patched_imgs = 0
    promoted_slots = 0

    for si, mo in enumerate(markers):
        secs = [struct.unpack_from("<II", buf, mo + 8 + i * 8) for i in range(10)]
        c2, o2 = secs[2]
        c6, o6 = secs[6]
        c8, o8 = secs[8]
        c9, o9 = secs[9]
        if c2 == 0 or c8 == 0 or c9 == 0:
            continue

        s2 = [list(struct.unpack_from("<IIII", buf, o2 + i * 16)) for i in range(c2)]
        s2_idx = {row[0]: i for i, row in enumerate(s2)}
        s9 = [struct.unpack_from("<IIII", buf, o9 + i * 16) for i in range(c9)]

        # Find all 64-byte sec[9] records with jump_code == COMPASS_JUMP (0x11870001)
        compass_uids = []
        for uid, _, foff, flen in s9:
            if flen == 64 and struct.unpack_from("<I", buf, foff + 40)[0] == COMPASS_JUMP:
                compass_uids.append(uid)
                img1_uid, _, _, img2_uid, _, _, _ = struct.unpack_from("<IIIIIII", buf, foff + 36)
                for img_uid in (img1_uid, img2_uid):
                    if img_uid in s2_idx:
                        idx = s2_idx[img_uid]
                        orig_off = s2[idx][2]
                        _, _, _, iw, ih, _ = struct.unpack_from("<BBHHHI", buf, orig_off)
                        new_off, new_len = get_bike_img_off_len(iw, ih)
                        # Update sec[2] table entry IN PLACE (same size, zero offset shift!)
                        struct.pack_into("<II", buf, o2 + idx * 16 + 8, new_off, new_len)
                        patched_imgs += 1

        # Update sec[6] string entries IN PLACE: Compass -> Ride HR, and style title
        if c6:
            for i in range(c6):
                suid, sres, soff, slen = struct.unpack_from("<IIII", buf, o6 + i * 16)
                if suid == COMPASS_STR_UID:
                    struct.pack_into("<II", buf, o6 + i * 16 + 8, ride_str_off, ride_str_len)
                elif si == 0 and suid == 0x06000000:
                    # Check if this is the watchface title (contains 数据环岛 or 流光数据)
                    sraw = bytes(buf[soff : soff + slen])
                    if ("数据环岛".encode("utf-8") in sraw) or ("流光数据".encode("utf-8") in sraw):
                        struct.pack_into("<II", buf, o6 + i * 16 + 8, title_str_off, title_str_len)

        # Promote one compass_uid to FIRST (default) position of one app-shortcut slot in sec[8]
        # (modify sec[8] array IN PLACE — exact same byte count, just moving compass_uid to index 0!)
        if compass_uids:
            s8 = [struct.unpack_from("<IIII", buf, o8 + i * 16) for i in range(c8)]
            # Find slots that contain any compass_uid
            cand_slots = []
            for slot_i, (u8, _, foff8, flen8) in enumerate(s8):
                vals = list(struct.unpack_from(f"<{flen8 // 4}I", buf, foff8))
                cnt = vals[0] & 0xFFFF
                items = vals[1 : 1 + cnt]
                matching = [u for u in compass_uids if u in items]
                if matching:
                    cand_slots.append((slot_i, foff8, vals[0], items, matching[0]))

            if cand_slots:
                # If any slot already has compass_uid as default (items[0]), keep it!
                already_def = any(items[0] in compass_uids for _, _, _, items, _ in cand_slots)
                if not already_def:
                    target = cand_slots[-1] if promote_slot_policy == "last" else cand_slots[0]
                    _, foff8, hdr0, items, target_uid = target
                    items.remove(target_uid)
                    items.insert(0, target_uid)
                    struct.pack_into(f"<{1 + len(items)}I", buf, foff8, hdr0, *items)
                    promoted_slots += 1
            patched_styles += 1

    out_path.write_bytes(buf)
    return {
        "src": src_path.name,
        "out": out_path.name,
        "new_id": new_id,
        "size": len(buf),
        "styles_patched": patched_styles,
        "imgs_replaced": patched_imgs,
        "slots_promoted": promoted_slots,
        "icon_sizes": [f"{w}x{h}" for (w, h) in sorted(img_appended.keys())],
    }


def main() -> None:
    root = Path("/working_dir/c_dba44d4b9df420f2")
    wf_h3 = root / "artifacts/file_generation/ttl=63d/intermediate/wf_extract/hyperos3"
    out_dir = root / "artifacts/file_generation/ttl=63d/output"
    out_dir.mkdir(parents=True, exist_ok=True)

    r1 = patch_p67_watchface(
        wf_h3 / "120917392326.bin",
        out_dir / "p67_h3_data_island_ridehr.bin",
        new_id="120917399326",
        new_title_en="Data Island Ride",
        new_title_cn="数据环岛·骑行",
        new_title_tw="資料環島·騎行",
        promote_slot_policy="last",
    )
    r2 = patch_p67_watchface(
        wf_h3 / "120917392328.bin",
        out_dir / "p67_h3_aurora_data_ridehr.bin",
        new_id="120917399328",
        new_title_en="Aurora Data Ride",
        new_title_cn="流光数据·骑行",
        new_title_tw="流光資料·騎行",
        promote_slot_policy="last",
    )

    canopus_mod = root / "Canopus/modules/ridehr/dist/ridehr-1.2.0.canopus"
    assert canopus_mod.exists()

    readme = (
        "小米手环 10 Pro (3.101.048) 官方多快捷方式表盘·一键骑行改造套件\n"
        "================================================================\n\n"
        "包含文件：\n"
        "1. ridehr-1.2.0.canopus\n"
        "   - 在 v1.1.0 基础上新增 RAM 级表盘快捷方式钩子（零 Flash 修改，停用自动还原）\n"
        "   - 拦截原生表盘「一键骑行」(原指南针 0x11870001) 快捷方式点击，直接执行：\n"
        "     开启 BLE 心率广播 -> 原生运动列表 -> 户外骑行 GO（完整原生返回栈，无 panic）\n"
        "   - 同时保留应用列表内正常打开指南针、Canopus Manager 入口及 /dev/ridehr 接口\n\n"
        "2. p67_h3_data_island_ridehr.bin（数据环岛·骑行，ID: 120917399326）\n"
        "   - 基于 HyperOS 3 官方「数据环岛」(8 套样式、5 个可编辑槽位、3 个圆环快捷方式)\n"
        "   - 已将快捷方式中的「指南针」替换为绿色自行车图标 +「一键骑行」名称，并默认置顶到第 3 个快捷圆环\n\n"
        "3. p67_h3_aurora_data_ridehr.bin（流光数据·骑行，ID: 120917399328）\n"
        "   - 基于 HyperOS 3 官方「流光数据」(6 套样式、3-4 个可编辑槽位、3 个快捷方式)\n"
        "   - 同样已替换为绿色自行车图标 +「一键骑行」，所有样式均默认直接显示在表盘上\n\n"
        "安装步骤：\n"
        "1. 在 AstroBox 的 Canopus 中升级安装 ridehr-1.2.0.canopus。\n"
        "2. 通过 AstroBox 安装上面任意一款（或两款）表盘 .bin，切换到新表盘。\n"
        "3. 直接点击表盘上的绿色自行车快捷方式，即可一键开启心率广播并进入户外骑行。\n"
        "   （长按表盘进入编辑，也可以把「一键骑行」调换到任意其他快捷槽位。）\n"
    )
    readme_p = root / "artifacts/file_generation/ttl=63d/intermediate/wf_extract/README_official_wf.txt"
    readme_p.write_text(readme, encoding="utf-8")

    out_zip = out_dir / "p67_048_official_wf_ridehr.zip"
    with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.write(canopus_mod, arcname="ridehr-1.2.0.canopus")
        zf.write(out_dir / "p67_h3_data_island_ridehr.bin", arcname="p67_h3_data_island_ridehr.bin")
        zf.write(out_dir / "p67_h3_aurora_data_ridehr.bin", arcname="p67_h3_aurora_data_ridehr.bin")
        zf.write(readme_p, arcname="README.txt")

    print(json.dumps({
        "wf1": r1,
        "wf2": r2,
        "canopus": str(canopus_mod.name),
        "zip": str(out_zip),
        "zip_size": out_zip.stat().st_size,
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
