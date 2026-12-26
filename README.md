# Xiaomi Smart Band 10 Pro (`p67cn`) — Canopus `3.101.048` Port, `ridehr` & Watchface Mod

## 当前状态

| 固件 | 适用范围 |
|---|---|
| p67cn 3.101.048 | [RideHR 1.3.1 测试包](releases/p67_048_ridehr-1.3.1-legacy.zip)，供现有 rev 8 Canopus Supervisor 使用 |
| p67cn 3.101.043 | 静态分析与原厂表盘资源基准 |
| p67cn 4.103.060 | [原生加载器、Manager 与 RideHR 离线验证](canopus/ports/xiaomi-band-10-pro-4.103.060/README.md)，无可安装版本 |

**禁止跨固件安装。** 新版已通过主机测试与构建校验，未经手环实测。rev 8 使用 .043 的 AP 摘要作为历史安装凭据，运行时仍检查 .048 版本和构建号。仓库没有 .048 完整 AP，无法独立验证其摘要。详见 [审查与移植记录](P67_REVIEW.md)。

### 使用 RideHR 1.3.1

1. 解压测试包，在现有 .048 Canopus 中安装并启用模块。重启手环后重新启动 Canopus，确认管理器状态行显示 1.3.1。仅停用再启用不会热更新模块。Flash 开机持久化保持关闭。
2. 管理器可直接使用。包内 Lua 表盘需要先在管理器中开启「允许本地控制」，默认关闭，停用模块或重启后失效。开启后，任何能写入 `/dev/ridehr` 的本地程序均可控制心率广播和运动导航。关闭开关只阻止后续请求，已开启的广播需单独关闭。实际 BLE 广播需在接收端确认。
3. 默认保留指南针。使用旧版数据环岛或流光数据自行车图标时，可临时开启「替换指南针」。该设置只在本次运行有效，其他指南针入口也可能触发骑行。旧版 v2 压缩包中的模块为 1.2.0。
4. 启动过程中关广播会取消后续导航。启动失败时仅回退本次启动所请求的广播。结束运动后请检查广播状态。

## 目录

- `patches/` 包含固定上游版本、管理器与 C 运行库补丁、目标生成器及回归测试补丁。
- `canopus/` 包含 .048 目标、生成文件、模块源码和单独冻结的 .060 移植目标。
- `probes/` 包含早期原型与 Lua 表盘源码，历史探针仅适用于对应版本。
- `watchfaces/` 包含原厂快捷方式改造脚本和表盘。脚本直接读取已校验的 .043 OTA。
- `releases/` 保留各历史版本与当前 .048 测试包。

## 原移植记录的 `p67cn 3.101.048` 关键地址

| 符号 / 用途 | 地址 |
|---|---|
| `ADDR_HR_BC_CTX` (`+0x14` bit0 为广播开关) | `0x20112DFC` |
| `ADDR_PAGE_ROUTER` (`[1]`=`start_page`, `[2]`=`start_app`, `[5]`=`go_home`) | `0x200EB6E0` |
| `ADDR_SPORT_END_CB` | `0x0C56512D` |
| `ADDR_KEEP_CONN_STATE` | `0x0C565E4D` |
| `ADDR_STOP_HR_BC` | `0x0C565FC1` |
| `ADDR_WF_LAUNCH_SPORT` | `0x0C579A19` |
| `ADDR_EVT_SUB` | `0x0CA41461` |
| `ADDR_HRS_CB_REG` | `0x0CAA5269` |
| `ADDR_HRS_IPC_SEND` | `0x0CAA52ED` |
| `canopus_fw_register_driver` / `unregister_driver` | `0x0C1AFF61` / `0x0C1B002D` |

## `p67cn 4.103.060`（HyperOS 4）离线静态研究进展

以下条目均通过 `.060` 固件反汇编、启动拷贝表与 XIP veneer 交叉核验恢复，证据文件严格保持 `"device": "not_probed"`，详见 [`.060` 端口说明](canopus/ports/xiaomi-band-10-pro-4.103.060/README.md) 与 [三轨真机验证手册](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md)：

