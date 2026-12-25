# Dell Latitude E7440 · OpenCore Hackintosh

Dell Latitude E7440 上运行 macOS Big Sur 的 OpenCore 配置仓库，包含 EFI 引导文件、内核扩展与调优记录。

仓库的主要用途是**版本化管理 EFI**。黑苹果的排错高度依赖「哪一版还能启动」，没有版本回溯，一次失败的改动就可能丢掉可用配置。

> **适用性说明**：EFI 与机型的 BIOS 版本、硬件批次强相关。本配置只在下方列出的硬件组合上验证过，其他机器请勿直接套用。

## 硬件配置

| 项目 | 规格 |
| --- | --- |
| 机型 | Dell Latitude E7440 |
| CPU | Intel Core i5-4310U（Haswell-ULT，2 核 4 线程） |
| 内存 | 16 GB |
| 核显 | Intel HD Graphics 4400（device-id `0x0412`，ig-platform-id `0x0A260006`，动态显存上限 2048 MB） |
| 屏幕 | 1920 × 1080 |
| 存储 | 256 GB SSD（macOS）+ 256 GB SSD（Windows，独立磁盘双系统） |
| 无线 | Intel Wi-Fi 6 AX200 |
| 有线 | Intel I218-LM |
| 蓝牙 | Intel AX200 集成（USB `8087:0029`，蓝牙 5.1） |
| 声卡 | Realtek ALC292（vendor `0x10EC0292`），layout-id 12 |
| 触控板 | ALPS |
| SMBIOS | MacBookAir6,2 |

## 当前状态

目标系统：**macOS 11.7.11（Big Sur）**

| 功能 | 状态 | 说明 |
| --- | --- | --- |
| 引导 | ✅ | OpenCore，EFI 见 `EFI/` |
| 显卡 | ✅ | HD 4400 硬件加速，1920 × 1080 |
| 音频输出 | ✅ | AppleALC，layout-id 12 |
| 内置麦克风 | ✅ | 自定义 AppleALC，输入增益已下调，详见下文 |
| 无线 | ✅ | AirportItlwm_BS 2.0.0，802.11 a/b/g/n/ac |
| 蓝牙 | ✅ | IntelBluetoothFirmware + Injector + BTPatcher |
| 有线网络 | ✅ | IntelMausi |
| 键盘 / 触控板 | ✅ | VoodooPS2Controller 2.3.7 |
| 电池 | ✅ | SMCBatteryManager |
| S3 睡眠 / 唤醒 | ✅ | RTC 坏区已固化黑名单；2026-12-23 修复 `Sleep Wake Failure 0x1F` 后，多次手动与空闲自动睡眠均正常唤醒 |
| 合盖睡眠 | ✅ | 2026-11 实测合盖进入睡眠并唤醒成功 |
| USB 端口图 | ✅ | USBToolBox + UTBMap（实测 6 条外口路径），内部 Hub/蓝牙内建 |
| AirDrop / Handoff | ❌ | 网卡不支持，见「已知限制」 |
| Recovery | ⚠️ | 系统卷完整性异常时画面异常，与 EFI 无关 |

## 目录结构

```text
.
├── README.md
├── .gitignore
├── EFI/
│   ├── BOOT/                  # BOOTx64.efi
│   └── OC/
│       ├── config.plist       # OpenCore 主配置
│       ├── OpenCore.efi
│       ├── ACPI/              # 13 个 SSDT
│       ├── Drivers/           # OpenCanopy / OpenHfsPlus / OpenRuntime / ResetNvramEntry
│       ├── Kexts/             # 19 个独立 kext + VoodooPS2 的 4 个 PlugIns
│       ├── Tools/             # CleanNvram 等
│       └── Resources/         # 图形界面主题
├── tools/
│   └── ALCPlugFix/            # 历史方案存档，已不再使用
└── docs/
    ├── 开发计划.md
    ├── 开发进度.md
    └── RTC休眠修复-rtc-blacklist.md
```

