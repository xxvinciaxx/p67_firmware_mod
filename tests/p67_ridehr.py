"""Test the .060 RideHR module with the real SDK, UI runtime and synthetic services."""
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import tomllib

from capstone import Cs, CS_ARCH_ARM, CS_MODE_MCLASS, CS_MODE_THUMB
import unicorn
from unicorn import arm_const as reg
from p67_identity import BASE, PACK, PORT, ROOT, read_ap


def check_ap(ap):
    doc = json.loads((PORT / "evidence/EVID-P67-4060-RIDEHR-001.json").read_text())
    assert hashlib.sha256(ap).hexdigest() == PACK["firmware_sha256"] == doc["firmware_sha256"]
    decoder = Cs(CS_ARCH_ARM, CS_MODE_MCLASS | CS_MODE_THUMB)
    decoder.detail = True

    def word(addr):
        return struct.unpack_from("<I", ap, addr - BASE)[0]

    def ins(addr):
        return next(decoder.disasm(ap[addr-BASE:addr-BASE+4], addr))

    def literal(addr):
        op = ins(addr)
        assert op.mnemonic.startswith("ldr")
        return word(((addr + 4) & ~3) + op.operands[1].mem.disp)

    def string(ptr):
        start = ptr - BASE - 0x20000000
        return ap[start:ap.index(0, start)].decode()

    assert literal(0x0c76cf1c) == int(doc["sport_callback"], 16) + 1
    assert ins(0x0c76cf20).operands[1].imm == doc["watchface_event"]
    assert string(literal(0x0c76c8f8)) == "wf_launch_sport_cb"
    assert ins(0x0c76c8ee).op_str == "r4, [r0, #8]"
    assert ins(0x0c76c922).op_str == "r2, [r4, #4]"
    assert ins(0x0c76c916).operands[1].imm == 15
    assert ins(0x0c76c9ae).operands[1].imm == 3 and ins(0x0c76c9b6).operands[1].imm == 5
    for name, addr in doc["sports_pages"].items():
        page = int(addr, 16)
        assert string(word(page + 16)) == "page_" + name
        assert word(page + 20) == (15 << 16) | dict(home_list=0, waiting=3, realtime=5,
                                                   setting_details=6)[name]
    assert string(literal(0x0c731a56)) == "hrs_start_adv_to_bt"
    assert string(literal(0x0c731bfc)) == "hrs_stop_adv_to_bt"
    assert literal(0x0c731a42) == literal(0x0c731b80) == literal(0x0c731924)
    assert ins(0x0c731a46).op_str == "r1, [r5, #0xc]"
    assert ins(0x0c731b84).op_str == "r3, [r4, #0xc]"
    assert literal(0x0c731a72) == int(doc["hr_control"], 16)
    assert literal(0x0c731b04) == int(doc["sport_end"], 16)
    assert literal(0x0c731b02) == 0x0c731925
    assert string(literal(0x0c73193a)) == "sports_end_notify_cb"
    for addr in (0x0c731a66, 0x0c731c14):
        assert ins(addr).operands[1].imm == doc["hr_message_bytes"]
    # Verify statically recovered outdoor_cycling (id=6) and HR broadcast context/vtable
    cyc = doc["outdoor_cycling"]
    assert cyc["sport_type"] == 6
    uri_entry = int(cyc["uri_table_entry"], 16)
    assert string(word(uri_entry)) == cyc["uri_string"]
    assert word(uri_entry + 4) == cyc["sport_type"]
    hr = doc["hr_broadcast"]
    assert literal(0x0c731a42) == int(hr["ctx"], 16)
    vrom = int(hr["vtable_rom"], 16)
    assert word(vrom + 4) == int(hr["reg_bt_cb_fn"], 16) + 1
    assert word(vrom + 8) == int(hr["sub_sport_end_fn"], 16) + 1
    assert word(vrom + 12) == int(hr["unsub_sport_end_fn"], 16) + 1
    assert word(vrom + 16) == int(hr["start_fn"], 16) + 1
    # Verify wf_launch_sport_cb synchronous stack copy, HR broadcast state machine, and Compass isolation
    for at, mnemonic, op_str in (
        (0x0c76c8f6, "ldr", "r6, [r4]"),
        (0x0c76c92c, "cbnz", "r6, #0xc76c940"),
        (0x0c76c934, "ldr", "r3, [r3, #8]"),
        (0x0c76c9be, "strh", "r2, [r7, #0x30]"),
        (0x0c76c9c0, "ldr", "r3, [r3, #4]"),
        (0x0c731974, "cbz", "r2, #0xc731978"),
        (0x0c731980, "str", "r0, [r4]"),
        (0x0c731a48, "ands", "r4, r1, #1"),
        (0x0c731aa4, "orr", "r3, r3, #1"),
        (0x0c731bc2, "bic", "ip, ip, #1"),
        (0x0c8f1ff6, "ldr.w", "r2, [r8, #8]"),
        (0x0c8f2000, "bl", "#0xcaaddfc"),
        (0x0c8f2028, "bl", "#0xcaad650"),
        (0x0c912750, "bl", "#0xc911a24"),
    ):
        op = ins(at)
        assert (op.mnemonic, op.op_str) == (mnemonic, op_str), (hex(at), op.mnemonic, op.op_str)
    compass = doc["compass_isolation"]
    cpage = int(compass["compass_page"], 16)
    assert string(word(cpage + 16)) == compass["page_name"]
    assert word(cpage + 20) == (compass["app_id"] << 16) | compass["page_id"]


