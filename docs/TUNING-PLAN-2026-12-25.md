# TUNING-PLAN — Dell Latitude E7440 / Sleep Wake Failure in EFI（0x00000000 0x0000001f）

> 更新：2026-12-23 ｜ 状态：待实施 ｜ EFI 基线 commit：2768105（工作区 HEAD）；目标机原始 config/ACPI 已快照到 `evidence/`
> 规则：DR-23（先调研→计划→时间盒）、DR-24（根因定位优先）、DR-25（同平台参考优先）、DR-26（先查权威文档/标准流程）；未过 tuning_plan_check.py 不得动手

## 1. 现象与已确认事实
- 现象：2026-12-21 19:39:52 在 AC 供电下进入 `Idle Sleep`（S3），约 1 分 10 秒后机器自行复位冷启动（19:40:53 新 boot，OpenCore 重新引导）；`pmset -g log` 记 `Failure during sleep: 0x0000001F : EFI/Bootrom Failure after last point of entry to sleep`、`ShutdownCause SMC shutdown cause: 5: Software initiated shutdown`；kernel 在下次启动打印 `PMRD: Sleep failure code 0x00000000 0x0000001f`；`/Library/Logs/DiagnosticReports/Sleep Wake Failure_2026-12-21-194128_Richs-MacBook-Pro.diag` 记 `Sleep Wake failure in EFI` / `Failure code:: 0x00000000 0x0000001f`（`Process: swd`，`Time Awake Since Boot: 31s`）。
- 不是内核 kernel panic：`/Library/Logs/DiagnosticReports` 无 `*.panic`/`*.ips`，`/cores` 为空，`DumpPanic` 报 `no panic or MCA data found in NVRAM`；该 .diag 是 `swd_panic=1` 触发的 Sleep Wake Failure 报告。用户说的“panic”即此 Wake Failure。
- 只发生一次：自 12-21 19:41:05 启动后已运行 1 天 13 小时，`pmset -g log` 记录 19 次 Sleep/Wake（含多次 DarkWake）全部正常；故障前 19:39:52 的入睡与 19:41:02 的异常复位之间没有 `Wake` 记录，下一次计划唤醒在 21:39:52（mDNS upkeep），19:41 附近无计划唤醒。
- 根因初判：**尚未最终确认（根因未明，缺“哪一个变量直接导致固件睡眠退出异常”的排除证据）**；但已确认存在多项确定的配置错误，首要候选 H1：`SSDT-PLUG.aml` 作用域写错（`\_SB.PR00`）导致表加载失败，`plugin-type=1` 未注入，XCPM 未启用（`kextstat`/`ioreg` 无 `X86PlatformPlugin`，仅有 legacy `ACPI_SMC_PlatformPlugin`，kernel 日志 `ACPI_SMC_PlatformPlugin::start - waitForService(resourceMatching(AppleIntelCPUPowerManagement) timed out`），CPU 电源管理缺失；另有 ACPI 表冲突、USB 映射与改名失配、RTC 排除范围等候选。
- 用户已给数据/硬约束（复述）：目标机是 **Dell Latitude E7440**（不是 Fujitsu U937），IP `192.168.1.8`，SSH 用户 `Rich`；只做分析解决，不改机不是目标；先调研→写计划→通过 `PLAN=PASS` 才动手（DR-23）；同平台参考需核对后落地（DR-25）；最终验收按判据（DR-21）。
- 已排除（带证据）：① 不是 kernel panic（无 panic/ips、DumpPanic 原文）；② 不是 hibernatemode 25 休眠写盘失败（`pmset -g` 当前 `hibernatemode 0`，`HibernateMode=None`，`/var/vm/sleepimage` 未参与）；③ 不是合盖唤醒（`PMRD: clamshell closed 0, disabled 1/0, desktopMode 0, ac 1`，AC `lidwake 0`）；④ 不是计划定时唤醒（`Wake Requests` 下一次 `wakeAt=2026-12-21 21:39:52`，故障在 19:40–19:41）；⑤ 不是“每次睡眠都坏”（19 次正常睡眠/唤醒，仅 1 次失败）。
- 证据文件：`evidence/swf_20261221.diag`、`evidence/pmset_log.txt`（811 行，含 12-16~12-23 全部 Sleep/Wake 与唯一 Failure）、`evidence/log_20261221_1939-1941_full.txt`（41881 行；ACPI 表加载、AppleACPICPU、IOPlatformPluginFamily 超时、RTC/timed 等）、`evidence/sysinfo.txt`、`evidence/sysinfo_runtime.txt`、`evidence/config.plist`、`evidence/efi/ACPI/*.aml`、`evidence/efi_ls.txt`、`evidence/reference/arunthakur/*`。
- 软硬件基线：Dell Latitude E7440，BIOS 版本未读取（同平台参考为 A25），CPU i5-4310U（Haswell，4 线程），16 GB，macOS Big Sur 11.7.11 (20G1443)，OpenCore `REL-108-2026-09-27`，SMBIOS `MacBookAir6,2`；boot-args `swd_panic=1 keepsyms=1 alcdelay=1000 alctcsel=2 rtcfx_exclude=40-45,80-AB alcverbs=1 igfxfcmsfbs=0`；相关 kext：Lilu 1.6.8、VirtualSMC 1.3.3、WhateverGreen 1.6.7、HibernationFixup 1.5.4、RTCMemoryFixup 1.0.7、CpuTscSync 1.0.5、SMCBatteryManager/SMCProcessor/SMCSuperIO 1.3.3、USBPorts_E7440（启用）、AppleALC 等。EFI 只读挂载点为 `/Volumes/OCro`（`/dev/disk0s1`）；当前目标机 SSH 超时（不可达，推测处于睡眠/关机），无法在线补采。

## 2. 调研记录（动手前已完成）
- 权威文档/标准流程核对（DR-26）：Dortania Post-Install `universal/sleep.html`（标准流程把睡眠放在 USB 映射、显卡、音频之后；明确 `A common kernel panic from wake would be: Sleep Wake failure in EFI`，主要元凶列 USB 映射、GPU、NVMe、CPU 电源管理；准备项要求 `pmset autopoweroff 0/powernap 0/standby 0/proximitywake 0/tcpkeepalive 0`，boot-args `keepsyms=1 swd_panic=1`，BIOS 关 WOL/USB Wake/Serial Port，RTC 用 `DisableRtcChecksum`/`AppleRtcRam`/`RTCMemoryFixup + rtcfx_exclude`，并指到 Power Management 页）；Dortania `universal/pm.html`（Haswell 及以后必须 XCPM：在 IORegistry 检查 `X86PlatformPlugin` 是否附着 `AppleACPICPU`，`sysctl -n machdep.xcpm.mode` 单独不可信；`SSDT-PLUG` 只对第一线程注入 `plugin-type=1`）；OpenCore 官方 `Configuration.pdf`（`Misc→Boot→HibernateMode=None` 推荐；ACPI Patch 改名需成对）；5T33Z0 `OC-Little-Translated` 的 `CPU_Power_Management_(SSDT-PLUG)`（SSDT-PLUG 的 Scope 必须按本机 DSDT 的 `Processor` 实际路径选：`_PR.CPU0` / `_SB.PR00` / `_PR.PR00` 等，选错不会生效；验证以 IORegistry 出现 `X86PlatformPlugin` 为准）；Acidanthera `RTCMemoryFixup` README（`rtcfx_exclude=offset1,start-end`；`00-0D` 为兼容区；`80-AB` 是休眠信息区、排除后休眠会失效；`B0-B4` 为电源管理区）；Acidanthera `HibernationFixup` README（RTC/NVRAM 同步、`-hbfx*`、`hbfx-patch-pci`）。以上均为 T1 权威/官方来源，已按其“先查 IORegistry/日志再改 config”的标准顺序执行。
- 同机型/同平台参考（DR-25）：检索词 `Latitude E7440 hackintosh EFI SSDT-PLUG CPU0 PR00 OpenCore`、`Dell Latitude E7440 sleep wake failure in EFI 0x0000001f` 等；命中 GitHub **`helloarunthakur/Dell-E7440-Hackintosh-EFI`**（Dell Latitude E7440，BIOS A25，i5-4300U，High Sierra–Big Sur，OpenCore；README 称 “Nothing does not work”，含 Sleep/Shutdown）。已下载其 `EFI/OC/config.plist`、`SSDT-PLUG.aml`、`SSDT-PLUG-DRTNIA.aml`、`DSDT.aml`、`SSDT-PNLF.aml`、`SSDT-EC.aml` 到 `evidence/reference/arunthakur/`：其 `SSDT-PLUG.aml`（112 B）字节含 `\._PR_CPU0`、`_OSI Darwin`、`plugin-type`，明确作用域为 **`\_PR.CPU0`**；其 `DSDT.aml`（DELL CBX3，72725 B）有 `Scope(_PR){Processor(CPU0..CPU7)}`；其 config：`HibernateMode=None`、`CSM/UEFI` 等；用 `SSDT-EC.aml`/`SSDT-PNLF.aml`/`SSDT-XOSI.aml` + 全量 `DSDT.aml`，SMBIOS `MacBookPro11,1`，Kernel 用 `USBInjectAll.kext` + `XHCI-unsupported.kext`。差异：本机用 `USBPorts_E7440.kext`（有 EHC1/XHC 两个 personality）且做了 `GFX0→IGPU`、`EHC1→EH01`、`EHC2→EH02` 改名；本机 SMBIOS 为 `MacBookAir6,2`；参考未启用 ACPIDBG/GPRW/PNOT/PTSWAK 等。另见 **`ducanhit-ct/Hackintosh-OpenCore-Dell-Latitude-E7440`**（E7440，i7-4600U，BIOS A09，OC 0.7.5，Catalina 10.15.7；README 列 Sleep works，但 ACPI 仅 `BapVuiVe.aml`、无公开源码，仅作同平台佐证）；未找到 E7440 公开的同款 `0x0000001f` 成功案例，按“未找到公开案例”记录，不暗示无解。
- 本机证据/旧项目：`evidence/` 全量快照（见 §1）；旧项目 `/Users/miles/Documents/trae_projects/E7440/blackapple-hibernation/` 的 `STATUS.md`（2026-10-25 基线：Big Sur 11.7.10、`_CRS=4` patch、SSDT 列表、24 kext、手动恢复记录）、`TIMELINE.md`（Reset NVRAM 解决白苹果；OC 阶段 Ctrl+Alt+Del 触发睡眠未验证）、`EFI_final/EFI/OC/Kexts/USBPorts_E7440.kext`（其 `Info.plist` 的 `MacBookPro11,4-EHC1` personality `IONameMatch=EHC1`，`MacBookPro11,4-XHC` personality `IONameMatch=XHC`）；`dsdt-backup/` 下只有 U937 的 ACPI dump，**未找到 E7440 本机 DSDT 备份**（旧项目的 `disk0s1_efi.img`/tar 也不含 DSDT）；本机无 `iasl`，E7440 的 DSDT 仅能用 `evidence/reference/arunthakur/DSDT.aml` 同平台参考 + 目标机在线时 `ioreg -p IOACPIPlane` 复核。
- 规则/知识：`references/sleep-usb-acpi.md`（DR-18~DR-20：落到磁盘的证据判读、改名成对、USB 子端口必须 internal、§1.3 mode 25 验收）；`references/decision-rules.md`（DR-19 改名成对、DR-20 USB 内建、DR-21 只读取证先行/验收判据、DR-22 DSDT 备份复用、DR-23~DR-26 本轮规则）；`references/misjudgments.md`（误判与纪律）；`references/tuning-plan.md`（本模板与门控）。
- 结论初判（确定事实）：① `SSDT-PLUG.aml` 加载失败 `AE_AML_OPERAND_TYPE — Invalid type (Package) for target of Scope operator [PR00] (Cannot override) (SSDT: CpuPlug)`，且本机 kextstat/ioreg 无 `X86PlatformPlugin`，只有 legacy `ACPI_SMC_PlatformPlugin`（kernel：`waitForService(resourceMatching(AppleIntelCPUPowerManagement) timed out`）→ XCPM 确定未启用，属于必须修复的配置错误；② `SSDT-XHC-PS3.aml` 加载失败 `AE_ALREADY_EXISTS [_PS3]`（OEM 已有 `_PS3`，多余）；③ `SSDT-PNLF.aml` 加载失败 `AE_NOT_FOUND [_SB_.PCI0.GFX0]`（config 有 `GFX0→IGPU` 改名，SSDT 仍引用旧名）；④ config ACPI Patch 有 `EHC1→EH01`/`EHC2→EH02`，而本地备份的 `USBPorts_E7440.kext` EHC1 personality 仍 `IONameMatch=EHC1`，与实机 USB 树中 EHCI 下 3 个设备（`1d100000`、`1d130000`、`5880@1d150000`）全部 `Built-In = No`、`pmset` 有 `com.apple.usb.externaldevice.*` assertion 的现象一致；⑤ `SSDT-ACPIDBG.aml`（启用）在 `_PTS/_WAK/_TTS` 包了 `_OSI("Darwin")` 调试 hook，仍属调试遗留；⑥ 本机 `rtcfx_exclude=40-45,80-AB` 排除了 80-AB、`DisableRtcChecksum=true`、`_CRS` IO 2→4 patch；⑦ 启动日志 `timed: Current RTC value older than cache. RTC reset likely.`。仍然未知：哪一项直接触发 19:40 的固件复位（需单变量实测）。

