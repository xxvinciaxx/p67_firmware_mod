# p67cn 4.103.060 · offline Canopus target

The frozen target selects the stock NuttX modlib registration path. The overlay keeps platform completeness at zero and emits no firmware call wrappers. The offline relocation profile disables autoload. Module installation and production approval remain pending.

## Native loader

[NSH and modlib evidence](evidence/EVID-P67-4060-MODLIB-001.json) links both command records to their handlers and the insert, handle lookup and removal functions. The ELF32 section and symbol strides and two context-free constructor loops support testing the stock SDK path. They do not establish the supported relocations or a working Supervisor driver.

Stage a clean checkout of the pinned Canopus revision with `python3 tools/prepare_p67.py /path/to/Canopus --native-060`. The old `--identity-060` spelling remains an alias. Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_native.py /path/to/Canopus` from this repository. This checks the AP references and executes the upstream SDK registration code with modeled file I/O. It checks the descriptor and atomic CMR1 write, refusal on a mismatched build, open and write failures, and publication despite close failure. The registration test maps firmware as read-only data.

### Relocations

[The REL evidence](evidence/EVID-P67-4060-REL-001.json) and `p67-4060-thumb-rel-v1` constrain the zero-import Cortex-M33 verifier to eight relocation types. Run `uv run --python 3.13 --with unicorn --with capstone --with pyelftools tests/p67_relocations.py /path/to/Canopus`. This suite runs only the exact AP’s isolated REL arithmetic routine and RELA rejection stub in Unicorn. Stack and fixture memory are non-executable. It checks all 12 relocations from the local assembly fixture against LLD, including forward and backward calls, data addends and a constructor pointer. The verifier rejects RELA sections and REL32 (type 3). Type 23 has different semantics and stays excluded.

## Supervisor drivers

[The .060 VFS evidence](evidence/EVID-P67-4060-DRIVER-001.json) records seven pending symbols and a 48-byte operations table. The generated type exposes the four scalar slots and both vector slots. Patch 0006 checks identity and uses the stock reservation result to track ownership of the control and installer nodes separately. It removes only successfully registered nodes on failure. A failed cleanup retains its ownership bit for retry.

Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_driver.py /path/to/Canopus`. This runs the actual Supervisor registration, file callbacks and descriptor validation against a two-node VFS model. It checks wrong identity, path collisions, partial rollback, cleanup retry, separate control and installer dispatch and SDK CMR1 slot, module and target matching. VFS calls and protocol handlers are test doubles. No active firmware wrappers, persistent registration, L2 service or production build are enabled.

## Native Manager

The [app and page records](evidence/EVID-P67-4060-MANAGER-001.json) differ from the previous generation. Patch 0004 gives the exact target writable 84-byte apps, 168-byte pages, the line-aware identity guard and separate create/resume/pause/destroy slots. Offset 104 now handles pause. Signal and system-back slots remain unbound. Routing, launcher and notification APIs still require independent validation.

Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_manager.py /path/to/Canopus` after staging. The test builds upstream Manager, UI, lifecycle and client sources for Cortex-M33. It verifies the AP records, five published pages, package ownership before and after install, failed and duplicate registration, the identity guard and nested routes under both resume/destroy orders. The registry, renderer, timer ticks, navigation, heap and launcher are modeled.

## RideHR

The [offline module](ridehr/ridehr_060.c) shares RideHR’s semantic UI with .048. It defers navigation through the Canopus timer service and passes a two-word event payload to a modeled sports controller. The [stock callback](evidence/EVID-P67-4060-RIDEHR-001.json) chooses the destination. Page 6 now opens sport settings. The settings HR code uses a 204-byte message and sport-end event `0x00160021`. No .048 message, router write, Compass replacement or watchface driver is included.

Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_ridehr.py /path/to/Canopus`. This compiles the module with the pinned SDK and real semantic UI runtime. A model supplies file I/O, timers, rendering, sports launch and HR state. The test checks CMR1 publication, descriptor validity, cancellation, retries, rollback, preservation of an existing broadcast, synchronous pause and stale callbacks. One pass disables cycling and a second uses a synthetic sport type solely to test payload delivery. The actual cycling type and HR control bindings are unresolved.

Run all offline suites with `tests/run_060.sh /path/to/Canopus` after staging. Keep the source repository available for the shared UI, tests and local OTA files.

## Evidence

The exact AP SHA-256 and offsets are in [the identity evidence](evidence/EVID-P67-4060-ID-001.json). The boot header suggests the same XIP base as p67 HyperOS 3. Extending that mapping to the embedded build.prop is a working assumption. The version and build ID have LF terminators. The customer version contains only a prefix. No .048 function, timer, HR or router address was imported.

From the repository root, run `python3 tools/p67_inventory.py` with both local OTAs. Run `uv run --python 3.13 --with unicorn tests/p67_identity.py` with LLVM Clang, LLD and llvm-objcopy on PATH. The latter compiles the actual guard and emulates it with read-only AP data. It checks the full .060 AP digest, the header literal, both token offsets, rejection of .043, and rejection of altered values and suffixes.

## Remaining device work

1. Independently verify the live mapping and firmware properties on a p67cn running the exact build. Validate whole-module linking, driver I/O, Supervisor receipt checks and safe unload on the exact build.
2. Validate the Manager lifecycle, UI thread, timer delivery, back gestures and teardown independently before enabling any capabilities. Keep boot persistence and L2 off.
3. Verify the sports app and broadcast interfaces independently. Recheck argument ownership, return conventions, cancellation and an already running broadcast. Preserve normal Compass behavior. The watchface tests validate only resources.
