# Xiaomi Smart Band 10 Pro (`p67cn`) — Canopus `3.101.048` Port, `ridehr` & Watchface Mod

本仓库整理了小米手环 10 Pro (`p67cn`) 在原厂 HyperOS 3 (`3.101.048` / `CONBINE_LTALM078_T3.101.048_10291234`) 下的零刷机 / 纯内存热加载开发资料，包含：

- **Canopus Supervisor `xiaomi-band-10-pro-3.101.048` 完整移植**（加密 L2 `0x43`、右滑返回 `0x4a`、禁用 Flash 开机持久化）
- **`ridehr v1.2.1` 模块**：一键开启 BLE 心率广播 + 户外骑行 GO（支持从 Canopus 管理器或改造表盘快捷方式触发，正常左滑/右滑返回与结束运动无 Panic）
- **原厂表盘快捷方式改造脚本与成品**：从 HyperOS 3 / HyperOS 4 固件解包「数据环岛」「流光数据」，将指南针 (`0x11870001`, `app_id = 0x18`) 改造为「一键骑行」图标并随机化表盘 ID（`3252304389`、`4570822997`）
- **实机内存/符号探测工具链**：Lua 表盘探针、打包脚本与早期 `.ko` 原型

## 目录结构

- `patches/`
  - `0001-canopus-p67-3.101.048-manager-and-aeabi.patch`：相对上游 `AstralSightStudios/Canopus` (`e311190358104c6ae051d7ae0fe5ace09bfcbeed`) 的核心源码改动
  - `UPSTREAM_BASE.txt`：上游仓库地址与基线提交哈希
- `canopus/`
  - `targets/xiaomi-band-10-pro-3.101.048/`：目标固件符号表、类型定义、生成头文件与逆向证据
  - `modules/ridehr/`：`ridehr` 源码 (`src/ridehr.c`, `Canopus.toml`, `i18n/`) 及历史构建产物 (`dist/ridehr-1.0.0.canopus` .. `1.2.1.canopus`)
  - `tools/gcc-arm-wrap.sh`：规避 GCC 12.2 `-Os` 循环误编译的编译包装脚本 (`-O1 -fno-aggressive-loop-optimizations`)
- `probes/`
  - `p67_probe/`：用于 `3.101.048` 实机内存扫描与验证的 Lua 表盘探针及打包脚本 (`p67_pack.py`)
  - `p67_ridehr/`：早期独立 `.ko` 原型代码
- `watchfaces/`
  - `patch_p67_shortcuts.py`：原厂表盘 `sec[9]` 快捷方式替换与随机 ID 脚本
  - `built/`：已构建好的安装器表盘与两款改造表盘 `.bin`
- `releases/`：关键阶段的可直接安装压缩包

## 已验证的 `p67cn 3.101.048` 关键地址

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

## 复现构建

```bash
git clone https://github.com/AstralSightStudios/Canopus.git
cd Canopus
git checkout e311190358104c6ae051d7ae0fe5ace09bfcbeed
git apply /path/to/patches/0001-canopus-p67-3.101.048-manager-and-aeabi.patch
cp -r /path/to/canopus/targets/xiaomi-band-10-pro-3.101.048 targets/
cp -r /path/to/canopus/modules/ridehr modules/

# 编译 ridehr 模块（务必使用包装脚本规避 GCC 12.2 -Os bug）
CC=/path/to/canopus/tools/gcc-arm-wrap.sh LD=arm-none-eabi-ld \
  cargo run -- build --module modules/ridehr --target xiaomi-band-10-pro-3.101.048
```

## 固件包说明（单独分卷提供）

> 注：`3.101.048` 未有公开独立 OTA 归档，本移植以 HyperOS 3 `3.101.043` 为静态分析基准并结合 `3.101.048` 实机内存探针校准全部符号；同时附带 HyperOS 4 最新固件 `4.103.060` 供后续升级逆向。

- `p67cn_3.101.043.bin` (HyperOS 3 基准固件, 90,739,541 bytes)
  - SHA256: `a4ce8564778624f8287ea91015867dc1725b649fbc10f2c4fa4b6813af7bc4d9`
- `p67cn_4.103.060.bin` (HyperOS 4 最新固件, 111,812,378 bytes)
  - SHA256: `722993fbfdef2fe96456fe026ca8a28310a4c701f9a3e6e0e63498fdf6f1e603`