| 模块 / 主题 | 关键静默发现与覆盖范围 | 证据 / 补丁 |
|---|---|---|
| **启动热代码搬运** | `0x0c0c01a0` / `0x0c0c01e4` / `0x0c0c024c` 分别搬运 ITCM Block 1/2（LVGL 样式/事件热路径 `VMA = LMA - 0xbe4a5cc`）与 PSRAM Block 3（LVGL 核心/控件 `VMA = LMA + 0xfeebcd4`）；XIP `>= 0x0c19beac` 原地执行 | `EVID-P67-4060-CORE-001.json`、`tests/p67_core.py` |
| **Native Manager** | 84B App / 168B Page，`+116 (0x74)` `on_signal` / `system-back`（相位 `0x4b`）；112B (`0x70`) 通知结构体（全 19 字段恢复，`start_reminder` `+101`）；`app_lookup`、`page_router` 与 1-arg launcher 包装器 | `EVID-P67-4060-MANAGER-001.json`、`patches/0004-p67-060-manager.patch` |
| **Loader / Modlib / Driver** | `modlib_remove` 安全卸载（`dependents` `-EBUSY`、`uninitializer` 负值中止、`.text`/`.data` 释放与 `-1`/errno 约定）；`register_driver` `-EEXIST` 与 `inode_remove` 先 unlink 再检 `i_crefs` (`-EBUSY`) | `EVID-P67-4060-MODLIB-001.json`、`EVID-P67-4060-DRIVER-001.json`、`tests/p67_driver.py` |
| **RideHR** | `outdoor_cycling = 6`（`by://watch.sportmode/outdoor_riding`），`wf_launch_sport_cb` 同步栈拷贝，HR 广播 `0x2010c9c0`（`reg_bt_cb` 幂等、bit0 保护、stop `3→2→7` IPC）与指南针 (`app_id=24`) 隔离 | `EVID-P67-4060-RIDEHR-001.json`、`tests/p67_ridehr.py` |
| **Core OS / LVGL v9 / 字体** | NuttX VFS/堆/时间、libuv、`property_*`、`screen_*`、`wakelock_*`、`vibratord`，以及 66 个 LVGL v9 / LVX / UIKit 字体管理原语（含 54 项重定位 VMA 与 48 项 veneer 交叉验证） | `EVID-P67-4060-CORE-001.json`、`tests/p67_core.py` |

### HyperOS 4（`4.103.060`）开发 Roadmap

离线静态分析与仿真基准已基本就绪，但 `.060` 目标仍处于冻结态（`platform completeness = 0`、`"device": "not_probed"`）。距离实机可用的 HyperOS 4 Canopus 安装器需按以下里程碑推进：

| 阶段 | 核心目标 | 当前状态 | 关键门槛 / 产出 |
|---|---|---|---|
| **M0 · 离线静态与仿真基准** | `.060` 固件身份校验、8 种 REL 重定位、Modlib/VFS、Manager（84B/168B/112B/`+116`）、RideHR（`outdoor_cycling=6` / `0x2010c9c0`）与启动热代码搬运（ITCM/PSRAM）静态证据与离线断言 | **已完成** | `tests/run_060.sh` 全绿、[`DEVICE_VALIDATION_RUNBOOK.md`](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md) 就绪 |
| **M1 · 真机执行入口与 Track 1 首探** | 在真实 `p67cn` (`4.103.060`) 上建立最小执行/日志通道，实测 `property_get`、live XIP 基址 `0x0c0c0000`、`insmod`/`rmmod`（含 Cortex-M I/D-cache 一致性）与 VFS 驱动注册/卸载 | **受阻（待受支持原生入口）** | [八次表盘实测](canopus/ports/xiaomi-band-10-pro-4.103.060/M1_DEVICE_LOG.md) 确认文件身份、单脚本 CPC2 回放和 Lua 公开字段，表盘返回 `NO EXEC`、四次 `OPEN 2` 和 `STUB MATCH`，仍需受支持的原生测试入口 |
| **M2 · 解冻 Target 与最小 Supervisor** | 根据 M1 实机日志批准 Modlib/Driver 符号 `callable_address`，解除 `target.toml` 冻结并重新运行 `canopus target generate` | 未开始 | 产出首个可在 `.060` 运行的内存态 Supervisor（boot persistence 与 L2 保持关闭） |
| **M3 · Track 2（Native Manager 实机）** | 实测 Manager 注册、UI 所属线程与 `lv_timer_handler`（PSRAM VMA）投递同线程性、`+116`（`0x4b`）返回手势、112B 通知与页面 teardown | 未开始 | 确认无跨线程 LVGL 竞态、无内存/定时器泄漏 |
| **M4 · Track 3（RideHR 实机）** | 实测指南针（`app_id=24`）隔离、冷启动 `[0x2010c9c0+0]` 回调状态、`outdoor_cycling=6` 跳转、真实 BLE `0x180D` 广播及取消/已有广播保护 | 未开始 | 产出 `.060` 可用的 RideHR `.canopus` 模块 |
| **M5 · 安装器与 Beta 发布** | 封装 `.060` 专用安装器（强校验 `CONBINE_LTALM078_T4.103.060` 防错刷、标准回滚脚本），再单独评估是否开放 L2 与开机持久化 | 未开始 | 面向 `p67cn 4.103.060` 的可分发安装器测试包 |

### M1 · Supervisor 启动与回滚（离线验证）