## 部署

### 一、EFI 部署

1. 挂载目标盘 EFI 分区（E7440 上通常为 `disk0s1`，卷名 `OC`）：

```bash
sudo diskutil mount disk0s1
```

2. 从仓库同步（源目录末尾的 `/` 不能省）：

```bash
rsync -a --delete --exclude 'Microsoft' --exclude '.Spotlight-V100' --exclude '.fseventsd' \
  ./EFI/ /Volumes/OC/EFI/
```

3. 校验后卸载：

```bash
shasum -a 256 EFI/OC/config.plist /Volumes/OC/EFI/OC/config.plist
sudo diskutil unmount /Volumes/OC
```

boot-args 已固化在 `config.plist` 的 `NVRAM → Add → 7C436110-AB2A-4BBB-A880-FE41995C9F82 → boot-args`，无需在系统里另行设置。

### 二、麦克风（不再需要系统侧安装）

早期版本用 ALCPlugFix 在用户态发送 HDA verb 压制输入增益，需要往系统卷安装二进制与 LaunchAgent，重装系统后即失效。现已改为在 AppleALC 层直接修改默认增益，**只需部署 EFI**。

验证方式：用任意 HDA verb 工具读取节点 `0x12` 的输入增益（verb `0xB60` / `0xB50`），应返回 `0x01`。

### 三、重装系统后的检查清单

1. EFI：未抹盘则无需操作；抹盘后按「一、EFI 部署」重新写入
2. 确认 `config.plist` 的 boot-args 包含 `alcverbs=1`
3. 确认 `NVRAM` 中 `oc:rtc-blacklist` 为 `40-45,80-AB`
4. 若音频无声：先确认 `layout-id` 为 12、AppleALC 已加载
5. 若睡眠唤醒失败：确认 `RTCMemoryFixup` 已加载且 `rtcfx_exclude` 未被删除

## 关键配置

### boot-args

```text
swd_panic=1 keepsyms=1 alcdelay=1000 alctcsel=2 rtcfx_exclude=40-45,80-AB alcverbs=1 igfxfcmsfbs=0
```

| 参数 | 作用 |
| --- | --- |
| `swd_panic=1` / `keepsyms=1` | 睡眠唤醒失败时保留现场与符号，便于定位 |
| `alcdelay=1000` / `alctcsel=2` | AppleALC 初始化延时与 codec 选择 |
| `rtcfx_exclude=40-45,80-AB` | RTCMemoryFixup 排除 RTC 固定坏区 |
| `alcverbs=1` | AppleALC 加载后立即应用 verb，自定义输入增益依赖此项 |
| `igfxfcmsfbs=0` | framebuffer 相关修正 |

### ACPI（21 个文件，核心清单）

| 文件 | 用途 |
| --- | --- |
| SSDT-XHC-PS3 | XHCI 电源管理（PS3）；**当前在 `ACPI → Add` 中禁用**，因与 OEM `_PS3` 冲突报 `AE_ALREADY_EXISTS` |
| SSDT-EC-LAPTOP | 嵌入式控制器，保证笔记本 EC 正常枚举 |
| SSDT-XOSI | OS 判断重命名，让 DSDT 走 Windows 分支 |
| SSDT-HPET_RTC_TIMR-fix | HPET / RTC / TIMR 资源冲突修复 |
| SSDT-LPC | LPC 设备补全 |
| SSDT-PLUG | CPU 电源管理（XCPM）；作用域已修正为 `\_PR.CPU0`（原 `\_SB.PR00` 导致 `AE_AML_OPERAND_TYPE`、XCPM 未启用） |
| SSDT-PNLF | 背光控制；引用已随 `GFX0 → IGPU` 改名修正（原 `GFX0` 报 `AE_NOT_FOUND`） |
| SSDT-PNOT | 亮度变更通知 |
| SSDT-SMBUS | SMBus 设备，供温度与内存信息读取 |
| SSDT-ALS0 | 环境光传感器占位，避免亮度服务异常 |
| SSDT-GPRW | 唤醒事件重命名（GPRW → XPRW），修复即时唤醒 |
| SSDT-ALCfix | 音频 codec 相关补丁（实机版本节点增益为 `0x01`） |
| SSDT-ACPIDBG | **已停用**（2026-12-23 技术债拆分）：原表把 `DBGX`/`DBOR`/`DBG` 调试设施与 `_PTS/_WAK → \ZPTS/\ZWAK` 转发混在一起；功能部分已拆到 `SSDT-PTSWAK-E7440.aml` |
| SSDT-PTSWAK-E7440 | **关键：`_PTS/_WAK` 的唯一提供者**（80 B）：仅保留 `Method(_PTS,1,NotSerialized){ZPTS(Arg0)}` 与 `Method(_WAK,1,Serialized){Return(ZWAK(Arg0))}`，对应 config 的 `_PTS→ZPTS`、`_WAK→ZWAK` 改名；源码见 `docs/SSDT-PTSWAK-E7440.dsl`。**必须保持启用**，单独禁用会导致每次睡眠必定复位报 `0x1F` |

