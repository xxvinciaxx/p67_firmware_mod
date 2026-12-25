# p67cn 4.103.060 · offline Canopus target

The frozen target emits a C version/build guard and no firmware call wrappers. It is kept outside the active target directory. The generated custom-loader flag is a side effect of the upstream generator classifying every other loader string as custom. The actual loader remains unknown. The platform-complete flag must stay zero.

## Evidence

The exact AP SHA-256 and offsets are in [the identity evidence](evidence/EVID-P67-4060-ID-001.json). The boot header suggests the same XIP base as p67 HyperOS 3. Extending that mapping to the embedded build.prop is a working assumption. The version and build ID have LF terminators. The customer version contains only a prefix. No .048 function, timer, HR or router address was imported.

From the repository root, run `python3 tools/p67_inventory.py` with both local OTAs. Run `uv run --python 3.13 --with unicorn tests/p67_identity.py` with LLVM Clang, LLD and llvm-objcopy on PATH. The latter compiles the actual guard and emulates it with read-only AP data. It checks the full .060 AP digest, the header literal, both token offsets, rejection of .043, and rejection of altered values and suffixes.

## Remaining device work

1. Independently verify the live mapping and firmware properties on a p67cn running the exact build. Determine which loader and module registration contract the device supports. Strings alone do not establish this.
2. Validate the Manager lifecycle, UI thread, timer delivery, back gestures and teardown independently before enabling any capabilities. Keep boot persistence and L2 off.
3. Verify the sports app and broadcast interfaces independently. Recheck argument ownership, return conventions, cancellation and an already running broadcast. Preserve normal Compass behavior. The watchface tests validate only resources.
