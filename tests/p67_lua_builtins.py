"""Optional host comparison of openVela built-ins and standard Lua preloads."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def check(apps, lua):
    # Only compile the pinned openVela example and interpreter initializer.
    # The four optional packages are neither built nor imported.
    inputs = {
        "interpreters/lua/nuttx_linit.c": "0f2781197b903ed8fb88a7f82b42531458857e77ebbf96acee846182745a123b",
        "examples/lua_module/luamod_hello.c": "1ed95543fe1970769d216330c56980ee4d07742e5d6e69521a4a57ae4d1be28e",
    }
    module_dir = apps / "interpreters/luamodules"
    for folder, name in (("cjson", "cjson"), ("lfs", "lfs"), ("luasyslog", "lsyslog"), ("luv", "luv")):
        makefile = (module_dir / folder / "Makefile").read_text()
        assert re.findall(r"^LUAMODNAME\s*=\s*(\w+)$", makefile, re.M) == [name]

    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        for rel, expected in inputs.items():
            data = (apps / rel).read_bytes()
            if hashlib.sha256(data).hexdigest() != expected:
                raise ValueError(f"Unexpected openVela source: {rel}")
            (work / Path(rel).name).write_bytes(data)
        # Model the generated registration headers with a minimal core plus hello.
        (work / "nuttx").mkdir()
        (work / "nuttx/config.h").write_text("#define CONFIG_INTERPRETER_LUA_CORELIBS 1\n")
        (work / "luamod_proto.h").write_text("int luaopen_hello(lua_State *L);\n")
        (work / "luamod_list.h").write_text(
            '{"package", luaopen_package},\n{"string", luaopen_string},\n{"hello", luaopen_hello},\n')
        subprocess.run([os.environ.get("CC", "cc"), "-std=c11", "-I.", "-I", lua,
                        "nuttx_linit.c", "luamod_hello.c", lua / "lua.o", lua / "liblua.a",
                        "-lm", "-o", "reference"], cwd=work, check=True)
        # The Lua CLI expects other standard libraries for its usual interactive
        # startup. Run a fixed expression with environment initialization off.
        subprocess.run([work / "reference", "-E", "-e", """
            assert(_VERSION == "Lua 5.4")
            assert(package.preload.hello == nil and package.loaded.hello == hello)
            assert(type(hello) == "table" and require("hello").say_hello() == "Hello World!")
            assert(package.loaded.string == string and package.preload.string == nil)
            package.preload.sample = function() return {} end
            assert(package.loaded.sample == nil)
            local sample = require("sample")
            assert(package.loaded.sample == sample and type(package.preload.sample) == "function")
            print("openVela hello starts loaded without a preload entry. The sample starts preloaded.")
        """], cwd=work, check=True)


if __name__ == "__main__":
    check(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
