"""Compare .060 REL with LLD, then run the relocated local fixture in isolation."""
from hashlib import sha256
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from capstone import Cs, CS_ARCH_ARM, CS_MODE_THUMB, CS_MODE_MCLASS
from elftools.elf.elffile import ELFFile
import unicorn as uc
from unicorn import arm_const as reg

from p67_identity import BASE, PACK, PORT, read_ap

RAM = 0x20000000
STOP = 0x100000
SECTIONS = (".text.first", ".text.second", ".rodata.words", ".data.check",
            ".init_array", ".fini_array")


def relocation_cpu(ap, doc):
    assert sha256(ap).hexdigest() == doc["firmware_sha256"] == PACK["firmware_sha256"]
    decoder = Cs(CS_ARCH_ARM, CS_MODE_MCLASS | CS_MODE_THUMB)
    decoder.detail = True
    for key in ("rel", "rela"):
        call = int(doc[key + "_call"], 16)
        ins = next(decoder.disasm(ap[call-BASE:call-BASE+4], call))
        assert ins.mnemonic == "bl" and ins.operands[0].imm == int(doc[key], 16)
    # Only the two bounded leaf routines and their literal pool are present.
    # The fixture, ELF header fields and stack are non-executable.
    cpu = uc.Uc(uc.UC_ARCH_ARM, uc.UC_MODE_THUMB | uc.UC_MODE_MCLASS)
    start, end = int(doc["rel"], 16), int(doc["rela"], 16) + 16
    cpu.mem_map(start & ~4095, 4096, uc.UC_PROT_READ | uc.UC_PROT_EXEC)
    cpu.mem_write(start, ap[start-BASE:end-BASE])
    cpu.mem_map(RAM, 0x10000, uc.UC_PROT_READ | uc.UC_PROT_WRITE)

    def apply(kind, record, sym, place):
        cpu.mem_write(RAM, record)
        cpu.mem_write(RAM + 32, sym)
        for r, value in enumerate((RAM, RAM + 32, place, 0)):
            cpu.reg_write(reg.UC_ARM_REG_R0 + r, value)
        cpu.reg_write(reg.UC_ARM_REG_SP, RAM + 0x10000)
        cpu.reg_write(reg.UC_ARM_REG_LR, STOP | 1)
        cpu.emu_start(int(doc[kind], 16) | 1, STOP, count=256)
        assert cpu.reg_read(reg.UC_ARM_REG_PC) == STOP
        return cpu.reg_read(reg.UC_ARM_REG_R0)
    return cpu, apply


def verify(checkout, obj, error=None):
    result = subprocess.run(["target/debug/canopus", "verify", str(obj), "--target",
                             PACK["target_id"], "--targets-dir", "targets"], cwd=checkout,
                            capture_output=True, text=True)
    output = result.stdout + result.stderr
    if error is None:
        assert result.returncode == 0, output
    else:
        assert result.returncode != 0 and error in output, output


def check_lifecycle(relocated, ref):
    # No firmware in this second CPU. Execute only our own relocated text.
    cpu = uc.Uc(uc.UC_ARCH_ARM, uc.UC_MODE_THUMB | uc.UC_MODE_MCLASS)
    for name in SECTIONS:
        section = ref.get_section_by_name(name)
        start = section["sh_addr"]
        assert start % 4096 == 0 and 0 < section["sh_size"] <= 4096
        flags = uc.UC_PROT_READ
        if name.startswith(".text."):
            flags |= uc.UC_PROT_EXEC
        elif name == ".data.check":
            flags |= uc.UC_PROT_WRITE
        cpu.mem_map(start, 4096, flags)
        cpu.mem_write(start, bytes(relocated.mem_read(start, section["sh_size"])))
    cpu.mem_map(RAM, 4096, uc.UC_PROT_READ | uc.UC_PROT_WRITE)

    def word(name):
        section = ref.get_section_by_name(name)
        assert section["sh_size"] == 4
        return struct.unpack("<I", cpu.mem_read(section["sh_addr"], 4))[0]

    assert word(".data.check") == 7
    for name, expected in ((".init_array", 9), (".fini_array", 7)):
        entry = word(name)
        assert entry & 1, name
        cpu.reg_write(reg.UC_ARM_REG_LR, STOP | 1)
        cpu.reg_write(reg.UC_ARM_REG_SP, RAM + 4096)
        cpu.reg_write(reg.UC_ARM_REG_R0, 0)
        cpu.emu_start(entry, STOP, count=64)
        assert cpu.reg_read(reg.UC_ARM_REG_PC) == STOP, name
        assert cpu.reg_read(reg.UC_ARM_REG_SP) == RAM + 4096, name
        assert word(".data.check") == expected, name


