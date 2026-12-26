# M1 device log · p67cn 4.103.060

## M1.0 · watchface transfer · first report

The band owner reported this screen after tapping **Run check**. The expected artifact at commit `9ddb91e` is [Canopus M1](../../../watchfaces/built/p67_060_m1_preflight.bin), ID `979826040601`. Its repository SHA-256 is `0a9179df38d3c9c7bbd57d1db227016ac47821e59f56af0ca25ad137e4b66cb1`. The transferred bytes were not independently hashed.

| Display | Observed |
|---|---|
| Headline | NO EXEC (yellow) |
| build.prop | OK |
| Shell echo | - |
| Live version | - |
| Build ID | - |
| insmod help | - |
| rmmod help | - |

The [Lua check](../../../probes/p67_m1/main.lua) reached the tap handler and read `/etc/build.prop`. Its OK branch requires a single exact match for each of `ro.build.version=4.103.060` and `ro.build.id=CONBINE_LTALM078_T4.103.060`. The two live rows refer to separate property service queries.

The runtime exposed no usable `os.execute` through this watchface. M1.0 returns the same headline when `os` is absent or not a table, and when its `execute` member is absent or not a function. This branch returns before any scratch file access or command. All five dashes mean skipped. This result says nothing about whether NSH or modlib is present or functional elsewhere.

**Track 1 remains blocked.** Retain the stock watchface as the normal face. No repeat transfer is needed on this build. The next hardware step needs a supported device interface for live properties and XIP validation. The Lua result does not validate the live AP digest, native addresses, linking, cache behavior, driver I/O or unload. Leave native evidence and target status unchanged.

## M1 ABI · second report

The owner reported a yellow `CHECK ROWS` and a yellow `READ ?` for the sample. The other five rows matched the expected values. The repository [Canopus ABI](../../../watchfaces/built/p67_060_m1_abi.bin) at `0329f83` has ID `979826040602` and SHA-256 `82b02940bc3406b7c05b9ef7adb943c5b2241b0fcb9a36ae86a1bc952584eced`. The transferred bytes were not independently hashed.

| Row | Observed |
|---|---|
| build.prop | OK |
| Sample file | READ ? |
| Byte order | LE |
| Int / Long / Size | 4/4/4 |
| CMR1 pack | OK |
| CMR1 unpack | OK |

This confirms little-endian encoding and four-byte unsigned int, unsigned long and size_t as exposed by Lua. Both in-memory codec checks passed with a zero descriptor. They use a local constant independently of the file read. No pointer width, registration, native execution or live mapping was tested.

The [original ABI reader](../../../probes/p67_m1/abi.lua) saw a nonempty string in `SCRIPT_PATH` at tap time. `READ ?` can mean open returned no handle, the read raised an error or returned no string, or the 41-byte request returned more than 40 bytes. A short string or different 40-byte payload would have shown `DIFF`. The report alone cannot determine the cause.

## M1 Files · third report

The owner reported the following screen for [Canopus Files](../../../watchfaces/built/p67_060_m1_files.bin), ID `979826040603`. The repository artifact at `edbbedd` has SHA-256 `70b966d832a8aa6e128a64ea86fc5deec100a4ce2f939e79368fa2962ab0a921`. The transferred bytes were not independently hashed.

| Display | Observed |
|---|---|
| Headline | CHECK ROWS (yellow) |
| build.prop | OK |
| Script path | SAME / |
| Main prefix | OPEN 2 |
| Sample 41 | OPEN 2 |
| Sample 40 | OPEN 2 |
| Plain 40 | OPEN 2 |