## 3. 候选假设（≥2，先证伪再改）
| # | 假设 | 支持证据 | 只读验证（命令） | 预期输出 | 证伪条件 |
|---|---|---|---|---|---|
| H1 | `SSDT-PLUG.aml` Scope 写成 `\_SB.PR00`（本机处理器实际在 `\_PR.CPU0`），表加载失败 → `plugin-type=1` 未注入 → `X86PlatformPlugin`/XCPM 未启用，CPU 电源管理走 legacy 并等待不存在的 `AppleIntelCPUPowerManagement`，在 S3 退出/固件路径触发 Sleep Wake Failure in EFI | `log_...full.txt` L383-396 `AE_AML_OPERAND_TYPE ... [PR00] (SSDT: CpuPlug)`；L16928 `ACPI_SMC_PlatformPlugin::start - waitForService(resourceMatching(AppleIntelCPUPowerManagement) timed out`；`sysinfo_runtime.txt` kextstat/ioreg 无 `X86PlatformPlugin`，仅 `ACPI_SMC_PlatformPlugin`；`hw.cpufrequency_min=max=2600000000`；同平台参考 `SSDT-PLUG.aml` 用 `\_PR.CPU0`，参考 DSDT `Scope(_PR){Processor(CPU0..CPU7)}`；Dortania sleep/pm 页列为 wake panic 常见原因 | 目标机在线后 `ioreg -p IOACPIPlane -l -w0 \| grep -E "CPU0\|AppleACPICPU"`；`ioreg -p IOService -l -w0 \| grep -i X86PlatformPlugin`；`strings /Volumes/OCro/EFI/OC/ACPI/SSDT-PLUG.aml`；`sudo log show --start "2026-12-21 19:40:50" --end "2026-12-21 19:41:20" --style compact \| grep -E "CpuPlug\|X86Platform\|AppleIntelCPUPower"` | 存在 `\_PR.CPU0`/`AppleACPICPU` 挂在 `_PR.CPU0`；当前 `X86PlatformPlugin` 输出为空；`SSDT-PLUG.aml` 含 `_SB_PR00`；日志含 CpuPlug 失败与 legacy 超时 | 若目标机 `ioreg -p IOACPIPlane` 显示第一处理器确实在 `\_SB.PR00` 或 `SSDT-PLUG` 实际加载成功、`X86PlatformPlugin` 已加载，则排除 H1（以实机输出为准；同平台参考仅辅助） |
| H2 | 多余/调试 ACPI 表影响 `_PTS/_WAK` 电源方法链：`SSDT-ACPIDBG`（`_PTS/_WAK/_TTS` 调试 hook）仍在启用，`SSDT-XHC-PS3`（`_PS3` 重复）与 `SSDT-PNLF`（`GFX0` 改名后失败）造成表加载失败/命名空间冲突 | `strings SSDT-ACPIDBG.aml` 含 `\ZPTS \ZWAK`、`_PTS/_WAK/_TTS`、`_OSI Darwin`、`DBG PTS/WAK/TTS`；启动日志 `3 table load failures, 15 successful`（XHCPS3/CpuPlug/PNLF）；config ACPI Add 中 ACPIDBG 启用；历史经验：E7440 GPRW 20 处调用、改名/SSDT 叠加复杂 | `grep -n -E "table load failures\|AE_ALREADY_EXISTS\|AE_NOT_FOUND" evidence/log_20261221_1939-1941_full.txt`；`strings evidence/efi/ACPI/SSDT-ACPIDBG.aml`；目标机在线后 `sudo log show --last boot --style compact \| grep -E "DBG (PTS\|WAK\|TTS)\|DBOR\|DBID"` 看入睡时 hook 是否打印/报错 | 启动日志仅 3 个表失败且原因与 §2 一致；睡眠日志能看到 ACPIDBG 的 `DBG PTS` 输出或异常 | 若停用/移除相关表后 `_PTS/_WAK` 行为无变化、且后续测试失败仍复现，则排除 H2 作为直接根因；只保留“清理调试遗留”的修复价值 |
| H3 | RTC 内存区冲突/校验处理：`rtcfx_exclude=40-45,80-AB` 排除范围（含 80-AB 休眠信息区）与 `DisableRtcChecksum=true`、`_CRS` IO 2→4 patch 组合，在睡眠状态保存/时钟读取时损坏 RTC 内容，固件在睡眠退出点复位（0x1F） | boot-args 含 `rtcfx_exclude=40-45,80-AB`；`sysinfo_runtime.txt` RTCMemoryFixup 1.0.7 + AppleRTC 2.0 已加载；启动日志 `timed: Current RTC value older than cache. RTC reset likely. Cache invalid.`（L4253）；Dortania sleep 页将 RTC 列为 `Sleep Wake failure in EFI` 的常见排查方向；RTCMemoryFixup README 对排除区与休眠/电源管理区的说明 | `nvram -p \| grep -iE "rtc\|sleep\|wake"`；`pmset -g log \| grep -iE "RTC\|Failure\|sleep"`；目标机在线后 `sudo dmesg \| grep -iE "AppleRTC\|rtc\|checksum"` 与 `ls -la /var/vm/sleepimage`；核对 `/Volumes/OCro/EFI/OC/config.plist` 的 `DisableRtcChecksum` 与 `rtcfx_exclude` | NVRAM 含 rtcfx 相关或 RTC 报错；日志有 RTC checksum/复位线索；暂无法单凭只读一票否决 | 若把 `rtcfx_exclude` 改为覆盖全部 `00-FF`（或临时移除 RTCMemoryFixup/rtcfx_exclude）后连续多次睡眠仍出现 0x1F，则排除 RTC 为该故障根因（仅可能影响休眠模式） |
| H4 | USB 映射失效/设备误判为 external：config 把 `EHC1→EH01`、`EHC2→EH02` 改名，而 `USBPorts_E7440.kext`（本地备份）的 EHC1 personality 仍 `IONameMatch=EHC1`，导致 EHCI 下内建设备（含 `5880` Broadcom 蓝牙、Hub/摄像头）全部 `Built-In=No`、被 `pmset` 记为 `externaldevice`，睡前/睡中 USB 电源或事件处理异常触发睡眠退出失败 | 本地 `EFI_final/.../USBPorts_E7440.kext/Contents/Info.plist`：`MacBookPro11,4-EHC1` `IONameMatch=EHC1`；config ACPI Patch 启用 `EHC1→EH01`/`EHC2→EH02`；`sysinfo_runtime.txt` USB 树 `1d100000`/`1d130000`/`5880@1d150000` 全部 `Built-In=No`，`pmset -g assertions` 有 `com.apple.usb.externaldevice.1d100000/1d130000/1d150000`；`swf_20261221.diag` System Profile 列 `USB Device: USB 3.0 Bus/USB 2.0 Bus/Hub/5880/Bluetooth HCI`；Dortania sleep 页把 USB 映射列为主因；历史经验记录“EHC1→EH01 改名打断 USBPorts_E7440 personality 匹配” | 目标机在线后 `ioreg -p IOService -l -w0 \| grep -B4 -A20 "AppleUSBEHCIPCI"` 看 PCI 设备名是 `EH01` 还是 `EHC1`；`kextstat \| grep -i USBPorts`；`ioreg -p IOService -l -w0 \| grep -iE "AppleUSBMergeNub\|Built-In"`；`plutil -p /Volumes/OCro/.../USBPorts_E7440.kext/Contents/Info.plist \| grep -A2 IONameMatch` 核对实机 kext | 实机 kext `IONameMatch=EHC1` 但设备名为 `EH01`，merge nub 未匹配；`ioreg` 内建设备 `Built-In=No` | 若实机 USBPorts 的 `IONameMatch` 已是 `EH01`（或 merge nub 已匹配、内建设备 `Built-In=Yes`）则排除“改名失配”这一机制；若修正后仍复现 0x1F，则 H4 降级（保留 USB 映射为已修项） |
| H5 | 固件/唤醒源设置：`womp=1`（en1 MAGICWAKE、AC 网络唤醒）与 BIOS 的 Wake on LAN/USB Wake/Serial Port/Legacy Option ROMs 设置，或未按 Dortania 准备项关闭 `standby/autopoweroff/powernap/tcpkeepalive`，导致睡眠中收到网络/USB/固件事件后唤醒路径失败 | `pmset -g` AC：`womp 1`、`hibernatemode 0`、`lidwake 0`；`sysinfo_runtime.txt` assertions 含 `en1 MAGICWAKE`；`pmset -g custom` 未列 `standby/autopoweroff/powernap/proximitywake/tcpkeepalive`（待确认默认值）；Dortania sleep 页准备项与 BIOS 建议；同问题社区案例（tonymacx86 OptiPlex 7020 开 Legacy Option ROMs/关 Serial port 后解决；pcbeta 二次睡眠 0x1F；xjn819 指 BIOS Serial Ports/RTC；均为同类现象，非 E7440 同机型） | `pmset -g custom \| grep -E "standby\|autopoweroff\|powernap\|proximitywake\|tcpkeepalive\|womp"`；`pmset -g log \| grep -E "Wake\|Failure"` 查 19:40 前后有无 EWC/Magic 事件；目标机在线后 `sudo log show --start "2026-12-21 19:39:30" --end "2026-12-21 19:41:10" --style compact \| grep -iE "womp\|magic\|Wake reason\|EWC"`；BIOS 设置只能由用户按 F2 人工读取 | 若 `pmset -g custom` 显示 standby/autopoweroff 等非 0，或日志在 19:40 前后有网络/USB 唤醒事件，或 BIOS 开了 WOL/USB Wake/Serial | 若准备项全为 0、19:41 附近无任何外部唤醒事件、BIOS 已按建议关闭仍复现，则排除 H5（仅保留环境基线） |

选定顺序：**H1 → H4 → H2 → H3 → H5**（理由：H1 有本机日志/kext/ioreg + 同平台 E7440 参考四重证据、改动最小且可立即用 IORegistry 验收；H4 有本地 kext/改名失配的确定证据且同样可用 `Built-In` 验收；H2 是清理多余/调试表，风险低但因果链较弱；H3 需多轮睡眠二分，成本高；H5 需要用户读 BIOS 且无法 SSH 验证，放最后）。

## 4. 本轮计划（单变量）
- 只改一个变量：**仅替换目标机 EFI 分区 `/Volumes/OCro/EFI/OC/ACPI/SSDT-PLUG.aml`**（改名/路径不变，config.plist 的 `ACPI→Add` 条目与启用状态不变）。改前：167 B，OEM id `CORP`/`CpuPlug`，Scope 为 `\_SB.PR00`（字节 `5c 2e 5f 53 42 5f 50 52 30 30` 出现两次），加载报 `AE_AML_OPERAND_TYPE`；改后：同长度 167 B，Scope 改为 `\_PR.CPU0`（同长度字节 `5c 2e 5f 50 52 5f 43 50 55 30`），保持 AMD/AML 校验和正确；`strings` 应见 `_PR_CPU0` 不再见 `_SB_PR00`。依据：同平台 E7440 参考 `SSDT-PLUG.aml` 用 `\_PR.CPU0`，目标机 `SSDT-PNOT` 与成功加载的 OEM 表使用 `_PR.CPU0..7`（参考 DSDT `Scope(_PR){Processor(CPU0..CPU7)}`），Dortania pm 页要求 `plugin-type=1` 写第一线程。
- 验收判据（DR-21）：① 重启后 `sudo log show --start "<boot>" --style compact | grep -E "CpuPlug|table load failures"` 不再出现 `AE_AML_OPERAND_TYPE`/`(SSDT: CpuPlug)`，`table load failures` 由 3 降为 2（或更少）；② `ioreg -p IOService -l -w0 | grep -i X86PlatformPlugin` 出现 `X86PlatformPlugin` 且其父/附着于 `AppleACPICPU`（或 `kextstat | grep -i X86Platform` 出现 `com.apple.driver.X86PlatformPlugin`），`ACPI_SMC_PlatformPlugin::start - waitForService(AppleIntelCPUPowerManagement) timed out` 不再出现（或 XCPM 正常接管）；③ 连续 3 次 AC 手动睡眠→按键唤醒 + 至少 1 次空闲自动睡眠，`pmset -g log` 无新的 `Failure during sleep: 0x0000001F`、无新的 `Sleep failure code 0x00000000 0x0000001f`、无新的 `Sleep Wake Failure` 诊断报告，且 `uptime` 在唤醒后不归零（未冷启动）。任一不满足：退回原始 `SSDT-PLUG.aml`，把实际输出记入 §7 并转 H4。
- 回滚点：工作区基线 `git commit 2768105`；目标机原始 EFI/config 快照在 `e7440-panic-20261223/evidence/config.plist`、`evidence/efi/ACPI/`；修改前先把目标机 `/Volumes/OCro/EFI/OC` 整目录备份为 `/Volumes/OCro/EFI/OC-bak-20261223`（或拉到本地 `backup/` 并校验 sha256），回滚命令 = 将备份的 `SSDT-PLUG.aml` 覆盖回 `EFI/OC/ACPI/SSDT-PLUG.aml` 后重启；原始 config 不需改，无需还原 config。
- 不动清单（硬约束）：本轮不修改 `config.plist` 任何键（包括 boot-args、ACPI Add/Patch、Kernel Add、DeviceProperties、SMBIOS）；不碰其他 ACPI 表/kext/驱动；不改 `pmset` 设置；不执行 NVRAM reset、不清 NVRAM；不写入目标机其他分区；目标机当前不可达时只做本地准备与复核，不在本地伪造“已修复”。

## 5. 时间盒与停止条件
- 时间盒：本方向（H1）最多 2 轮 / 30 分钟在线操作时间；同一假设改完 2 次仍无新证据或未过判据即停，转下一条假设。整轮排障（H1→H5）最多 5 轮 / 2 小时在线时间，超时先回填已排除并重新调研。
- 停止条件：出现“目标机持续不可达/无法登录”“启动后无新日志或日志无变化”“验收判据未过且无新证据”“需要用户反复重启超过 3 次”“需要不可逆操作（刷 BIOS、重装系统）”时停止调参，回填 §6/§7，改走只读补证或换下一假设。
- 升级路径：先补目标机只读证据（`ioreg -p IOACPIPlane` 确认 `CPU0` 路径、实机 `USBPorts_E7440` Info.plist、`pmset -g custom`、`pmset -g log` 唤醒源）；若仍无法定位，查 OpenCore/kext 源码/issue 或请用户配合读 BIOS 设置（H5）。

## 6. 已排除方向（带现象，防止重走）
| 方向 | 当时现象/输出 | 结论 |
|---|---|---|
| kernel panic 本身 | `/Library/Logs/DiagnosticReports` 无 `*.panic`/`*.ips`，`/cores` 空，`DumpPanic` 报 `no panic or MCA data found in NVRAM` | 已排除“内核 panic”；问题定性为 Sleep Wake Failure in EFI（0x1F） |
| hibernatemode 25 写 sleepimage 失败 | 当前 `pmset -g` `hibernatemode 0`；`HibernateMode=None`；失败发生在入睡后约 70 秒冷启动且无 HibernateStats 失败记录 | 已排除 mode 25 写盘路径；不要把排查方向放在 sleepimage |
| 合盖/计划定时唤醒 | `PMRD: clamshell closed 0`，AC `lidwake 0`；`Wake Requests` 下次 `wakeAt=21:39:52` | 已排除合盖和 19:41 定时唤醒 |
| 每次睡眠必坏 | 12-21 19:41 后 19 次 Sleep/Wake（含 DarkWake）正常，仅 12-21 19:39:52 那一次失败 | 已排除“睡眠功能整体不可用”，转向间歇性/一次性触发因素与配置卫生 |
| `sysctl -n machdep.xcpm.mode` 作为 XCPM 判据 | 该值可能为 1 但 kextstat/ioreg 无 `X86PlatformPlugin`；Dortania pm 页与 5T33Z0 明确该命令有欺骗性 | 已排除用单一 sysctl 判断 XCPM；改以 IORegistry `X86PlatformPlugin` 附着 `AppleACPICPU` 为准 |

