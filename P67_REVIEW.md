# p67cn Canopus review and HyperOS 4 feasibility

Reviewed commit `80d95a2`, RideHR 1.2.1 and [Canopus e311190](https://github.com/AstralSightStudios/Canopus/tree/e311190358104c6ae051d7ae0fe5ace09bfcbeed) with the local patch. The available OTAs are 3.101.043 and 4.103.060. There was no 3.101.048 AP image or live band in the test setup.

**Keep the current installer and module on 3.101.048 only.** HyperOS 4 retains the watchface shortcut format and several stock app names. The native runtime still needs its own target and on-device validation.

## Changes since review

RideHR 1.3.1 addresses the local control issue reported by Daybreak scan `8ff3ea98` on .048. The Manager now requires session consent before accepting external commands. The driver requests mode `0600` and checks consent again on every command, including writes on existing handles. The watchface has no distinct authenticated identity. Enabling the switch allows every local writer with access to the node to control broadcasting and sport navigation. Revoke the permission and stop any ongoing broadcast separately. The host tests cover both UI commit failure and revocation during a write. Actual VFS permission enforcement and watchface compatibility remain unverified on hardware. The .060 model has no such driver.

RideHR 1.3.0 adds transactional activation, checked timers, rollback for new broadcasts, cancel-on-stop, explicit command errors, localized status, and opt-in session-only Compass routing. Lua checks each I/O result. Generated .048 headers now retain the UI and QuickApp definitions. The stock watchface builder includes its codec and updates the main header title. The version 1.2.1 observations below describe the original snapshot. Source line numbers in this section refer to that snapshot.

The .048 rev 8 build retains its original receipt digest for compatibility. The optional rev 9 workflow requires a trusted .048 AP. No exact .048 digest was inferred from the baseline. The .060 frozen port now has ARM tests for identity, stock registration, native Manager and RideHR. Current findings supersede the original exploration plan below. See [the port notes](canopus/ports/xiaomi-band-10-pro-4.103.060/README.md).

## HyperOS 3 findings at 80d95a2

### High priority

1. **A failed launch can leave HR broadcast requested and silently discard the ride.** [Activation](canopus/modules/ridehr/src/ridehr.c#L402) accepts missing timers. With three free slots, the fourth allocation fails. A mocked watchface write of `1` returned one byte and sent the advertising request with zero timers started. [Manager and watchface launches](canopus/modules/ridehr/src/ridehr.c#L231) both request broadcast before checking scheduling. [Later callbacks](canopus/modules/ridehr/src/ridehr.c#L203) ignore start failures. Injecting a failed final start left state 3 set and the next write returned success without scheduling anything. Validate the required timers before launch, reset to idle on every scheduling error, report the error, and undo only a broadcast started by this launch. Test with broadcast already active as well.
2. **Failed activation leaves live side effects.** [The module](canopus/modules/ridehr/src/ridehr.c#L417) registers its driver and replaces router entries before registering its UI. A mocked UI rejection returned failure with the driver registered, router modified and context retained. The [supervisor failure path](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/manager/service/canopus_supervisor.c#L203-L228) releases managed services, but cannot restore those direct changes. Register the UI before publishing external callbacks, unwind partial activation, and retain cleanup state on unregister failure.
3. **The .048 package identifies the .043 AP image by hash.** [target.toml](canopus/targets/xiaomi-band-10-pro-3.101.048/target.toml#L17), the generated supervisor digest and the 1.2.1 manifest all use the exact SHA-256 of the extracted .043 `vela_ap.bin`. Of 448 symbol records, 441 carry that hash and seven RideHR records use zeros. The cited `EVID-RIDEHR-048-DEVICE-001` evidence file is missing. This explains how package and supervisor checks can agree while provenance remains unresolved. The separate [runtime string guard](canopus/targets/xiaomi-band-10-pro-3.101.048/generated/canopus_veneer.h#L193) still checks .048. Obtain the exact .048 AP digest and evidence, then update the pack revision, supervisor, module and receipts together. Preserve .043 as the analysis baseline.

### User-visible behavior

- **Compass routing is global for both intercepted entry points.** [The hooks](canopus/modules/ridehr/src/ridehr.c#L259) match only app ID `0x18`. A normal Compass request through either entry point can start HR broadcast and cycling. A busy sequence swallows the request. This broad behavior is intentional in the 1.2.1 release notes. Whether the app drawer uses either entry point needs testing. Prefer the explicit watchface command until the launcher and shortcut can be distinguished reliably.
- **The reported broadcast state is optimistic.** [start_hr_broadcast](canopus/modules/ridehr/src/ridehr.c#L112) sets the bit before registration or IPC. Returning zero from both mocked registrations still set the bit and sent the start request. Confirm firmware failure conventions and distinguish requested state from confirmed advertising. [The status row](canopus/modules/ridehr/src/ridehr.c#L322) also hardcodes Chinese for English users.
- **The Lua watchface shows success after failed I/O.** [ridehr_write](canopus/modules/ridehr/src/ridehr.c#L288) returns the requested length even for unknown or busy commands. [send_cmd](probes/p67_probe/ridehr_wf_main.lua#L196) only checks for Lua exceptions. Returning `nil, "I/O error"` from write, flush and close still produced a green success message in a Lua mock. Check each result, always close the file, and distinguish accepted commands from completed actions.
- **Toggling does not reload a resident module.** The [pinned supervisor](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/manager/service/canopus_supervisor.c#L730-L766) records the next boot's intent. The 1.2.1 manifest also sets `reboot_required`. Verify the version after a fresh supervisor load. The official watchface v2 ZIP bundles 1.2.0.

### Build reproducibility

- [README line 54](README.md#L54) fails twice. Cargo needs a binary selection and the CLI expects `--manifest`. After applying the patch and copying the target and module into upstream, this invocation passed with LLVM Clang and LLD on PATH.

```sh
CC=clang LD=ld.lld cargo run --locked --bin canopus -- build \
  --manifest modules/ridehr/Canopus.toml --target xiaomi-band-10-pro-3.101.048
```

- `canopus target generate xiaomi-band-10-pro-3.101.048 --targets-dir targets --check` reported two stale C headers and two missing Rust outputs. [Upstream code generation](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/tools/canopus-core/src/target_config.rs#L1139-L1150) limits a block of image, font, input and QuickApp definitions to .043. Regeneration drops [lines 66–100](canopus/targets/xiaomi-band-10-pro-3.101.048/generated/canopus_target_config.h#L66) from the supplied config. Both supervisors passed verification, at 118,152 bytes with supplied headers and 115,396 after regeneration. Document and validate the .048-specific definitions in the generator before replacing the headers.
- [The watchface builder](watchfaces/patch_p67_shortcuts.py#L16) raises `ModuleNotFoundError` for `patch_watchface_cycling_hr`. Its [main function](watchfaces/patch_p67_shortcuts.py#L288) also assumes another machine's directories, 1.2.0 packaging and IDs different from the releases. The [title branch](watchfaces/patch_p67_shortcuts.py#L243) looks for UID `0x06000000`, absent in the first style of both stock faces on both OTAs. Full header inspection confirmed that the shipped faces already point to a second copy of the title at header fields 0x74 and 0x78. The original source omitted that step.

## HyperOS 4 implementation notes

Run `python3 tools/p67_inventory.py` from this repository with both local OTAs and Python 3.11+. It verifies the archive checksums and reads the application and resource images in memory. The offsets below are **file offsets inside the uncompressed AP**, never runtime addresses.

| Property | 3.101.043 baseline | 4.103.060 |
|---|---|---|
| AP bytes | 13,795,728 | 14,757,372 |
| AP SHA-256 | `519307675665e4866d722a8119a98589c397b614ac3294cb87bfc86de45756ec` | `b9506f022a33fc54cc62af0458ae7f130e7b84f9e800d3e41279ac5c52cffa2f` |
| Standalone NUL-delimited version | Present | Absent |
| LF-terminated version value | `3.101.043` | `4.103.060` at `0xd74cc1` |
| LF-terminated build ID | `CONBINE_LTALM078_T3.101.043` | `CONBINE_LTALM078_T4.103.060` at `0xd74d5f` |
| Data Island, ID 120917392326 | Compass in 8/8 styles, index 29 | 8/8, index 27 |
| Aurora Data, ID 120917392328 | Compass in 6/6 styles, indices 0, 1, 27 | 6/6, indices 24, 25 |

Indices are zero-based within editable slot choices. All 14 HyperOS 4 styles retain a linked 64-byte record with jump code `0x11870001`. None defaults to Compass. This supports reusing the resource parser. It says nothing about the native app ID or the destination of a tap.

1. **Start with a separate identity-only profile.** Use `xiaomi-band-10-pro-4.103.060` and the AP digest above. The AP's `ro.build.customer_version` is only `CONBINE_LTALM078_T`. Use the complete `ro.build.id` and `ro.build.version` tokens with [Canopus line termination support](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/tools/canopus-core/src/veneer.rs#L397-L412). Validate the mapping on hardware and test rejection of other versions. Keep the profile outside buildable targets while the loader is unresolved. The [generator](https://github.com/AstralSightStudios/Canopus/blob/e311190358104c6ae051d7ae0fe5ace09bfcbeed/tools/canopus-core/src/target_config.rs#L1086-L1093) automatically marks stock modlib profiles complete.
2. **Establish loader and UI compatibility independently.** Both images contain `insmod`, `rmmod`, `modhandle` and `/proc/modules` strings. They do not prove stock module support or the registration ABI. The pinned upstream has p67 HyperOS 3 targets and Band 11 HyperOS 4 targets, with no p67 4.103.060 target. Verify the loader, UI owner thread, timer lifecycle and back gesture before enabling any module. Keep persistence and L2 off during initial testing. Neither the .048 back phase nor the Band 11 phase is established for this build.
3. **Test RideHR last, with the router untouched.** Both APs contain `wf_launch_sport_cb`, `hrs_start_adv_to_bt`, `hrs_stop_adv_to_bt` and the home and sports package names. The reminder asset moves from `sports/setting` to `settings/hr_broadcast` and the old `goto_setting_hr_broadcast_cb` string disappears. Verify navigation and HR control separately, including return, cancel, end-of-ride, pre-existing broadcast and failed launch. Check normal Compass access and repeated taps before considering shortcut interception.

## Original validation scope

The upstream patch applied cleanly. The released 1.2.1 archive matched the checked-in package byte for byte. Package verification and ELF verification passed for the released module, and the Clang rebuild passed with zero undefined symbols. The GNU Arm compiler was unavailable, so the documented GCC workaround remains untested. Upstream's Manager back-navigation and timer-pump suites passed 14 and 3 tests respectively in Unicorn after substituting .048 for the .043 fixture and retaining the p67 phase expectation. These tests model firmware behavior. Separate host mocks exercised the RideHR and Lua failure paths above. No installer was deployed and no hardware behavior is claimed.