The [file check](../../../probes/p67_m1/files.lua) successfully opened and read `/etc/build.prop`. The base string stayed the same from startup to tap and already ended in a slash. Each of the four resource opens returned no file handle and code 2, consistent with `ENOENT` in [openVela's errno definitions](https://github.com/open-vela/nuttx/blob/dev/include/errno.h#L53) and the [Lua I/O error convention](https://www.lua.org/manual/5.3/manual.html#6.8). This includes the attempt to reopen the executing script as `main.lua`. No resource read, length check, EOF check or content comparison ran.

The repository package contains all three named entries. The device observation establishes that Lua could not open those paths at tap time. It does not establish whether the transfer omitted files, the runtime uses a separate resource namespace, or another condition prevented lookup. The stock image renderer was not tested.

[The offline replay](../../../tests/p67_m1.py) loads the packaged scripts separately and points `SCRIPT_PATH` at an empty temporary directory. Real host Lua opens reproduce both the earlier `READ ?` and all four `OPEN 2` rows. The Files face passes against the extracted resources. This is one explanation consistent with both reports. It does not identify the internal storage mechanism on the band.

**M1 decision.** No further transfer of these faces is needed on the same build. Keep watchface diagnostics self-contained where possible. The existing installer depends on both a callable shell and ordinary file access to bundled resources. Neither prerequisite has been demonstrated on this band. A supported native test interface is still required to verify live properties, XIP, linking and unload.

## M1 Replay · fourth report

The owner reported a green **REPLAY OK** with all six rows showing **OK** on the .060 band. The repository [Canopus Replay](../../../watchfaces/built/p67_060_m1_replay.bin) at `058062d` has ID `979826040604` and SHA-256 `0ccbc3fd65d2a9376f4f02ac4d44d9787e18e8f758f742921f54c39bb00e01dc`. The transferred bytes were not independently hashed.

| Check | Reported |
|---|---|
| Query bytes | OK |
| Clean reply | OK |
| Prior error -6 | OK |
| Reject stale ID | OK |
| Reject short | OK |
| Reject target | OK |

This confirms that a single Lua script can reconstruct both 36-byte CPC2 queries and interpret the two embedded 124-byte replies, including a signed `-6` fixture. It also rejected a stale request ID, a short record and a different target. The simulated error did not come from the band.

The [replay](../../../probes/p67_m1/replay.lua) uses no shell, file access, live properties or device nodes. Its target label comes from the fixture. This completes the self-contained Lua check. No repeat transfer is needed. A live Supervisor exchange, XIP mapping, native loading and driver teardown remain unverified on hardware.

## M1 Lua package · fifth report

The owner reported yellow **FIELDS ONLY** on p67cn .060. The repository [Canopus Lua](../../../watchfaces/built/p67_060_m1_package.bin) at `e0a9f19` has ID `979826040605` and SHA-256 `384a2502bce7706531f2a8e760efa8c7548ad8799725271bb1a5c9fedf226034`. The transferred bytes were not independently hashed.

| Row | Reported |
|---|---|
| Lua version | Lua 5.4 |
| package | TABLE |
| loadlib | FUNC |
| cpath | SET |
| searchers | TABLE |
| Preload lvgl | FUNC |

The script saw a nonempty C search path string and a function in `package.preload.lvgl`. The latter can explain why the watchface can use LVGL without loading any library from a file. The test did not determine how LVGL was actually resolved. It did not call `package.loadlib` or inspect any path contents.

Both [Lua 5.4.0 reference builds](DEVICE_VALIDATION_RUNBOOK.md#m1-lua-package-support) reproduced this exact screen using their own package tables with a preloaded UI mock. The result cannot distinguish enabled and disabled dynamic linking. No further transfer of this diagnostic is needed on the same build. M1 remains blocked on a supported native execution interface.

## M1 Lua loadlib · sixth report

The owner reported yellow **STUB MATCH** on p67cn 4.103.060. The repository [Canopus Link](../../../watchfaces/built/p67_060_m1_loadlib.bin) at `64883b1` has ID `979826040606` and SHA-256 `2a70b67dec007709aa0bf23a31ecfa7a6bb22b139a6d83bf01ffea77aa5ed375`. The transferred bytes were not independently hashed.

| Row | Reported |
|---|---|
| build.prop | OK |
| Lua version | Lua 5.4 |
| loadlib | FUNC |
| Result | NIL |
| Error tag | ABSENT |
| Stub text | MATCH |

The [script](../../../probes/p67_m1/loadlib.lua) verified the two exact build fields before making one negative call. The public function returned nil, the exact disabled-linking diagnostic and the `absent` tag. The [Lua 5.4.0 controls](DEVICE_VALIDATION_RUNBOOK.md#m1-lua-loadlib-check) gave the same screen with dynamic linking disabled and `OPEN ERROR` with it enabled. No native library was supplied or executed.

**M1 decision.** Treat `package.loadlib` as a disabled stub in the .060 watchface runtime. The fifth report established visibility only. This result closes that route for the current build. It does not test the separate NuttX module loader or invalidate preloaded LVGL. Keep the native target frozen. No repeat transfer is needed unless the firmware or supported interface changes.

## M1 Lua built-ins · seventh report

The owner reported the following startup snapshot for [Canopus Libs](../../../watchfaces/built/p67_060_m1_preload.bin) on p67cn 4.103.060. The repository package at `62474a0` has ID `979826040607` and SHA-256 `397d82ad1b38683d01cd669d0aa60ff8f5789914b4cc1f18420e57501c39baa9`. The transferred bytes were not independently hashed. The displayed firmware label is fixed at build time.

| Module | PRELOAD | LOADED |
|---|---|---|
| lvgl | NO | YES |
| string | NO | YES |
| cjson | NO | NO |
| lfs | NO | NO |
| lsyslog | NO | NO |
| luv | NO | NO |

The [script](../../../probes/p67_m1/preload.lua) checked exactly these six names before its own LVGL import. The two controls already had truthy entries in `package.loaded`. None of the four optional libraries was visible in either public table. No optional module was imported. These observations cannot rule out other names or searchers.

The [fifth report](#m1-lua-package--fifth-report) saw `Preload lvgl FUNC` on tap in a separate face after its UI import. These are separate runs. In both Lua 5.4.0 reference builds, starting with LVGL cached reproduced this seventh screen. Importing that cached mock UI left its preload entry nil. The cause of the difference between the two device reports is unresolved.

**M1 decision.** No supported native loading interface emerged from these four optional libraries. The [sixth report](#m1-lua-loadlib--sixth-report) still rules out the public dynamic linker for this build. Keep native evidence unchanged. No repeat transfer is needed.

## M1 LVGL import timing · eighth report

The owner reported **NONE / SAME** remaining unchanged through **Tap** for [Canopus Timing](../../../watchfaces/built/p67_060_m1_lvgl_timing.bin) on p67cn 4.103.060. The repository package at `ce84a7b` has ID `979826040608` and SHA-256 `e8dd694d4013d32fcd3371b247bbf22b5b07778092c03056083f3fb0f1eb178e`. The transferred bytes were not independently hashed, and the two footer lines (`Loader data` and `Preload table`) were not separately transcribed.

| Stage | PRELOAD | CACHE |
|---|---|---|
| Before | NONE | SAME |
| After | NONE | SAME |
| UI ready | NONE | SAME |
| Tap | NONE | SAME |

The [timing script](../../../probes/p67_m1/lvgl_timing.lua) sampled `package.preload.lvgl` and `package.loaded.lvgl` within a single watchface instance before and after `require("lvgl")`, after UI construction, and on tap. Consistent `NONE / SAME` across all four stages matches the pre-cached LVGL control in both Lua 5.4.0 reference builds (`Cached only`).

**M1 watchface closeout.** All eight read-only watchface reports are now recorded. Watchface transfer on retail p67cn 4.103.060 provides no `os.execute`, no `package.loadlib` (disabled stub), no `io.open(SCRIPT_PATH .. ...)` resource access, and no optional NuttX Lua modules (`cjson`, `lfs`, `lsyslog`, `luv`). Separately, static inspection of the 46 registered Vela QuickApp `system.*` / `service.*` feature strings in the .060 AP found no shell, dynamic-linking, or NuttX `modlib` loader API. Keep the native target frozen and `"device": "not_probed"` until a supported native execution or debugging interface becomes available.