### Kexts（21 个独立 + 4 个 PlugIns）

| Kext | 版本 | 用途 |
| --- | --- | --- |
| Lilu | 1.6.8 | 内核补丁框架 |
| VirtualSMC | 1.3.3 | SMC 模拟 |
| SMCBatteryManager | 1.3.3 | 电池状态 |
| SMCProcessor | 1.3.3 | CPU 温度与频率 |
| SMCSuperIO | 1.3.3 | 风扇与传感器 |
| WhateverGreen | 1.6.7 | 显卡补丁 |
| AppleALC | 1.9.9（本地修改构建） | 音频，详见下文 |
| AirportItlwm_BS | 2.0.0 | Intel 无线（Big Sur 分支） |
| IntelBluetoothFirmware | 2.2.0 | Intel 蓝牙固件 |
| IntelBluetoothInjector | 2.2.0 | 蓝牙注入 |
| IntelBTPatcher | 2.2.0 | 蓝牙补丁 |
| IntelMausi | 1.0.8 | 有线网卡 |
| VoodooPS2Controller | 2.3.7 | 键盘与触控板（含 VoodooInput / Keyboard / Mouse / Trackpad 四个 PlugIn） |
| BrightnessKeys | 1.0.2 | 亮度快捷键 |
| CpuTscSync | 1.0.5 | TSC 同步 |
| CodecCommander | 2.7.1 | codec 电源状态维护 |
| RTCMemoryFixup | 1.0.7 | RTC 坏区规避 |
| HibernationFixup | 1.5.4 | 休眠兼容 |
| USBToolBox | 1.2.0 | USB 端口映射运行时（配合 `UTBMap.kext`） |
| UTBMap | 1.0 | E7440 XHC 端口图（`HS01/HS02/HS06/HS09`、`SSP1~3`，2026-12-23 插拔实测） |
| USBInjectAll | 0.7.5（裁剪） | 仅保留 `EH01/HUB1` 内部 Hub 定义，避免与 UTBMap 在同一 XHC 控制器叠加 |
| USBPorts_E7440 | 1.0 | **已停用**：`model=MacBookPro11,4` 与当前 `MacBookAir6,2` 不匹配，端口名为旧 `HS04/SS01..03`，从未生效 |
| SystemProfilerMemoryFixup | 1.0.0 | 内存信息显示修正 |

`EFI/OC/Kexts/` 下另存有若干未启用的历史副本（不同 macOS 版本的 AirportItlwm、USBPorts_E7440、VerbStub、VoodooPS2 的 R6 与 ALPS 变体等），以及一处官方 AppleALC 1.6.6 回滚备份，均未列入 `config.plist` 的 `Kernel → Add`。

### Quirks

