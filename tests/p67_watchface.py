"""Check the .060 Lua build markers, factory watchfaces and upstream installer prerequisites."""
from pathlib import Path
import re
import runpy
import struct
import subprocess
import sys
import tomllib
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from probes.p67_probe.p67_pack import MAGIC, read_block
from tools.p67_inventory import verified_ota
from tools.prepare_p67 import PIN


PACK = tomllib.loads((ROOT / "canopus/ports/xiaomi-band-10-pro-4.103.060/target.toml").read_text())


def lua_package_markers(ap):
    # Lua 5.4.0 registers the public function even with a disabled backend.
    # Literals alone cannot establish which implementation a watchface uses.
    for literal in (
        b"Lua 5.4.0  Copyright (C) 1994-2020 Lua.org, PUC-Rio",
        b"loadlib", b"cpath", b"searchers",
        b"dynamic libraries not enabled; check your Lua installation", b"absent",
    ):
        assert ap.count(b"\0" + literal + b"\0") == 1, literal
    print("p67 .060 AP contains Lua 5.4.0 package names and the disabled-linker diagnostic")


def factory_faces(resource):
    # ROMFS resource.bin has a 32-byte header including the padded filename.
    faces = {}
    for hit in re.finditer(rb"resource\.bin\x00", resource):
        start = hit.start() + 16
        size = struct.unpack_from(">I", resource, start - 24)[0]
        face = resource[start:start + size]
        assert len(face) == size and struct.unpack_from("<I", face)[0] == MAGIC
        face_id = face[40:52].rstrip(b"\0").decode()
        assert face_id.isdigit() and face_id not in faces
        faces[face_id] = face
    assert len(faces) == 17
    assert all(b"\x7fELF" not in face for face in faces.values())
    assert {key for key, face in faces.items() if b".lua" in face} == {"120917385439"}

    # This Lua face uses 0xa0-byte style headers, unlike the two shortcut faces.
    face = faces["120917385439"]
    assert struct.unpack_from("<H", face, 0x1c)[0] == 6
    scripts = []
    for i in range(6):
        style = 0xa8 + i * 0xa0
        assert struct.unpack_from("<I", face, style)[0] == 0x80000000
        count, table = struct.unpack_from("<II", face, style + 6 * 8)
        assets = {}
        for j in range(count):
            offset, size = struct.unpack_from("<II", face, table + j * 16 + 8)
            block = read_block(face, offset)
            assert block["length"] == size and offset + size <= len(face)
            assert block["name"] not in assets
            assets[block["name"]] = block["data"]
        for name, source in assets.items():
            if not name.endswith(".lua"):
                continue
            scripts.append(name)
            # Literal calls in these three pinned scripts, not a runtime API inventory.
            code = re.sub(rb"--[^\n]*", b"", source)
            assert re.findall(rb'\brequire\("([^"]+)"\)', code) == [b"lvgl"]
            assert b"lvgl.Image(" in code and b"local fsRoot = SCRIPT_PATH" in code
            assert b"io.open" not in code
            image, = re.findall(rb'imgPath\("([^"]+)"\)', code)
            assert assets[str(Path(name).with_name(image.decode()))]
    assert scripts == [f"_lua/theme{i}/theme{i}.lua" for i in (1, 2, 3)]
    print("p67 .060 factory resources: 17 faces, 3 Lua scripts with LVGL image assets")


def properties(ap, version):
    # .043 has another build.prop string before the ROMFS file.
    marker = b"build.prop\0" + bytes(5) + b"ro.build.version=" + version.encode() + b"\n"
    assert ap.count(marker) == 1, version
    start = ap.index(marker) + 16
    return ap[start:ap.index(b"\0", start)].decode()


def module_installers(upstream, props):
    # This separate product installs modules into an existing framework.
    # Only render supported reference targets. Never package a payload.
    script = "scripts/build_module_installer_prod.py"
    pinned = subprocess.check_output(["git", "-C", upstream, "show", f"{PIN}:{script}"])
    if (upstream / script).read_bytes() != pinned:
        raise ValueError("Expected the pinned Canopus module installer generator")
    builder = runpy.run_path(str(upstream / script))
    assert PACK["target_id"] not in builder["SUPPORTED"]
    product = "bluetooth-audio"
    try:
        builder["render"](product, [PACK["target_id"]])
    except ValueError as error:
        assert str(error) == "unsupported production target: " + PACK["target_id"]
    else:
        raise AssertionError("Review the new upstream .060 module installer support")

    assert "ro.build.customer_version=CONBINE_LTALM078_T" in props.splitlines()
    for model, version, endpoint in (("10-pro", "3.101.043", "/dev/canopus"),
                                     ("11", "4.100.139", "/canopus/install")):
        target = f"xiaomi-band-{model}-{version}"
        source, config = builder["render"](product, [target])
        build = config["targets"][version]["build"]
        if model == "10-pro":
            with zipfile.ZipFile(verified_ota(version)) as ota:
                matched = properties(ota.read("vela_ap.bin"), version)
            assert "ro.build.customer_version=" + build in matched.splitlines()
            key = "ro.build.customer_version"
        else:
            matched = f"ro.build.version={version}\nro.build.id={build}\n"
            key = "ro.build.id"
        subprocess.run(["lua", "-E", Path(__file__).with_name("p67_module_installer.lua"),
                        endpoint, matched, props, version, key], input=source, text=True,
                       check=True, timeout=10)
    print("Module faces: .060 rejected, matching profiles require an existing Supervisor")


def installers(upstream, ap):
    props = properties(ap, PACK["firmware_version"])
    assert "ro.build.id=" + PACK["firmware_build"] in props.splitlines()
    module_installers(upstream, props)
    installers_dir = upstream / "watchfaces/canopus-installer-prod"
    subprocess.run(["lua", Path(__file__).with_name("p67_installer.lua"),
                    installers_dir / "xiaomi-band-10-pro/main.lua", props, PACK["firmware_version"]],
                   check=True)

    entry = installers_dir / "xiaomi-band-11/main.lua"
    cases = []
    for path in sorted((upstream / "targets").glob("xiaomi-band-11-*/target.toml")):
        target = tomllib.loads(path.read_text())
        assert target["board_revision"] == "q66cn" and PACK["board_revision"] == "p67cn"
        assert target["loader"] != PACK["loader"]
        assert target["relocation_profile"] != PACK["relocation_profile"]
        assert target["target_id"] == path.parent.name
        cases.extend(target[k] for k in ("firmware_version", "firmware_build",
                                         "target_id", "firmware_sha256"))
    assert len(cases) == 6 * 4
    subprocess.run(["lua", Path(__file__).with_suffix(".lua"), entry, props, *cases], check=True)


if __name__ == "__main__":
    with zipfile.ZipFile(verified_ota(PACK["firmware_version"])) as ota:
        ap = ota.read("vela_ap.bin")
        lua_package_markers(ap)
        installers(Path(sys.argv[1]), ap)
        factory_faces(ota.read("vela_resource.bin"))
