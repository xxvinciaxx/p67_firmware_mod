# p67cn 4.103.060 · offline Canopus target

The frozen target selects the stock NuttX modlib registration path. The overlay keeps platform completeness at zero and emits no firmware call wrappers. The offline relocation profile disables autoload. Module installation and production approval remain pending.

## M1 watchface result

The [standalone module installer tests](DEVICE_VALIDATION_RUNBOOK.md#m1-first-installation-versus-module-installation) show why a module watchface cannot start Supervisor on a clean band. The Band 10 Pro and Band 11 clients both require a running Supervisor before reading any module assets. The .060 target remains excluded from production builds.

The [eighth device report](M1_DEVICE_LOG.md#m1-lvgl-import-timing--eighth-report) for [Canopus Timing](DEVICE_VALIDATION_RUNBOOK.md#m1-lvgl-import-timing) (ID `979826040608`) confirmed **NONE / SAME** through tap in a single run, matching pre-cached LVGL and closing out watchface-only M1 probing. Static inspection of the 46 Vela QuickApp `system.*` / `service.*` feature names in the .060 AP also found no shell or NuttX module loader interface. M1 remains blocked pending a supported native execution channel.

The [seventh device report](M1_DEVICE_LOG.md#m1-lua-built-ins--seventh-report) found `lvgl` and `string` already loaded. The four optional modules were absent from both public tables at startup. Both [reference builds](DEVICE_VALIDATION_RUNBOOK.md#m1-lua-built-ins-at-startup) reproduced the snapshot with a cached UI. The earlier LVGL preload reading came from a separate run. M1 remains blocked on a supported native execution interface.

The [NuttX interface review](DEVICE_VALIDATION_RUNBOOK.md#m1-nuttx-access-from-a-watchface) found no supported way to invoke the stock module loader from a transferred watchface. The pinned Band 10 Pro installer fails at version detection under the reported shell restrictions. The reference `/proc/modules` file only reports status.

The [sixth device report](M1_DEVICE_LOG.md#m1-lua-loadlib--sixth-report) showed yellow `STUB MATCH` with `NIL / ABSENT / MATCH`. The watchface's `package.loadlib` behaves like the [disabled Lua 5.4.0 reference](DEVICE_VALIDATION_RUNBOOK.md#m1-lua-loadlib-check). That rules it out for M1 on this build. The separate NuttX module loader remains untested on hardware.

The [Lua package comparison](DEVICE_VALIDATION_RUNBOOK.md#m1-lua-package-support) found the standard disabled-linker diagnostic in the .060 AP. Two host builds of Lua 5.4.0 expose identical package field types with and without dynamic linking. Field visibility alone cannot establish native loading support. The [fifth device report](M1_DEVICE_LOG.md#m1-lua-package--fifth-report) showed yellow `FIELDS ONLY`. Both [host builds](DEVICE_VALIDATION_RUNBOOK.md#check-the-public-lua-fields-on-the-band) reproduced every row with LVGL preloaded.

The [Band 11 compatibility check](DEVICE_VALIDATION_RUNBOOK.md#m1-band-11-compatibility) confirms its six q66cn profiles exclude p67cn. The stock .060 property file parses successfully. The installer depends on firmware-specific shell recovery and a different loader. No supported native installation route through watchface transfer has been verified.

The [first device report](M1_DEVICE_LOG.md) confirms Lua rendering, tap handling and both exact build fields from the file. The watchface lacks a callable `os.execute`. Live property queries, mapping and native loader checks remain open. The separate native evidence records still say `not_probed`.

The [second watchface test](DEVICE_VALIDATION_RUNBOOK.md#m1-watchface-abi-check) uses only built-in Lua functions to compare native byte order, integer widths and CMR1 encoding with the Cortex-M33 SDK test. The [second device report](M1_DEVICE_LOG.md) confirms all in-memory checks passed. The sample resource returned `READ ?`. Native execution remains untested.

The [third device report](M1_DEVICE_LOG.md) shows `SAME /` and four `OPEN 2` results. The [file check](DEVICE_VALIDATION_RUNBOOK.md#m1-watchface-file-check) could read the build properties but could not reopen its own script or either data file through `SCRIPT_PATH`. No further transfer of these faces is needed. M1 still needs a supported native execution interface.

The [self-contained replay](DEVICE_VALIDATION_RUNBOOK.md#m1-self-contained-replay) removes the file and shell dependencies. The [fourth device report](M1_DEVICE_LOG.md) confirms green `REPLAY OK` with all six checks passing on embedded data. A live Supervisor exchange remains unverified.

## Supervisor mailbox test

Run `uv run --python 3.13 --with unicorn tests/p67_mailbox.py /path/to/Canopus` after staging. The [C harness](../../../tests/p67_mailbox.c) links the pinned Supervisor, its protocol and control code for Cortex-M33. It runs the patched platform registration and both driver callback tables against a [two-node VFS model](../../../tests/p67_vfs_model.h). Only the test code executes. The AP is mapped as read-only data for the identity guard. The upstream host define disables boot integration and the L2 hook returns unsupported.

The test calls the pinned Supervisor constructor and destructor through the linked `.init_array` and `.fini_array` entries. Fifteen fresh emulator runs cover first startup, wrong build, either endpoint already taken, failed open verification, unreadable or corrupt registry, an enabled saved slot and a busy handle on rollback. The pinned serializer and metadata restore code process the saved slot without activating it. In the clean startup case a second constructor call must leave the existing instance intact. These checks exercise initialization after linking. They do not install a module on the band or test firmware loading and unloading.

The platform reader uses in-memory files and simulated open, read, close and errno functions. Reads deliver at most 53 bytes at a time. Tests verify recovery from a truncated primary using a valid backup, recovery from a temporary copy when both earlier files are absent, and rollback after a read error with no usable fallback. If closing a registry file fails, the .060 reader records stage 9 and errno, then stops immediately. This applies after a complete read and after an early end of file. Neither case retries close or opens another copy.

The test checks an initially empty mailbox and performs two local CPC2 `QUERY_DEVICE` exchanges. Each query closes the write handle, verifies that the installer endpoint rejects the query without consuming the control reply, and opens a fresh read handle. A short read must fail while leaving the full reply available. After both exchanges the test closes all handles, unregisters both paths and checks that neither reopens. It compares all 320 bytes to [the data fixtures](../../../probes/p67_m1/replay.py). The second completed query carries a simulated prior load error of `-6`. This checks signed error handling independently of the query result. It does not attempt a module load.

## Native loader

[NSH and modlib evidence](evidence/EVID-P67-4060-MODLIB-001.json) links both command records to their handlers and the insert, handle lookup and removal functions. The ELF32 section and symbol strides and two context-free constructor loops support testing the stock SDK path. They do not establish the supported relocations or a working Supervisor driver.

Stage a clean checkout of the pinned Canopus revision with `python3 tools/prepare_p67.py /path/to/Canopus --native-060`. The old `--identity-060` spelling remains an alias. Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_native.py /path/to/Canopus` from this repository. This checks the AP references and executes the upstream SDK registration code with modeled file I/O. It checks the descriptor and atomic CMR1 write, refusal on a mismatched build, open and write failures, and publication despite close failure. The registration test maps firmware as read-only data.

### Relocations

[The REL evidence](evidence/EVID-P67-4060-REL-001.json) and `p67-4060-thumb-rel-v1` constrain the zero-import Cortex-M33 verifier to eight relocation types. Run `uv run --python 3.13 --with unicorn --with capstone --with pyelftools tests/p67_relocations.py /path/to/Canopus`. The first Unicorn instance runs the exact AP’s isolated REL arithmetic routine and RELA rejection stub with non-executable stack and fixture memory. It compares all 16 relocation records against LLD, including forward and backward calls, data addends and both lifecycle pointers. The verifier rejects RELA sections and REL32 (type 3). Type 23 has different semantics and stays excluded.

A second Unicorn instance without firmware executes the relocated local fixture via its Thumb `.init_array` and `.fini_array` entries. Only the fixture text is executable. The test checks the private word changes from 7 to 9 and back to 7, both entries return, and the stack is balanced. LLD supplies the layout. This does not exercise the complete stock loader or hardware caches.

## Supervisor drivers

[The .060 VFS evidence](evidence/EVID-P67-4060-DRIVER-001.json) records seven pending symbols and a 48-byte operations table. The generated type exposes the four scalar slots and both vector slots. Patch 0006 checks identity and uses the stock reservation result to track ownership of the control and installer nodes separately. It removes only successfully registered nodes on failure. On any removal error it finishes cleanup of the other owned path and remembers the first error for the lifetime of the instance. Further unregister and registration attempts return that error without touching the paths. This protects replacement nodes after `-EBUSY` unlinks a name while an old handle still refers to the driver. An uncertain cleanup requires reboot recovery. The upstream destructor ignores errors, so the platform guard alone cannot veto a module unload.

Both Supervisor nodes allow open and close during registration checks. The .060 overlay requests owner-only mode `0600` for both nodes. Actual VFS permission enforcement and access by the intended client require device validation. Reads and writes return `-ENODEV` until both checks succeed and the constructor finishes registry recovery. A missing registry is valid for a first startup. A restore error rolls back both nodes and blocks deferred activation. Before the first removal, teardown blocks new opens and I/O on both nodes, including previously opened descriptors. Close remains available. The atomic state check assumes serialized lifecycle changes and does not wait for operations that already passed the check. An independent drain and unload veto are still required.

Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_driver.py /path/to/Canopus`. This runs the actual Supervisor registration, file callbacks and descriptor validation against a two-node VFS model. It checks wrong identity, path collisions, partial rollback, busy unlink during rollback and teardown, rejected reads and writes on retained handles, successful close after unlink, preservation of replacement nodes, separate control and installer dispatch and SDK CMR1 slot, module and target matching. VFS calls and protocol handlers are test doubles. No active firmware wrappers, persistent registration, L2 service or production build are enabled.

## Native Manager

The [app and page records](evidence/EVID-P67-4060-MANAGER-001.json) differ from the previous generation. Patch 0004 gives the exact target writable 84-byte apps, 168-byte pages, 112-byte (`0x70`) notification messages (`large_icon_path` `+32`, `small_icon_path` `+36`, 64-bit `timestamp` `+48`, `start_reminder` `+101`, `callback_data` `+104`), the line-aware identity guard, separate create/resume/pause/destroy slots (`+84/+92/+104/+112`), and the `+116` (`0x74`) `on_signal` / system-back (`0x4b`) callback on module UI pages. Offset 104 now handles pause. Static disassembly also maps `app_lookup` (`0x0c8a6d80`), the 1-arg `launcher_add_app`/`launcher_del_app` wrappers (`0x0c6c9d0c`/`0x0c6c9d88`), the `page_router` navigator vtable (`0x200eaf20`, where `activity_finish` `0x0c86f268` takes `uint32_t page_key`), and a 112-byte (`0x70`) `lvx_notification_insert_message` copy size (up from 88 bytes on `.043`). All entries remain static-only (`not_probed`) pending device validation.

Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_manager.py /path/to/Canopus` after staging. The test builds upstream Manager, UI, lifecycle and client sources for Cortex-M33. It verifies the AP records (including `+116` `0x4b` system-back, `app_lookup`, navigator ROM vtable and 112-byte notification copy), five published pages, package ownership before and after install, failed and duplicate registration, the identity guard, nested routes under both resume/destroy orders, and `+116` system-back phase handling. The registry, renderer, timer ticks, navigation, heap and launcher are modeled.

## RideHR

The [offline module](ridehr/ridehr_060.c) shares RideHR’s semantic UI with .048. It defers navigation through the Canopus timer service and passes a two-word event payload to a modeled sports controller. The [stock callback](evidence/EVID-P67-4060-RIDEHR-001.json) chooses the destination. Page 6 now opens sport settings. Static disassembly maps `outdoor_cycling = 6` (`by://watch.sportmode/outdoor_riding`, enabled in hash table `0x2ce0e2d0`), synchronous stack copying in `wf_launch_sport_cb` (`0x0c76c8e8`), and HR broadcast context `0x2010c9c0` (`start = 0x0c731a3c`, `stop = 0x0c731b7c`, 204-byte `0x00170015` IPC via `0x0c8f1ae4`, sport-end event `0x00160021`). No .048 message, router write, Compass replacement or watchface driver is included, and all bindings remain `not_probed`.

Run `uv run --python 3.13 --with unicorn --with capstone tests/p67_ridehr.py /path/to/Canopus`. This compiles the module with the pinned SDK and real semantic UI runtime. A model supplies file I/O, timers, rendering, sports launch and HR state. The test checks CMR1 publication, descriptor validity, cancellation, retries, rollback, preservation of an existing broadcast, synchronous pause and stale callbacks, alongside static AP assertions for `outdoor_cycling = 6` and the HR broadcast vtable.

## Core OS / LVGL / System symbols

[Core static evidence](evidence/EVID-P67-4060-CORE-001.json) records cross-matched `.060` entries for NuttX VFS/time/heap, boot-time text relocations (`0x0c0c01a0`/`0x0c0c01e4`/`0x0c0c024c`: ITCM `0x002b9700` delta `-0xbe4a5cc`, PSRAM `0x1c000000` delta `+0xfeebcd4`, XIP `>= 0x0c19beac`), 63 LVGL v9 / LVX / UIKit font manager entries with both flash LMA and relocated runtime VMA (`lv_obj_create`/`add_flag`/`remove_flag`/`set_size`/`align`/`align_to`/`get_coords`/`update_layout`/`get_scroll_x`/`get_scroll_y`/`scroll_to`, `lv_bar_*`, `lv_image_*`, `lv_label_*`, `lv_indev_get_point`, `lvx_page_title_*`, `lvx_page_msgbox_create`, `uikit_font_manager_create_font`/`release_font`), libuv, `property_*`, `screen_*`, `wakelock_*`, `miwear_system_reboot`, and the `vibratord` pipe connector (`not_probed`).

Run all offline suites with `tests/run_060.sh /path/to/Canopus` after staging. Keep the source repository available for the shared UI, tests and local OTA files.

## Evidence

The exact AP SHA-256 and offsets are in [the identity evidence](evidence/EVID-P67-4060-ID-001.json). The boot header suggests the same XIP base as p67 HyperOS 3. Extending that mapping to the embedded build.prop is a working assumption. The version and build ID have LF terminators. The customer version contains only a prefix. No .048 function, timer, HR or router address was imported.

From the repository root, run `python3 tools/p67_inventory.py` with both local OTAs. Run `uv run --python 3.13 --with unicorn tests/p67_identity.py` with LLVM Clang, LLD and llvm-objcopy on PATH. The latter compiles the actual guard and emulates it with read-only AP data. It checks the full .060 AP digest, the header literal, both token offsets, rejection of .043, and rejection of altered values and suffixes.

## Remaining device work

Offline static audits and Capstone instruction assertions now cover the unload/VFS semantics, notification/page teardown, and RideHR/Compass isolation paths across all three tracks (`tests/p67_core.py`, `tests/p67_driver.py`, `tests/p67_manager.py`, `tests/p67_ridehr.py`), while keeping `"device": "not_probed"` everywhere. Follow [DEVICE_VALIDATION_RUNBOOK.md](DEVICE_VALIDATION_RUNBOOK.md) for the exact step-by-step on-device pass/fail criteria and safe rollback order:

1. Independently verify the live mapping and firmware properties (`ro.build.version` / `ro.build.id` via `property_get`) on a p67cn running the exact build. Validate whole-module linking, driver I/O (`-EEXIST` collision and `inode_remove` unlink-before-`i_crefs` `-EBUSY` behavior), Supervisor receipt checks and safe `modlib_remove` unload on the exact build.
2. Validate the Manager lifecycle, UI owner thread, `lv_timer_handler` delivery, `+116` (`0x4b`) back gestures, 112-byte notification struct (dual-path temporary-copy free and runtime `destroy_callback`), and page teardown independently before enabling any capabilities. Keep boot persistence and L2 off.
3. Verify the sports app (`outdoor_cycling = 6`) and broadcast interfaces (`0x2010c9c0`) independently. Recheck argument ownership, cold-boot BT callback registration (`reg_bt_cb` idempotency), cancellation (`3 → 2 → 7` IPC) and an already running broadcast (`bit 0` no-op). Preserve normal Compass (`app_id = 24`) behavior. The M1 preflight tests exercise Lua with simulated I/O. Shortcut tests validate only resources.
