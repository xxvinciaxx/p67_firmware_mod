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
