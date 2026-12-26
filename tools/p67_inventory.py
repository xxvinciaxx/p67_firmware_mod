#!/usr/bin/env python3
"""Read-only comparison of the two p67cn OTAs and the local RideHR target (Python 3.11+)."""

from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import struct
import tomllib
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "canopus/targets/xiaomi-band-10-pro-3.101.048"
FACES = ("120917392326", "120917392328")
MARKERS = (
    "insmod", "rmmod", "modhandle", "/proc/modules", "com.xiaomi.miwear.home",
    "com.xiaomi.miwear.sports", "wf_launch_sport_cb", "hrs_start_adv_to_bt",
    "hrs_stop_adv_to_bt", "hr_broadcast.sport", "goto_setting_hr_broadcast_cb",
)


def stock_face(resource, face_id):
    # These two ROMFS images place resource.bin immediately after its 32-byte inode.
    candidates = []
    for hit in re.finditer(rb"resource\.bin\x00", resource):
        start = hit.start() + 16
        if resource[start:start + 4] != b"\x5a\xa5\x34\x12":
            continue
        if resource[start + 40:start + 104].rstrip(b"\0") != face_id.encode():
            continue
        size = struct.unpack_from(">I", resource, start - 24)[0]
        if start + size > len(resource):
            raise ValueError(f"Truncated resource for {face_id}")
        candidates.append(memoryview(resource)[start:start + size])
    if len(candidates) != 1:
        raise ValueError(f"Expected one stock face for {face_id}, got {len(candidates)}")
    return candidates[0]


def records(face, style, section):
    count, offset = struct.unpack_from("<II", face, style + 8 + section * 8)
    for i in range(count):
        uid, _, start, size = struct.unpack_from("<4I", face, offset + i * 16)
        if start + size > len(face):
            raise ValueError(f"Invalid record {uid:#x}")
        yield uid, face[start:start + size]


def shortcut_summary(face):
    styles = struct.unpack_from("<H", face, 0x1C)[0]
    linked = defaults = 0
    positions = set()
    for i in range(styles):
        style = 0xA8 + 0xB0 * i
        if struct.unpack_from("<I", face, style)[0] != 0x80000000:
            raise ValueError(f"Unexpected header in style {i}")
        compass = {uid for uid, data in records(face, style, 9)
                   if len(data) == 64 and struct.unpack_from("<I", data, 40)[0] == 0x11870001}
        indices = set()
        for _, data in records(face, style, 8):
            count = struct.unpack_from("<H", data)[0]
            items = struct.unpack_from(f"<{count}I", data, 4)
            indices.update(j for j, uid in enumerate(items) if uid in compass)
        linked += bool(indices)
        defaults += 0 in indices
        positions.update(indices)
    return dict(styles=styles, styles_with_compass=linked, styles_defaulting_to_compass=defaults,
                compass_indices_zero_based=sorted(positions))


def verified_ota(version):
    directory = ROOT / "firmware" / version
    path = directory / f"p67cn_{version}.bin"
    expected, name = (directory / "SHA256SUMS.txt").read_text().split()
    with path.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    if name != path.name or digest != expected:
        raise ValueError(f"OTA checksum mismatch for {path.name}")
    return path


def inventory(version):
    path = verified_ota(version)
    digest = (path.parent / "SHA256SUMS.txt").read_text().split()[0]
    with zipfile.ZipFile(path) as archive:
        ap = archive.read("vela_ap.bin")
        resource = archive.read("vela_resource.bin")
    props = {}
    for key in ("ro.build.version", "ro.build.id", "ro.build.customer_version"):
        matches = list(re.finditer(re.escape(key.encode()) + rb"=([ -~]+)\n", ap))
        if len(matches) != 1:
            raise ValueError(f"Expected one LF-terminated {key} in {path.name}")
        match = matches[0]
        props[key] = dict(value=match[1].decode(), ap_file_offset=hex(match.start(1)))
    if props["ro.build.version"]["value"] != version or b"miwear.watch.p67cn" not in ap:
        raise ValueError(f"Unexpected firmware identity in {path.name}")
    return dict(
        ota_sha256=digest, ap_sha256=hashlib.sha256(ap).hexdigest(), ap_bytes=len(ap),
        properties=props, standalone_nul_version=b"\0" + version.encode() + b"\0" in ap,
        string_counts={key: ap.count(b"\0" + key.encode() + b"\0") for key in MARKERS},
        stock_faces={key: shortcut_summary(stock_face(resource, key)) for key in FACES},
    )


def main():
    images = {v: inventory(v) for v in ("3.101.043", "4.103.060")}
    target = tomllib.loads((TARGET / "target.toml").read_text())
    hashes = Counter(json.loads(path.read_text())["provenance"]["firmware_sha256"]
                     for path in (TARGET / "symbols").glob("*.json"))
    print(json.dumps({
        "images": images,
        "target": target["target_id"],
        "declared_ap_sha256": target["firmware_sha256"],
        "matching_ap_versions": [v for v, image in images.items()
                                 if image["ap_sha256"] == target["firmware_sha256"]],
        "symbol_provenance_counts": hashes,
    }, indent=2))


if __name__ == "__main__":
    main()
