#!/usr/bin/env python3
"""Patch official Xiaomi Band 10 Pro (p67) multi-shortcut watchfaces:
Replaces the Compass (0x11870001, app_id=0x18) shortcut with a native-style
circular badge + vibrant green bicycle icon ("Ride HR / 一键骑行 / 一鍵騎行")
and promotes it to the default slot in every style.

Works together with Canopus module ridehr v1.3.0 with opt-in Compass redirection.
"""
import json
import math
import struct
import argparse
import zipfile
from itertools import groupby
from pathlib import Path

WF_MAGIC = 0x1234A55A
RLE_MAGIC = 0x5AA521E0


def rle_compress(raw: bytes) -> bytes:
    """Vela I8 RLE. The high bit distinguishes literals from repeated bytes."""
    result = bytearray(struct.pack("<II", RLE_MAGIC, len(raw) << 4 | 1))
    literals = bytearray()

    def flush():
        if literals:
            result.append(0x80 | len(literals))
            result.extend(literals)
            literals.clear()

    for value, group in groupby(raw):
        length = sum(1 for _ in group)
        if length >= 3:
            flush()
            while length:
                n = min(length, 127)
                result.extend((n, value))
                length -= n
        else:
            for _ in range(length):
                literals.append(value)
                if len(literals) == 127:
                    flush()
    flush()
    return bytes(result)


def rle_decompress(data: bytes) -> bytes:
    magic, header = struct.unpack_from("<II", data)
    if magic != RLE_MAGIC or header & 15 != 1:
        raise ValueError("Expected byte RLE")
    out = bytearray()
    i = 8
    while i < len(data):
        tag = data[i]
        n = tag & 127
        i += 1
        size = n if tag & 128 else 1
        if not n or i + size > len(data):
            raise ValueError("Invalid RLE packet")
        out.extend(data[i:i+size] if tag & 128 else data[i:i+1] * n)
        i += size
    if len(out) != header >> 4:
        raise ValueError("Invalid RLE length")
    return bytes(out)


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
    if len(raw) < 0xA8 or struct.unpack_from("<I", raw)[0] != WF_MAGIC:
        raise ValueError("Invalid watchface header")
    if not (new_id.isascii() and new_id.isdigit() and len(new_id) < 64):
        raise ValueError("Expected a numeric ID shorter than 64 bytes")
    if raw[0x28:0x68].rstrip(b"\0") == new_id.encode():
        raise ValueError("Refusing to reuse the stock ID")
    buf = bytearray(raw)

    # 1. Update Watchface ID (0x28..0x68) so it installs alongside stock watchface without conflict
    id_b = new_id.encode("ascii")
    buf[0x28 : 0x28 + 64] = id_b.ljust(64, b"\x00")

    count = struct.unpack_from("<H", raw, 0x1C)[0]
    markers = [0xA8 + 0xB0 * i for i in range(count)]
    if not count or any(m + 0xB0 > len(raw) or struct.unpack_from("<I", raw, m)[0] != 0x80000000
                        for m in markers):
        raise ValueError("Unsupported p67 style headers")
    if struct.unpack_from("<II", raw, 0x68) != (0xFFFFFFFF, 0x06000000):
        raise ValueError("Missing p67 multilingual title descriptor")

    icon_cache: dict[tuple[int, int], bytes] = {}
    new_str_blob = make_multilang_str("Ride HR", "一键骑行", "一鍵騎行")
    new_title_blob = make_multilang_str(new_title_en, new_title_cn, new_title_tw)

    # Append shared multi-lang string for Compass -> Ride HR
    align4(buf)
    ride_str_off = len(buf)
    buf.extend(new_str_blob)
    ride_str_len = len(new_str_blob)

    # UID 0x06000000 belongs to the header, outside the per-style tables.
    align4(buf)
    title_str_off = len(buf)
    buf.extend(new_title_blob)
    struct.pack_into("<II", buf, 0x74, title_str_off, len(new_title_blob))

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

    for mo in markers:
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

        # Replace the Compass label in each style.
        if c6:
            for i in range(c6):
                suid, sres, soff, slen = struct.unpack_from("<IIII", buf, o6 + i * 16)
                if suid == COMPASS_STR_UID:
                    struct.pack_into("<II", buf, o6 + i * 16 + 8, ride_str_off, ride_str_len)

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

    if patched_styles != count or not patched_imgs:
        raise ValueError("A style lacks a linked Compass shortcut or icon")
    align4(buf)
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
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=root / "watchfaces/built")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    # Restrict the packaged watchfaces to the supported H3 resource image.
    import sys
    sys.path.insert(0, str(root / "tools"))
    from p67_inventory import stock_face, verified_ota
    from tempfile import TemporaryDirectory

    with zipfile.ZipFile(verified_ota("3.101.043")) as ota:
        resource = ota.read("vela_resource.bin")
    with TemporaryDirectory() as tmp:
        for face, name, new_id, en, cn, tw in [
            ("120917392326", "data_island", "3252304389", "Data Island Ride", "数据环岛·骑行", "資料環島·騎行"),
            ("120917392328", "aurora_data", "4570822997", "Aurora Data Ride", "流光数据·骑行", "流光資料·騎行"),
        ]:
            src = Path(tmp, face + ".bin")
            src.write_bytes(stock_face(resource, face))
            out = args.output / f"p67_h3_{name}_ridehr.bin"
            result = patch_p67_watchface(src, out, new_id, en, cn, tw)
            print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
