"""Build the patched native Manager and run the .060 page lifecycle on Cortex-M33."""
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest

from capstone import Cs, CS_ARCH_ARM, CS_MODE_THUMB, CS_MODE_MCLASS
import unicorn
from unicorn import arm_const
from p67_identity import BASE, PACK, PORT, read_ap

UPSTREAM = Path(sys.argv.pop(1)).resolve()
sys.path[:0] = [str(UPSTREAM / "scripts/tests"), str(UPSTREAM / "tests/hook")]
import test_module_page_back as back
from test_service_timer_pump import build_image
from test_thumb import load_elf

TARGET = PACK["target_id"]
SOURCES = ("runtime/ui/canopus_ui.c", "manager/ui/canopus_manager.c",
           "runtime/i18n/canopus_catalog.c", "manager/ui/canopus_i18n.c",
           "manager/ui/canopus_manager_native.c", "manager/client/canopus_client.c",
           "manager/protocol/canopus_protocol.c", "runtime/module/canopus_module.c",
           "runtime/lifecycle/canopus_lifecycle.c")
# Addresses are private emulator traps, never exported by the target generator.
OPS = ("ACTIVITY_NAVIGATE", "ACTIVITY_FINISH", "APP_LOOKUP", "APP_INSTALL",
       "LAUNCHER_ADD", "NUTTX_OPEN", "NUTTX_CLOSE", "NUTTX_READ", "NUTTX_WRITE",
       "NOTIFICATION_INSERT")
TRAPS = {name: 0x08000000 + i * 0x100 for i, name in enumerate(OPS)}


