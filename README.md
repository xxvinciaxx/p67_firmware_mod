# Xiaomi Smart Band 10 Pro (`p67cn`) — Canopus `3.101.048` Port, `ridehr` & Watchface Mod

## 当前状态

| 固件 | 适用范围 |
|---|---|
| p67cn 3.101.048 | [RideHR 1.3.0 测试包](releases/p67_048_ridehr-1.3.0-legacy.zip)，供现有 rev 8 Canopus Supervisor 使用 |
| p67cn 3.101.043 | 静态分析与原厂表盘资源基准 |
| p67cn 4.103.060 | [原生加载器、Manager 与 RideHR 离线验证](canopus/ports/xiaomi-band-10-pro-4.103.060/README.md)，无可安装版本 |

**禁止跨固件安装。** 新版已通过主机测试与构建校验，未经手环实测。rev 8 使用 .043 的 AP 摘要作为历史安装凭据，运行时仍检查 .048 版本和构建号。仓库没有 .048 完整 AP，无法独立验证其摘要。详见 [审查与移植记录](P67_REVIEW.md)。

### 使用 RideHR 1.3.0

1. 解压测试包，在现有 .048 Canopus 中安装并启用模块。重启手环后重新启动 Canopus，确认管理器状态行显示 1.3.0。仅停用再启用不会热更新模块。Flash 开机持久化保持关闭。
2. 可直接使用管理器或包内的 Lua 表盘。后者通过 `/dev/ridehr` 提交请求。广播状态表示已请求，实际 BLE 广播需在接收端确认。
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
| **M1 · 真机执行入口与 Track 1 首探** | 在真实 `p67cn` (`4.103.060`) 上建立最小执行/日志通道，实测 `property_get`、live XIP 基址 `0x0c0c0000`、`insmod`/`rmmod`（含 Cortex-M I/D-cache 一致性）与 VFS 驱动注册/卸载 | **当前阻塞点** | [首次实测](canopus/ports/xiaomi-band-10-pro-4.103.060/M1_DEVICE_LOG.md) 文件身份通过，表盘返回 `NO EXEC`，仍需受支持的原生测试入口 |
| **M2 · 解冻 Target 与最小 Supervisor** | 根据 M1 实机日志批准 Modlib/Driver 符号 `callable_address`，解除 `target.toml` 冻结并重新运行 `canopus target generate` | 未开始 | 产出首个可在 `.060` 运行的内存态 Supervisor（boot persistence 与 L2 保持关闭） |
| **M3 · Track 2（Native Manager 实机）** | 实测 Manager 注册、UI 所属线程与 `lv_timer_handler`（PSRAM VMA）投递同线程性、`+116`（`0x4b`）返回手势、112B 通知与页面 teardown | 未开始 | 确认无跨线程 LVGL 竞态、无内存/定时器泄漏 |
| **M4 · Track 3（RideHR 实机）** | 实测指南针（`app_id=24`）隔离、冷启动 `[0x2010c9c0+0]` 回调状态、`outdoor_cycling=6` 跳转、真实 BLE `0x180D` 广播及取消/已有广播保护 | 未开始 | 产出 `.060` 可用的 RideHR `.canopus` 模块 |
| **M5 · 安装器与 Beta 发布** | 封装 `.060` 专用安装器（强校验 `CONBINE_LTALM078_T4.103.060` 防错刷、标准回滚脚本），再单独评估是否开放 L2 与开机持久化 | 未开始 | 面向 `p67cn 4.103.060` 的可分发安装器测试包 |

### M1.0 · 仅通过表盘传输进行首测

**首测已完成，同一固件无需重复传输。** 实机显示 `build.prop OK` 和黄色 `NO EXEC`。两个文件字段均匹配，表盘环境未提供可调用的 `os.execute`。其余五项均为跳过，尚未验证实时属性、XIP 或原生加载能力。

复现实验仅限 `p67cn 4.103.060`。传输 [Canopus M1 检测表盘](watchfaces/built/p67_060_m1_preflight.bin)，选中后点 **Run check**，拍下完整结果页，然后切回原表盘。选择器预览沿用旧版缩略图，请核对名称和 ID `979826040601`。如果传输失败或界面没有出现，请记录失败阶段及提示。

检测脚本仅核对固件属性、命令回显及两个命令的帮助信息，使用一个临时文件并尝试清理。即使显示 `HELP OK`，仍需独立验证 XIP 映射和原生加载能力。此表盘不携带原生模块，不安装 Supervisor。用 `python3 probes/p67_m1/build.py` 重新打包，详见[检测结果说明](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md#m10-watchface-preflight)。

### M1 · 表盘数据兼容性测试

[Canopus ABI 表盘](watchfaces/built/p67_060_m1_abi.bin) 已完成[第二次实测](canopus/ports/xiaomi-band-10-pro-4.103.060/M1_DEVICE_LOG.md)。固件属性、字节序 `LE`、整数宽度 `4/4/4` 与内存中的 CMR1 编解码均通过，唯独样本文件显示黄色 `READ ?`。目前无法区分打开失败、读取失败或读取超长。

该表盘只读固件属性和自带的 40 字节样本，用 Lua 内置函数检查字节序、整数宽度与 CMR1 数据格式。样本已与离线 Cortex-M33 仿真捕获的 SDK 数据比对，描述符字段清零。表盘不含原生模块，不执行命令或注册驱动。`DATA OK` 仅表示数据检查通过。原生加载仍然阻塞，详见[测试途径和结果说明](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md#m1-watchface-abi-check)。

### M1 · 样本文件读取复测

只传输 [Canopus Files](watchfaces/built/p67_060_m1_files.bin)（ID `979826040603`），无需重复前两次测试。选中后点 **Run check**，拍下标题和六行结果，再切回原表盘。预览图与前两版相同，请按名称确认。

此表盘沿用原厂脚本在启动时保存的 `SCRIPT_PATH`，只读固件属性和自身资源。它对同一个 40 字节样本分别请求 41 字节和 40 字节，另用等长纯文本作对照。请保留错误编号，详见[读文件结果说明](canopus/ports/xiaomi-band-10-pro-4.103.060/DEVICE_VALIDATION_RUNBOOK.md#m1-watchface-file-check)。即使全部通过，原生加载仍需独立验证。

## 构建与测试

从本仓库根目录执行。需要 Python 3.11+、Rust/Cargo、LLVM Clang、LLD 和 Lua。macOS 使用 Homebrew LLVM 时，将其 bin 目录放在 PATH 前面。准备脚本只接受干净的固定版本上游目录。

```bash
git clone https://github.com/AstralSightStudios/Canopus.git ../Canopus-p67
git -C ../Canopus-p67 checkout e311190358104c6ae051d7ae0fe5ace09bfcbeed
python3 tools/prepare_p67.py ../Canopus-p67 --legacy-048
(
  cd ../Canopus-p67
  CC=clang LD=ld.lld target/debug/canopus package --build --manifest modules/ridehr/Canopus.toml
  target/debug/canopus package verify modules/ridehr/dist/ridehr-1.3.0.canopus
  CANOPUS_TARGET=xiaomi-band-10-pro-3.101.048 CC=clang sh scripts/build_canopus_supervisor.sh
)
tests/run.sh ../Canopus-p67
python3 probes/p67_probe/build_ridehr_wf.py --module ../Canopus-p67/modules/ridehr/dist/ridehr-1.3.0.canopus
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