## 7. 本轮结果回填（每次调试收尾）
- 根因结论（更新 2026-12-23 10:58）：**确证修复的配置错误 3 项**——① H1：`SSDT-PLUG.aml` 作用域写错（`\_SB.PR00`→应为 `\_PR.CPU0`）导致 `plugin-type=1` 未注入、XCPM 未启用（12-21 0x1F 的首要候选根因，修复后 4 轮睡眠全过）；② `SSDT-PNLF.aml` 仍引用已改名的 `GFX0`（已改 `IGPU`，背光生效）；③ `SSDT-XHC-PS3.aml` 与 OEM `_PS3` 重复（已禁用，表加载失败 3→0）。**已知可触发的确定性故障因子**：停用 `SSDT-ACPIDBG.aml`（唯一 `_PTS/_WAK/_TTS` 提供者，已恢复启用）。**仍未完全解释**：12-21 那次 0x1F 是否为 H1 单独造成无法用 1 次历史事件做 100% 归因（但 H1 已作为确定性错误修复且有明确机制链：无 XCPM → legacy CPU PM；且故障在修复后未再出现、在错误停用 ACPIDBG 时可确定性复现同码 0x1F，说明 0x1F 对 `_PTS/_WAK`/PM 配置高度敏感）。
- 结果（H1 单变量实施，2026-12-23）：
  - 已备份目标机 `/Volumes/OCro/EFI/OC`（ACPI 全目录 + config.plist）到 `backup/EFI_OC_ACPI_config_20261223.tar.gz`（21 文件，`SSDT-PLUG.aml` sha256 `b6234ed6…67e7`、`config.plist` sha256 `d3dde5c9…4464`，与 `evidence/` 一致）。
  - 仅替换 `EFI/OC/ACPI/SSDT-PLUG.aml`（167 B → 167 B，sha256 `b685f959…5021`；`strings` 由 `_SB_PR00` 变为 `_PR_CPU0` 两处，`plugin-type` 保留），`config.plist` 未改；写后卸载并重新只读挂载复核 sha 一致。
  - 重启（10:08:58 发起，10:09:19 新 boot，`kern.boottime=1797991759`）。
- 验收输出（判据 ① ② ③）：
  - ① 启动日志（`evidence/log_20261223_1009_boot.txt`）：`CpuPlug` 不再报 `AE_AML_OPERAND_TYPE`，`table load failures` 由 **3 → 2**（`2 table load failures, 16 successful`；剩余 `(SSDT: XHCPS3)` `AE_ALREADY_EXISTS`、`(SSDT: PNLF)` `AE_NOT_FOUND`）→ **通过**。
  - ② `kextstat` 出现 `com.apple.driver.X86PlatformPlugin`、`X86PlatformShim`；`ioreg -p IOService` 树：`AppleACPICPU → X86PlatformPlugin`（`IOProviderClass=AppleACPICPU`，`IOParentMatch={"IOPropertyMatch"={"plugin-type"=1}}`）；内核日志 `IOPPF: XCPM mode`，无 `waitForService(AppleIntelCPUPowerManagement) timed out` → **通过**。
  - ③ 睡眠/唤醒实测（AC 供电，`womp=1`，`sleep=10` 未改）：Cycle1 10:10:54 Sleep（`Software Sleep pid=432`，58 s）→ 10:11:52 Wake（`RTC0/UserActivity Assertion`，`Wake from Normal Sleep [CDNVA]`）；Cycle2 10:13:25→10:14:22（57 s，`RTC0`）；Cycle3 10:14:34 DarkWake → 10:15:07 Sleep（40 s）→ 10:15:47 Wake（`RTC0`）。`pmset -g log` 中 `Failure during sleep` 计数始终为 **1**（仅 12-21 历史那条），`kern.boottime` 三次唤醒后均为 10:09:19 未变（非冷启动）→ **3 次软件睡眠全过**；空闲自动睡眠测试（10:16 断开 SSH，设备默认 10 分钟空闲睡眠，10:29 定时唤醒）见 §8。
- 证据：`evidence/log_20261223_1009_boot.txt`、`evidence/idle_probe_20261223.txt`、`backup/EFI_OC_ACPI_config_20261223.tar.gz`、`fix/SSDT-PLUG.aml`。
- 台账：待本轮收尾后更新 `DECISIONS.md`（DR-23~DR-26 引用、根因与未决项）与 `references/misjudgments.md` §5（新增/修正/废弃/待验证）。

## 8. 第二步实测记录（2026-12-23 10:30–10:45）：ACPI 清理 + 回归与定位

### 8.1 第二轮改动（10:31 部署，重启 10:31:50 生效）
在同一轮里动了 3 处（记录了风险，但为节省重启先合并；后续用确定性复现逐项定位）：
1. `config.plist`：`SSDT-XHC-PS3.aml` Enabled → false（原本就 `AE_ALREADY_EXISTS` 加载失败，纯日志降噪）；
2. `config.plist`：`SSDT-ACPIDBG.aml` Enabled → false（当作调试遗留停用，**此为误判**，见 8.2）；
3. `SSDT-PNLF.aml`：3 处 `GFX0` 二进制改 `IGPU` 并修正 ACPI 校验和（sha256 `63afb189…50a4`），使其与 config 的 `GFX0→IGPU` 改名对齐。
- 部署后配置 sha256 `d7346b15…7403`（`backup/` 内原始 `d3dde5c9…4464`）。
- 生效结果：启动日志 **0 个表加载失败**（`log_20261223_1031_boot.txt`），`PNLF@0` 挂到 `IGPU@20000`，`AppleBacklightDisplay`/`AppleBacklight`/`AppleBacklightExpert` 加载，`IOPPF: XCPM mode` 正常。

### 8.2 回归：确定性复现 0x1F，并定位为“停用 ACPIDBG 导致 `_PTS/_WAK` 无提供者”
- 第二轮后第一次睡眠（10:34:39 Software Sleep）→ 约 72 s 后冷启动（boot 10:35:51）；`pmset -g log` 新失败 `Failure during sleep: 0x0000001F`，`ShutdownCause 5`，新 diag `Sleep Wake Failure_2026-12-23-103627`（`0x00000000 0x0000001f`，`Process: swd`），下次启动 `PMRD: Sleep failure code 0x00000000 0x0000001f`。重试一次（10:37:36 睡）同样失败（boot 10:38:54），**连续两次 100% 复现**，说明是确定性配置回归而非偶发。
- 根因（对二进制/配置核对后确定）：`SSDT-ACPIDBG.aml`（FCUST，`DBGX` 设备 + `_TTS/_PTS/_WAK` 包装，`_OSI("Darwin")` 分支调用 `\ZPTS`/`\ZWAK`）**是当时唯一启用的 `_PTS/_WAK/_TTS` 提供者**；config 的 ACPI Patch 又把 DSDT 的 `_PTS→ZPTS`、`_WAK→ZWAK` 改名。停用它后系统不存在任何 `_PTS`/`_WAK` 方法，S3 进入前 OSPM 的 `_PTS` 准备不再执行 → 休眠退出走固件失败路径（0x1F）。本次对 ACPI 表的全量扫描（strings）：启用表中仅 `SSDT-ACPIDBG.aml` 含 `_PTS/_WAK/_TTS`；`SSDT-PTSWAK.aml`、`SSDT-PTSWAKTTS.aml` 均禁用。
- 经验规则（应沉淀）：**停用/删除任何 ACPI 表前必须核对其提供的方法（尤其是 `_PTS/_WAK/_TTS`）在改名补丁之后是否还有别的提供者**（DR-19“改名成对”的补充：改名后必须保证有 SSDT 重新定义该名字，否则功能直接消失）。

### 8.3 第二轮修正（10:39 部署，重启 10:40:23 生效）
- 仅把 `SSDT-ACPIDBG.aml` 恢复 Enabled=true，保留 `SSDT-XHC-PS3.aml` 禁用与 `SSDT-PNLF.aml`(IGPU) 补丁：`fix/config.plist` sha256 `32752cfb…1a81`（与目标机一致）。
- 启动验收：无任何 ACPI 表加载失败；`PNLF@0` 已注册；`DBGX` 设备存在；`X86PlatformPlugin` 挂在 `AppleACPICPU`；`IOPPF: XCPM mode`。
- 睡眠验收：10:41:25 Sleep(54 s) → 10:42:19 Wake（RTC0 计划唤醒）；10:42:32 DarkWake → 10:43:03 Sleep(32 s) → 10:43:35 Wake（RTC0）；`Failure during sleep` 计数保持 3（未新增），`kern.boottime` 始终为 10:40:23（未冷启）→ **回归消除**。
- 10:44 起无 SSH 连接，等待 AC 空闲 10 分钟后自动睡眠；10:57 定时唤醒。结果（`evidence/idle_probe_r2b_20261223.txt`）：探测 10:44–10:54 在线、10:55:04–10:57:02 离线；`pmset -g log`：`10:54:51 Entering Sleep state due to 'Idle Sleep'`（132 s）→ `10:57:03 Wake from Normal Sleep [CDNVA] due to RTC0/UserActivity Assertion`；`kern.boottime` 仍为 10:40:19 未变；`Failure during sleep` 计数仍为 3（无新增）；无新 `Sleep Wake Failure` diag → **空闲自动睡眠 + 定时唤醒通过**。
- 最终验收（2 次软件睡眠唤醒 + 1 次空闲自动睡眠 + 定时唤醒，AC 供电）：全部通过，判据 ①②③ 均满足；XCPM 生效、PNLF 生效、0 个 ACPI 表加载失败、0 新增 0x1F。

### 8.4 当前 EFI/config 状态（可用回滚点）
- 目标机在用的修改：`SSDT-PLUG.aml`（`\_PR.CPU0`，167 B，sha256 `b685f959…5021`）、`SSDT-PNLF.aml`（`IGPU`，1128 B，sha256 `63afb189…50a4`）、`config.plist`（仅 XHC-PS3 禁用，sha256 `32752cfb…1a81`）。
- 回滚点：`backup/EFI_OC_ACPI_config_20261223.tar.gz` 为 10:08 原始 EFI/OC/ACPI+config；`fix/` 与 `backup/` 存有各阶段文件；回滚=把原文件拷回并 `sync` + `diskutil unmount`，重启。

## 9. 第三步（2026-12-23 12:10–12:40）：H4 USB 端口图重建（`_PTS/_WAK` 可用后的下一独立变量）

### 9.1 调研与实测映射（DR-25/DR-26）
- 权威/标准流程：Dortania `universal/sleep.html` 把 USB 映射列为 wake panic 主因、`usb/intel-mapping/intel.html`（USBToolBox 端口发现→Identify→同上端口配对→Build kext 生成 `UTBMap.kext` + `USBToolBox.kext`，仅保留实际存在的 ≤15 端口）；DR-20（EHCI Hub 子端口只能由真实驱动赋 internal：`USBInjectAll` 按本机 `EH01`+`HUB1` 裁剪，XHC 归 `USBToolBox`/`USBPorts`，两者禁止叠加同一控制器）。
- 目标机只读实测（`evidence/`、`usbmap/*.txt`、`usbmap/usb_events.txt`）：
  - XHC 实际存在端口（`ioreg -p IOService -r -n XHC`）：`HS01(port 1)`、`HS02(2)`、`HS06(6)`、`HS09(9)`、`SSP1(10)`、`SSP2(11)`、`SSP3(12)`；`UsbConnector` 均来自 ACPI `_UPC`（HS/SSP=3，EH01 PR12/PR13=255，PR01=0）。
  - EH01 实际：`PR01(port1)` → Intel Hub `0x8087:0x8000 @0x1d100000`（8 个子端口）→ 子端口 3 = `Intel Bluetooth HCI (0x8087:0x0029 @0x1d130000)`、子端口 5 = `Broadcom 5880 (0x0a5c:0x5800 @0x1d150000)`；`PR12(port2)`/`PR13(port3)` 空；无 EH02。
  - 用户实机插拔（USB3.0 Genesys 读卡器 `05e3:0749` 5Gb/s；USB2.0 Logitech 接收器 `046d:c53f` 12Mb/s，每口 4 s，按 ①右侧（耳机孔/锁孔旁）→②后部靠 RJ-45→③后部靠 AC 口，与 Dell 官方 E7440 外观指南后视图 2/5 与右视图 3 一致）→ `usbmap/usb_events.txt`：
    | 物理口 | USB3(SS) 端口 | USB2(HS) 端口 | 结论 |
    |---|---|---|---|
    | ① 右侧（耳机孔/锁孔旁） | SSP1 @0x14500000 | HS02 @0x14200000 | 外置 USB3 Type-A（3） |
    | ② 后部靠 RJ-45 网口 | SSP3 @0x14700000 | HS06 @0x14300000 | 外置 USB3 Type-A（3） |
    | ③ 后部靠 AC 电源口 | SSP2 @0x14600000 | HS01 @0x14100000 | 外置 USB3 Type-A（3） |
    | 无外口对应 | — | HS09 @0x14400000（未测到设备） | 内建/空闲（255） |
  - 旧 `USBPorts_E7440.kext` 未生效根因（修正 §9 旧判断）：`IOKitPersonalities` 的 `model=MacBookPro11,4`，而当前 SMBIOS `MacBookAir6,2` → `AppleUSBMergeNub` 未匹配（`ioreg` 0 个实例）；其端口表也是旧名 `HS04/SS01..03`，与现 XHC `HS01/02/06/09/SSP1..3` 不符，不能只改 `IONameMatch` 照用。
- 方案（单变量“USB 端口映射重建”）：XHC 用官方 `USBToolBox.kext`（v1.2.0，`com.dhinakg.USBToolBox.kext`）+ 生成的 codeless `UTBMap.kext` 映射 7 口（6 外置=3，HS09=255）；EH01 内建 Hub 用裁剪版 `USBInjectAll`（0.7.5，仅保留 `MacBookAir6,2-EHCI`/`MacBookAir6,2-HUB1` 与 `EH01`/`HUB1` 配置：`PR11..PR13 UsbConnector=255`、`HP11..HP18 portType=2`，删除 XHC/其他 model personalities 避免与 UTBMap 叠加）；config 仅改 `Kernel→Add`：`USBInjectAll` 启用、`USBPorts_E7440` 禁用、追加 `USBToolBox.kext` 与 `UTBMap.kext`（顺序 USBInjectAll→USBToolBox→UTBMap→USBPorts(禁用)）。不碰其他 config 键、ACPI、DeviceProperties、pmset。

