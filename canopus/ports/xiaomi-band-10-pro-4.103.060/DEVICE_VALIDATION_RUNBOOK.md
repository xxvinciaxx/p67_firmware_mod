# p67cn 4.103.060 · On-Device Validation Runbook

All static reverse-engineering and Cortex-M33 offline emulation checks for `xiaomi-band-10-pro-4.103.060` remain **`"device": "not_probed"`** until executed on a physical `p67cn` running the exact build. Run the three tracks below in order.

## Pre-Flight Safety Gates

- **Exact build required**: `ro.build.version = 4.103.060`, `ro.build.id = CONBINE_LTALM078_T4.103.060`, AP SHA-256 `b9506f022a33fc54cc62af0458ae7f130e7b84f9e800d3e41279ac5c52cffa2f`. Abort immediately on any mismatch.
- **Keep boot persistence OFF and L2 service OFF** throughout all three tracks.
- **Safe rollback order**: (1) close/drain all active pages, timers, and open file descriptors → (2) `unregister_driver` (expect `0`) → (3) `rmmod` (expect `0`). Never call `rmmod` while a driver node or callback pointer into module `.text` is still registered.
- **Evidence policy**: Do not flip `"device": "not_probed"` or enable generated firmware wrappers until the corresponding track passes on hardware.

---

## M1.0 Watchface preflight

**[First hardware result](M1_DEVICE_LOG.md)** on .060 was `build.prop OK` with `NO EXEC`. File identity passed. The watchface skipped every shell check. Do not repeat this preflight on the same build or advance to 1.2 based on this result.

For a watchface-only connection, check the band model and firmware version in Settings first. Transfer [Canopus M1](../../../watchfaces/built/p67_060_m1_preflight.bin) using the normal watchface workflow. Check the name and ID `979826040601` because the thumbnail is shared with an older package. Select it, tap **Run check** once, photograph all six rows and the headline, then restore the previous face. Record any transfer rejection or failure to render separately.

The single Lua resource does no I/O on activation. On tap it checks both fields in `/etc/build.prop` when readable, then checks shell echo, both live properties with `getprop` and the usage text for `help insmod` and `help rmmod`. It uses only `/tmp/canopus-m1-979826040601.txt` for output, requires ENOENT before each command, and attempts cleanup even on a command error. No native module is bundled or loaded.

| Headline | Interpretation |
|---|---|
| `HELP OK` | Echo and both exact live values matched and NSH advertised both commands. `N/A` on the file row means the static file was unavailable. |
| `FILE STOP`, `VER STOP`, `ID STOP` | Missing, malformed or unexpected identity. Stop here. |
| `NO IO`, `NO EXEC`, `NO CLEAN` | Required Lua API unavailable. |
| `TEMP`, `CLEAN` | Cannot establish that the scratch path is free, or cleanup failed. Do not reuse stale results. |
| `EXEC`, `ECHO`, `OUTPUT`, `HELP ?`, `LUA ERROR` | Execution, readback or usage text unconfirmed. A VER or ID prefix identifies the failed property. Report the full screen. |

Rebuild with `python3 probes/p67_m1/build.py`. The offline suite compares the binary byte for byte and runs its extracted Lua with mocked I/O. A positive screen supplies only property and command-help evidence. It cannot attest the live AP hash, XIP mapping, module permissions, cache coherence or driver behavior. Keep the target frozen and require independent mapping evidence before 1.2.

## Track 1 · Live Mapping, Loader, Driver VFS & Safe Unload

Use a disposable test driver for 1.4. A busy unlink removes the name while old handles may still call the module. Never retry removal by name. The Supervisor platform remembers the first removal error and refuses subsequent registration and cleanup for that instance. On any such failure, keep code resident and use reboot recovery. The upstream void destructor cannot propagate that error to modlib. A separate, verified unload veto or explicit successful pre-unload check is required before testing 1.5.

Static anchors verified in `EVID-P67-4060-MODLIB-001.json`, `EVID-P67-4060-DRIVER-001.json`, and `tests/p67_driver.py`:

