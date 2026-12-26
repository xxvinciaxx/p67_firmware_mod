"""Rebuild and run all eight packaged .060 watchfaces."""
import argparse
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from p67_identity import PACK, ROOT, read_ap

sys.path.insert(0, str(ROOT / "probes/p67_m1"))
from build import (ABI_OUTPUT, FILES_OUTPUT, LOADLIB_OUTPUT, OUTPUT, PACKAGE_OUTPUT,
                   PRELOAD_OUTPUT, REPLAY_OUTPUT, TIMING_OUTPUT, ENTRY, SAMPLE, PLAIN, build, contents)
from replay import records


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("upstream", nargs="?", help="prepared checkout passed by run_060.sh")
parser.add_argument("--lua54-reference", nargs=2, type=Path, metavar=("GENERIC", "DLOPEN"),
                    help="check loadlib errors and startup module visibility in two Lua 5.4.0 builds")
args = parser.parse_args()

with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp, "face.bin")
    script = build(path)
    assert path.read_bytes() == OUTPUT.read_bytes(), "Rebuild with python3 probes/p67_m1/build.py"
    assert b"\x7fELF" not in path.read_bytes()
    ap = read_ap(PACK["firmware_version"])
    start = ap.index(b"ro.build.version=" + PACK["firmware_version"].encode() + b"\n")
    props = ap[start:ap.index(b"\0", start)]
    assert b"ro.build.id=" + PACK["firmware_build"].encode() + b"\n" in props
    lua = Path(tmp, "main.lua")
    lua.write_bytes(script)
    subprocess.run(["lua", Path(__file__).with_suffix(".lua"), lua, props.decode()], check=True)

    script = build(path, "abi")
    assert path.read_bytes() == ABI_OUTPUT.read_bytes(), "Rebuild with python3 probes/p67_m1/build.py"
    assert b"\x7fELF" not in path.read_bytes()
    # Keep the script executable by the harness while SCRIPT_PATH points to
    # an empty directory. Host Lua must produce the failure, not a stub.
    empty = Path(tmp, "empty")
    empty.mkdir()
    sample = Path(tmp, "sample.bin")
    sample.write_bytes(contents(path)[SAMPLE])
    lua.write_bytes(script)
    subprocess.run(["lua", Path(__file__).with_name("p67_abi.lua"), lua, props.decode(), sample, empty],
                   check=True)

    script = build(path, "files")
    assert path.read_bytes() == FILES_OUTPUT.read_bytes(), "Rebuild with python3 probes/p67_m1/build.py"
    assert b"\x7fELF" not in path.read_bytes()
    resources = contents(path)
    assert resources[SAMPLE] == sample.read_bytes()
    assert len(resources[PLAIN]) == 40 and resources[PLAIN].isascii() and b"\0" not in resources[PLAIN]
    for name, data in resources.items():
        Path(tmp, Path(name).name).write_bytes(data)
    subprocess.run(["lua", Path(__file__).with_name("p67_files.lua"), tmp, props.decode(), empty],
                   check=True)
    assert not any(empty.iterdir())

    script = build(path, "replay")
    assert path.read_bytes() == REPLAY_OUTPUT.read_bytes(), "Rebuild with python3 probes/p67_m1/build.py"
    assert contents(path) == {ENTRY: script}
    assert b"\x7fELF" not in path.read_bytes() and script.isascii()
    # Decode the four literals independently of the builder. Only protocol data is embedded.
    literals = re.findall(rb'"((?:\\[0-9]{3})+)"', script)
    embedded = [bytes(int(v) for v in data.split(b"\\")[1:]) for data in literals]
    fixtures = records(PACK["target_id"])
    assert embedded == [fixtures[k] for k in ("query1", "query2", "reply1", "reply2")]
    lua.write_bytes(script)
    subprocess.run(["lua", Path(__file__).with_name("p67_replay.lua"), lua], cwd=empty, check=True)
    assert not any(empty.iterdir())

    script = build(path, "package")
    assert path.read_bytes() == PACKAGE_OUTPUT.read_bytes(), "Rebuild with python3 probes/p67_m1/build.py"
    assert contents(path) == {ENTRY: script}
    assert b"\x7fELF" not in path.read_bytes() and script.isascii()
    lua.write_bytes(script)
    subprocess.run(["lua", Path(__file__).with_name("p67_package.lua"), lua], cwd=empty, check=True)
    assert not any(empty.iterdir())

    script = build(path, "loadlib")
    assert path.read_bytes() == LOADLIB_OUTPUT.read_bytes(), "Rebuild with python3 probes/p67_m1/build.py"
    assert contents(path) == {ENTRY: script}
    assert b"\x7fELF" not in path.read_bytes() and script.isascii()
    lua.write_bytes(script)
    check = [Path(__file__).resolve().with_name("p67_loadlib.lua"), lua, props.decode()]
    subprocess.run(["lua", *check], cwd=empty, check=True)
    if args.lua54_reference:
        for binary, reason in zip(args.lua54_reference, ("absent", "open")):
            subprocess.run([binary.resolve(), "-E", *check, reason], cwd=empty, check=True)
    assert not any(empty.iterdir())

    for name, artifact in (("preload", PRELOAD_OUTPUT), ("timing", TIMING_OUTPUT)):
        script = build(path, name)
        assert path.read_bytes() == artifact.read_bytes(), "Rebuild with python3 probes/p67_m1/build.py"
        assert contents(path) == {ENTRY: script}
        assert b"\x7fELF" not in path.read_bytes() and script.isascii()
        lua.write_bytes(script)
        snapshot = [Path(__file__).resolve().with_name(f"p67_{name}.lua"), lua]
        subprocess.run(["lua", *snapshot], cwd=empty, check=True)
        for binary in args.lua54_reference or ():
            subprocess.run([binary.resolve(), "-E", *snapshot, "--reference"], cwd=empty, check=True)
        assert not any(empty.iterdir())