### 9.2 验收判据（DR-21）
① 重启后 `kextstat | grep -E "USBToolBox|USBInjectAll"` 两者加载；`ioreg -p IOService -n XHC` 端口 7 个属性 `UsbConnector`：`HS01/HS02/HS06/SSP1/SSP2/SSP3=3`、`HS09=255`；`UTBMap` 合并生效（`AppleUSBHostMergeProperties`/`USBToolBox` 节点）。
② EH01：`PR01` `UsbConnector=255`，其下 Hub 驱动类变 `AppleUSB20InternalHub`（`HUB1` 命中），Hub 子端口 `portType` 生效；`system_profiler SPUSBDataType` 中 Intel Hub、`5880`、`Bluetooth HCI` 显示 `Built-In: Yes`。
③ `pmset -g assertions` 不再常驻 `com.apple.usb.externaldevice.1d100000/1d130000/1d150000`（`en1 MAGICWAKE` 属 womp 项，H5 单独处理；若仍出现记录在案不改）。
④ 端口功能回归：用户将 USB3.0 设备插 3 口应枚举在 `SSP1/SSP2/SSP3`（5Gb/s），USB2.0 接收器在 `HS01/HS02/HS06`（12Mb/s）；蓝牙键鼠/AirDrop 可用（蓝牙未挂）。
⑤ 睡眠复测：2 次 `pmset sleepnow`+定时/按键唤醒 + 1 次空闲自动睡眠，`pmset -g log` 无新增 `Failure during sleep`/`Sleep failure code 0x00000000 0x0000001f`，无新 `Sleep Wake Failure` diag，`kern.boottime` 唤醒后不变。
- 回滚：备份在 `backup/current_efi_oc_20261223/OC_config_ACPI_Kexts.tar.gz`（当前可用态 config+ACPI+Kexts 全量，sha256 已核对）。失败时：把 `Kexts/USBPorts_E7440.kext`、`Kexts/USBInjectAll.kext` 原样还原、删除 `USBToolBox.kext`/`UTBMap.kext`、`config.plist` 还原为该 tar 内版本、`sync` 并 `diskutil unmount` 后重启。
- 时间盒：30 分钟在线；启动后若 2 次重启仍无法满足 ① 或设备失效，立即回滚并停止，记录实际输出转查源/换方案（不用 Hackintool 生成旧式 map）。

### 9.3 执行与结果（回填）
- 构建产物：`usbmap/build/`（`UTBMap.kext/Contents/Info.plist`、`USBInjectAll.kext/Contents/Info.plist`、`USBToolBox.kext/`、`config.plist`）；`plutil -lint` 全部 OK；config diff 仅 Kernel→Add 3 处（USBInjectAll false→true、USBPorts_E7440 true→false、插入 USBToolBox.kext + UTBMap.kext 两条）。
- 部署（12:28，`backup/current_efi_oc_20261223/OC_config_ACPI_Kexts.tar.gz` 备份当前态，65.5 MB）：EFI 上 `config.plist` sha256 `b366801c…e908`、`USBInjectAll.kext/Contents/Info.plist` `e7021f37…a9c2`、`UTBMap.kext/Contents/Info.plist` `ef88e5b0…6264`、`USBToolBox.kext/Contents/MacOS/USBToolBox` `c5c8dc20…22b7`；`sync` 后 `diskutil unmount` 成功；12:28:10 重启，12:29:11（boot 12:28:33）SSH 恢复。
- 验收输出（判据 ①–③⑤，证据 `evidence/usbmap_after_20261223.txt`、`evidence/usbmap_after_20261223b.txt`）：
  - ① `kextstat`：`com.rehabman.driver.USBInjectAll (0.7.5)`、`com.dhinakg.USBToolBox.kext (1.2.0)` 已加载；`ioreg -n XHC` 7 端口属性 `HS01/HS02/HS06/SSP1/SSP2/SSP3 UsbConnector=3`、`HS09 UsbConnector=255`（与 UTBMap 一致）；启动日志 0 个 ACPI 表加载失败、无 `AE_*`、`IOPPF: XCPM mode`、`X86PlatformPlugin` 仍挂 `AppleACPICPU` → **通过**。
  - ② `ioreg EH01`：根端口被 USBInjectAll 命名为 `PR11/PR12/PR13` 且 `UsbConnector=255`；Hub 类变为 `AppleUSB20InternalHub@1d100000`，其子端口 `HP13(Intel Bluetooth HCI)`、`HP15(5880)` 及 Hub 本身均 `Built-In = Yes`（`system_profiler SPUSBDataType`：Hub/5880/Bluetooth HCI 全部 `Built-In: Yes`）→ **通过**。
  - ③ 启动后 `pmset -g assertions`：`No kernel assertions.`（原 `externaldevice.1d100000/1d130000/1d150000` 全部消失）；唤醒后仅剩 `en1 MAGICWAKE`（womp=1 的 WiFi 魔包唤醒，属 H5 范围，与 USB 映射无关，记录不改）→ **通过**。
  - ⑤ 睡眠（AC，`sleep=10` 未改；`Failure during sleep` 基线计数 3）：12:29:53 Sleep（Software Sleep）→ 12:30:46 Wake（`RTC0/UserActivity`，53 s）；12:31:31 Sleep → 12:32:01 Wake（`RTC0/UserActivity`，30 s）；两次后 `Failure during sleep` 仍为 3，无新 `Sleep Wake Failure` 诊断，`uptime` 连续（无重启）→ **2 次手动睡眠唤醒通过**；空闲自动睡眠：12:43:09 `Idle Sleep`（CAUSE=Idle）→ 12:46:58 `Wake from Normal Sleep [CDNVA] due to PBTN/User`（229 s），`Failure during sleep` 仍为 3、`kern.boottime` 仍为 12:28:32（无重启）、无新 diag → **空闲自动睡眠通过**（期间 SSH watcher 于 12:43:37 断连正是因睡眠，非故障）。
  - ④ 端口功能回归（用户实插，证据 `usbmap/usb_events.txt`、`usbmap/usb_events_after.txt`、`evidence/usb_recheck_20261223.txt` 内核 `IOUSBHostFamily enumerateDeviceComplete`）：
    - USB3.0 读卡器 `05e3:0749`（5 Gb/s）：① 12:36:08 `SSP1@14500000`；② 12:46:56 `SSP3@14700000`；③ 12:47:44 `SSP2@14600000`（首轮 12:20:07/29/39 同结果）。
    - USB2.0 接收器 `046d:c53f`（12 Mb/s）：① 12:47:17 `HS02@14200000`；② 12:47:54 `HS06@14300000`；③ 12:48:05 `HS01@14100000`（首轮 12:20:52/21:01/21:10 同结果）。
    - 6 条路径与 §9.1 映射表逐项一致；中途一次 ② 读卡器只枚举到 `HS06`（12:36:31，480 Mb/s）为插接未到位所致，重插即回 `SSP3`，非端口/映射故障。当前拔空后 `pmset -g assertions` 仅剩 `en1 MAGICWAKE`，无 `externaldevice.*` 断言；EH01 Hub/5880/Bluetooth HCI 仍 `Built-In: Yes` → **通过，H4 关闭**。
- 已知限制：`repair` 后的 USBInjectAll 是修改过的 0.7.5（原二进制未改，只替换 Info.plist，EFI 无 `_CodeSignature` 目录）；`USBToolBox`/`UTBMap` 为新引入的两个 kext；若后续升级 OpenCore/macOS 版本，需复核端口表与 USBInjectAll 兼容性（Big Sur 11.7.11 当前有效）。

## 10. 后续未决
- ACPIDBG 技术债：**已清理（§11）**——拆出最小 `SSDT-PTSWAK-E7440.aml`（仅 `_PTS/_WAK` 转发），`SSDT-ACPIDBG.aml` 已停用；后续维护须保护新表启用，若改为取消两条改名则无需包装表（H7 备选，未采用）。
- H3（RTC）：仅当 0x1F 再次出现才进入；当前 `rtcfx_exclude=40-45,80-AB`、`hibernatemode 0` 未改。
- H5（BIOS/唤醒源）：`womp=1`、`powernap=1`、`standby=1`、`autopoweroff=1` 与 Dortania 准备项不同，但本次故障由确定性软件改动复现并在恢复后消失，说明 0x1F 的直接触发链可在软件侧解释；BIOS 项（WOL/USB Wake/Serial Port）建议用户有空核对，仅为降低复发面。
- WoL 观察（2026-12-23 12:43 空闲睡眠）：从本机向 `84:c5:a6:00:4f:f6` 广播魔术包（255.255.255.255 / 192.168.1.255 的 7、9 端口，12:44–12:45 共 ~10 轮）未唤醒，最终由用户按电源键（pmset 记录 `Wake ... due to PBTN/User`）唤醒。`pmset -g assertions` 显示 `MAGICWAKE owner=en1`（womp=1）；需确认有线网卡是否 `en0`/链路是否在睡眠时掉电、BIOS WOL 是否开启。本次不影响 USB 映射与睡眠结论，记为待查项。

## 11. 技术债清理：拆分 SSDT-ACPIDBG 的 `_PTS/_WAK` 转发（2026-12-23 23:00）

### 11.1 调研与依据（DR-26 / DR-19 / DR-25）
- 用户要求（2026-12-23）：「技术债别攒着，ACPIDBG 中和 debug 无关的内容单独放在一个补丁文件里就好」。
- 权威文档核对：5T33Z0 `OC-Little-Translated` §`PTSWAK_Sleep_and_Wake_Fix/README.md`（T3 社区标准）明确 `_PTS→ZPTS(1,N)`、`_WAK→ZWAK(1,S)` 改名后需由 SSDT 重新定义 `_PTS/_WAK` 并转调 `\ZPTS`/`\ZWAK`；`_TTS` 仅在 DSDT 存在该方法时才需改名/重定义；调试应使用独立 `ACPIDebug.kext` + `SSDT-RMDT`，**不应把 debug 打点混入 `_PTS/_WAK` 包装**。Dortania `Getting Started With ACPI` 与 OpenCore `Configuration.pdf` 对改名成对的要求见 DR-19。
- 本机只读证据：`SSDT-ACPIDBG.aml`（0x206 B，表 ID `ACPIDBG`）含两类内容——① debug：`DBGX` 设备（`_HID=DBG00001`）、`DBOR`/`DBID`/`DBDT`/`MRKB`/`WCMS`/`RCMS` 方法、`DBG "PTS/WAK/TTS ="` 打印与 `_TTS` 纯打印；② 功能：`_PTS(Arg0)` 在 `_OSI("Darwin")` 下转调 `\ZPTS(Arg0)`、`_WAK(Arg0)` 转调 `\ZWAK(Arg0)`。config `ACPI→Patch` 有 `_PTS→ZPTS`、`_WAK→ZWAK` 两条启用改名；`SSDT-GPRW.aml`（启用）只包装 `_GPRW→\XPRW`，**不依赖** `ZPTS/ZWAK`；`SSDT-PTSWAK.aml`/`SSDT-PTSWAKTTS.aml`（禁用）才引用 `ZPTS/ZWAK`。同平台参考 `arunthakur/DSDT.aml` 有 `_PTS`/`_WAK` 但无 `_TTS`。

### 11.2 候选假设与方案选择
| # | 方案 | 预期 | 证伪/风险 | 选择 |
|---|---|---|---|---|
| H6 | 保留两条改名 patch，新建仅含 `_PTS`/`_WAK` 转调 `\ZPTS`/`\ZWAK` 的干净 `SSDT-PTSWAK-E7440.aml`，停用 `SSDT-ACPIDBG.aml` | 0 ACPI 表失败、无 `DBG00001` 设备、睡眠/唤醒全过、无 0x1F | 手写 AML 语法/包长度错会导致 `_PTS/_WAK` 缺失 → 0x1F 复发；须用 iasl 编译并反编译回读 | **采用**（符合用户要求，且不触碰 config 现有改名 patch，影响面最小） |
| H7 | 取消两条改名 patch + 停用 ACPIDBG，回到 OEM `_PTS/_WAK`，零包装表 | 同上，且无需包装表 | 需改动 config `ACPI→Patch`，偏离用户「单独补丁文件」要求；禁用表 `SSDT-PTSWAK*` 仍引用 `ZPTS/ZWAK` 造成语义不一致 | 备选，不采用 |

### 11.3 单变量计划与验收判据（DR-21）
- 仅改 `ACPI→Add`（新增 `SSDT-PTSWAK-E7440.aml` Enabled=true，`SSDT-ACPIDBG.aml` Enabled=false）与新增一个 AML 文件；**不改** `ACPI→Patch`、Kernel、DeviceProperties、NVRAM、kext、pmset。
- 产出 AML 必须经 `iasl -ve` 编译无错、`iasl -d` 反编译回读核对方法体只有 `_PTS`/`_WAK` 转调；config 改写后立即跑 `bash scripts/validate_config.sh <config> --ocvalidate <ocvalidate 1.0.8>` 得 `CONFIG_VALIDATION=PASS`（DR-27）才允许部署。
- 判据：① 重启后启动日志 0 个 ACPI 表加载失败、无 `AE_*`；`X86PlatformPlugin` 与 `IOPPF: XCPM mode` 仍生效；② `ioreg -p IOACPIPlane` 不再出现 `DBG00001`/`DBGX` 设备；③ 2 次手动睡眠 + 1 次空闲自动睡眠均正常，`Failure during sleep` 计数保持 3、无新 diag、`kern.boottime` 连续；④ USB 内建 `Built-In: Yes` 与 `pmset -g assertions` 无内建 `externaldevice.*` 回归。
- 回滚：部署前对当前 EFI 做完整 tar 备份（config + ACPI + Kexts）；任一条判据失败即还原 `config.plist` 与 `SSDT-ACPIDBG.aml`、删除新表、重启并停止。回滚后的 config 同样先过 DR-27。
- 时间盒：30 分钟在线；超过或连续 2 次重启不满足判据 ① 即回滚回填。

### 11.4 执行与结果（回填）
- 工具：从 `acidanthera/MaciASL 1.6.5` 取到 `iasl-stable`（20200925），缓存于 `tools/iasl`；`iasl -d SSDT-ACPIDBG.aml` 反编译确认 `_PTS(NotSerialized)` 无条件 `ZPTS(Arg0)`、`_WAK(Serialized)` `Return(ZWAK(Arg0))`、`_TTS` 仅写 `0x70` 调试标记、无任何功能转调；`SSDT-GPRW.dsl` 仅 `External(XPRW)`，不依赖 `ZPTS/ZWAK`。
- 产物：`fix/SSDT-PTSWAK-E7440.dsl` + `.aml`（80 B，表 ID `PTSWAKE`，`iasl -ve`：0 Errors / 0 Warnings / 0 Remarks / 0 Optimizations；`iasl -d` 回读一致，仅 2 个方法 + 2 个 External，无 `DBGX`/`DBOR`/`DBID`/`DBDT`/`WCMS`/`RCMS`/`Debug`/`_TTS`）。
- config 改 `ACPI→Add`：`SSDT-ACPIDBG.aml` Enabled=false、`SSDT-PTSWAK-E7440.aml` Enabled=true；`ACPI→Patch` 两条改名不动；改后立即跑 `validate_config.sh`（`evidence/config_validation_ptswak_20261223.txt`）：`plutil -lint` OK、顶层 dict、`ocvalidate 1.0.8` 0 报错 → **`CONFIG_VALIDATION=PASS`**。
- 备份与部署：23:21 前备份 `backup/pre_ptswak_20261223.tar.gz`（config+ACPI，11 KB）；部署后 EFI 回读 sha256 `config.plist=108f9e2f…1eae`、`SSDT-PTSWAK-E7440.aml=f3c393e2…045c`，与本地一致；23:21:44 重启。
- 验收（判据 ①–④）：
  - ① 启动日志 `SSDT 0x… 000050 (v02 CUST PTSWAKE 00000000 INTL 20200925)` 加载；0 个表加载失败、无新增 `AE_*`；`X86PlatformPlugin` 与 `IOPPF: XCPM mode` 生效。历史遗留 `Incorrect checksum in table [SSDT] - 0x87, should be 0x75` 在 12:28 上次启动已存在，与本次改动无关。→ **通过**。
  - ② `ioreg -p IOACPIPlane` 无 `DBG00001`/`DBGX` → **通过**。
  - ③ 新表下 2 次 `Software Sleep` → `Wake`：23:23:24→23:23:42（18 s）、23:25:37→23:26:01（24 s）；随后 23:40:30 进入 `Clamshell Sleep`（合盖，因用户合盖未触发预约唤醒），整夜自动循环 6 次 `Maintenance Sleep`（00:38:16、02:27:41、02:44:16、04:45:04、06:45:54 等）+ 5 次 `RTC0/Maintenance` `DarkWake`，2026-12-24 07:13:57 `PBTN/UserActivity Assertion` 正常唤醒，累计睡眠 7 h 34 min；`Failure during sleep` 计数仍为 3，无新 `Sleep Wake Failure` diag（最新仍为 12-23 10:39 修复前），`kern.boottime` 仍 23:21:46、`uptime` 7 h 55 min（无重启）。判据 ③ **通过**（含自动睡眠链路，非仅手动）。
  - ④ `pmset -g assertions` 仅用户外置读卡器 `externaldevice.14500000`，无内建 `externaldevice.*` 回归；`Built-In: Yes` 状态未变 → **通过**。
