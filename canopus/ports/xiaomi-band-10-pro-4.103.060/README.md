# p67cn 4.103.060 · offline Canopus target

The frozen target selects the stock NuttX modlib registration path. The overlay keeps platform completeness at zero and emits no firmware call wrappers. No loader profile, autoload, module install or production approval is supplied.

## Native loader

[NSH and modlib evidence](evidence/EVID-P67-4060-MODLIB-001.json) links both command records to their handlers and the insert, handle lookup and removal functions. The ELF32 section and symbol strides and two context-free constructor loops support testing the stock SDK path. They do not establish the supported relocations or a working Supervisor driver.

Stage a clean checkout of the pinned Canopus revision with `python3 tools/prepare_p67.py /path/to/Canopus --native-060`. The old `--identity-060` spelling remains an alias. Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_native.py /path/to/Canopus` from this repository. This checks the AP references and executes the upstream SDK registration code with modeled file I/O. It checks the descriptor and atomic CMR1 write, refusal on a mismatched build, open and write failures, and publication despite close failure. Firmware data is read-only and never executed.

## Native Manager

The [app and page records](evidence/EVID-P67-4060-MANAGER-001.json) differ from the previous generation. Patch 0004 gives the exact target writable 84-byte apps, 168-byte pages, the line-aware identity guard and separate create/resume/pause/destroy slots. Offset 104 now handles pause. Signal and system-back slots remain unbound. Routing, launcher and notification APIs still require independent validation.

Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_manager.py /path/to/Canopus` after staging. The test builds upstream Manager, UI, lifecycle and client sources for Cortex-M33. It verifies the AP records, five published pages, package ownership before and after install, failed and duplicate registration, the identity guard and nested routes under both resume/destroy orders. The registry, renderer, timer ticks, navigation, heap and launcher are modeled.

## Evidence

The exact AP SHA-256 and offsets are in [the identity evidence](evidence/EVID-P67-4060-ID-001.json). The boot header suggests the same XIP base as p67 HyperOS 3. Extending that mapping to the embedded build.prop is a working assumption. The version and build ID have LF terminators. The customer version contains only a prefix. No .048 function, timer, HR or router address was imported.

From the repository root, run `python3 tools/p67_inventory.py` with both local OTAs. Run `uv run --python 3.13 --with unicorn tests/p67_identity.py` with LLVM Clang, LLD and llvm-objcopy on PATH. The latter compiles the actual guard and emulates it with read-only AP data. It checks the full .060 AP digest, the header literal, both token offsets, rejection of .043, and rejection of altered values and suffixes.

## Remaining device work

1. Independently verify the live mapping and firmware properties on a p67cn running the exact build. Verify ELF relocations, driver I/O, Supervisor receipt checks and safe unload on the exact build.
2. Validate the Manager lifecycle, UI thread, timer delivery, back gestures and teardown independently before enabling any capabilities. Keep boot persistence and L2 off.
3. Verify the sports app and broadcast interfaces independently. Recheck argument ownership, return conventions, cancellation and an already running broadcast. Preserve normal Compass behavior. The watchface tests validate only resources.