| 位置 | 项 | 值 |
| --- | --- | --- |
| Kernel → Quirks | DisableRtcChecksum | true |
| Kernel → Quirks | AppleXcpmCfgLock | true |
| Kernel → Quirks | DisableIoMapper | true |
| Kernel → Quirks | XhciPortLimit | false |
| Kernel → Quirks | ProvideCurrentCpuInfo | false |

`XhciPortLimit` 关闭是因为端口已由 `USBToolBox + UTBMap` 直接映射，无需放开 15 端口限制。

## 自定义 AppleALC 说明

**问题**：ALC292 内置麦克风路径（pin `0x12`，NodeID 18）的输入放大器默认 `Boost = 3`，录音底噪与爆音明显，正常说话即接近削波。

**改动**：在 `Resources/ALC292/Platforms12.xml` 中，PathMapID 1 的第一组路径、NodeID 18 的 `Boost` 由 `3` 改为 `1`，重新编译。

**结果**：节点 `0x12` 增益读回 `0x01`，底噪与爆音消失，录音电平正常。

**注意**：仓库内 `EFI/OC/Kexts/AppleALC.kext` 是**修改后自行编译**的 1.9.9，不是上游发布的二进制。使用前请知悉这一点。修改遵循上游项目的许可证；如需自行构建，克隆上游源码后按上述单点修改，用 Xcode 编译 `AppleALC` scheme 即可。

**回滚**：`EFI/OC/Kexts/AppleALC.kext.bak-*` 为改动前的官方 1.6.6 版本备份。

## 已知限制

1. **AirDrop / Handoff / 隔空播放**：当前不可用。网卡是 Intel AX200，硬件本身具备条件，但 Big Sur 下使用的 AirportItlwm 2.0.0 不提供 AWDL，无线投送无法工作。社区已有带 AWDL 的实验分支，均要求 macOS 15 及以上，本项目不采用。
2. **RTC 坏区与休眠信息区**：本机 RTC 的 `0x40-0x45` 为需排除的坏区；`0x80-0xAB` 是 macOS 保存休眠信息的 `IOHibernateRTCVariables` 区，**不得排除**（Acidanthera `RTCMemoryFixup` README：排除该区后 `hibernation won't work`）。2026-12-25 已将 `boot-args` 的 `rtcfx_exclude` 由 `40-45,80-AB` 收窄为 `40-45`，保留 `oc:rtc-blacklist=40-45,80-AB` 与 `DisableRtcChecksum=true` 不动（固件级黑名单未配 `AppleRtcRam` 协议覆盖，实际生效的只有内核级 `rtcfx_exclude`）。请勿把 `80-AB` 加回排除区，也不要删除 `rtcfx_exclude=40-45` 与 `DisableRtcChecksum`。
3. **Recovery 画面异常**：系统卷完整性受损时进入 Recovery 会出现灰白或花屏，属系统卷问题，需重装或恢复快照。
4. **引导器版本**：当前 EFI 使用 OpenCore 1.0.8 官方发行包，核心组件与官方二进制逐字节一致。升级时请整包替换 `OpenCore.efi` 与 `Drivers/` 下的相关组件，不要只替换其中一部分，否则会出现 config 键不被识别的情况。

## 文档

- [开发计划](docs/开发计划.md)
- [开发进度](docs/开发进度.md)
- [RTC 休眠修复记录](docs/RTC休眠修复-rtc-blacklist.md)
- [2026-12-23 睡眠 0x1F 与 USB 端口图调优计划/验收](docs/TUNING-PLAN-2026-12-23.md)
- [2026-12-25 RTC 休眠信息区修复与 pmset 恢复默认](docs/TUNING-PLAN-2026-12-25.md)
- [2026-12-25 config 校验记录](docs/validation-2026-12-25-rtcfx.txt)

## 免责声明

本项目为个人学习与自用记录，不对任何结果提供担保。刷写 EFI 存在无法启动的风险，操作前请备份原厂固件与原有 EFI。仓库不包含任何 Apple 版权文件，macOS 相关组件请通过合法渠道获取。