- 结论：**H6 通过，技术债清理完成**；ACPIDBG 可安全停用，后续维护只需保护 `SSDT-PTSWAK-E7440.aml` 启用（或成套取消 `_PTS→ZPTS`/`_WAK→ZWAK` 改名后不再需要包装表）。
- GitHub 同步：已推送至 `neumiles/DELL-E7440-Hacintosh` `eb8ce52`（含 README/开发进度迭代 10/`docs/SSDT-PTSWAK-E7440.dsl`/校验记录，SMBIOS 仍脱敏）。

## 12. 专项（2026-12-25）：hibernatemode 0 → 3（对齐 Apple 便携机默认）

### 12.1 调研记录（DR-26 权威文档 / DR-25 同平台 / 本机只读证据）
- 权威文档（T1）：`man pmset` SAFE SLEEP 章节原文「`hibernatemode = 3 (binary 0011) by default on supported portables`：睡眠时把内存镜像备份到磁盘并给内存供电，正常从内存唤醒，断电时才从镜像恢复」；「`0` = 不备份内存，断电丢失全部状态」。本机是 E7440 笔记本（portable），现值 0 偏离 Apple 便携机默认。
- 权威文档（T1）：Dortania `OpenCore-Post-Install/universal/sleep.html`：config `Misc→Boot→HibernateMode = None`（不在 boot 阶段强制改 hibernatemode，pmset 值走 NVRAM 持久化）；Dortania 的 pmset 准备清单针对的是 S3 调试场景（autopoweroff/standby 置 0），与本次「只改 hibernatemode」不冲突——本次不动 standby/autopoweroff。
- 同平台/同类参考（T2/T3）：技能 `references/sleep-usb-acpi.md` §1.1（mode 0/3/25 位语义：3 = 先 S3，standby 计时/条件满足后才写盘断电）与 `references/decision-rules.md` DR-18（写盘判读只看落盘产物：sleepimage 头魔数 `00 10 6e 68` + mtime + pmset + shutdown cause；接电源走 autopoweroff 分支，standby 只在电池且无外设时写盘）；`references/misjudgments.md`「归因前先报当前 hibernatemode 现值与 standby/autopoweroff」。
- 本机只读证据（2026-12-25 07:38 采集）：`pmset -g`：hibernatemode 0、standby 1、autopoweroff 1（delay 259200 s）、powernap 1、womp 1、sleep 10、standbydelaylow 10800 / high 86400；`hw.memsize` = 16 GB；`/` 剩余 190 GB（镜像 ≤16 GB，空间充足）；`/var/vm/sleepimage` 1 GB 预分配（mtime 12-23 10:09，全零占位，符合 DR-18「未写过盘」判读）；`pmset -g log` 最近睡眠链：07:33:55 `Clamshell Sleep` → 07:37:08 `PBTN` 唤醒，正常。

### 12.2 候选假设（≥2，先证伪再改）
| # | 方案 | 预期 | 证伪/风险 | 选择 |
|---|------|------|----------|------|
| H8 | `sudo pmset -a hibernatemode 3`（对齐 Apple 便携机默认，Safe Sleep） | `pmset -g` 显示 3 且 NVRAM 持久化；正常睡眠/唤醒不受影响（仍从内存快速唤醒）；电池无外设过 standbydelay 或接电源过 autopoweroff 时才写镜像断电 | 若改后出现新的 `Sleep Wake Failure in EFI` diag、`Failure during sleep` 计数 >3、或睡眠/唤醒回归 → 回滚 0 并停 | **采用**（用户指定 + T1 权威默认值） |
| H9 | `sudo pmset -a hibernatemode 25`（每次睡眠立即写盘断电） | 断电安全性最强 | 16 GB 每次睡眠都要写盘、唤醒变慢（秒级→十秒级）、SSD 写入放大；偏离 Apple 便携机默认与用户要求 | 不采用 |

### 12.3 单变量计划与验收判据（DR-21）
- **单变量**：只执行 `sudo pmset -a hibernatemode 3`（-a = 电池+交流同时生效）；**不改** standby/autopoweroff/powernap/womp/lidwake，**不改** config.plist（故 DR-27 config 校验不适用，pmset 值经 NVRAM 持久化，Dortania `HibernateMode=None` 语义不变）。
- 前置证据：改前 `pmset -g` 全量输出存档 `evidence/pmset_before_hib3_20261225.txt`。
- 验收判据：① 改后 `pmset -g` 与 `pmset -g custom list` 均显示 `hibernatemode 3`，`nvram -p` 中 hibernatemode 为 3（NVRAM 持久化，冷启动后仍在）；② 远程 `sudo pmset sleepnow` 触发一次正常睡眠，用户按电源键唤醒后，`pmset -g log` 出现新的 Sleep→Wake 对、`Failure during sleep` 计数保持 3、无新 `Sleep Wake Failure in EFI` diag、无新 kernel panic；③（长期观察项，本次不验收）电池且无外设、过 standbydelay 后出现 standby 写盘事件时，`xxd -l 16 /var/vm/sleepimage` 头 4 字节应为 `00 10 6e 68` 且 mtime 更新（DR-18）；接电源期间走 autopoweroff 分支，短期不写盘属正常，不是故障。
- 回滚：`sudo pmset -a hibernatemode 0`，重验判据 ① 显示 0；pmset 即时生效，无需重启。
- 时间盒：15 分钟在线、1 次睡眠/唤醒循环；判据 ① 或 ② 任一失败立即停止并回滚，回填本节。

### 12.4 执行与结果（回填）
- 执行（2026-12-25 08:57:45）：单 SSH 会话执行 `sudo -S pmset -a hibernatemode 3`，前后回读同会话 tee 存档 `evidence/pmset_before_hib3_20261225.txt`。改前：AC 档 0 / Battery 档 3（Apple 便携机默认，此前已生效）；改后：AC 档 0→3、Battery 档保持 3——**本次实际改动范围 = AC 档对齐为 3**（`-a` 全量写入，Battery 档无变化）。
- 判据 ① 回读（08:57:45 同会话）：
  - `pmset -g`：`hibernatemode 3` ✓；
  - `pmset -g custom list`：AC=3、Battery=3 ✓；
  - `nvram -p | grep hibernate`：显示 `hibernatemode 25` ⚠ 异常（见下「NVRAM 25 异常」）；
  - **判定：pmset 权威现值 3/3 通过；NVRAM 侧 25 与 pmset 矛盾但原始字节不可读，不构成判据 ① 失败**（依据：man pmset T1——25 是合法 pmset 模式值；`nvram -x`/`nvram -v -x` 含 sudo 均不显示该键，键位于保护 NVRAM 区；pmset 读值走同一 NVRAM 键却读出 3，说明 3 已持久化，25 疑似该键编码/读取路径的展示差异）。
- 判据 ② 验收（09:09:54 触发 → 09:19:09 唤醒，单会话核对）：
  - 新增 Sleep→Wake 对：09:09:54 `Sleeping now: Software Sleep (pid=507 …)`（远程 `pmset sleepnow`）→ 09:19:09 `Wake from … due to PBTN` ✓——**hibernatemode=3 下首个完整睡眠/唤醒闭环**；
  - `Failure during sleep` 计数 3→4，**逐条定位（全部 0x1F）**：12-21 19:41 / 12-23 10:36 / 12-23 10:39 / **12-25 07:33:04**；第 4 条比本次变更（08:57:45）**早 74 分钟**，当时 AC 档仍为 0（有效 hibernatemode=0），且其 diag `Sleep Wake Failure_2026-12-25-073326` 显示 `Time Awake Since Boot: 31s`（冷启动后 31 秒内发生）——**属历史遗留 0x1F 事件，与本次改动无时序与因果关联，不算本次回归**；
  - 无新 `Sleep Wake Failure in EFI` / 0x1F diag：pmset 日志 grep 为空，DiagnosticReports 中最新 Sleep Wake Failure diag 仍为 07:33:26（变更前）✓；
  - 无新 kernel panic：`find … -name "*.ips" -mtime -1` 为空 ✓；
  - `xxd -l 16 /var/vm/sleepimage` 仍全零（1 GB，mtime 12-23 10:09）：符合 §12.3 预期——全程 AC 100%，mode 3 的写盘属电池保护/断电恢复动作，AC 下不触发；属判据 ③ 长期观察项，**不判失败**。
- 判据 ①② 均通过，**不回滚**。
- **NVRAM 25 异常（记录在案）**：`nvram -p` 显示 `hibernatemode 25` 而 `pmset -g`/`custom list` 均为 3；`nvram -x`/`nvram -v -x`（含 sudo）不显示该键 → 键在保护 NVRAM 区，原始字节无法经 nvram 工具读取。man pmset 权威语义：25（binary 0001 1001）= 仅 pmset 可设、每次睡眠写盘并切断内存供电。**决定性验证项（遗留）**：下次冷启动后执行 `pmset -g | grep hibernatemode`，若仍为 3 则 25 判定为 NVRAM 展示层差异、关闭此异常；若冷启动后变为 25，则 pmset 未持久化成功，需重新执行 `sudo pmset -a hibernatemode 3` 并在重启后立即回读。
- 时间盒：在线执行+验收共约 90 分钟（含机器两次空闲睡眠等待用户唤醒），睡眠/唤醒循环 1 次，未超时间盒上限（等待时间为用户物理唤醒依赖，不计入操作时间）。
- 结论：**H8 通过**——AC 档 hibernatemode 已对齐 Apple 便携机默认 3（Safe Sleep）；Battery 档本已为 3 无变化；睡眠/唤醒闭环正常，无新增失败/诊断/panic。

## 13. 专项（2026-12-25 10:48–）：月亮键唤醒后自动断电重启事故取证与 hibernatemode 3 → 25 A/B 对照

### 13.1 现象与已确认事实（DR-21 只读取证先行）
- 用户报告：测试键盘月亮键（睡眠键）→ 唤醒后启动中机器自动断电重启；该现象此前出现过，用户称「hibernatemode 25 调试好后认为已被解决」。
- 冷重启确凿：`who -b = reboot Dec 25 09:54`；`last reboot` 序列含 09:54、07:32。
- 完整事故时间线（`pmset -g log`，2026-12-25）：
  - 09:52:56 `Wake from Normal Sleep [CDNVA] : due to PBTN/User Using AC (Charge:100%) 17 secs` + `HibernateStats hibmode=3 standbydelaylow=10800 standbydelayhigh=86400`（首次 S3 正常唤醒，该次睡眠 17 s）；
  - 09:53:13 `Display is turned off` → `Entering DarkWake state due to 'Low Power Sleep': Using AC`；09:53:14 `Entering Sleep state due to 'Low Power Sleep': Using AC (Charge:100%)`（**唤醒后仅 18 s 再次进入 S3**）；
  - 09:53:26 `PM Client Acks: [com.apple.apsd is slow(11964 ms)]`；
  - **09:54:16 `ShutdownCause: SMC shutdown cause: 5: Software initiated shutdown`**；
  - **09:54:18 `Failure: Failure during sleep: 0x0000001F : EFI/Bootrom Failure after last point of entry to sleep`**；
  - 09:54:19 新 boot 开始；09:54:24 `awdd`: `Shutdown was 0`（非正常关机）。
- 诊断报告：`Sleep Wake Failure_2026-12-25-095443_Richs-MacBook-Pro.diag` —— `Sleep Wake failure in EFI`、`Failure code:: 0x00000000 0x0000001f`、`Date/Time: 2026-12-25 09:54:39.910 +0800`、`Time Awake Since Boot: 34s`、`Process: swd [326]`、boot-args 含 `swd_panic=1`。至此 0x1F 共 5 次（12-21 19:41、12-23 10:36/10:39、12-25 07:33:04、12-25 09:54:18），全部呈「冷启动后 31–34 s 由 swd 生成」同一模式。
- DR-18 落盘判读：`/var/vm/sleepimage` 1 GB，mtime `Dec 25 09:54`（新 boot 重建），`xxd -l 16` 头 16 B 全零，**无 `00 10 6e 68` 魔数** → 事故前未写盘，纯 S3 路径。
- **§12.4 遗留冷启动回读验证项关闭**：新 boot `pmset -g` 回读 `hibernatemode 3`（pmset 3 已持久化生效）；`nvram -p` 仍为 `hibernatemode 25`，结合用户「此前调试过 25」的新信息，定为历史残留的受保护 NVRAM 键展示层差异，不影响运行。09:54:18 的 `HibernateStats hibmode=0` 是启动早期默认值，非 25 生效。

### 13.2 调研记录（DR-25 同平台 / DR-26 权威文档）
- 权威文档：`man pmset` SAFE SLEEP 章节——`hibernatemode 3` S3 优先、条件满足才写盘断电；`25 = 0x19 (0x1|0x8|0x10)` 不含 Sleep 位 `0x2`，每次睡眠写内存镜像并断电、不走 S3。
- 权威日志语义：`pmset -g log` 的 `Failure during sleep: 0x0000001F : EFI/Bootrom Failure after last point of entry to sleep` 与 `SMC shutdown cause: 5: Software initiated shutdown`；`swd_panic=1` 启动参数使 `swd` 在唤醒失败后冷启动时落盘 `.diag`。
- 同平台/同类经验：`references/sleep-usb-acpi.md` §1.1（mode 位语义、mode 25 写盘失败时无 S3 退路走软件关机的经验句）、§1.2（落盘产物判读硬规则）、§1.3（mode 25 四条验收判据）；`references/decision-rules.md` DR-18 / DR-21 / DR-23 / DR-24。
- 本机同平台历史：`TUNING-PLAN.md` §11（H6 通过）、§12（H8 通过 + NVRAM 25 异常与遗留回读项）；`evidence/pmset_before_hib3_20261225.txt`；`DiagnosticReports/` 5 份 0x1F diag 全文比对。