class Manager(unittest.TestCase):
    call = back.ModulePageBackTests.call
    state = back.ModulePageBackTests.state
    machine = back.ModulePageBackTests.machine
    route_machine = back.ModulePageBackTests.route_machine
    unicorn, regs = unicorn, arm_const

    @classmethod
    def setUpClass(cls):
        cls.ap = read_ap(PACK["firmware_version"])
        assert hashlib.sha256(cls.ap).hexdigest() == PACK["firmware_sha256"]
        wrapper = "".join(f"#define FW_{name} {addr+1:#x}u\n" for name, addr in TRAPS.items())
        wrapper += f'#include "{UPSTREAM}/tests/host/test_module_page_back.c"\n'
        wrapper += "int install(void) { canopus_manager_target_init(); return canopus_manager_native_install(); }"
        with tempfile.TemporaryDirectory() as tmp:
            try:
                cls.images = {TARGET: build_image(
                    Path(tmp), TARGET, [], "clang", "ld.lld", load_elf,
                    wrapper_source=wrapper, sources=SOURCES,
                    exports=("install", *back.EXPORTS))}
            except subprocess.CalledProcessError as error:
                raise RuntimeError(error.stderr) from error

    def test_records(self):
        doc = json.loads((PORT / "evidence/EVID-P67-4060-MANAGER-001.json").read_text())
        self.assertEqual(doc["firmware_sha256"], PACK["firmware_sha256"])
        decoder = Cs(CS_ARCH_ARM, CS_MODE_MCLASS | CS_MODE_THUMB)
        decoder.detail = True

        def word(at):
            return struct.unpack_from("<I", self.ap, at - BASE)[0]

        def string(ptr):
            start = ptr - 0x20000000 - BASE
            return self.ap[start:self.ap.index(0, start)].decode()

        def ins(at):
            return next(decoder.disasm(self.ap[at-BASE:at-BASE+4], at))

        def literal(at):
            load = ins(at)
            self.assertEqual(load.mnemonic, "ldr")
            return word(((at + 4) & ~3) + load.operands[1].mem.disp)

        self.assertEqual(word(0x0cec00b8 + 36), 0x0c8a8249)
        self.assertEqual(ins(0x0c8a82a6).op_str, "r2, #0x54")
        self.assertEqual(ins(0x0c8a82f8).op_str, "r0, [r4, #0x3c]")
        self.assertEqual(ins(0x0c8a836a).op_str, "r0, [r4, #0x4c]")
        for app in doc["apps"]:
            address = int(app["record"], 16)
            self.assertEqual(string(word(address + 12)), "com.xiaomi.miwear." + app["name"])
            self.assertEqual(word(address + 20) & 0xffff, app["id"])
        for idx in range(6):
            self.assertEqual(string(word(0x0cead908 + idx * 168 + 16)),
                             ("guide", "help", "settings", "main", "sport_pay_code", "pay_code")[idx])
        page = int(doc["compass_page"], 16)
        self.assertEqual(string(word(page + 16)), "main")
        self.assertEqual(word(page + 20), 24 << 16)
        for name, offset in doc["lifecycle"].items():
            fn = word(page + offset) - 1
            self.assertEqual(string(literal(fn + (6 if name == "create" else 4))), "on_" + name)
        # Verify +116 (0x74) on_signal / system-back (0x4b) dispatcher in firmware
        self.assertEqual(doc["extended_slots"]["signal"], 116)
        self.assertEqual(int(doc["system_back"]["event_id"], 16), 0x4b)
        self.assertEqual(ins(int(doc["dispatchers"]["signal_and_system_back"], 16)).op_str,
                         "r3, [r0, #0x74]")
        self.assertEqual(ins(0x0c870128).op_str, "r3, #0x4b")
        # Verify app_lookup, navigator ROM vtable, launcher wrappers, and 112-byte notification copy
        fw = doc["framework_entries"]
        self.assertEqual(word(int(fw["app_mgr_vtable"], 16) + 4) & ~1, int(fw["app_lookup"], 16))
        self.assertEqual(ins(0x0c8a6d96).op_str, "r2, [r3, #0x14]")
        router_rom = int(fw["page_router_rom_template"], 16)
        nav = doc["navigator_vtable"]
        for slot, key in ((0, "finish"), (4, "navigate"), (8, "navigate_app"), (12, "navigate_back")):
            self.assertEqual(word(router_rom + slot) & ~1, int(nav[key], 16))
        self.assertEqual(ins(0x0c6c9d20).mnemonic, "bl")
        self.assertEqual(ins(0x0c6c9d9c).mnemonic, "bl")
        notif = doc["notification_message"]
        self.assertEqual(notif["size"], 112)
        self.assertEqual(ins(0x0c8a55f6).op_str, "r0, #0x70")
        self.assertEqual(ins(0x0c8a5602).op_str, "r2, #0x70")
        self.assertEqual(ins(0x0c8a5fc4).op_str, "r3, [r4, #0x65]")
        for addr, expected_op in (
            (0x0c8a5c98, "r1, [r0, #0xc]"),
            (0x0c8a5cb6, "r1, [r0, #0x14]"),
            (0x0c8a5cf8, "r1, [r0, #0x20]"),
            (0x0c8a5d08, "r1, [r0, #0x24]"),
            (0x0c8a5d18, "r2, r3, [r0, #0x30]"),
            (0x0c8a5d38, "r1, [r0, #0x65]"),
            (0x0c8a5d70, "r1, [r0, #0x68]"),
        ):
            self.assertEqual(ins(addr).op_str, expected_op)
        # Verify notification null-guard/teardown, on_pause/on_ui_destroy/on_signal, and activity_finish
        for addr, mnemonic, op_str in (
            (0x0c8a5ee0, "cmp", "r0, #0"),
            (0x0c8a5f42, "ldr", "r0, [r5, #0x20]"),
            (0x0c8a5fe4, "ldr", "r0, [r5, #0x20]"),
            (0x0c86dd6c, "ldr", "r2, [r3, #0x68]"),
            (0x0c86dd76, "movs", "r3, #0x12"),
            (0x0c86d774, "ldr", "r2, [r3, #0x70]"),
            (0x0c86d77e, "ldr", "r0, [r6, #0x38]"),
            (0x0c86f272, "b.w", "#0xc86f19c"),
            (0x0c86f1d4, "ldr", "r3, [r0, #0x14]"),
            (0x0c8a5b0a, "movs", "r1, #0x70"),
            (0x0c8a5b0c, "bl", "#0xc596cd0"),
        ):
            op = ins(addr)
            self.assertEqual((op.mnemonic, op.op_str), (mnemonic, op_str), hex(addr))

    def test_install(self):
        for mode in ("new", "existing", "foreign", "collision", "failed", "wrong-build"):
            with self.subTest(mode=mode):
                u = self.route_machine(TARGET)
                u.mem_map(BASE, (len(self.ap) + 4095) & ~4095, unicorn.UC_PROT_READ)
                u.mem_write(BASE, self.ap)
                if mode == "wrong-build":
                    u.mem_write(BASE + self.ap.index(PACK["firmware_build"].encode() + b"\n"), b"!")
                installed = 0x203e0000
                if mode == "existing":
                    u.mem_write(installed + 12, struct.pack("<I", installed + 128))
                    u.mem_write(installed + 128, b"com.canopus.manager\0")
                calls = []

                def trap(cpu, pc, size, user):
                    op = OPS[(pc - TRAPS[OPS[0]]) // 256]
                    calls.append(op)
                    arg = cpu.reg_read(self.regs.UC_ARM_REG_R0)
                    result = 0
                    if op == "APP_INSTALL":
                        pages = cpu.reg_read(self.regs.UC_ARM_REG_R1)
                        self.assertEqual(cpu.reg_read(self.regs.UC_ARM_REG_R2), 5)
                        self.assertEqual(cpu.mem_read(arg + 20, 2), b"\xca\0")
                        cpu.mem_write(arg + 23, b"\1\1")  # stock installer mutates defaults
                        cpu.mem_write(installed, bytes(cpu.mem_read(arg, 84)))
                        if mode == "collision":
                            cpu.mem_write(installed + 12, bytes(4))
                        for i, page in enumerate(struct.unpack("<5I", cpu.mem_read(pages, 20))):
                            self.assertEqual(cpu.mem_read(page + 20, 4), struct.pack("<HH", i, 202))
                            live = [j for j in range(84, 168, 4) if any(cpu.mem_read(page+j, 4))]
                            # Manager page 3 hosts module UI. Page 4 is Device Info.
                            expected_live = [84, 92, 104, 112]
                            if i == 3:
                                expected_live.append(116)
                            self.assertEqual(live, expected_live)
                    else:
                        self.assertEqual(arg, 202)
                        if op == "APP_LOOKUP" and (mode in ("existing", "foreign") or
                                                   (mode in ("new", "collision") and "APP_INSTALL" in calls)):
                            result = installed
                    cpu.reg_write(self.regs.UC_ARM_REG_R0, result)
                    cpu.reg_write(self.regs.UC_ARM_REG_PC, cpu.reg_read(self.regs.UC_ARM_REG_LR))

                for op in ("APP_INSTALL", "APP_LOOKUP", "LAUNCHER_ADD"):
                    u.hook_add(unicorn.UC_HOOK_CODE, trap, begin=TRAPS[op], end=TRAPS[op])
                self.assertEqual(self.call(u, "install"),
                                 {"foreign": -101, "collision": -101, "failed": -100, "wrong-build": -1}.get(mode, 0))
                expected = [] if mode == "wrong-build" else ["APP_LOOKUP"]
                if mode in ("new", "failed", "collision"):
                    expected += ["APP_INSTALL", "APP_LOOKUP"]
                if mode == "new":
                    expected.append("LAUNCHER_ADD")
                self.assertEqual(calls, expected)

    def test_lifecycle(self):
        for resume_first in (0, 1):
            u = self.route_machine(TARGET, resume_first)
            descriptor, = struct.unpack("<I", u.mem_read(self.symbols["fixture_descriptor"], 4))
            self.call(u, "test_route_goto_mode", 3)
            for route in (1, 2, 5, 1, 0):
                self.assertEqual(self.call(u, "test_route_request", route), 0)
                self.call(u, "test_route_poll")
                if self.state(u, 12):
                    self.call(u, "test_route_poll")
                self.assertEqual(self.state(u, 8), 100 + route)
                self.assertEqual(self.state(u, 1), 0)
                self.assertEqual(self.state(u, 4), 0)
            self.assertEqual([self.state(u, i) for i in (9, 10, 11)], [1, 5, 5])
            destroy, = struct.unpack("<I", u.mem_read(descriptor + 112, 4))
            self.call(u, destroy, descriptor)
            self.assertEqual(self.state(u, 1), 1)

    def test_system_back(self):
        for launcher in (0, 1):
            for mode, expected in ((0, 1), (1, 0)):
                with self.subTest(launcher=launcher, mode=mode):
                    u = self.machine(TARGET, launcher=launcher, mode=mode)
                    cb = self.callback
                    self.assertNotEqual(cb, 0)
                    slot_fn, = struct.unpack("<I", u.mem_read(self.descriptor + 116, 4))
                    self.assertEqual(slot_fn, cb)
                    # .043 phase (0x4a) must not be consumed on .060
                    u.mem_write(back.PAYLOAD, b"\x00" * 8 + struct.pack("<H", 0x4a) + b"\x00\x00")
                    self.assertEqual(self.call(u, cb, self.descriptor, back.PAYLOAD), 0)
                    # .060 system-back phase (0x4b): mode=0 handles (1), mode=1 declines (0)
                    u.mem_write(back.PAYLOAD, b"\x00" * 8 + struct.pack("<H", 0x4b) + b"\x00\x00")
                    self.assertEqual(self.call(u, cb, self.descriptor, back.PAYLOAD), expected)
                    self.assertEqual(self.state(u, 4), 0)
                    self.assertEqual(self.finishes, [])


if __name__ == "__main__":
    unittest.main()