def exercise(checkout, tmp):
    doc = json.loads((PORT / "evidence/EVID-P67-4060-REL-001.json").read_text())
    cpu, apply = relocation_cpu(read_ap(PACK["firmware_version"]), doc)
    obj, script, linked = tmp / "thumb.o", tmp / "ref.ld", tmp / "ref.elf"
    subprocess.run(["clang", "--target=arm-none-eabi", "-mcpu=cortex-m33", "-mthumb",
                    "-c", Path(__file__).with_suffix(".s"), "-o", obj], check=True)
    verify(checkout, obj)
    script.write_text("ENTRY(first)\nSECTIONS {\n" + "".join(
        f"  {name} {RAM + 0x4000 + i * 0x1000:#x} : {{ *({name}) }}\n"
        for i, name in enumerate(SECTIONS)) + "}\n")
    subprocess.run(["ld.lld", "-T", script, obj, "-o", linked], check=True)
    seen = []
    with obj.open("rb") as f, linked.open("rb") as g:
        src, ref = ELFFile(f), ELFFile(g)
        for name in SECTIONS:
            dest = ref.get_section_by_name(name)
            start = dest["sh_addr"]
            cpu.mem_write(start, src.get_section_by_name(name).data())
            rels = src.get_section_by_name(".rel" + name)
            if rels is None:
                assert name == ".data.check" and cpu.mem_read(start, dest["sh_size"]) == dest.data()
                continue
            syms = src.get_section(rels["sh_link"])
            for r in rels.iter_relocations():
                sym = syms.get_symbol(r["r_info_sym"])
                section = src.get_section(sym["st_shndx"])
                value = ref.get_section_by_name(section.name)["sh_addr"] + sym["st_value"]
                info = 2 if sym["st_info"]["type"] == "STT_FUNC" else 0
                resolved = struct.pack("<IIIBBH", 0, value, sym["st_size"], info, 0, 1)
                record = struct.pack("<II", r["r_offset"], r["r_info"])
                assert apply("rel", record, resolved, start + r["r_offset"]) == 0
                seen.append(r["r_info_type"])
            actual = cpu.mem_read(start, len(dest.data()))
            assert actual == dest.data(), (name, actual.hex(), dest.data().hex())
        assert len(seen) == 16
        assert set(seen) == {rule["arm_type"] for rule in PACK["loader_profile"]["relocations"]}
        check_lifecycle(cpu, ref)
        # Use a known local data symbol and a scratch word for rejection cases.
        start = RAM + 0x1000
        resolved = struct.pack("<IIIBBH", 0, start + 4, 4, 1, 0, 1)
        assert apply("rela", struct.pack("<III", 0, 2, 0), resolved, start) == (-38 & 0xffffffff)
        assert apply("rel", struct.pack("<II", 0, 3), resolved, start) == (-22 & 0xffffffff)
        bad = tmp / "rejected.o"
        raw = bytearray(obj.read_bytes())
        raw[src.get_section_by_name(".rel.init_array")["sh_offset"] + 4] = 3
        bad.write_bytes(raw)
        verify(checkout, bad, "relocation type 3")
        # Verify by section type even when the section name still reads .rel.*.
        raw = bytearray(obj.read_bytes())
        idx = src.get_section_index(".rel.init_array")
        struct.pack_into("<I", raw, src["e_shoff"] + idx * src["e_shentsize"] + 4, 4)
        bad.write_bytes(raw)
        verify(checkout, bad, "SHT_RELA")
    print(f".060 REL matches LLD for {len(seen)} records ({len(set(seen))} types), init/fini passed, REL32 and RELA rejected")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(sys.argv[1]).resolve(), Path(directory))