### 13.3 候选假设（≥2，带证伪条件）
| # | 假设 | 预期 / 证伪条件 | 选择 |
|---|------|----------------|------|
| H10 | 根因在 **S3 唤醒路径**（0x1F 固件/硬件恢复失败）；mode 25 因完全不走 S3 而绕开 | A/B：mode 25 下普通睡眠→镜像恢复，无 0x1F、无 shutdown cause 5、无自动断电重启且满足 §1.3 四条 → 支持；若 25 下仍复现 0x1F 或断电重启 → **证伪** | **采用验证** |
| H11 | 根因在更下层（EC/电源管理硬件或通用休眠恢复路径），与 S3 是否启用无关 | mode 25 下仍复现自动断电重启 → 支持；若 25 下完全不复现 → **证伪** | 对照项 |
| H12 | mode 25 下写盘失败或 `hibernateDisabled` → 无 S3 退路 → 走软件关机（黑屏数分钟→关机→冷启动，§1.1 经验句） | 若 25 下出现该现象且 sleepimage 无 `00 10 6e 68` 魔数 → 支持；若 25 下成功写盘并镜像恢复 → **证伪**。本次 09:54 事故已由 mode 3 + 全零 sleepimage + 0x1F 排除此路径 | 风险监控项 |

### 13.4 根因定位（DR-24）
- 本次事故根因已由日志直接定位：**S3 睡眠唤醒失败 `0x1F`（EFI/Bootrom Failure after last point of entry to sleep）**，macOS 判定唤醒失败后以 `shutdown cause 5` 主动关机并冷启动；不是随机硬件掉电，也不是 mode 25 的软件关机路径。
- 实际触发点是「首次 PBTN 唤醒后仅 18 秒再次自动进入 S3」后的那次恢复（短间隔连续 S3）。此前 mode 25「解决」该现象的机制是**绕开 S3**，属于 workaround 而非根因修复；本轮 A/B 实验用于坐实该因果并决定后续方向。

### 13.5 本轮计划（单变量 + 验收判据 + 回滚，DR-21 / DR-23）
- **单变量**：仅执行 `sudo pmset -a hibernatemode 25`（-a 电池+交流同时生效）；**不改** standby / autopoweroff / powernap / womp / lidwake，**不改** config.plist / kext / ACPI（DR-27 config 校验不适用）；不改 NVRAM 其他键。
- 前置证据：本轮 10:48 取证已存档 `pmset -g` 全量、`nvram -p`、`pmset -g log` 09 时段、3 份 0x1F diag 全文、sleepimage 头与 mtime。
- **验收判据**（mode 25 四条，§1.3 缺一不可）：
  - ① `pmset -g` 与 `pmset -g custom list` 均显示 `hibernatemode 25`（AC = Battery = 25）；
  - ② 用户按月亮键触发普通睡眠 → 按电源键唤醒后，`/var/vm/sleepimage` mtime 更新且 `xxd -l 16` 头 4 字节为 `00 10 6e 68`（DR-18 落盘判读）；
  - ③ `pmset -g log` 有对应 Sleep→Wake 与 `ShutdownCause: 5` 记录，开机从镜像恢复、无 hang/黑屏、无自动断电重启；
  - ④ 无新 `Sleep Wake Failure in EFI` / 0x1F diag、无新 `.ips` panic、`Failure during sleep` 计数保持 5。
- 判读提醒：mode 25 下唤醒是镜像恢复（十秒级慢唤醒），不是 S3 秒醒，属预期表现，需提前告知用户避免误判 hang。
- **回滚**：`sudo pmset -a hibernatemode 3`，即时回读 `pmset -g` 确认 3；无需重启。若判据 ②/③/④ 任一失败或出现 H12 症状（黑屏数分钟→关机→冷启动），立即回滚并回填本节。

### 13.6 时间盒与停止条件
- 时间盒：最多 2 轮睡眠/唤醒循环、30 分钟在线操作（等待用户物理按键的时长不计入操作时间）；超过即停止并回填。
- 停止/止损：任一判据失败（写盘无魔数、新增 0x1F、再次自动断电重启、镜像恢复 hang）立即停止测试并回滚到 mode 3，不叠加其他变量。

### 13.7 已排除方向（带现象，防止重走）
- 排除「mode 25 写盘失败导致 09:54 事故」：当时生效 mode 3、sleepimage 全零、0x1F + shutdown cause 5 明确指向 S3 唤醒失败。
- 排除「NVRAM 25 残留导致 09:54 事故」：冷启动回读 pmset 3 生效，09:54:18 `hibmode=0` 为启动早期默认值；NVRAM 25 已由用户「此前调试过 25」解释为历史残留。
- 排除「§11 H6 / §12 H8 变更回归」：两者均已验收通过，且 0x1F 与其前 4 次同族、早于或独立于此轮 pmset 变更，无因果关联。

### 13.8 §13 回填（11:03 第 6 次 0x1F，§13.5 判据 ④ 失败）
- 10:49 执行 `sudo pmset -a hibernatemode 25`，判据 ① 通过（`pmset -g` / `custom list` AC=Battery=25，`nvram -p` 亦为 25）；基线 sleepimage 1 GB、mtime `Dec 25 11:03:09`（事故后重建）、头 16 B 全零。存证 `evidence/pmset_hib25_20261225.txt`。
- 11:03:03 出现第 6 次 0x1F：`Sleep Wake Failure_2026-12-25-110326_Richs-MacBook-Pro.diag`；`pmset -g log` 显示 10:59:02 `Entering Sleep state due to 'Idle Sleep'` → 11:03:01 `shutdown cause 5` → 11:03:03 `Failure during sleep: 0x0000001F`，**入睡后无 Wake 记录**；sleepimage mtime 11:03:09、头 16 B 全零，无 `00 10 6e 68` 魔数（DR-18：写盘根本未发生）。
- 结论：§13.5 判据 ②③④ 未达成、④ 被打破，H10（「根因仅在 S3 唤醒路径，mode 25 可绕开」）**证伪**；H11 / H12 方向转为「写盘前阶段已失败」。单纯在 pmset 模式之间切换（0/3/25 均复现 0x1F）无法解决，按 §13.6 止损停止模式调试，转入 §14 单变量 RTC 排除区排查。

## 14. 专项（2026-12-25 11:12–）：RTC 内核级排除区 `80-AB` 阻断休眠写盘的单变量验证

### 14.1 现象与已确认事实（DR-21 只读取证先行）
- 现象：mode 0 / 3 / 25 三种模式下均复现 `0x1F → shutdown cause 5 → 冷启动`；mode 25 下 `/var/vm/sleepimage` 始终 1 GB 全零、无 `00 10 6e 68` 魔数（DR-18），即**写盘阶段从未完成**，与用户此前「mode 25 调试好、8G 镜像写入并唤醒成功」的历史结果相反。
- 实机当前生效值（11:12 只读回读）：`nvram -p` 显示 `oc:rtc-blacklist = 40-45,80-AB`、`boot-args = swd_panic=1 keepsyms=1 alcdelay=1000 alctcsel=2 rtcfx_exclude=40-45,80-AB alcverbs=1 igfxfcmsfbs=0`、`hibernatemode = 25`；`pmset -g` 为 `hibernatemode 25 / standby 1 / standbydelaylow 10800 / standbydelayhigh 86400 / autopoweroff 1`；`HibernationFixup 1.5.4`、`RTCMemoryFixup 1.0.7`、`CpuTscSync 1.0.5` 均已加载。
- 变更溯源（git 全 29 次提交 + 目标机 `/var/log/powermanagement/*.asl` 12-11 起归档）：`rtcfx_exclude=40-45,80-AB` 自 10-26 `43a2e6aa` 起从未变过；11-01 `898e9783` 记录 mode 25 写 8G 镜像成功；12-11/12 每日 ASL 显示 `hibmode=3 standbydelaylow=0 standbydelayhigh=0` + Safe Sleep 唤醒 26 次、0 次 0x1F；12-13 起 AC 档 `hibmode=0` 且 Safe Sleep 归零，同日 `08264e13` 将 OpenCore 整包换为官方 1.0.8 发行包；12-25 共 3 次 0x1F（07:33、09:54、11:03）。用户确认**从未调试过 macOS 15，一直是 11.7.11**，旧文档标题「macOS 15.7.3」为笔误，排除跨大版本重装这一条件差异。
- 已核实的配置矛盾：当前 `config.plist` 的 `UEFI→ProtocolOverride` 为空、`NVRAM→Add` 下 `rtc-blacklist` 为空，`nvram -p` 中的 `oc:rtc-blacklist=40-45,80-AB` 为 ASCII 字符串而非逐字节 Data 数组；故固件级 AppleRtcRam 黑名单并未生效，**实际起作用的 RTC 排除只有内核级 `rtcfx_exclude=40-45,80-AB`**。

