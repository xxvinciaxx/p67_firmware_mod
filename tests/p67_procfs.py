"""Optional host test against pinned openVela sources. No firmware or live procfs access."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

# open-vela/nuttx f77620be2f574bb9e063ccf91c7d6f61428803b2
def checked(root, name, digest):
    data = (root / name).read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected openVela source: {name}")
    return data.decode()


def main(root):
    source = checked(root, "sched/module/mod_procfs.c",
                     "65cd53f6e6a3be0f451c3fdbe3db94ef4b6ae37c9c9e06aff519013ad010d5fb")
    flags = checked(root, "include/fcntl.h",
                    "dadcc432f7d69c8fbaa9b94855ce14efb3a2f930f69d72febc7fb81312e513e1")
    # Keep host system headers independent of the NuttX header tree. Use the
    # actual NuttX flag definitions, especially the nonzero O_RDONLY.
    modes = re.findall(r"^#define O_(?:RDONLY|WRONLY|RDOK|WROK|RDWR)\s+.*$", flags, re.M)
    assert len(modes) == 5
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        for name in re.findall(r"^#include <(nuttx/[^>]+|debug.h)>", source, re.M):
            header = work / name
            header.parent.mkdir(exist_ok=True, parents=True)
            header.touch()
        (work / "fcntl.h").write_text("\n".join(modes) + "\n")
        (work / "mod_procfs.c").write_text(source)
        test = Path(__file__).resolve().with_suffix(".c")
        exe = work / "test"
        subprocess.run([os.environ.get("CC", "cc"), "-std=c11", "-I", work, test, "-o", exe],
                       cwd=work, check=True)
        subprocess.run([exe], cwd=work, check=True)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