| Check | Procedure | Pass Criteria | Fail / Notes |
|---|---|---|---|
| **1.1 Live mapping & properties** | Call `property_get` (`0x0c54c894`) or NSH `getprop` for `ro.build.version` and `ro.build.id`. | Exact strings `4.103.060` and `CONBINE_LTALM078_T4.103.060`; live XIP base `0x0c0c0000` matches boot-header assumption. | Abort before loading any module. |
| **1.2 Whole-module linking** | `insmod` minimal test module built against `p67-4060-thumb-rel-v1` (8 REL types only; no RELA, no type 3/23). | Returns non-NULL `module_s*` (`0xa4` bytes); duplicate `insmod` with same name returns `NULL` with `errno == 17` (`EEXIST`). | Check Cortex-M I/D-cache maintenance if linked code faults. |
| **1.3 Driver VFS & collision** | Register `/dev/canopus_test` via `register_driver` (`0x0ca03394`) with 48-byte `file_operations` (`readv`/`writev` at `+32/+36` set `NULL`). Repeat on same path. | First call returns `0`; second returns `-17` (`-EEXIST`); scalar `open`/`read`/`write`/`close` (`+0/+8/+12/+4`) succeed. | Offset `+28` (`0x1c`) is statically confirmed as `poll` (`poll_notify(..., POLLIN|POLLOUT)` via `0x0ca2bd2c`); keep unused slots zeroed. |
| **1.4 Busy-inode unregister edge case** | Hold an open fd to `/dev/canopus_test` and call `unregister_driver` (`0x0ca033e8`). | Returns `-16` (`-EBUSY`). Because `inode_remove` (`0x0ca13950`) unlinks the node **before** checking `i_crefs`, confirm re-`open` returns `ENOENT` and heap frees cleanly after `close(fd)`. | Measure heap before/after to verify no leaked inode. |
| **1.5 Supervisor receipt & safe unload** | Validate Supervisor control/installer node ownership and CMR1 receipt write, close all fds, `unregister_driver`, then call `rmmod` (`0x0ca434b8`). | `rmmod` returns `0`; second `rmmod` returns `-1` with `errno == 2` (`ENOENT`). If a test `uninitializer` (`modp+0x64`) returns `< 0`, `rmmod` returns `-1` with negated `errno` and leaves `.text`/`.data` allocated. | Confirm `dependents` (`modp+0x88`) == 0 before unloading. |

---

## Track 2 · Native Manager Lifecycle, UI Thread, +116 Back & 112B Notification

Static anchors verified in `EVID-P67-4060-MANAGER-001.json`, `EVID-P67-4060-CORE-001.json`, and `tests/p67_manager.py`:

| Check | Procedure | Pass Criteria | Fail / Notes |
|---|---|---|---|
| **2.1 Boot persistence & L2 off** | Confirm boot autoload and L2 service flags remain disabled before installing Manager. | Neither boot persistence nor L2 registers on-device. | Do not proceed if either is enabled. |
| **2.2 UI owner thread & timer delivery** | Install Manager (84B app, 168B page), start a Canopus UI timer, and log thread ID (`pthread_self` / `getpid`) in page `on_create` (`+84`) and timer callback. | Timer callback executes on the exact same UI owner thread as `lv_timer_handler` (`0x1c064ff4` PSRAM VMA) and page callbacks; no cross-thread LVGL access. | If thread IDs differ, marshal UI mutations onto the UI thread before enabling widgets. |
| **2.3 Page lifecycle & teardown** | Navigate through Manager pages and exit via `activity_finish` (`0x0c86f268`, passing `uint32_t page_key` or `0` for top page). | `on_pause` (`+104`, state `[page+0x2d] = 0x12`) runs before `on_ui_destroy` (`+112`); root `[page+0x38]` is freed via `0x0c596868` and zeroed; zero dangling timers or heap leaks. | Verify both `resume`-before-`destroy` and `destroy`-before-`resume` orders. |
| **2.4 `+116` (`0x4b`) system-back gesture** | Trigger hardware/swipe back on a module UI page with `+116` (`0x74`) callback installed. | Event ID `0x4b` (`[arg+8]` via `0x0c870116`) arrives; returning `1` consumes back (stays on page); returning `0` delegates to system back navigation. | `.043` phase `0x4a` must not be consumed. |
| **2.5 112-byte notification struct** | Call `lvx_notification_insert_message` (`0x0c8a5ed8`) with a stack-allocated 112-byte (`0x70`) struct (`large_icon_path` `+0x20` and `small_icon_path` `+0x24` both NULL and non-NULL; `start_reminder` `+0x65` tested). | Returns non-zero on valid insert, `0` on `NULL` input; temporary 112B copy (`0x0c8a55ec`) and duplicated icon paths are freed before return; no use-after-free when caller stack frame exits. | Confirm whether `destroy_callback` (`+0x54`) is invoked when the notification is dismissed on-device. |