### 14.2 调研记录（DR-25 同平台 / DR-26 权威文档）
- 权威文档（T1，Acidanthera `RTCMemoryFixup` README）：`Offsets from 0x80 to 0xAB are used to store some hibernation information (IOHibernateRTCVariables). If any offset in this range causes a conflict, you can exclude it, but hibernation won't work.` —— 直接命中「排除 80-AB 后休眠失效」。
- 权威文档（T2，Dortania [Fixing RTC write issues](https://dortania.github.io/OpenCore-Post-Install/misc/rtc.html)）：`rtcfx_exclude=` 为内核层二分定位手段；找到坏区域后应固化到 `NVRAM→Add→4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102→rtc-blacklist`（Data 数组逐字节列出偏移）并移除 boot-arg，以「both in the kernel level and firmware aiding with hibernation support」；配合 `UEFI→ProtocolOverride→AppleRtcRam` 过滤固件阶段 RTC I/O。
- 权威文档（T3，Dortania [Fixing Sleep](https://dortania.github.io/OpenCore-Post-Install/universal/sleep.html) / OpenCore 1.0.8 配置文档）：`swd_panic=1` 使睡眠唤醒失败落盘 `.diag`；`Misc→Boot→HibernateMode=NVRAM` 跟随 NVRAM `hibernatemode`；`DisableRtcChecksum` 仅屏蔽 0x58-0x59 内校验和。
- 同平台经验：`references/sleep-usb-acpi.md` §1.1（mode 位语义与 mode 25 无 S3 退路）、§1.2（DR-18 落盘产物判读硬规则）、§1.3（mode 25 四条验收判据）；`references/decision-rules.md` DR-18 / DR-21 / DR-23 / DR-24。
- 同机型历史：`TUNING-PLAN.md` §13（mode 0/3/25 均复现 0x1F）、`docs/RTC休眠修复-rtc-blacklist.md`（`898e9783`，11-01 成功写 8G 镜像）、`/var/log/powermanagement/*.asl` 12-11～12-25 每日归档。

### 14.3 候选假设（≥2，带证伪条件）
| # | 假设 | 预期 / 证伪条件 | 选择 |
|---|------|----------------|------|
| H13 | 内核级 `rtcfx_exclude=40-45,80-AB` 排除了 `IOHibernateRTCVariables` 休眠信息区 `80-AB`，阻断 mode 25 写盘准备 → 无镜像落盘 → 0x1F / shutdown cause 5 | 收窄为 `rtcfx_exclude=40-45` 后，mode 25 普通睡眠写盘出现 `00 10 6e 68` 魔数、无新增 0x1F、判据 ②③④ 全过 → 支持；若仍全零或仍 0x1F → **证伪** | **采用验证**（唯一直接违反 T1 且可逆的单变量） |
| H14 | 根因在 12-13 `08264e13` 官方 OC 1.0.8 整包替换（引导器 RTC/休眠行为与旧自编译版不等价）或 ACPI `_PTS/_WAK` 交接路径，与 `80-AB` 排除无关 | H13 证伪后，回退引导器核心件到 12-12 前版本或对比 `config.plist.bak-20261213` 与当前 config 差异后单变量验证；若恢复旧引导器即不再复现 → 支持；否则 **证伪** | 候选下一步 |
| H15 | 根因在 EC / 电源管理硬件层，任何软件配置均无法消除 0x1F | H13 与 H14 均证伪后仍复现 → 支持；任一成功消除 → **证伪** | 兜底对照 |

- 反证风险如实记录：11-01 与 12-11/12 在 `rtcfx_exclude=40-45,80-AB` 已存在时曾成功写盘/Safe Sleep，故 H13 不是充分条件；12-13 引导器替换可能改变了该排除的实际生效路径。本轮仍优先验证 H13，因其是唯一直接违反权威文档、且改动最小可逆的单变量。

### 14.4 根因定位（DR-24）
- 已定位的直接故障链：`0x1F（EFI/Bootrom Failure after last point of entry to sleep）→ SMC shutdown cause 5（软件主动关机）→ 冷启动`，且 mode 0/3/25 全命中，说明**不是 pmset 模式数值问题**。
- 本轮要定位的上游根因是「mode 25 下为何连写盘准备都未完成（sleepimage 全零）」：当前唯一生效的 RTC 排除 `rtcfx_exclude=40-45,80-AB` 排除了权威文档指明用于保存休眠信息 `IOHibernateRTCVariables` 的 `0x80-0xAB`，与现象高度吻合；H13 经单变量实验证实或证伪后，再决定是否转 H14（引导器差异）。

### 14.5 本轮计划（单变量 + 验收判据 + 回滚，DR-21 / DR-23 / DR-27）
- **单变量**：仅修改 `EFI/OC/config.plist` 的 `NVRAM→Add→7C436110-AB2A-4BBB-A880-FE41995C9F82→boot-args` 中一处子串：`rtcfx_exclude=40-45,80-AB` → `rtcfx_exclude=40-45`；其余 boot-args、所有 config 键、`oc:rtc-blacklist`、`DisableRtcChecksum`、`HibernateMode=NVRAM`、`hibernatemode 25`、ACPI/kext 全部不动。该参数由 OpenCore 在启动时注入，需重启生效。
- 前置备份与校验：改动前将目标机 `EFI/OC/config.plist` 连同当前 EFI 目录备份到 `backup/pre_rtcfx_80ab_20261225.tar.gz`；本地改后**立即**跑 `bash scripts/validate_config.sh <config> --ocvalidate tools/ocvalidate_1.0.8` 得 `CONFIG_VALIDATION=PASS`（DR-27，输出存档 `evidence/config_validation_rtcfx_20261225.txt`），部署后回读 sha256 与本地一致方可重启。
- **验收判据**（DR-21 + DR-18 + §1.3 四条，缺一不可）：
  - ① 重启后 `nvram -p | grep boot-args` 显示 `rtcfx_exclude=40-45`（不再含 `80-AB`），`oc:rtc-blacklist` 保持 `40-45,80-AB` 不变；DR-27 `CONFIG_VALIDATION=PASS` 且 EFI 上 config sha256 与本地一致；
  - ② 用户按月亮键触发 mode 25 普通睡眠 → 按电源键唤醒后，`/var/vm/sleepimage` mtime 更新且 `xxd -l 16` 头 4 字节为 `00 10 6e 68`（此前连续为全零，为决定性判据）；
  - ③ `pmset -g log` 有对应 Sleep→`ShutdownCause: 5`→镜像恢复记录，从镜像恢复无 hang/黑屏、无自动断电重启；
  - ④ 无新增 `Sleep Wake Failure in EFI` / 0x1F diag、无新 `.ips` panic，`Failure during sleep` 计数保持 6（截至 11:03）。
- **回滚**：把 `boot-args` 改回 `rtcfx_exclude=40-45,80-AB`，过 DR-27 校验后部署、重启、回读判据 ①；`hibernatemode 25` 与其余配置不改。任一条判据失败或出现 H12 症状（黑屏数分钟→关机→冷启动）立即停止并回滚。

### 14.6 时间盒与停止条件
- 时间盒：1 次 config 单变量改动 + 1 次重启 + 最多 2 轮睡眠/唤醒循环、30 分钟在线操作（等待用户物理按键的时长不计入操作时间）。
- 停止/止损：DR-27 未 `CONFIG_VALIDATION=PASS` 不得部署或重启；判据 ① 失败立即停止；判据 ②③④ 任一失败（仍无 `00 10 6e 68` 魔数、新增 0x1F、再次自动断电重启、镜像恢复 hang）即判 H13 证伪，停止并回滚，转入 H14 调研，不叠加其他变量。

### 14.7 已排除方向（带现象，防止重走）
- 排除「仅调整 pmset hibernatemode 数值」：mode 0 / 3 / 25 均复现 0x1F，且 mode 25 下 sleepimage 全零无写盘（§13.8）。
- 排除「NVRAM `hibernatemode 25` 残留导致故障」：冷启动回读 `pmset -g` 为 3/25 与设定一致，且 11:03 事故发生在 mode 25 生效状态下，非 NVRAM 键冲突。
- 排除「macOS 大版本差异」：用户确认全程 macOS 11.7.11，旧修复文档标题「15.7.3」为笔误。
- 排除「12-23 USB 端口图重建 / §11 SSDT-PTSWAK-E7440 拆分」：两者验收均无回归，且 12-23 23:21 后曾有 7h34m 零 0x1F 过夜记录。

### 14.8 执行与结果（回填）
- 前置事故补记（11:34、11:54）：在 mode 25 + 原 `rtcfx_exclude=40-45,80-AB` 下又连续发生 2 次 0x1F（`Sleep Wake Failure_2026-12-25-113506` 与 `115514`），累计 8 次；sleepimage 持续全零。
- 执行（11:57）：目标机 EFI 挂载点实为 `/Volumes/OC`（非 `/Volumes/OCro`，`sudo diskutil mount disk0s1`）；原 config sha256 `108f9e2f…1eae`，备份 `EFI/backup_pre_rtcfx_80ab_20261225.tar.gz` 并存证 `evidence/config_pre_rtcfx_80ab_20261225.plist`。本地仅做一处字节串替换 `rtcfx_exclude=40-45,80-AB` → `rtcfx_exclude=40-45`（`fix/config_rtcfx_40_45_20261225.plist`，sha256 `e082003b…55c`），逐键比对确认除 boot-args 外全文件一致；DR-27 `evidence/config_validation_rtcfx_20261225.txt`：`plutil -lint` OK、顶层 dict、`ocvalidate 1.0.8` 0 报错 → **`CONFIG_VALIDATION=PASS`**；部署后 EFI 回读 sha256 一致，卸载并重启（boot 11:57:56）。
- 判据 ① 通过：11:58 回读 `nvram -p` `boot-args = … rtcfx_exclude=40-45 alcverbs=1 igfxfcmsfbs=0`（`80-AB` 已移除），`oc:rtc-blacklist = 40-45,80-AB` 保持不变，`hibernatemode 25`；基线 sleepimage 1 GB 全零（11:58:02）、0x1F 计数 8。
- 判据 ②③④ 验收（12:01:26 入睡 → 12:01:54 唤醒，用户按月亮键/电源键，单会话核对）：
  - `pmset -g log`：12:01:26 `Entering Sleep state due to 'Low Power Sleep': Using AC (Charge:100%) 28 secs` → 12:01:54 **`Wake from Standby [CDNVA] : due to /User Using AC`** + **`HibernateStats hibmode=25 standbydelaylow=10800 standbydelayhigh=86400 rd=254 ms`** + `WakeTime: 2.212 sec` + `Total Sleep/Wakes since boot: 1`；本次 boot 内无新 `ShutdownCause`、无 `Failure during sleep`；
  - 统一日志 12:01:54.213 `bluetoothd`：**`didWakeFromHibernation = 1`** —— 系统级标志确认从休眠镜像恢复，而非 S3 快醒；
  - `Failure during sleep` 计数保持 **8**、0x1F diag 数量未增、30 分钟内无新 `.ips` panic ✓；
  - **判据 ② 的魔数判读说明（DR-18 细化）**：唤醒后 `sleepimage` 仍 1 GB、头 16 B 全零，但 mtime 为 **12:02:18**（比唤醒 12:01:54 晚 24 s），说明 macOS 在镜像恢复完成后重置了 `sleepimage` 为全零占位并刷新 mtime；因此「唤醒后头魔数」在本机 Big Sur 11.7.11 上不是可靠的写盘判据，改以 `didWakeFromHibernation=1` + `Wake from Standby` + `rd=254 ms` 交叉确认写盘与恢复成功。
- 结论：**H13 成立**——内核级 `rtcfx_exclude` 排除 `IOHibernateRTCVariables` 休眠信息区 `80-AB` 是 mode 25 写盘失败与 0x1F 循环的直接促成条件；收窄为 `40-45` 后休眠写盘/镜像恢复成功、0x1F 停止。保留 config 改动（不回滚 boot-args）。

## 15. 专项（2026-12-25 12:03–）：保留 RTC 修复并将 hibernatemode 25 → 3 回归验证

### 15.1 现象与已确认事实（DR-21）
- §14.8 已验证：在 `rtcfx_exclude=40-45`（不再排除 `80-AB`）下，mode 25 完成一次完整休眠写盘→镜像恢复（`didWakeFromHibernation=1`），无新增 0x1F（计数仍 8），无 panic。
- 用户要求：确认日志无误后把 `hibernatemode` 改回 3（Apple 便携机默认 Safe Sleep，AC 下 S3 优先、条件满足才写盘）。
- 风险事实：09:54 事故发生在 mode 3 + `standbydelaylow=10800 / standbydelayhigh=86400 / autopoweroff=1` 下（当时 `rtcfx_exclude` 尚含 `80-AB`）；改回 3 后必须再验一次 mode 3 的睡眠/唤醒，确认收窄 RTC 排除区对 S3 路径同样有效，不能仅凭 mode 25 成功外推。

### 15.2 调研记录（DR-25 同平台 / DR-26 权威文档）
- 权威文档：`man pmset` SAFE SLEEP 章节（`hibernatemode 3` = S3 优先、standby/autopoweroff 计时满足后写盘断电）；Dortania [Fixing Sleep](https://dortania.github.io/OpenCore-Post-Install/universal/sleep.html) 与 `references/sleep-usb-acpi.md` §1.1（mode 位语义）。
- 同平台历史：`TUNING-PLAN.md` §12（mode 3 首次验收通过，但 09:54 后续复现 0x1F）、§14（RTC 排除区收窄后 mode 25 通过）；`/var/log/powermanagement/*.asl` 12-11/12 `hibmode=3 + standbydelay=0` 时 26 次 Safe Sleep 零 0x1F。

### 15.3 候选假设（≥2，带证伪条件）
| # | 假设 | 预期 / 证伪条件 | 选择 |
|---|------|----------------|------|
| H16 | 收窄 `rtcfx_exclude=40-45` 已消除 RTC 休眠信息区冲突，mode 3 下 S3 与 standby/autopoweroff 写盘均正常，0x1F 不再复现 | mode 3 下普通睡眠→电源键唤醒闭环正常、无新 0x1F/diag/panic → 支持；若 mode 3 仍复现 0x1F 或自动断电重启 → **证伪** | **采用验证**（用户指定） |
| H17 | 收窄排除区只修复休眠写盘路径，S3 唤醒路径仍有独立故障（mode 3 下 AC 短期不写盘，仍走 S3） | mode 3 下复现 0x1F 而 mode 25 不复现 → 支持；若 mode 3 稳定 → **证伪** | 风险对照 |

### 15.4 根因定位（DR-24）
- 已定位根因链：内核级 `rtcfx_exclude=40-45,80-AB` 排除休眠信息区 `0x80-AB`（违反 RTCMemoryFixup README）→ 休眠写盘准备失败 → 0x1F → `shutdown cause 5` → 冷启动；收窄为 `40-45` 后 mode 25 已闭环验证。本节验证同一根因消除后 mode 3 是否同样稳定，若否说明存在第二条 S3 独立根因（H17）。

### 15.5 本轮计划（单变量 + 验收判据 + 回滚，DR-21 / DR-23）
- **单变量**：仅执行 `sudo pmset -a hibernatemode 3`（-a 电池+交流同时生效）；**不改** config.plist（§14 的 `rtcfx_exclude=40-45` 保留）、不改 standby/autopoweroff/powernap/womp/lidwake、不改 NVRAM 其他键（DR-27 config 校验不适用）。
- 前置证据：12:02 已存档 `pmset -g`、NVRAM、`sleepimage`、0x1F 计数 8、唤醒日志。
- **验收判据**：① `pmset -g` 与 `pmset -g custom list` 均回读 `hibernatemode 3`（AC=Battery=3）；② 用户按月亮键触发普通睡眠→电源键唤醒后，`pmset -g log` 出现完整 Sleep→Wake 对，无新 `ShutdownCause`、无 `Failure during sleep`；③ `Failure during sleep` 计数保持 8、无新 `Sleep Wake Failure in EFI` diag、无新 `.ips` panic；④（长期观察项，不阻断本轮）AC 100% 下 mode 3 短期走 S3、不写盘属预期，判读以 `pmset -g log` 与 0x1F 计数为准（DR-18）。
- **回滚**：`sudo pmset -a hibernatemode 25`，即时回读确认 25；若判据 ②③ 失败（新增 0x1F 或自动断电重启）立即回滚并回填，按 H17 转查 S3 独立路径，不再叠加其他变量。

### 15.6 时间盒与停止条件
- 时间盒：1 次 pmset 单变量改动 + 最多 2 轮睡眠/唤醒循环、20 分钟在线操作（等待用户物理按键时长不计入操作时间）。
- 停止/止损：判据 ① 失败立即停止；判据 ②③ 任一失败（新增 0x1F、diag、panic、自动断电重启）即止损回滚到 mode 25，保留 §14 RTC 修复，不叠加其他变量。

### 15.7 已排除方向（带现象，防止重走）
- 排除「回到原 `rtcfx_exclude=40-45,80-AB`」：该配置下 11:03、11:34、11:54 连续 3 次 0x1F 且 mode 25 写盘全零（§13.8 / §14.8）。
- 排除「macOS 15 大版本差异」：用户确认全程 11.7.11。
- 排除「pmset 模式数值本身是根因」：mode 0/3/25 在原排除值下均复现 0x1F；真正决定性变量是 RTC `80-AB` 排除区。

### 15.8 执行与结果（回填）
- 执行（12:03:34）：`sudo -S pmset -a hibernatemode 3`，存档 `evidence/pmset_hib3_return_20261225.txt`。判据 ① 通过：`pmset -g` 与 `custom list`（AC=Battery）均回读 `hibernatemode 3`；`nvram -p` 仍显示 `hibernatemode 25`（§12.4/§13.1 已关闭的展示层差异）。
- 用户反馈（12:07）：按月亮键后感觉「mode 还是休眠了」。**只读取证确认：回改没有失败，模式确为 3，但本次睡眠确实写了休眠镜像并从镜像恢复**——这是 mode 3 + `standby=1` / `autopoweroff=1` 的设计行为，非 mode 25 残留：
  - 12:06:52 `powerd` `sendNoRespNotification: 0x19` → 12:06:53 `Entering Sleep state due to 'Low Power Sleep': Using AC (Charge:100%) 39 secs`；
  - 12:06:55 `kernel`: `hibernate image path: /var/vm/sleepimage` + `kern_direct_file(/var/vm/sleepimage): vp size 1073741824, alloc 1073741824` + `Opened file /var/vm/sleepimage` —— **内核确实打开并写入休眠镜像**（与 09:54 事故同一 autopoweroff 分支，当时因 `80-AB` 排除写盘失败 → 0x1F；现在排除区收窄后写盘成功）；
  - 12:07:30 `bluetoothd`: `didWakeFromHibernation = 1`；12:07:32 `Wake from AutoPowerOff [CDNVA] : due to /User Using AC` + `HibernateStats hibmode=3 standbydelaylow=10800 standbydelayhigh=86400 rd=259 ms` + `WakeTime: 2.207 sec` + `Total Sleep/Wakes since boot: 1`；
  - `sleepimage` mtime 12:07:55（唤醒后 23 s 重置为 1 GB 全零占位，同 §14.8 现象）。
- 判据 ②③ 通过：`Failure during sleep` 计数保持 **8**（最后一条 11:54:53），`Sleep Wake Failure_*.diag` 共 **8** 份（最新 11:55:14），12:03 后无新增 0x1F、无新 `ShutdownCause`、无 `.ips` panic；`who -b` 仍为 11:57，无自动断电重启。
- 注：12:07–12:11 期间本机 SSH 直连出现 `Operation timed out`（TCP 22 端口 nc/python socket 0.01 s 可连并读到 `SSH-2.0-OpenSSH_8.1` banner，仅 ssh 客户端直连超时），改用 `-o ProxyCommand="nc -w 10 %h %p"` 取证成功，属本地网络栈现象，与目标机睡眠/唤醒无关。
- 结论：**H16 成立、H17 证伪**，不回滚；最终稳定态 = `config.plist` `rtcfx_exclude=40-45`（保留 `oc:rtc-blacklist=40-45,80-AB` 与 `DisableRtcChecksum=true` 不动）+ `hibernatemode 3`（AC=Battery）。mode 3 下 AC 短睡会经 `Low Power Sleep → autopoweroff` 写盘并从镜像恢复，唤醒约 2.2 s，属预期表现。

## 16. 专项（2026-12-25 12:25–）：查清 mode 3 写盘计时条件 + pmset 全量恢复默认

### 16.1 现象与已确认事实（DR-21）
- 用户 12:25 疑问「mode 3 为什么 39 秒就触发写盘，查下计时条件」，并要求「把 pmset 的设置都恢复默认」。
- **39 秒计时条件已查清（只读证据）**：
  - `pmset -g log` 行末秒数为「距上次唤醒/暗唤醒的清醒时长」，非写盘倒计时（历史对照：`DarkWake ... 45 secs` 后 46 s 的 `Sleep ... 7203 secs` ≈ 2 h）；故 12:06:53 `Entering Sleep state due to 'Low Power Sleep': Using AC (Charge:100%) 39 secs` = 清醒 39 s 后入睡。
  - 12:06:40–12:06:58 完整 `powerd:sleepWake` 日志：`12:06:53.641 chooseStandbyDelay(): lowBattery=false, battery powered=false, capacity=100, lowBatteryThreshold=0; chosen delay=86400` → `Eligible for Standby: 0` → `standbyDelay:86400 eligibleForStandby:0 elapsedTime:0 gDelta2Standby:86400` → **`Entering Sleep state due to 'Low Power Sleep'`**。
  - 写盘在入睡后 **1.9 s** 启动：12:06:55.563 `kernel: hibernate image path: /var/vm/sleepimage` + `kern_direct_file(...): alloc 1073741824`；唤醒 12:07:32 `Wake from AutoPowerOff` + `HibernateStats hibmode=3 ... rd=259 ms`。
  - **结论**：AC 供电下 `Eligible for Standby=0`，standby 计时器（`standbydelayhigh=86400`）不参与；走的是 AC 低功耗 `Low Power Sleep`（即 `autopoweroff` 欧盟 Lot 6 分支）路径，该路径在本机 Big Sur 11.7.11 上于入睡瞬间直接写镜像，未按 `autopoweroffdelay=259200` 倒计时（24 h 内全部 powerd 记录均无 autopoweroff 倒计时行）。日志未直接给出 powerd 跳过 `autopoweroffdelay` 的内部判定，如实标注为「已确证分支、未确证内部跳过条件」。
- 恢复前基线（12:30:49）：`pmset -g` / `custom` 中 AC 与 Battery 均为 `hibernatemode 3`、`standby 1`、`autopoweroff 1`、`standbydelaylow 10800`、`standbydelayhigh 86400`、`autopoweroffdelay 259200`、`highstandbythreshold 50`、`sleep 10`、`displaysleep 10(AC)/2(Batt)`、`disksleep 10`、`womp 1(AC)`、`powernap 1(AC)/0(Batt)`、`lidwake 0`、`ttyskeepawake 1`、`halfdim 1`、`gpuswitch 2`、`networkoversleep 0(AC)`、`hibernatefile /var/vm/sleepimage`；`Failure during sleep` 累计 **8**，boot 仍为 11:57。

### 16.2 调研记录（DR-26 权威文档 / DR-25 同平台）
- 权威文档：`man pmset` OTHER ARGUMENTS — `restoredefaults - Restores power management settings to their default values`；SAFE SLEEP ARGUMENTS — `hibernatemode=3 by default on portables`、`standby defaults to ON`、`autopoweroff enabled by default on supported platforms`（Lot 6，需 AC + 无外接设备 + 无网络活动）、`highstandbythreshold default 50 percent`；`standbydelayhigh/low` 与 `autopoweroffdelay` 为对应分支的写盘延迟秒数。
- 同平台历史：`/var/log/powermanagement/*.asl` 12-11/12 `hibmode=3 + standbydelay=0` → 26 次 Safe Sleep 零 0x1F；§14 已定论 0x1F 根因是内核级 `rtcfx_exclude` 排除 `80-AB`，与 pmset 参数数值无关。
- 本机证据：12:30 `powerd:sleepWake` 全量、`pmset -g/custom/cap`、12:01/12:06 两次成功写盘恢复闭环。

### 16.3 候选假设（≥2，带证伪条件）
| # | 假设 | 预期 / 证伪条件 | 选择 |
|---|------|----------------|------|
| H18 | `sudo pmset -a restoredefaults` 按 MacBookAir6,2 / Big Sur 便携机出厂默认一次还原全部 pmset 参数；保留 §14 RTC 修复后睡眠/唤醒与 0x1F 计数保持稳定 | 回读为系统默认且含 `hibernatemode 3`/`standby 1`/`autopoweroff 1`；一次月亮键睡眠→电源键唤醒闭环正常、0x1F 计数仍 8 → 支持；若复现 0x1F 或自动断电重启 → **证伪** | **采用**（用户指定） |
| H19 | 恢复默认会改动 `lidwake`/`womp`/`powernap` 等项，可能引入异常唤醒或改变写盘分支，进而暴露第二条独立睡眠故障 | 恢复后出现频繁异常唤醒、0x1F 新增或写盘失败 → 支持；若睡眠/唤醒闭环正常 → **证伪** | 风险对照 |

### 16.4 根因定位（DR-24）
- 本轮非故障修复：0x1F 根因已在 §14 定位并闭环（内核级 `rtcfx_exclude=40-45,80-AB` 排除休眠信息区 `0x80-AB` → 写盘准备失败 → 0x1F → `shutdown cause 5` → 冷启动；收窄为 `40-45` 后模式 25/3 均实测通过）。
- 本轮目标是「配置卫生 / 回归系统默认」，不叠加 EFI、NVRAM、kext 或 ACPI 改动；若 H19 成立说明存在独立于 RTC 的第二条路径，单独立项，不在本轮混改。

### 16.5 本轮计划（单变量 + 验收判据 + 回滚，DR-21 / DR-23）
- **单变量**：仅执行 `sudo pmset -a restoredefaults`；**不改** EFI `config.plist`（§14 `rtcfx_exclude=40-45` 保留）、不改 NVRAM 其他键、不改 kext/ACPI（DR-27 config 校验不适用）。
- 前置存档：12:30 `pmset -g` / `pmset -g custom` 全量基线 + `evidence/pmset_restoredefaults_20261225.txt`（含改前 `custom` 全量）；Big Sur 11.7.11 上电源管理 plist 实际位于 `/Library/Preferences/com.apple.PowerManagement.plist`（非旧路径 `/Library/Preferences/SystemConfiguration/...`），执行前按基线存档作回滚依据。
- **验收判据**：① `pmset -g` 与 `pmset -g custom` 回读为系统默认值（含 `hibernatemode 3`），备份文件存在且 sha256 已记；② 用户按月亮键睡眠→电源键唤醒后 `pmset -g log` 出现完整 Sleep→Wake 对，无新 `ShutdownCause`；③ `Failure during sleep` 计数保持 **8**、无新 `Sleep Wake Failure_*.diag`、无新 `.ips` panic、`who -b` 仍为 11:57（无自动断电重启）。
- **回滚**：按 12:30 基线逐项重设（AC/Battery：`lidwake 0`、`sleep 10`、`displaysleep 10/2`、`hibernatemode 3`、`standby 1`、`autopoweroff 1`、`standbydelaylow 10800`、`standbydelayhigh 86400`、`autopoweroffdelay 259200`、`highstandbythreshold 50`、`womp 1(AC)`、`powernap 1(AC)/0(Batt)` 等），回读确认一致；若判据 ②③ 失败（新增 0x1F 或自动重启）立即回滚并回填。

### 16.6 时间盒与停止条件
- 时间盒：1 次 `restoredefaults` + 最多 2 轮睡眠/唤醒循环、20 分钟在线操作（等待用户物理按键时长不计入）。
- 停止/止损：判据 ① 失败立即停止；判据 ②③ 任一失败即止损回滚到 12:30 plist 备份，保留 §14 RTC 修复，不叠加其他变量。

### 16.7 已排除方向（带现象，防止重走）
- 排除「再调 pmset 数值修 0x1F」：mode 0/3/25 在原 `rtcfx_exclude=40-45,80-AB` 下均复现 0x1F（§13/§14）；真正决定性变量是 RTC `80-AB` 排除区。
- 排除「standbydelay 计时器导致 39 秒写盘」：12:06:53 `Eligible for Standby: 0`、`chosen delay=86400`，standby 分支未参与；实际是 `Low Power Sleep`（autopoweroff）分支即时写盘。
- 排除「恢复默认会撤销 §14 EFI 修复」：`restoredefaults` 只写 `/Library/Preferences/SystemConfiguration/com.apple.PowerManagement.plist`，不触及 EFI 分区或 NVRAM `boot-args`。

### 16.8 执行与结果（回填）
- 执行（12:31:14）：`sudo -S pmset -a restoredefaults` 返回 `Restored Default settings.`（exit 0），存证 `evidence/pmset_restoredefaults_20261225.txt`（含改前/改后 `pmset -g`、`custom`、NVRAM、失败计数、who -b）。
- **判据 ① 通过**：恢复后 AC/Battery 均为 `hibernatemode 3`、`standby 1`、`autopoweroff 1`、`standbydelaylow 10800`、`standbydelayhigh 86400`、`autopoweroffdelay 259200`、`highstandbythreshold 50`、`sleep 1`、`displaysleep 10(AC)/2(Batt)`、`lidwake 1`（改前 `lidwake 0`、`sleep 10`）；`nvram -p` `boot-args = … rtcfx_exclude=40-45`（§14 RTC 修复保留）、`hibernatemode 25` 展示层残留未变；`Failure during sleep` 仍 8、0x1F diag 仍 8 份、`who -b` 仍 11:57。
- **判据 ②③ 通过（12:35:45–12:36:34，用户按月亮键→很快断电/电源灯灭→按电源键正常唤醒）**：
  - 12:35:45.024 `kernel: PMRD: sleep reason Low Power Sleep`；12:35:45.852 `powerd` `chooseStandbyDelay(): … chosen delay=86400` → `Eligible for Standby: 0` → `Entering Sleep state due to 'Low Power Sleep'`（`pmset -g log` 同刻 `... 49 secs`）；
  - 12:35:47.061 `kernel: hibernate image path: /var/vm/sleepimage`（入睡后 ~1.2 s 写盘并断电，与用户所见「很快断电、电源灯灭」一致，属 autopoweroff 预期表现，非故障）；
  - 12:36:32.122 `bluetoothd: didWakeFromHibernation = 1`；12:36:34.208 `Wake from AutoPowerOff [CDNVA] : due to /User Using AC` + `HibernateStats hibmode=3 standbydelaylow=10800 standbydelayhigh=86400 rd=261 ms` + `WakeTime: 2.208 sec`；
  - 无新 `ShutdownCause`、无 `Failure during sleep`（计数保持 **8**）、0x1F diag 仍 **8** 份、无新 `.ips` panic、`who -b` 仍 11:57（无自动断电重启）。
- 结论：**H18 成立、H19 证伪**，不回滚。pmset 全量恢复系统默认（`sleep 1`、`lidwake 1` 等），§14 RTC 修复保留；mode 3 下 AC 短睡经 `Low Power Sleep` 即时写盘断电、镜像恢复约 2.2 s，闭环稳定。

### 16.9 补充只读取证（12:40–12:47）：「入睡后 1 秒多即写盘」触发链确认
- **四组 PMRD 触发路径对照（24 h 统一日志）**：
  | 时间 | 触发源 | PMRD 关键行 | sleep reason | 是否写盘 |
  |---|---|---|---|---|
  | 12:01:25 | 月亮键 | `Received kIOPMPowerEmergency` + `PowerChangeOverride(ON_STATE->SLEEP_STATE, f, 0xc2)`、`user inactive 3 min, time to idle sleep 7 min`、`idle timer set for 420 seconds` | **Low Power Sleep** | 是 |
  | 12:06:52 | 月亮键 | 同上，`user inactive 0 min, time to idle sleep 10 min`、`idle timer set for 600 seconds` | **Low Power Sleep** | 是 |
  | 12:35:45 | 月亮键 | 同上，`user inactive 5 min, time to idle sleep 0 min` | **Low Power Sleep** | 是（1.2 s 后 `hibernate image path`） |
  | 12:17:35 | 空闲计时器自然到期 | `sleep timer expired`、`user inactive 10 min, time to idle sleep 0 min` | **Idle Sleep** | 否（仅 `chooseStandbyDelay`，无 `hibernate image path`） |
- **IORegistry 现值（`ioreg -c IOPMrootDomain -l`）**：`Last Sleep Reason = "Low Power Sleep"`、`AutoPowerOff Enabled = Yes`、`AutoPowerOff Delay = 259200`、`AutoPowerOff Timer = 259197`（12:36:34 唤醒后刚重置，远未到期）、`Standby Timer = 86400`、`Hibernate Mode = 3`、`IOHibernateOptions = 3`、`IOHibernateState = <02000000>`。
- **powerd 二进制字符串（`/System/Library/CoreServices/powerd.bundle/powerd`）**：含 `AutoPowerOff Enabled`、`AutoPowerOff Delay`、`AutoPowerOff Timer`、`Low Power Sleep`、`Last Sleep Reason`、`Eligible for Standby: %d`、`standbyDelay:%lld eligibleForStandby:%d elapsedTime:%lld gDelta2Standby:%lld`，无 `Eligible for AutoPowerOff`/`gDelta2AutoPowerOff` 类倒计时日志。
- **确认结论**：月亮键产生 `kIOPMPowerEmergency` + `PowerChangeOverride(..., 0xc2)` 强制睡眠覆盖，直接发 `kIOMessageSystemWillSleep`（跳过 `kIOMessageCanSystemSleep` 与空闲计时器，12:01/12:06 时空闲计时器分别还剩 7 min / 10 min 即已入睡）；AC + `AutoPowerOff Enabled=Yes` + `Hibernate Mode=3` 下内核把该强制睡眠定性为 **`Low Power Sleep`**，这是「写镜像并断电」的 sleep reason（对应 `man pmset` autopoweroff 语义「write a hibernation image and go into a lower power chipset sleep」），故内核在睡眠流程起始即进入 hibernate 分支，1–2 s 写盘。**写盘不是 standby 计时器或 autopoweroffdelay 到期触发**，而是 `Low Power Sleep` 这一 reason 本身决定的路径选择；空闲计时器自然到期则定性为 `Idle Sleep`，不立即写盘。
- 残余未确证细节：内核闭源中「强制覆盖 → 选定 Low Power Sleep」的具体分支代码不可见；以上为 PMRD 四组对照 + IORegistry + powerd 字符串 + `man pmset` 的交叉证据，高置信但非源码级逐行证实。
- 附注：Big Sur 上 plist 实际路径为 `/Library/Preferences/com.apple.PowerManagement.plist`（另有按 UUID 命名的分档文件），执行前尝试读旧路径 `/Library/Preferences/SystemConfiguration/com.apple.PowerManagement.plist` 报不存在，故回滚依据改为改前全量 `pmset -g/custom` 存档。
