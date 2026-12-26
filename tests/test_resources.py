import struct
import tempfile
import tomllib
import unittest
import zipfile
from pathlib import Path

from tools.p67_inventory import FACES, ROOT, TARGET, records, shortcut_summary, stock_face, verified_ota
from tools.prepare_p67 import bind_ap
from watchfaces.patch_p67_shortcuts import patch_p67_watchface, rle_compress, rle_decompress


class Resources(unittest.TestCase):
    def test_rle_boundaries(self):
        for size in (1, 2, 3, 126, 127, 128, 129, 254, 255, 256):
            data = bytes(range(size)) + b"a" * size + b"end"
            self.assertEqual(rle_decompress(rle_compress(data)), data)
        with self.assertRaises(ValueError):
            rle_decompress(rle_compress(b"abc")[:-1])

    def test_ap_binding(self):
        manifest = (TARGET / "target.toml").read_text()
        with tempfile.TemporaryDirectory() as tmp:
            # A synthetic layout tests only the manifest update.
            path = Path(tmp, "fixture")
            image = bytearray(0xA00000)
            pack = tomllib.loads(manifest)
            for off, value in [(0x810, pack["firmware_version"]), (0x850, pack["firmware_build"]),
                               (0x1000, "miwear.watch.p67cn")]:
                image[off:off + len(value)] = value.encode()
            path.write_bytes(image)
            staged = tomllib.loads(bind_ap(manifest, path))
            self.assertEqual(staged["revision"], 9)
            self.assertNotEqual(staged["firmware_sha256"], pack["firmware_sha256"])
            image[0x850] = 0
            path.write_bytes(image)
            with self.assertRaises(ValueError):
                bind_ap(manifest, path)

    def test_ota_faces(self):
        for version in ("3.101.043", "4.103.060"):
            if not (ROOT / "firmware" / version / f"p67cn_{version}.bin").exists():
                self.skipTest(f"Missing local OTA {version}")
            with zipfile.ZipFile(verified_ota(version)) as ota:
                resources = ota.read("vela_resource.bin")
            with tempfile.TemporaryDirectory() as tmp:
                for face, count in zip(FACES, (8, 6)):
                    src, out = Path(tmp, face), Path(tmp, "result")
                    src.write_bytes(stock_face(resources, face))
                    patch_p67_watchface(src, out, "1234567890", "Ride", "骑行", "騎行")
                    data = out.read_bytes()
                    self.assertEqual(data[0x28:0x32], b"1234567890")
                    off, size = struct.unpack_from("<II", data, 0x74)
                    self.assertEqual(data[off+20:off+size], "Ride骑行騎行".encode())
                    self.assertEqual(shortcut_summary(data)["styles_defaulting_to_compass"], count)
                    for i in range(count):
                        style = 0xA8 + 0xB0 * i
                        labels = dict(records(data, style, 6))
                        self.assertIn(b"Ride HR", labels[0x0600001B])
                        images = dict(records(data, style, 2))
                        for _, action in records(data, style, 9):
                            if len(action) != 64 or struct.unpack_from("<I", action, 40)[0] != 0x11870001:
                                continue
                            for position in (36, 48):
                                uid = struct.unpack_from("<I", action, position)[0]
                                img = images[uid]
                                width, height, length = struct.unpack_from("<HHI", img, 4)
                                self.assertEqual(length, len(img)-12)
                                self.assertEqual(len(rle_decompress(img[12:])), 1024+width*height)
