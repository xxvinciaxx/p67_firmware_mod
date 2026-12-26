"""Offline static verification for .060 boot text relocations and LVGL/Core OS entries."""
import hashlib
import json
import struct
import unittest

from capstone import Cs, CS_ARCH_ARM, CS_MODE_MCLASS, CS_MODE_THUMB
from p67_identity import BASE, PACK, PORT, read_ap


class CoreStaticChecks(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ap = read_ap(PACK["firmware_version"])
        assert hashlib.sha256(cls.ap).hexdigest() == PACK["firmware_sha256"]
        cls.doc = json.loads((PORT / "evidence/EVID-P67-4060-CORE-001.json").read_text())
        cls.decoder = Cs(CS_ARCH_ARM, CS_MODE_MCLASS | CS_MODE_THUMB)

    def word(self, at):
        return struct.unpack_from("<I", self.ap, at - BASE)[0]

    def ins(self, at):
        return next(self.decoder.disasm(self.ap[at - BASE:at - BASE + 4], at))

    def test_metadata_and_boot_relocations(self):
        self.assertEqual(self.doc["firmware_sha256"], PACK["firmware_sha256"])
        self.assertEqual(self.doc["device"], "not_probed")
        # ITCM Block 1 (0x0c0c01a0), ITCM Block 2 (0x0c0c01e4), PSRAM Block 3 (0x0c0c024c)
        self.assertEqual(self.word(0x0c0c01d0), 0x2c0c1b54)
        self.assertEqual(self.word(0x0c0c01d4), 0x20076600)
        self.assertEqual(self.word(0x0c0c01d8), 0x2c103ccc)
        self.assertEqual(self.word(0x0c0c022c), 0x2c103ccc)
        self.assertEqual(self.word(0x0c0c0230), 0x200b9700)
        self.assertEqual(self.word(0x0c0c0234), 0x2c114324)
        self.assertEqual(self.word(0x0c0c02a4), 0x2c11432c)
        self.assertEqual(self.word(0x0c0c02a8), 0x3c000000)
        self.assertEqual(self.word(0x0c0c02ac), 0x2c19beac)

    def test_vma_veneer_consistency(self):
        veneers = set()
        for off in range(0x0c595000 - BASE, 0x0c599000 - BASE, 4):
            if struct.unpack_from("<I", self.ap, off)[0] == 0xF000F85F:
                veneers.add(struct.unpack_from("<I", self.ap, off + 4)[0] & ~1)
        vma_map = self.doc["lvgl_runtime_vma_entries"]
        self.assertGreaterEqual(len(vma_map), 50)
        hits = sum(1 for v in vma_map.values() if int(v, 16) in veneers)
        self.assertGreaterEqual(hits, 45)

    def test_lvgl_and_font_instructions(self):
        self.assertEqual(self.ins(0x0c13d5b0).op_str, "#0xc13d9b0")
        self.assertEqual(self.ins(0x0c13d5dc).op_str, "r3, r5")
        self.assertEqual(self.ins(0x0c13d686).mnemonic, "bic.w")
        self.assertEqual(self.ins(0x0c13f04c).op_str, "r1, #1")
        self.assertEqual(self.ins(0x0c13f06a).op_str, "r1, #2")
        self.assertEqual(self.ins(0x0c13f36e).op_str, "r3, [r0, #0x1c]")
        self.assertEqual(self.ins(0x0c141764).op_str, "r0, [r0, #0x24]")
        self.assertEqual(self.ins(0x0c141778).op_str, "r0, [r0, #0x28]")
        self.assertEqual(self.ins(0x0c142c06).op_str, "#0xc142308")
        self.assertEqual(self.ins(0x0c14b480).op_str, "#0xc14b278")
        self.assertEqual(self.ins(0x0c167d5a).op_str, "r3, [r0, #0x50]")
        self.assertEqual(self.ins(0x0c1809a0).op_str, "#0xc13d9b0")
        self.assertEqual(self.ins(0x0c1809b4).op_str, "r3, [r0, #0x34]")
        self.assertEqual(self.ins(0x0c180b9c).op_str, "#0xc13fc94")
        self.assertEqual(self.ins(0x0c187830).op_str, "#0xc13d9b0")
        self.assertEqual(self.ins(0x0c188c90).op_str, "#0xc13d9b0")
        self.assertEqual(self.ins(0x0c390d02).op_str, "#0xc390010")
        self.assertEqual(self.ins(0x0c390dba).op_str, "#0xc39024c")
        self.assertEqual(self.ins(0x0c5f81f2).op_str, "r0, [r0, #0x54]")

    def test_property_get_and_build_prop_static(self):
        # Static verification of property_get (0x0c54c894) and embedded build.prop tokens
        self.assertEqual(int(self.doc["property_entries"]["property_get"], 16), 0x0c54c894)
        self.assertIn(b"ro.build.version=" + PACK["firmware_version"].encode() + b"\n", self.ap)
        self.assertIn(b"ro.build.id=" + PACK["firmware_build"].encode() + b"\n", self.ap)


if __name__ == "__main__":
    unittest.main()