[启动测试](canopus/ports/xiaomi-band-10-pro-4.103.060/README.md#supervisor-mailbox-test)在 Cortex-M33 仿真器中通过构造与析构函数验证十五种场景。控制与安装端点均请求 `0600` 权限，完成双端点校验与模块注册表恢复后才接受读写。首次启动允许注册表不存在。主文件被截断时可从有效备份恢复。无法恢复或关闭文件失败时回滚。尚未在手环上安装 Supervisor，仍需受支持的原生执行入口。

### M1 · 单脚本协议回放（实测通过）

[Canopus Replay](watchfaces/built/p67_060_m1_replay.bin)（ID `979826040604`）已在手环上显示绿色 `REPLAY OK`，六项均为 `OK`。两个查询、正常应答和带历史错误的应答解析正确，过期请求 ID、截短应答和错误目标均被拒绝。无需重复传输。

表盘仅包含一个 Lua 脚本，内嵌两组 CPC2 查询和应答样本。离线测试在 Cortex-M33 仿真中通过模拟文件系统调用实际 Supervisor 驱动和查询处理代码，逐字节核对全部 320 字节，并检查控制与安装端点隔离及清理。表盘测试不访问文件或 shell，不携带原生模块。显示的版本号来自测试数据，`-6` 是模拟的历史错误。回放成功不代表已连接手环上的 Supervisor。[测试说明](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md#m1-self-contained-replay)

### M1 · 表盘传输实测结论

[独立模块安装表盘离线验证](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md#m1-first-installation-versus-module-installation)确认，小米手环 10 Pro 与 11 的模块安装表盘均拒绝 `.060`。即使匹配各自固件，也需先由 Supervisor 提供安装端点，缺少端点时会在读取模块文件前停止。无法用这两种表盘首次安装 Supervisor，无需传输。

[Canopus Timing](watchfaces/built/p67_060_m1_lvgl_timing.bin)（ID `979826040608`）实测点击后仍全程为 **`NONE / SAME`**，确认单实例下 LVGL 为预缓存态，八份表盘探测至此收口。同时静态核查 `.060` 固件内注册的 46 项 Vela 快应用 `system.*` / `service.*` 接口后，未发现任何 shell、动态链接或 NuttX `modlib` 加载能力。纯表盘与标准快应用（`.rpk`）通道均无法直接加载 Canopus 原生模块，无需继续传输探测表盘，M1 等待受支持的原生执行或调试通道。[实测记录](canopus/ports/xiaomi-band-10-pro-4.103.060/M1_DEVICE_LOG.md#m1-lvgl-import-timing--eighth-report)

[Canopus Libs](watchfaces/built/p67_060_m1_preload.bin)（ID `979826040607`）实测启动时 **PRELOAD** 六项均为 `NO`，**LOADED** 仅 `lvgl` 和 `string` 为 `YES`。四个可选模块在两张公开表中均不可见。两次 LVGL 读数来自不同表盘，无法判定差异原因。未发现受支持的原生加载入口，无需重复传输。[实测记录](canopus/ports/xiaomi-band-10-pro-4.103.060/M1_DEVICE_LOG.md#m1-lua-built-ins--seventh-report)

[原生模块接口核查](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md#m1-nuttx-access-from-a-watchface)显示，固件包含 NuttX 模块管理命令，但尚未找到仅通过表盘传输调用它们的受支持接口。离线复现中，手环 10 Pro 上游安装器在查询固件版本时就因缺少 shell 接口而停止。openVela 参考实现中的 `/proc/modules` 仅供读取状态。无需为此再传表盘。

[Canopus Link](watchfaces/built/p67_060_m1_loadlib.bin)（ID `979826040606`）实测显示黄色 **`STUB MATCH`**。末三行 `NIL / ABSENT / MATCH` 与禁用动态链接的 Lua 5.4.0 对照组完全一致，启用动态链接的对照组显示 `OPEN ERROR`。当前固件的表盘无法通过 `package.loadlib` 加载 Canopus，无需重复传输。独立的 NuttX 模块加载器仍待实机验证。[测试说明](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md#m1-lua-loadlib-check)

[Canopus Lua](watchfaces/built/p67_060_m1_package.bin)（ID `979826040605`）实测显示黄色 `FIELDS ONLY`。Lua 5.4 可见 `package.loadlib` 函数和 LVGL 预加载入口。主机上启用和禁用动态链接的两个 Lua 5.4.0 版本均复现了全部六行结果。该项仅确认函数可见。详见[对照实验和读数说明](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md#m1-lua-package-support)。

**请勿向 p67cn 传输小米手环 11 安装器。** [离线兼容性测试](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md#m1-band-11-compatibility)确认，上游安装器能正确解析 `.060` 的原厂属性文件，但六个配置均只适配 `q66cn`。安装器依赖特定固件的受限 shell 功能恢复机制和独立加载器。原厂表盘中的 Lua 脚本通过 LVGL 显示图片，尚未找到仅靠表盘传输加载原生模块的受支持接口。

**同一固件和传输方式无需重复以下三项测试。** 三次实测均通过 `/etc/build.prop` 的完整版本号和构建 ID 校验。

| 表盘 | 实测结果 |
|---|---|
| [Canopus M1](watchfaces/built/p67_060_m1_preflight.bin) | `NO EXEC`。表盘环境没有可调用的 `os.execute`，未执行命令。 |
| [Canopus ABI](watchfaces/built/p67_060_m1_abi.bin) | 字节序 `LE`、整数宽度 `4/4/4` 与内存中的 CMR1 编解码均通过，样本文件显示 `READ ?`。 |
| [Canopus Files](watchfaces/built/p67_060_m1_files.bin) | `SAME /`。启动与点击时的路径一致，末尾已有斜杠。脚本自身、两次二进制样本和纯文本对照均在打开时返回 `OPEN 2`，未读取内容。 |

本地将 `SCRIPT_PATH` 指向空目录即可复现 ABI 和 Files 的结果。手环的实际资源存储方式仍未确认。当前无法依赖 `io.open(SCRIPT_PATH .. 文件名)` 读取表盘附件。实机原生加载、XIP 映射和卸载仍待验证。详见[实测记录](canopus/ports/xiaomi-band-10-pro-4.103.060/M1_DEVICE_LOG.md)和[验证手册](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md)。使用 `python3 probes/p67_m1/build.py` 可重建全部八个表盘。

## 构建与测试

从本仓库根目录执行。需要 Python 3.11+、Rust/Cargo、LLVM Clang、LLD 和 Lua。macOS 使用 Homebrew LLVM 时，将其 bin 目录放在 PATH 前面。准备脚本只接受干净的固定版本上游目录。

```bash
git clone https://github.com/AstralSightStudios/Canopus.git ../Canopus-p67
git -C ../Canopus-p67 checkout e311190358104c6ae051d7ae0fe5ace09bfcbeed
python3 tools/prepare_p67.py ../Canopus-p67 --legacy-048
(
  cd ../Canopus-p67
  CC=clang LD=ld.lld target/debug/canopus package --build --manifest modules/ridehr/Canopus.toml
  target/debug/canopus package verify modules/ridehr/dist/ridehr-1.3.1.canopus
  CANOPUS_TARGET=xiaomi-band-10-pro-3.101.048 CC=clang sh scripts/build_canopus_supervisor.sh
)
tests/run.sh ../Canopus-p67
python3 probes/p67_probe/build_ridehr_wf.py --module ../Canopus-p67/modules/ridehr/dist/ridehr-1.3.1.canopus
python3 watchfaces/patch_p67_shortcuts.py --output canopus/modules/ridehr/build/faces
```

- 套件输出到 `canopus/modules/ridehr/build/suite/`。如使用 GCC 12.2，请用 `canopus/tools/gcc-arm-wrap.sh` 和 `arm-none-eabi-ld`，保留原有优化规避方案。
- 若有可信完整的 .048 原始 AP，可在另一个干净副本中用 `--ap-048 /path/to/vela_ap.bin` 替换 `--legacy-048`。脚本检查机型和固件标识后生成 rev 9 的独立凭据。必须一起重建 Supervisor 和模块，不能与 rev 8 混用。历史符号证据不会自动升级。测试包打包脚本仅支持 rev 8。
- 准备 HyperOS 4 离线目标时，在独立干净副本中使用 `--native-060`。运行 `tests/run_060.sh ../Canopus-p67-060` 验证身份校验、原生加载器接口、Manager 页面、RideHR 及启动重定位/LVGL 核心静态断言（`tests/p67_core.py`）。硬件调用仍由测试替身模拟，构建 Supervisor 会被拒绝。
- 已准备的 .048 上游副本可在 `scripts/tests` 下执行 `uv run --python 3.13 --with unicorn python -m unittest test_service_timer_pump test_module_page_back`。

## 固件包说明（单独分卷提供）

请将以下 OTA 放入 `firmware/<版本号>/`，运行 `python3 tools/p67_inventory.py` 核对归档与 AP 摘要。下列 SHA-256 对应整个 OTA。

- `p67cn_3.101.043.bin` (HyperOS 3 基准固件, 90,739,541 bytes)
  - SHA256: `a4ce8564778624f8287ea91015867dc1725b649fbc10f2c4fa4b6813af7bc4d9`
- `p67cn_4.103.060.bin` (HyperOS 4 最新固件, 111,812,378 bytes)
  - SHA256: `722993fbfdef2fe96456fe026ca8a28310a4c701f9a3e6e0e63498fdf6f1e603`

## 许可证

本项目采用 [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE)，与上游 [AstralSightStudios/Canopus](https://github.com/AstralSightStudios/Canopus) 保持一致。
