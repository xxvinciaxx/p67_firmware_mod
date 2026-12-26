"""Validate the stock loader call chain and exercise the pinned SDK in Thumb mode."""
import hashlib
import json
from pathlib import Path
import struct
import sys

from capstone import Cs, CS_ARCH_ARM, CS_MODE_MCLASS, CS_MODE_THUMB
from p67_identity import BASE, PACK, PORT, ROOT, UC_ARM_REG_R0, compile_guard, execute, read_ap


def check_loader(ap):
    evidence = json.loads((PORT / "evidence/EVID-P67-4060-MODLIB-001.json").read_text())
    assert hashlib.sha256(ap).hexdigest() == PACK["firmware_sha256"] == evidence["firmware_sha256"]
    assert PACK["loader"] == "nuttx-modlib-elf32-rel" and PACK["status"] == "frozen"
    assert PACK["loader_profile"]["persistent_autoload"] is False and not PACK["capabilities"]
    decoder = Cs(CS_ARCH_ARM, CS_MODE_MCLASS | CS_MODE_THUMB)
    decoder.detail = True

    def instruction(addr, mnemonic):
        ins = next(decoder.disasm(ap[addr-BASE:addr-BASE+4], addr))
        assert ins.mnemonic == mnemonic, (hex(addr), ins)
        return ins

    def string(addr):
        start = addr - 0x20000000 - BASE
        assert 0 <= start < len(ap)
        return ap[start:ap.index(0, start)].decode()

    for name, row in evidence["commands"].items():
        key, handler, argc, usage = struct.unpack_from("<4I", ap, int(row["row"], 16) - BASE)
        assert (string(key), handler, argc, string(usage)) == (
            name, int(row["handler"], 16), row["argc"] * 257, row["usage"])
    for name, call in evidence["calls"].items():
        symbol = json.loads((PORT / "symbols" / f"{PACK['target_id']}.{name}.json").read_text())
        assert symbol["approval_state"] == "PENDING" and symbol["policy"] == "restricted"
        assert "callable_address" not in symbol
        site, entry = int(call["site"], 16), int(symbol["entry_address"], 16)
        assert instruction(site, "bl").operands[0].imm == entry
        assert instruction(entry + 10, "b.w").operands[0].imm == int(call["implementation"], 16)
    assert instruction(0x0c208f42, "ldrd").op_str == "r0, r1, [r2, #4]"
    assert instruction(0x0c208f84, "ldr").op_str == "r0, [r2, #4]"
    for addr in (0x0ca433e2, 0x0ca433fc):
        assert instruction(addr, "blx").op_str == "r3"


def check_registration(ap, checkout, sample):
    code, entry = compile_guard(Path(__file__).with_suffix(".c").read_text(),
                                [Path(__file__).resolve().parent, checkout.resolve() / "sdk/c"])
    for fd, written, closed, mismatch, expected in [
            (7, 40, 0, False, 0), (7, 40, -1, False, 0), (7, 39, 0, False, -1),
            (7, -1, 0, False, -1), (-1, 40, 0, False, -1), (7, 40, 0, True, -1)]:
        ram = 0x20000000
        offset = ap.index(PACK["firmware_build"].encode() + b"\n") if mismatch else None
        emu = execute(code, entry, ap, offset=offset, setup=lambda cpu:
                      cpu.mem_write(ram, struct.pack("<3i", fd, written, closed)))
        assert emu.reg_read(UC_ARM_REG_R0) == expected & 0xffffffff
        opened, writes, closes, path, flags, wfd, cfd, size = struct.unpack(
            "<8I", emu.mem_read(ram + 12, 32))
        sent = int(not mismatch and fd >= 0)
        assert (opened, writes, closes) == (int(not mismatch), sent, sent)
        if opened:
            assert emu.mem_read(path, 13) == b"/dev/canopus\0" and flags == 2
        if sent:
            assert (wfd, cfd, size) == (fd, fd, 40)
            frame = bytes(emu.mem_read(ram + 44, 40))
            # Strip the emulated descriptor address before comparing with inert test data.
            assert frame[:4] + bytes(4) + frame[8:] == sample
            magic, descriptor, module = struct.unpack("<4sI32s", frame)
            assert magic == b"CMR1" and module == b"p67.probe".ljust(32, b"\0")
            assert emu.mem_read(descriptor + 12, 32) == module
            assert emu.mem_read(descriptor + 92, 32).rstrip(b"\0") == PACK["target_id"].encode()


if __name__ == "__main__":
    sys.path.insert(0, str(ROOT / "probes/p67_m1"))
    from build import ABI_OUTPUT, SAMPLE, contents

    image = read_ap(PACK["firmware_version"])
    check_loader(image)
    check_registration(image, Path(sys.argv[1]), contents(ABI_OUTPUT)[SAMPLE])
    print("p67 .060 stock loader references and six SDK registration cases matched the ABI sample where written")
