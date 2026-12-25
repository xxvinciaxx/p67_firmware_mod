"""Stage the repo overlay into a clean, pinned Canopus checkout."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import tomllib

ROOT = Path(__file__).resolve().parents[1]
PIN = "e311190358104c6ae051d7ae0fe5ace09bfcbeed"
H3 = "xiaomi-band-10-pro-3.101.048"
H4 = "xiaomi-band-10-pro-4.103.060"


def bind_ap(manifest, path):
    """Bind a fresh supervisor/module pair. Historical evidence stays unchanged."""
    pack = tomllib.loads(manifest)
    ap = path.read_bytes()
    for key, offset in (("firmware_version", 0x810), ("firmware_build", 0x850)):
        if not ap.startswith(pack[key].encode() + b"\0", offset):
            raise ValueError(f"Expected the raw .048 vela_ap.bin with matching {key}")
    if b"miwear.watch.p67cn" not in ap or len(ap) < 0xA00000:
        raise ValueError("Missing p67cn model or incomplete AP")
    digest = hashlib.sha256(ap).hexdigest()
    text = manifest[manifest.index("schema ="):]
    text = text.replace(pack["firmware_sha256"], digest, 1).replace("revision = 8\n", "revision = 9\n")
    return "# New pair, raw AP hash supplied locally. Rebuild supervisor and modules together.\n" + text


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--ap-048", type=Path, help="trusted, complete raw .048 AP for a new pair")
    mode.add_argument("--legacy-048", action="store_true", help="match existing rev 8 receipts")
    mode.add_argument("--native-060", "--identity-060", action="store_true", help="stage only the frozen H4 port")
    args = parser.parse_args()
    dest = args.checkout.resolve()
    git = ["git", "-C", str(dest)]
    if subprocess.check_output(git + ["rev-parse", "HEAD"], text=True).strip() != PIN:
        parser.error(f"expected Canopus {PIN}")
    if subprocess.check_output(git + ["status", "--porcelain"]):
        parser.error("use a clean upstream checkout")
    target = H4 if args.native_060 else H3
    src = ROOT / "canopus" / ("ports" if args.native_060 else "targets") / target
    staged = dest / "targets" / target
    text = (src / "target.toml").read_text()
    if args.ap_048:
        text = bind_ap(text, args.ap_048)
    elif args.legacy_048:
        print("Legacy revision 8 uses the .043 baseline as a receipt key. Runtime requires .048.")
    patches = sorted((ROOT / "patches").glob("*.patch"))
    if args.native_060:
        patches = [p for p in patches if p.name.startswith(("0002-", "0004-", "0005-", "0006-"))]
    else:
        patches = [p for p in patches if p.name.startswith(("0001-", "0002-", "0003-"))]
    subprocess.run(git + ["apply", "--check", *patches], check=True)
    subprocess.run(git + ["apply", *patches], check=True)
    shutil.copytree(src, staged)
    (staged / "target.toml").write_text(text)
    if target == H3:
        shutil.copytree(ROOT / "canopus/modules/ridehr", dest / "modules/ridehr",
                        ignore=shutil.ignore_patterns("dist", "build"))
        if not args.ap_048:
            shutil.copytree(ROOT / "canopus/sdk", dest / "sdk", dirs_exist_ok=True)
    subprocess.run(["cargo", "build", "--locked", "--bin", "canopus", "--target-dir", "target"], cwd=dest, check=True)
    cmd = ["target/debug/canopus", "target", "generate", target, "--targets-dir", "targets"]
    if args.ap_048:
        subprocess.run(cmd, cwd=dest, check=True)
    subprocess.run(cmd + ["--check"], cwd=dest, check=True)


if __name__ == "__main__":
    main()
