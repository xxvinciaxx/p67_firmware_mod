"""Run Supervisor startup, CPC2 queries and teardown in an isolated Cortex-M33 model."""
from pathlib import Path
import subprocess
import sys
import tempfile

import unicorn as uc
from unicorn import arm_const as reg
from p67_identity import BASE, PACK, ROOT, read_ap

sys.path.insert(0, str(ROOT / "probes/p67_m1"))
from replay import records


def compile_mailbox(checkout):
    sys.path[:0] = [str(checkout / "scripts/tests"), str(checkout / "tests/hook")]
    from test_service_timer_pump import build_image
    from test_thumb import load_elf

    sources = [
        "runtime/control/canopus_control.c", "manager/protocol/canopus_protocol.c",
        *("manager/service/canopus_supervisor" + suffix + ".c"
          for suffix in ("", "_module", "_boot", "_upload", "_services", "_connect")),
        "manager/package/canopus_installer_bundle.c", "runtime/i18n/canopus_catalog.c",
        "runtime/module/canopus_module.c", "runtime/hook/canopus_hook.c",
        "runtime/ui/canopus_ui.c", "third_party/sha256/sha256.c", "sdk/c/canopus_aeabi_mem.c",
    ]
    with tempfile.TemporaryDirectory() as tmp:
        try:
            # HOST disables boot integration. The build still targets freestanding Thumb.
            defines = ["-DCANOPUS_HOST=1", "-I" + str(ROOT / "tests")]
            return build_image(Path(tmp), PACK["target_id"], defines,
                               "clang", "ld.lld", load_elf,
                               wrapper_source=Path(__file__).with_suffix(".c").read_text(),
                               exports=("exercise", "requests", "replies"), sources=sources)
        except subprocess.CalledProcessError as error:
            raise RuntimeError(error.stderr) from error


def exercise(image, ap, scenario):
    blob, segments, symbols = image
    cpu = uc.Uc(uc.UC_ARCH_ARM, uc.UC_MODE_MCLASS | uc.UC_MODE_THUMB)
    # The real driver registration checks both identity strings before binding.
    cpu.mem_map(BASE, (len(ap) + 4095) & ~4095, uc.UC_PROT_READ)
    cpu.mem_write(BASE, ap)
    if scenario == 1:
        cpu.mem_write(BASE + ap.index(PACK["firmware_build"].encode() + b"\n"), b"!")
    for kind, offset, addr, _, size, memsize, flags, _ in segments:
        if kind != 1 or not memsize:
            continue
        start = addr & ~4095
        stop = (addr + memsize + 4095) & ~4095
        assert flags in (4, 5, 6)
        access = {4: uc.UC_PROT_READ, 5: uc.UC_PROT_READ | uc.UC_PROT_EXEC,
                  6: uc.UC_PROT_READ | uc.UC_PROT_WRITE}[flags]
        cpu.mem_map(start, stop - start, access)
        if size:
            cpu.mem_write(addr, blob[offset:offset + size])
    cpu.mem_map(0x203e0000, 0x10000, uc.UC_PROT_READ | uc.UC_PROT_WRITE)
    cpu.reg_write(reg.UC_ARM_REG_R0, scenario)
    cpu.reg_write(reg.UC_ARM_REG_SP, 0x203f0000)
    cpu.reg_write(reg.UC_ARM_REG_LR, 0x203ff001)
    cpu.emu_start(symbols["exercise"] | 1, 0x203ff000, count=1_000_000)
    assert cpu.reg_read(reg.UC_ARM_REG_PC) == 0x203ff000
    assert cpu.reg_read(reg.UC_ARM_REG_SP) == 0x203f0000
    line = cpu.reg_read(reg.UC_ARM_REG_R0)
    assert not line, f"p67_mailbox.c scenario {scenario} failed on line {line}"
    if scenario != 0:
        return
    fixture = records(PACK["target_id"])
    for i in range(2):
        for symbol, name, size in (("requests", "query", 36), ("replies", "reply", 124)):
            key = f"{name}{i+1}"
            actual = bytes(cpu.mem_read(symbols[symbol] + i * size, size))
            assert fixture[key] == actual, (key, actual.hex(), fixture[key].hex())
    print(".060 Cortex-M33 Supervisor drivers matched both CPC2 exchanges and clean teardown (320 bytes)")


if __name__ == "__main__":
    image = compile_mailbox(Path(sys.argv[1]).resolve())
    ap = read_ap(PACK["firmware_version"])
    for scenario in range(15):
        exercise(image, ap, scenario)
    print(".060 Supervisor constructor and destructor passed 15 offline startup cases")