def test_module(ap, checkout, cycling):
    sys.path[:0] = [str(checkout / "scripts/tests"), str(checkout / "tests/hook")]
    from test_service_timer_pump import build_image, SRAM, SRAM_SIZE, STACK, STOP
    from test_thumb import load_elf

    module = ROOT / "canopus/modules/ridehr"
    with tempfile.TemporaryDirectory() as tmp:
        # Same sorted key IDs as the pinned CLI, without building a device package.
        keys = sorted(tomllib.loads((module / "i18n/en-US.toml").read_text()))
        Path(tmp, "canopus_strings.h").write_text("".join(
            f"#define STR_{key} {i}u\n" for i, key in enumerate(keys)))
        flags = [f"-I{module}/src", f"-I{PORT}/ridehr", f"-DTEST_CYCLING={cycling}u"]
        try:
            blob, segments, symbols = build_image(
                Path(tmp), PACK["target_id"], flags, "clang", "ld.lld", load_elf,
                wrapper_source=f'#include "{Path(__file__).resolve().with_suffix(".c")}"\n',
                exports=("exercise",), sources=("runtime/ui/canopus_ui.c",
                                                "runtime/module/canopus_module.c",
                                                "sdk/c/canopus_aeabi_mem.c"))
        except subprocess.CalledProcessError as error:
            raise RuntimeError(error.stderr) from error
    cpu = unicorn.Uc(unicorn.UC_ARCH_ARM, unicorn.UC_MODE_THUMB | unicorn.UC_MODE_MCLASS)
    cpu.mem_map(SRAM, SRAM_SIZE)
    for kind, offset, addr, _, length, *_ in segments:
        if kind == 1 and length:
            cpu.mem_write(addr, blob[offset:offset+length])
    cpu.mem_map(BASE, (len(ap) + 4095) & ~4095, unicorn.UC_PROT_READ)
    cpu.mem_write(BASE, ap)
    cpu.reg_write(reg.UC_ARM_REG_SP, STACK)
    cpu.reg_write(reg.UC_ARM_REG_LR, STOP | 1)
    cpu.emu_start(symbols["exercise"] | 1, STOP, count=3000000)
    assert cpu.reg_read(reg.UC_ARM_REG_PC) == STOP
    line = cpu.reg_read(reg.UC_ARM_REG_R0)
    assert not line, f"p67_ridehr.c failed on line {line}"
    magic, descriptor, name = struct.unpack("<4sI32s", cpu.mem_read(0x203d0000 + 44, 40))
    assert magic == b"CMR1" and name.rstrip(b"\0") == b"ridehr"
    assert cpu.mem_read(descriptor + 92, 32).rstrip(b"\0") == PACK["target_id"].encode()


if __name__ == "__main__":
    image = read_ap(PACK["firmware_version"])
    check_ap(image)
    for sport in (0, 0x1234):  # unavailable and synthetic, never a stock cycling ID
        test_module(image, Path(sys.argv[1]).resolve(), sport)
    print("p67 .060 sports and HR references, registration, UI and rollback cases passed")
