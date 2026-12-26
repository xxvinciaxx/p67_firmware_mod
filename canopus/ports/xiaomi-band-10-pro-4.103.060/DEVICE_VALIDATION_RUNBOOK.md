# p67cn 4.103.060 · On-Device Validation Runbook

All static reverse-engineering and Cortex-M33 offline emulation checks for `xiaomi-band-10-pro-4.103.060` remain **`"device": "not_probed"`** until executed on a physical `p67cn` running the exact build. Run the three tracks below in order.

## Pre-Flight Safety Gates

- **Exact build required**: `ro.build.version = 4.103.060`, `ro.build.id = CONBINE_LTALM078_T4.103.060`, AP SHA-256 `b9506f022a33fc54cc62af0458ae7f130e7b84f9e800d3e41279ac5c52cffa2f`. Abort immediately on any mismatch.
- **Keep boot persistence OFF and L2 service OFF** throughout all three tracks.
- **Safe rollback order**: (1) close/drain all active pages, timers, and open file descriptors → (2) `unregister_driver` (expect `0`) → (3) `rmmod` (expect `0`). Never call `rmmod` while a driver node or callback pointer into module `.text` is still registered.
- **Evidence policy**: Do not flip `"device": "not_probed"` or enable generated firmware wrappers until the corresponding track passes on hardware.

---

## M1 LVGL import timing