---

## Track 3 · RideHR Sports App (`outdoor_cycling = 6`), HR Broadcast (`0x2010c9c0`) & Compass Isolation

Static anchors verified in `EVID-P67-4060-RIDEHR-001.json` and `tests/p67_ridehr.py`:

| Check | Procedure | Pass Criteria | Fail / Notes |
|---|---|---|---|
| **3.1 Compass preservation (baseline & post-test)** | Launch stock Compass (`app_id = 24`, `0x0ceaece8`) before loading RideHR, and again after exercising RideHR. | Compass opens, displays live heading, and exits cleanly with zero routing interference (`wf_launch_sport_cb` writes only `app_id = 15`). | Watchface tests validate resources only; verify stock watchface gestures remain intact. |
| **3.2 Boot-time BT callback (`reg_bt_cb`)** | After a cold reboot (without opening stock Settings), inspect `[0x2010c9c0 + 0]`. | If non-zero, BT callback (`0x0c731731`, event `0x15`) is already registered at boot; if zero, calling `reg_bt_cb` (`0x0c73196c`) is statically idempotent (`cbz r2`) and registers it safely. | Static audit found no direct `BL` caller to `0x0c7341d0`; cold-boot state must be confirmed on hardware. |
| **3.3 Fresh start & `outdoor_cycling = 6` routing** | Ensure HR broadcast is off (`[0x2010c9c0 + 0xc] & 1 == 0`). Launch RideHR cycling flow. | `[0x2010c9c0 + 0xc]` bit 0 transitions `0 → 1`; `wf_launch_sport_cb` (`0x0c76c8e8`) synchronously copies both payload words to stack and opens `waiting` (`page_id = 3`) when idle or `realtime` (`page_id = 5`) when active; external BLE scanner sees Heart Rate Service (`0x180D`). | Statically confirmed: `0x0c8f1f64` synchronously protobuf-encodes the 204-byte stack message into a heap buffer before returning. |
| **3.4 Already-running broadcast preservation** | Enable HR broadcast in stock Settings first (`bit 0 == 1`), then launch RideHR and exit/cancel. | `start` (`0x0c731a3c`) returns as an immediate no-op; RideHR records `s_started_hr = 0` and does **not** disable the pre-existing broadcast on cancel/exit. | Confirm BLE receiver stays connected throughout. |
| **3.5 Pre-dispatch cancellation** | Launch RideHR cycling flow (with HR broadcast initially off) and press Back before the deferred timer dispatches. | RideHR clears `s_busy`, calls `stop` (`0x0c731b7c`, sending IPC `3 → 2 → 7` and clearing bits 0/2/3), and returns cleanly to UI. | Confirm no stale timer callback fires after cancel. |
| **3.6 Post-ride end notification (`0x00160021`)** | Complete an outdoor cycling workout and check HR broadcast state. | `sports_end_notify_cb` (`0x0c731924`) triggers reminder only (`[0x2010c9bc]`) and does **not** auto-stop broadcast; manual stop clears bits 0/2/3 and stops BLE advertising. | Document `0x00160055` behavior when bit 2 is set during stop. |

---

## Static vs. Hardware Verification Summary

- **Statically verified offline (`vela_ap.bin`, `"device": "not_probed"`)**: ELF32 modlib loader/unload & `-EEXIST`/`-EBUSY` paths; 48B `file_operations` & unlink-before-`i_crefs` `inode_remove`; boot text relocations (ITCM/PSRAM) & LVGL/font entries; 84B app, 168B page, `+116`/`0x4b` back, `activity_finish` `page_key`, 112B notification deep-copy & dual-path free; `outdoor_cycling = 6`, synchronous stack copy in `wf_launch_sport_cb`, HR broadcast `0x2010c9c0` flag transitions & `reg_bt_cb` idempotency, and Compass (`app_id = 24`) isolation.
- **Requires physical `p67cn` hardware**: Live XIP mapping & `property_get` runtime resolution; Cortex-M I/D-cache maintenance during `insmod`/`rmmod`; UI thread identity & `lv_timer_handler` delivery; `destroy_callback` (`+0x54`) runtime invocation; cold-boot `[0x2010c9c0 + 0]` population; live BLE `0x180D` advertising and physical Compass/workout verification.
