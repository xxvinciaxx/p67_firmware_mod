"""Execute the generated guard against read-only AP data in a Thumb emulator.

Requires Python 3.11+, unicorn, clang, ld.lld and llvm-objcopy on PATH.
Only our guard is executable. Firmware bytes are mapped as data.
"""
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import tomllib
import zipfile

from unicorn import Uc, UC_ARCH_ARM, UC_MODE_THUMB, UC_MODE_MCLASS, UC_PROT_READ, UC_PROT_EXEC
from unicorn.arm_const import UC_ARM_REG_LR, UC_ARM_REG_PC, UC_ARM_REG_R0, UC_ARM_REG_SP

ROOT = Path(__file__).resolve().parents[1]
PORT = ROOT / "canopus/ports/xiaomi-band-10-pro-4.103.060"
PACK = tomllib.loads((PORT / "target.toml").read_text())
EVIDENCE = json.loads((PORT / "evidence/EVID-P67-4060-ID-001.json").read_text())
BASE = int(EVIDENCE["ap_base"], 16)
CODE = 0x100000
STOP = CODE + 0xff0


def compile_guard(extra=None, includes=()):
    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp, "guard.c")
        source.write_text(extra or '''#include "canopus_target_config.h"
#include "canopus_veneer.h"
_Static_assert(CANOPUS_SUP_PLATFORM_COMPLETE == 0, "incomplete platform");
int probe(void) { return canopus_identity_guard(); }
''')
        subprocess.run(["clang", "--target=arm-none-eabi", "-mcpu=cortex-m33", "-mthumb",
                        "-Oz", "-ffreestanding", *[f"-I{path}" for path in includes], "-I", str(PORT / "generated"), "-c", "guard.c",
                        "-o", "guard.o"], cwd=tmp, check=True)
        Path(tmp, "guard.ld").write_text("""
ENTRY(probe)
SECTIONS {
  . = 0x100000;
  .text : { *(.text*) *(.rodata*) }
  /DISCARD/ : { *(.ARM.exidx*) }
}
""")
        subprocess.run(["ld.lld", "-T", "guard.ld", "guard.o", "-o", "guard.elf"], cwd=tmp, check=True)
        subprocess.run(["llvm-objcopy", "-O", "binary", "guard.elf", "guard.bin"], cwd=tmp, check=True)
        entry = struct.unpack_from("<I", Path(tmp, "guard.elf").read_bytes(), 24)[0]
        code = Path(tmp, "guard.bin").read_bytes()
        assert len(code) < STOP - CODE and CODE <= entry < CODE + len(code)
        return code, entry


def read_ap(version):
    path = ROOT / "firmware" / version / f"p67cn_{version}.bin"
    expected = (path.parent / "SHA256SUMS.txt").read_text().split()[0]
    with path.open("rb") as f:
        assert hashlib.file_digest(f, "sha256").hexdigest() == expected
    with zipfile.ZipFile(path) as archive:
        return archive.read("vela_ap.bin")


def execute(code, entry, image, minimum=0, offset=None, setup=None):
    emu = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
    emu.mem_map(CODE, 4096, UC_PROT_READ | UC_PROT_EXEC)
    emu.mem_write(CODE, code)
    emu.mem_map(0x20000000, 4096)
    # Pad shorter images with zeroes so the comparison can reject them.
    emu.mem_map(BASE, (max(minimum, len(image)) + 4095) & ~4095, UC_PROT_READ)
    emu.mem_write(BASE, image)
    if offset is not None:
        emu.mem_write(BASE + offset, b"X")
    if setup:
        setup(emu)
    emu.reg_write(UC_ARM_REG_SP, 0x20001000)
    emu.reg_write(UC_ARM_REG_LR, STOP | 1)
    emu.emu_start(entry, STOP, count=10000)
    assert emu.reg_read(UC_ARM_REG_PC) == STOP
    return emu


def main():
    assert PACK["status"] == "frozen" and PACK["capabilities"] == []
    assert PACK["identity_terminator"] == "line"
    ap = read_ap(PACK["firmware_version"])
    assert len(ap) == EVIDENCE["ap_bytes"]
    assert hashlib.sha256(ap).hexdigest() == PACK["firmware_sha256"] == EVIDENCE["firmware_sha256"]
    assert ap[16:20] == bytes.fromhex("14480047")
    assert struct.unpack_from("<I", ap, 0x64)[0] == BASE + 0x15
    code, entry = compile_guard()

    def check(image, expected, offset=None):
        emu = execute(code, entry, image, len(ap), offset)
        actual = emu.reg_read(UC_ARM_REG_R0)
        assert actual == expected & 0xffffffff, (offset, actual)

    check(ap, 0)
    check(read_ap("3.101.043"), -1)
    for key, value, result in [("ro.build.version", PACK["firmware_version"], -1),
                               ("ro.build.id", PACK["firmware_build"], -1)]:
        token = (key + "=" + value + "\n").encode()
        assert ap.count(token) == 1
        start = ap.index(token) + len(key) + 1
        assert start == int(EVIDENCE["properties"][key], 16)
        check(ap, result, start)
        check(ap, result, start + len(value))
    print("4.103.060 guard passed, rejected .043 and four altered identity tokens")


if __name__ == "__main__":
    main()