**[Eighth device report](M1_DEVICE_LOG.md#m1-lvgl-import-timing--eighth-report)** [Canopus Timing](../../../watchfaces/built/p67_060_m1_lvgl_timing.bin), ID `979826040608`, showed **NONE / SAME** through **Tap**, matching the pre-cached LVGL reference profile. No further watchface transfers are needed on this build. The [fifth report](M1_DEVICE_LOG.md#m1-lua-package--fifth-report) saw `Preload lvgl FUNC` on tap after UI setup in a separate launch. The [seventh](M1_DEVICE_LOG.md#m1-lua-built-ins--seventh-report) saw `NO / YES` before importing LVGL in a different watchface. Neither run observed a transition. [Lua 5.4 require](https://www.lua.org/manual/5.4/manual.html#pdf-require) checks the cache first. On a hit, [Lua 5.4.0](https://github.com/lua/lua/blob/v5.4.0/loadlib.c#L604-L614) returns the stored value without calling a searcher or adding a preload function.

1. Confirm p67cn and 4.103.060 in Settings. The watchface header is a build label.
2. Transfer [Canopus Timing](../../../watchfaces/built/p67_060_m1_lvgl_timing.bin), ID `979826040608`. Check the name because the preview is shared with earlier faces.
3. Tap **Capture tap** once. When it reads **Captured**, photograph all four rows and both lines below them. The first tap freezes the readings. Restore your previous watchface.

The [script](../../../probes/p67_m1/lvgl_timing.lua) samples the public tables immediately before and after its only `require("lvgl")`, after constructing the UI, and on the first tap. It imports no other modules, edits no package entries and uses no files, commands or native payload.

| Reading | Meaning |
|---|---|
| PRELOAD | `package.preload.lvgl` is nil (`NONE`), a function (`FUNC`) or another type (`OTHER`). |
| CACHE | `package.loaded.lvgl` is nil or false (`NONE`), identical to the imported value (`SAME`), or different (`DIFF`). `Before` compares the saved value with the later import. `SET` means a truthy value without `rawequal`. |
| Loader data | The second import result was nil (`NONE`), the standard `:preload:` marker (`PRELOAD`), or something else (`OTHER`). No path is displayed. |
| Preload table | `SAME` means all four samples saw the same table object. `CHANGED` means at least one reference differed. Entries can change within the same table. |

A `?` indicates an unavailable reading or comparison. If `FUNC` first appears at **After**, the change occurred during the import interval. If it first appears at **UI ready** or **Tap**, it appeared later. A stable column leaves differences between launches unresolved. These readings cannot identify the code responsible or establish native loading support.

The [packaged timing tests](../../../tests/p67_timing.lua) cover 11 simulated cases. Both [reference interpreters](#m1-lua-loadlib-check) produced the following results with the same mock LVGL object.

| Initial registration | Before | After, UI ready and Tap | Loader data |
|---|---|---|---|
| Cached only | NONE / SAME | NONE / SAME | NONE |
| Preload only | FUNC / NONE | FUNC / SAME | PRELOAD |
| Both | FUNC / SAME | FUNC / SAME | NONE |

## M1 Lua built-ins at startup

**[Seventh device report](M1_DEVICE_LOG.md#m1-lua-built-ins--seventh-report)** [Canopus Libs](../../../watchfaces/built/p67_060_m1_preload.bin), ID `979826040607`, showed **NO** for all six PRELOAD cells. Only `lvgl` and `string` showed **YES** in LOADED. No repeat transfer is needed. The firmware label is fixed at build time.

The [single script](../../../probes/p67_m1/preload.lua) reads six fixed names before importing LVGL for display. The [fifth report](M1_DEVICE_LOG.md#m1-lua-package--fifth-report) saw an LVGL preload function after the UI import. The reports came from different watchfaces, so they do not establish a before-and-after change within one Lua state. It never lists other names, imports optional libraries, inspects their functions, reads files or calls a shell or native loader.

| Column | YES | NO | ? |
|---|---|---|---|
| PRELOAD | A function is visible under this name in `package.preload`. | The entry is nil. | Table unavailable, read failed or unexpected type. |
| LOADED | A truthy value is visible in `package.loaded`. | The value is nil or false. | Table unavailable or read failed. |

The two controls are `lvgl` and `string`. [NuttX documents four optional modules](https://nuttx.apache.org/docs/latest/applications/interpreters/lua/index.html). The [openVela build definitions](https://github.com/open-vela/nuttx-apps/tree/17304318047a5e98938d40e833252d4603a9c922/interpreters/luamodules) use `cjson` for JSON, `lfs` for filesystem services, [`lsyslog`](https://github.com/open-vela/nuttx-apps/blob/17304318047a5e98938d40e833252d4603a9c922/interpreters/luamodules/luasyslog/Makefile#L57-L63) for logging and `luv` for libuv bindings. These are upstream options. Xiaomi's retail configuration may differ.

A visible entry establishes neither its implementation language nor permission to run a supplied native binary. A negative pair leaves other searchers and vendor-specific bindings unresolved. No documented p67cn watchface contract for installing or unloading Canopus through these optional libraries was found. The [disabled loadlib result](#m1-lua-loadlib-check) still applies. Keep Track 1 blocked.

### Host checks

The openVela [initializer](https://github.com/open-vela/nuttx-apps/blob/17304318047a5e98938d40e833252d4603a9c922/interpreters/lua/nuttx_linit.c#L47-L76) uses [luaL_requiref](https://www.lua.org/manual/5.4/manual.html#luaL_requiref). A host build with the upstream C example `hello` showed **NO / YES** at startup. A Lua function explicitly placed in the preload table showed **YES / NO** before import and **YES / YES** afterwards. This explains why a preload-only check can miss a built-in.

The [optional comparison](../../../tests/p67_lua_builtins.py) uses a host compiler, the [pinned openVela apps tree](https://github.com/open-vela/nuttx-apps/tree/17304318047a5e98938d40e833252d4603a9c922) and the `src` directory from a Lua 5.4.0 `make generic` build. It checks the four registration names and compiles the upstream initializer and example with a minimal generated library list. Run `python3 tests/p67_lua_builtins.py /path/to/nuttx-apps /path/to/lua-5.4.0/src`.

The [packaged UI tests](../../../tests/p67_preload.lua) cover seven simulated cases in the regular suite, including all twelve reported cells. The [two-interpreter comparison](#m1-lua-loadlib-check) checks both preloaded and already cached mock UI states. The cached case reproduced the seventh report on both builds. The subsequent import left the preload entry nil.

## M1 NuttX access from a watchface

**Blocked on retail p67cn 4.103.060 with watchface transfer alone.** The [stock AP checks](../../../tests/p67_native.py) confirm shell command records for module insertion and removal. I found no supported watchface API that invokes them. Native evidence stays `not_probed`. No new transfer is needed.

| Interface | What it requires | Consequence for M1 |
|---|---|---|
| Native module API | The [openVela C header](https://github.com/open-vela/nuttx/blob/f77620be2f574bb9e063ccf91c7d6f61428803b2/include/nuttx/module.h#L48-L91) describes a native caller, a module file path and a name. | A watchface script needs a documented binding or service to make this call. The [Lua result](#m1-lua-loadlib-check) concerns a separate [shared-library interface](https://nuttx.apache.org/docs/latest/os/binfmt/kernel_modules_vs_shared_libraries.html). |
| NSH | The [module commands](https://github.com/open-vela/nuttx-apps/blob/17304318047a5e98938d40e833252d4603a9c922/nshlib/nsh_modcmds.c#L36-L115) use the native API for insertion and removal. | The [first hardware report](M1_DEVICE_LOG.md) showed `NO EXEC`. No shell command ran. A command in the AP does not establish access from the Lua environment. |
| Module status | The [reference procfs implementation](https://github.com/open-vela/nuttx/blob/f77620be2f574bb9e063ccf91c7d6f61428803b2/sched/module/mod_procfs.c#L102-L165) exposes open, close and read. The shell's listing command reads `/proc/modules`. | The [OTA inventory](../../../tools/p67_inventory.py) finds that path in both APs. It gives no evidence of a live mount. Even a readable listing would provide no module control through this interface. |
| Built-in Lua libraries | [NuttX Lua](https://nuttx.apache.org/docs/latest/applications/interpreters/lua/index.html) documents built-in extensions. The [openVela initialization code](https://github.com/open-vela/nuttx-apps/blob/17304318047a5e98938d40e833252d4603a9c922/interpreters/lua/nuttx_linit.c#L47-L76) registers a [build-generated list](https://github.com/open-vela/nuttx-apps/blob/17304318047a5e98938d40e833252d4603a9c922/interpreters/lua/Makefile#L82-L114). | A shell can host a Lua interpreter. That fact does not grant a watchface access to the shell. The observed LVGL preload establishes only that binding. |

### Xiaomi watchface actions and app routing

Xiaomi describes [Band 10 Pro watchface shortcuts](https://www.mi.com/uk/support/faq/details/KA-703579/) for opening existing features. The [Vela JS router](https://iot.mi.com/vela/quickapp/en/features/basic/router.html) navigates pages within a JS app. The [device debugging guide](https://iot.mi.com/vela/quickapp/zh/tools/devicedebug/start.html) describes a separate partner workflow for Watch S4. Static inspection of the 46 registered Vela QuickApp `system.*` / `service.*` feature strings in the .060 AP (`system.app`, `system.router`, `system.file`, `system.interconnect`, `system.sensor`, `service.health`, etc.) likewise found no shell, dynamic-linking, or NuttX `modlib` loader API. Neither watchface transfer nor standard QuickApp (`.rpk`) installation provides a supported API for registering, starting or unloading a supplied native module; Track 1 remains blocked pending a supported native interface.

### Offline checks

The [Band 10 Pro startup test](../../../tests/p67_installer.lua) runs the [pinned generated installer](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/watchfaces/canopus-installer-prod/xiaomi-band-10-pro/main.lua#L1485-L1518) through its resource eligibility check with isolated Lua globals and simulated I/O. The stock property file is readable during language detection. Version detection separately tries the shell before the install UI appears. With a missing OS table, missing execute field or nonfunction field, startup raises a Lua error before any Supervisor lookup. A fourth case simulates successful version detection and the Files face's missing-resource result. The installer then reports the module as unsupported. That lookup is a model of the third report, not a hardware test of a Supervisor file.

Run `python3 tests/p67_watchface.py /path/to/Canopus` with the pinned checkout or use the full .060 suite. No installer command runs and no native payload is supplied.

For the separate upstream reference check, run `python3 tests/p67_procfs.py /path/to/open-vela/nuttx` with revision `f77620be2f574bb9e063ccf91c7d6f61428803b2`. The [runner](../../../tests/p67_procfs.py) checks hashes of the two input files and compiles the reference implementation with a [host filesystem model](../../../tests/p67_procfs.c). The empty registry returned EOF, close released the handle, and both write modes returned `-EACCES`. This optional test uses no live procfs files. Xiaomi's exact procfs configuration remains unverified.

Revisit Track 1 if a supported interface documents both how to invoke module management from this build and how to supply a readable module file, or if a separate supported native test channel becomes available.

## M1 self-contained replay

**Passed on the band.** The [fourth device report](M1_DEVICE_LOG.md) for [Canopus Replay](../../../watchfaces/built/p67_060_m1_replay.bin), ID `979826040604`, showed green `REPLAY OK` and six `OK` rows. No further transfer of these four faces is needed on this build.

This face contains one Lua script. Two sample requests and their replies are embedded as string literals. The screen shows the fixture version. It makes no live query, reads no files or properties, and needs no shell, device node, external data file or Supervisor. There is no native module in the watchface.

| Row | What OK means |
|---|---|
| Query bytes | Both local 36-byte CPC2 requests match the reference encoding. |
| Clean reply | The 124-byte reply has the expected header, CQD1 fields, target and zero error. |
| Prior error -6 | A completed query correctly reports an intentionally simulated prior load error. No load was attempted. |
| Reject stale ID | The first reply cannot satisfy the second request. |
| Reject short | The parser rejects a 123-byte local reply. |
| Reject target | A one-byte change to the target ID fails the exact target check. |

`REPLAY OK` means all six local checks passed. `CHECK ROWS` identifies differences. `NO CODEC` means pack or unpack is unavailable. `LUA ERROR` indicates a runtime exception. The [native mailbox test](README.md#supervisor-mailbox-test) compares the data against the real Supervisor handlers in Cortex-M33 emulation. A replay result cannot establish live firmware identity, XIP, device communication or native execution. Track 1 still requires a supported native interface.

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

## M1 Lua loadlib check

**Closed on .060.** The [sixth device report](M1_DEVICE_LOG.md#m1-lua-loadlib--sixth-report) for [Canopus Link](../../../watchfaces/built/p67_060_m1_loadlib.bin), ID `979826040606`, showed yellow `STUB MATCH`. All six rows matched the reference with dynamic linking disabled. Exclude `package.loadlib` from the .060 watchface installation plan. No repeat transfer is needed. Track 1 still requires a supported native interface.

The [script](../../../probes/p67_m1/loadlib.lua) reads and closes the build properties file and checks both exact identity fields and Lua 5.4. It then makes one protected call to the public `package.loadlib` function with a deliberately impossible filename beneath that regular file. There is no library in the package. The diagnostic never calls a returned function, searches for libraries, displays raw paths or errors, writes files or uses a shell. Repeated taps on the same instance do nothing.

| Headline | Last three rows | Interpretation |
|---|---|---|
| STUB MATCH | NIL / ABSENT / MATCH | Matches the error tag and exact [Lua 5.4.0 fallback message](https://github.com/lua/lua/blob/v5.4.0/loadlib.c). Treat dynamic linking as unavailable through this interface. |
| OPEN ERROR | NIL / OPEN / DIFF | The public API reported an open failure like the enabled reference build. A platform wrapper could also report this. Loading a real library remains unverified. |
| API ERROR | THREW / - / - | The API raised an exception. No conclusion about the backend. |
| CHECK ROWS | Varies | An unexpected result or inconsistent error fields. Preserve all rows. |

All headlines are amber. The first three expected rows are `OK`, `Lua 5.4` and `FUNC`. A `FILE STOP`, `LUA STOP` or `NO LOADLIB` skips the call. `LUA ERROR` indicates an exception outside the protected API call. A protected Lua call catches Lua errors only. This check cannot establish support for native Canopus modules or change Track 1 approval.

The [host harness](../../../tests/p67_loadlib.lua) runs 20 scenarios, including a one-character change to the diagnostic that must fail the exact match. With the two [reference builds](#m1-lua-package-support) it also forwards the fixed negative test to each interpreter's own package API. The extracted script showed `STUB MATCH` on the generic build and `OPEN ERROR` on the build with dynamic linking. Reproduce from the repository root with the paths to those two host interpreters in that order.

```sh
uv run --python 3.13 --with unicorn tests/p67_m1.py --lua54-reference /path/to/generic/src/lua /path/to/dlopen/src/lua
```

## M1 Lua package support

The [stock OTA check](../../../tests/p67_watchface.py) finds the Lua 5.4.0 banner, the standard package field names, the diagnostic for disabled dynamic libraries and the corresponding `absent` error tag in the .060 AP. This is consistent with a Lua build without dynamic linking. The strings alone cannot tell us which implementation serves a watchface.

[Lua 5.4.0](https://github.com/lua/lua/blob/v5.4.0/loadlib.c) registers `package.loadlib` even when the platform backend is a stub. A host comparison used the [verified 5.4.0 release](https://www.lua.org/ftp/) in two clean source trees on macOS. Both interpreters ran with environment overrides disabled. The final column records the error category for a deliberately missing library on the host. No library was supplied.

| Host build | loadlib type | cpath | Searchers | Host error |
|---|---|---|---|---|
| `make generic` | function | nonempty | 4 | `absent` |
| `make generic MYCFLAGS=-DLUA_USE_DLOPEN` | function | nonempty | 4 | `open` |

The [Lua module API](https://www.lua.org/manual/5.4/manual.html#6.3) allows `require` to return an already loaded or preloaded module. Successful LVGL rendering therefore says little about loading new modules. [Xiaomi's Vela features](https://iot.mi.com/vela/quickapp/zh/features/) describe JavaScript apps. I found no documented watchface contract for installing a developer C library on p67cn .060. Even an operational Lua C library loader would need a compatible library format and a supported resource path. The offline Canopus target models a separate NuttX kernel module interface.

### Check the public Lua fields on the band

**[Fifth hardware report](M1_DEVICE_LOG.md#m1-lua-package--fifth-report)** [Canopus Lua](../../../watchfaces/built/p67_060_m1_package.bin), ID `979826040605`, showed yellow `FIELDS ONLY`. All six rows matched both host builds above. No repeat transfer is needed. The firmware label is fixed at build time.

To reproduce the comparison, run each reference interpreter from the repository root with `-E tests/p67_package.lua /path/to/extracted/main.lua --reference`. Use the packaged entry text. This mode supplies LVGL through the host's own preload table and checks the row labels, values and headline color. Both builds can render the reported result without loading a library from disk.

The [single script](../../../probes/p67_m1/package.lua) uses the same LVGL UI binding as Replay. It reads only public Lua fields on tap. It does not call a searcher, invoke a native loader, print a path, access files or issue commands. The [host tests](../../../tests/p67_package.lua) trap unexpected calls and exercise missing fields and repeated taps.

| Display | Meaning |
|---|---|
| Lua version | Standard Lua major/minor version from `_VERSION`. |
| package | Whether the public table is visible. |
| loadlib | `FUNC` means a function is visible. The disabled stub also qualifies. |
| cpath | `SET` or `EMPTY` describes the string. No path is displayed or searched. |
| searchers | `TABLE` confirms the table type only. |
| Preload lvgl | `FUNC` indicates a visible LVGL entry in `package.preload`. A cached module can still work without this entry. |

All headlines are amber. `NO PACKAGE` or `NO LOADLIB` identifies a missing public field. `FIELDS ONLY` means a function is visible and native loading remains unverified. `CHECK ROWS` indicates a field error or unexpected type. `LUA ERROR` means the check failed. Rows use `NONE` for nil and `-` when a parent table was unavailable. No result authorizes a native module test.

## M1 first installation versus module installation

**No supported first install found for a watchface-only p67cn 4.103.060.** The [Band 10 Pro framework face](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/watchfaces/canopus-installer-prod/xiaomi-band-10-pro/README.md) is responsible for starting Supervisor. Its [startup test](#m1-nuttx-access-from-a-watchface) stops at the missing shell function. The [external module installer](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/watchfaces/module-installer-prod/src/main.lua#L103-L119) is a client. It checks for an existing Supervisor endpoint before it looks up a module or receipt.

| Reference module watchface | With the .060 property file | With matching properties and no Supervisor |
|---|---|---|
| Band 10 Pro 3.101.043 | Unsupported firmware | Stops at the first read-only open of `/dev/canopus` |
| Band 11 4.100.139 | Unsupported firmware | Stops at the first read-only open of `/canopus/install` |

The [host test](../../../tests/p67_watchface.py) runs the pinned [generator](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/scripts/build_module_installer_prod.py#L40-L53) and [Lua harness](../../../tests/p67_module_installer.lua). It uses the verified .043 and .060 OTAs plus a synthetic Band 11 identity from its manifest. Altering only the expected build property also stops both clients before endpoint access. On .043, `ro.build.customer_version` includes the build date. On .060, that key contains only `CONBINE_LTALM078_T` and the exact build is in `ro.build.id`. Neither an identity match nor a readable resource supplies the missing service.

The [Cortex-M33 model](../../../tests/p67_mailbox.c) checks that neither path exists before the constructor. The paths belong to Supervisor in this model. This is an offline lifecycle check, with no claim about the live filesystem. The [full suite](../../../tests/run_060.sh) also checks that the staged .060 profile is absent from the active list used by the [production build](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/scripts/build_prod_all.sh#L5-L10). The module generator independently rejects the frozen profile.

Xiaomi documents transfers of custom and game displays through Mi Fitness in the [Band 10 Pro FAQ](https://www.mi.com/uk/support/faq/details/KA-703579/). The guide covers downloading and applying displays in another region. It specifies no native extension contract for p67cn. A game display's interactivity alone gives no evidence of such a contract. No further transfer is needed for these checks.

## M1 Band 11 compatibility

**Do not transfer the Band 11 installer to p67cn.** Its [generated profile table](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/watchfaces/canopus-installer-prod/xiaomi-band-11/main.lua#L171-L244) covers six q66cn builds in the 4.100 series (.139, .155, .179, .188, .211 and .230). The directory README lists fewer versions. The generated entry and the corresponding target manifests agree.

The [host test](../../../tests/p67_watchface.py) reads the checksum-verified p67cn OTA. It passes the stock `build.prop` text through the [isolated Lua selector](../../../tests/p67_watchface.lua) from the generated entry. Both fields parse correctly. Version `4.103.060` has no profile. All six matching Band 11 identities select their own target. Six changed build IDs and six duplicate build IDs fail. The harness supplies read-only fixture I/O and never runs recovery, installation or a native payload.

| Requirement | Band 11 | p67cn .060 |
|---|---|---|
| Execution | The [installer](https://github.com/AstralSightStudios/Canopus/tree/e311190358104c6ae051d7ae0fe5ace09bfcbeed/watchfaces/canopus-installer-prod/xiaomi-band-11) relies on firmware-specific recovery of restricted shell access. | The watchface reported `NO EXEC` on tap. There is no documented p67cn watchface API for that recovery. |
| Resources | The script reads a separate loader profile and target-specific files through `SCRIPT_PATH`. | Four ordinary opens returned `OPEN 2` on the Files face. An embedded Lua fixture removes that dependency for data replay only. |
| Native format | [q66cn](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/targets/xiaomi-band-11-4.100.230/target.toml) uses a custom staged loader and `best1503-v1`. | The [frozen target](target.toml) models NuttX modlib and `p67-4060-thumb-rel-v1`. A shared Cortex-M33 CPU does not establish loader compatibility. |

The same test finds 17 factory watchface packages in the .060 resource image. None contains a literal ELF header. Face `120917385439` contains the three Lua scripts. Each requires LVGL and passes a bundled image path to the renderer. None uses `io.open`. This shows how stock scripts reference images. It leaves ordinary file access and the set of available runtime APIs unresolved.

The official openVela [Smart Band example](https://github.com/open-vela/docs/blob/0b6a71872d320444443103d74478334e37adbe28/en/demo/Smart_Band_Example.md) runs in an emulator. Its [native example](https://github.com/open-vela/docs/blob/0b6a71872d320444443103d74478334e37adbe28/en/app_dev/system_apps/hello_world/Hello_World.md) integrates an app into a system build. Neither documents a watchface-delivered native module on retail p67cn. Revisit Track 1 when a supported interface for this model and build documents how a transferred face can load and unload developer code, or when a separate supported native test channel becomes available.

Run `python3 tests/p67_watchface.py /path/to/Canopus` with the pinned checkout, host Lua and both local OTAs. The full .060 suite also runs this check. No hardware transfer is needed.

## M1 watchface ABI check

### What the transfer can test

I found no documented way to run a developer-supplied native module through the p67cn watchface channel on this build. The following distinctions matter when interpreting device reports.

| Route | Evidence and scope |
|---|---|
| Band display transfer | Xiaomi documents customization of displays and widgets in its [Band 10 Pro FAQ](https://www.mi.com/uk/support/faq/details/KA-703579/). This is product guidance for a different region. The [p67cn report](M1_DEVICE_LOG.md) independently confirms Lua rendering and file reads on .060. Neither establishes a native extension API. |
| Vela JavaScript apps | The IDE uses [RPK packages](https://iot.mi.com/vela/quickapp/en/tools/release/start.html). The [Chinese real-device debug guide](https://iot.mi.com/vela/quickapp/zh/tools/devicedebug/start.html) lists Xiaomi Watch S4 and a partner test setup. This requires a separate app channel. |
| Upstream target support | The pinned [Canopus targets](https://github.com/AstralSightStudios/Canopus/tree/e311190358104c6ae051d7ae0fe5ace09bfcbeed/targets) include Band 10 Pro .036 and .043. The .060 overlay remains local to this project. |
| Existing Canopus installer | The [pinned Band 10 Pro installer](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/watchfaces/canopus-installer-prod/xiaomi-band-10-pro/src/main.lua) needs a callable shell interface. The original .060 face stopped before its first command. |
| openVela native app tooling | The [VS Code guide, section 7](https://doc.openvela.com/document?id=849&language=cn&version=dev) builds a native app and runs it in a simulator terminal. This supports development on a configured image. The guide gives no stock p67cn watchface deployment procedure. |
| QuickApp native extensions | The [Feature API](https://doc.openvela.com/document?id=1166&language=cn&version=dev) describes C/C++ integration with the JavaScript runtime. It does not specify a Lua watchface binding or a p67cn installation channel. |
| Built-in Lua routines | The [Lua packing formats](https://www.lua.org/manual/5.3/manual.html#6.4.2) permit native byte order and C integer width checks if the band exposes them. The second hardware report confirmed the codec checks on .060. |
| Cortex-M33 emulation | The repository executes the compiled SDK with modeled file I/O on the host. The ABI face includes a 40-byte sample with a zero descriptor. The separate [mailbox test](README.md#supervisor-mailbox-test) exercises real Supervisor query handling without a hardware backend. |

### Reproduce the separate data test

The [second hardware report](M1_DEVICE_LOG.md) matched all rows except `Sample file`, which showed `READ ?`. The subsequent file check isolated the failure to resource opening on that run.

1. Confirm p67cn 4.103.060 in Settings. Transfer [Canopus ABI](../../../watchfaces/built/p67_060_m1_abi.bin), ID `979826040602`. Check the name because the preview is shared with the first face.
2. Select it and tap **Run check** once. Photograph the headline and all six rows. Restore the previous face. If transfer or rendering fails, record that stage instead.
3. Keep the native target frozen regardless of the result. No commands, device node access, writes, native payloads or persistent changes are part of this script.

| Row | Expected | Meaning |
|---|---|---|
| build.prop | OK | Both exact file fields matched. `FILE STOP` or `NO IO` ends the check. |
| Sample file | OK | The script read its own `sample.bin` through `SCRIPT_PATH` and compared all 40 bytes. `NO PATH`, `READ ?` and `DIFF` distinguish unavailable path, failed or oversized read, and different bytes. |
| Byte order | LE | Native-order 32-bit packing produced the CMR1 magic bytes. |
| Int / Long / Size | 4/4/4 | Widths in bytes of C unsigned int, unsigned long and size_t as seen by the Lua library. This does not measure pointer width. |
| CMR1 pack / unpack | OK / OK | The built-in codecs agree with a fixed in-memory example in each direction. These rows run independently of the sample file check. |

`N/A` means a codec is missing. `ERROR` means the individual check raised a Lua exception. `CHECK ROWS` means at least one expected value was unconfirmed. `DATA OK` confirms data handling only. No registration took place. This leaves live properties, XIP, loader permissions, cache behavior and VFS teardown open. The next native test requires a supported execution interface for this model and build.

Run `python3 probes/p67_m1/build.py` to reproduce the watchfaces. The offline suite checks the package bytes and replays the Lua using the stock AP properties. It also runs the [SDK registration code](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/sdk/c/canopus_module_registration.h) on an emulated Cortex-M33 and compares the captured frame to the packaged sample after clearing its emulated descriptor field.

## M1 watchface file check

**Completed on p67cn 4.103.060.** The [third report](M1_DEVICE_LOG.md) for [Canopus Files](../../../watchfaces/built/p67_060_m1_files.bin), ID `979826040603`, shows `build.prop OK`, `SAME /` and four `OPEN 2` results. No repeat is needed with the same firmware and transfer workflow.

The checked-in ABI package has a 40-byte `sample.bin` next to `main.lua`. The .060 stock face `120917385439` in `vela_resource.bin` also stores a script and adjacent binary resource as type 5 entries. Its Lua captures `SCRIPT_PATH` when the script loads for use with the image renderer. That observation does not establish how Lua file I/O treats these paths.

The script opens files read-only after a tap. It requires both exact build fields first. It captures the base at load time and never displays the path. There are no shell calls, native payloads, writes or accesses to device nodes.

| Row | What the test measures |
|---|---|
| build.prop | `OK` gates all resource checks. `FILE STOP` ends the run. |
| Script path | `SAME` or `CHANGED` compares the load-time and tap-time values. `/` means the base already ended in a slash. `+` means the test added one. `NO PATH` stops the run. |
| Main prefix | Compares only the opening comment of the face's own `main.lua`. |
| Sample 41 | Requests 41 bytes from the same 40-byte sample as the ABI face. A 40-byte match passes. |
| Sample 40 | Reopens the sample, checks the exact 40 bytes, then checks for EOF with a one-byte read. |
| Plain 40 | Repeats the exact-length and EOF checks on 40 ASCII digits in `plain.bin`. |

`OPEN`, `READ`, `EOF` and `CLOSE` identify the failing operation. A number is the error code returned by Lua, `?` means no numeric code, and `!` means an exception. `EMPTY` means the initial read returned nil without an error. `SHORT n` reports a string shorter than expected. `EXTRA` means excess bytes and `DIFF` means unequal bytes at the expected length.

All four resource lookups failed before the first read, including the script itself and a plain-text control. The requested byte count and binary content cannot explain a failure at that stage. Keep the file identity result separate from live property checks. Retain all native gates until an appropriate interface is available.

## Track 1 · Live Mapping, Loader, Driver VFS & Safe Unload

The [offline constructor test](README.md#supervisor-mailbox-test) covers startup after linking. When a supported native interface becomes available, verify both endpoints request mode `0600` and confirm access by the intended client. Require a fresh `QUERY_DEVICE` response matching the target and request ID after registry recovery. An existing path or successful loader return alone cannot establish Supervisor readiness. If registry recovery fails, command I/O and deferred activation must remain disabled. Record the diagnostic stage and errno before recovery. Stage 9 indicates that closing a registry file failed. Do not retry that descriptor. Keep Track 1 blocked until a supported interface exists.

The offline Supervisor model rejects new operations on both endpoints before unlink. Verify that already admitted callbacks have finished independently. A rejected read does not establish that module memory can be freed.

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
