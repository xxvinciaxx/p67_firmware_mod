"""Compile the real .060 Supervisor driver path with a modeled VFS."""
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from capstone import Cs, CS_ARCH_ARM, CS_MODE_THUMB, CS_MODE_MCLASS
import unicorn as uc
from unicorn import arm_const as reg
from p67_identity import BASE, PACK, PORT, read_ap


def build(checkout):
    sys.path[:0] = [str(checkout / "scripts/tests"), str(checkout / "tests/hook")]
    from test_service_timer_pump import build_image
    from test_thumb import load_elf
    with tempfile.TemporaryDirectory() as tmp:
        wrapper = f'#include "{Path(__file__).resolve().with_suffix(".c")}"\n'
        try:
            return build_image(Path(tmp), PACK["target_id"], [], "clang", "ld.lld", load_elf,
                               wrapper_source=wrapper, exports=("exercise",),
                               sources=("manager/service/canopus_supervisor.c",
                                        "runtime/module/canopus_module.c", "sdk/c/canopus_aeabi_mem.c"))
        except subprocess.CalledProcessError as error:
            raise RuntimeError(error.stderr) from error


def check_ap(ap):
    evidence = json.loads((PORT / "evidence/EVID-P67-4060-DRIVER-001.json").read_text())
    assert hashlib.sha256(ap).hexdigest() == PACK["firmware_sha256"] == evidence["firmware_sha256"]
    decoder = Cs(CS_ARCH_ARM, CS_MODE_MCLASS | CS_MODE_THUMB)
    decoder.detail = True

    def ins(at):
        return next(decoder.disasm(ap[at-BASE:at-BASE+4], at))

    def literal(at):
        load = ins(at)
        assert load.mnemonic == "ldr"
        offset = ((at + 4) & ~3) + load.operands[1].mem.disp - BASE
        return struct.unpack_from("<I", ap, offset)[0]

    for key, site in evidence["calls"].items():
        record = json.loads((PORT / "symbols" / f"{PACK['target_id']}.{key}.json").read_text())
        assert record["approval_state"] == "PENDING" and "callable_address" not in record
        branch = ins(int(site, 16))
        assert branch.mnemonic in ("bl", "b.w")
        assert branch.operands[0].imm == int(record["entry_address"], 16)
    layout = json.loads(next((PORT / "types").glob("*.file_operations.v1.json")).read_text())
    for key, addr in zip(("/dev/null", "/dev/zero"), (0x0c9f0680, 0x0c9f0714)):
        assert literal(addr) == int(evidence["tables"][key], 16) + 0x20000000
        assert ap.startswith(key.encode() + b"\0", literal(addr + 2) - 0x20000000 - BASE)
        assert ins(addr + 12).operands[0].imm == 0x0ca03394
    assert literal(0x0c9f0714) - literal(0x0c9f0680) == layout["size"] == 48
    offsets = {field["name"]: field["offset"] for field in layout["fields"]}
    for name, at in dict(open=0x0ca2bb22, close=0x0ca29d64, read=0x0ca2c696,
                         write=0x0ca2dd9e, readv=0x0ca2c660, writev=0x0ca2dd42).items():
        assert ins(at).mnemonic == "ldr" and ins(at).operands[1].mem.disp == offsets[name]
    # Verify modlib_insert / modlib_remove safe-unload and driver VFS error/busy semantics
    for at, mnemonic, op_str in (
        (0x0ca433c0, "movs", "r3, #0x11"),
        (0x0ca43436, "ldrb.w", "r4, [r0, #0x88]"),
        (0x0ca434b2, "mvn", "r4, #0xf"),
        (0x0ca43462, "blx", "r4"),
        (0x0ca434fc, "rsbs", "r3, r4, #0"),
        (0x0ca43500, "mov.w", "r4, #-1"),
        (0x0ca033ca, "str.w", "r8, [r2, #0x14]"),
        (0x0ca033d8, "str", "r6, [r2, #0x20]"),
        (0x0ca13c74, "mvn", "r4, #0x10"),
        (0x0ca13a38, "mvn", "r0, #0xf"),
        (0x0c9f0668, "movs", "r2, #5"),
        (0x0c9f066c, "bl", "#0xca2bd2c"),
    ):
        op = ins(at)
        assert (op.mnemonic, op.op_str) == (mnemonic, op_str), (hex(at), op.mnemonic, op.op_str)


def run(image, ap, scenario):
    blob, segments, symbols = image
    cpu = uc.Uc(uc.UC_ARCH_ARM, uc.UC_MODE_MCLASS | uc.UC_MODE_THUMB)
    cpu.mem_map(0x20000000, 0x400000)
    for kind, offset, addr, _, size, *_ in segments:
        if kind == 1 and size:
            cpu.mem_write(addr, blob[offset:offset+size])
    cpu.mem_map(BASE, (len(ap) + 4095) & ~4095, uc.UC_PROT_READ)
    cpu.mem_write(BASE, ap)
    if scenario == 1:
        cpu.mem_write(BASE + ap.index(PACK["firmware_build"].encode() + b"\n"), b"!")
    cpu.reg_write(reg.UC_ARM_REG_R0, scenario)
    cpu.reg_write(reg.UC_ARM_REG_SP, 0x203f0000)
    cpu.reg_write(reg.UC_ARM_REG_LR, 0x203ff001)
    cpu.emu_start(symbols["exercise"] | 1, 0x203ff000, count=500000)
    assert cpu.reg_read(reg.UC_ARM_REG_PC) == 0x203ff000
    line = cpu.reg_read(reg.UC_ARM_REG_R0)
    assert not line, f"p67_driver.c scenario {scenario} failed on line {line}"


if __name__ == "__main__":
    ap = read_ap(PACK["firmware_version"])
    check_ap(ap)
    image = build(Path(sys.argv[1]).resolve())
    for scenario in range(8):
        run(image, ap, scenario)
    print(".060 Supervisor driver layout, ownership, rollback, blocked stale I/O and CMR1 slot matching passed")
