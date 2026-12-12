# RTC 睡眠唤醒修复记录

平台：Dell Latitude E7440 / i5-4310U / macOS 11.7.11（Big Sur）

## 结论

睡眠唤醒失败已修复，根因是 RTC 芯片存在固定不可写区域，导致唤醒时 EFI 层校验失败。

| 项目 | 结果 |
| --- | --- |
| 坏区位置 | RTC 偏移 `0x40-0x45`、`0x80-0xAB` |
| 固化方式 | NVRAM `oc:rtc-blacklist`，持久保存 |
| 辅助措施 | boot-args `rtcfx_exclude` + `DisableRtcChecksum` |
| 实测 | S3 睡眠唤醒成功；断电休眠（hibernatemode 25）合盖触发、唤醒后从镜像恢复，均正常 |

## 问题现象

合盖或手动睡眠后，唤醒时出现 `Sleep Wake failure in EFI`：

```text
Sleep Wake failure in EFI
Failure code: 0x00000000 0x0000001f
Process: swd
```

关键判断：**这是 EFI / ACPI 层的唤醒失败，不是内核 panic**。进程 `swd` 是 OpenCore 内置的睡眠唤醒看门狗，它在唤醒后检查系统是否正常恢复，超时即判定失败并写入报告。

## 排查过程

### 第一步：排除显性配置缺失

`SSDT-HPET_RTC_TIMR-fix` 已屏蔽并重建原生 RTC 设备，`DisableRtcChecksum` 也已开启，但唤醒仍然失败。

结论：仅靠跳过 checksum 校验，不足以覆盖真实存在的坏区。checksum 失败只是症状之一，真正的问题是某些 RTC 偏移写入后读回不一致。

### 第二步：用 RTCMemoryFixup 二分定位

`RTCMemoryFixup` 的作用是拦截对指定 RTC 偏移范围的访问，让这些访问「看起来成功」但不真正落到硬件。

方法：把 `rtcfx_exclude` 设成一个较大的范围，确认睡眠恢复后逐步缩小，直到定位到最小坏区集合。本机结果为 `0x40-0x45`、`0x80-0xAB`。

### 第三步：固化到 NVRAM

`rtcfx_exclude` 是 boot-args，每次启动由 `config.plist` 覆盖写入。为了让坏区信息在引导早期就生效，同时写入 NVRAM：

```bash
sudo nvram oc:rtc-blacklist=40-45,80-AB
```

`oc:` 是 OpenCore 保留前缀，OpenCore 不会清理这类变量，因此可以跨重启持久保存。

## 最终配置

三项缺一不可：

| 层级 | 项 | 值 | 作用 |
| --- | --- | --- | --- |
| NVRAM | `oc:rtc-blacklist` | `40-45,80-AB` | 引导早期即规避坏区 |
| boot-args | `rtcfx_exclude` | `40-45,80-AB` | 与上者同区域，双保险 |
| Kernel → Quirks | `DisableRtcChecksum` | true | 跳过 RTC checksum 校验 |

`oc:rtc-blacklist` 与 `rtcfx_exclude` 覆盖同一区域并非冗余失误：前者由 OpenCore 在引导阶段读取，后者经 boot-args 传递给 kext，生效时机不同。只保留其一时，在部分唤醒路径上仍会失败。

## 验证方法

三步交叉确认，不要只看其中一项：

1. **回读 NVRAM**：`nvram oc:rtc-blacklist`，应输出 `40-45,80-AB`
2. **回读 boot-args**：`nvram boot-args`，应包含 `rtcfx_exclude=40-45,80-AB`
3. **实际睡眠测试**：触发睡眠后唤醒，检查 `pmset -g log | grep -i "Sleep\|Wake"` 中的计数是否递增，且无新的 `Sleep Wake Failure` 诊断报告

`hibernatemode` 的取值会影响测试路径，测 S3 必须用 3 或 1：

| 模式 | 行为 |
| --- | --- |
| 0 | 仅睡眠，不写镜像 |
| 3 | S3，内存保持供电，唤醒快 |
| 25 | 断电休眠，写完整镜像后断电，唤醒从镜像恢复 |

用 `pmset sleepnow` 在 `hibernatemode 25` 下不会真正进入 S3，测 S3 前需先切回 3。

## 注意事项

1. **不要删除这三项配置中的任何一项**，删掉后睡眠唤醒会重新失败。
2. **换主板或刷 BIOS 后需重新二分**，坏区位置属于个体硬件特征，不保证通用。
3. **唤醒时的花屏进度条是正常现象**：从休眠镜像恢复内存后显卡需要重新初始化，进度条走完即恢复正常。
4. `hibernatemode` 当前为 **3**。断电休眠（25）已验证可用，需要合盖带走时再切换。

## 历史误判更正

早期文档曾记录「在 `Kernel → Quirks` 新增 `RtcPower=1` / `RtcStop=1` / `ProvideRtcTime=1` 解决问题」。

核对后的事实：

- 这三项在 `config.plist` 中实际始终为 `false`，从未被写入为 1，该记录不成立。
- OpenCore 官方文档在 RTC 睡眠唤醒问题上，并未将这三项列为对症手段。

因此这三项不应再作为有效修复被引用。真正起作用的是上文的三项配置。

## 曾评估但未采用的方案

| 方案 | 未采用原因 |
| --- | --- |
| 纯 S3、不写镜像（`hibernatemode 0/1`） | 需要保留镜像以便合盖带走，纯 S3 断电即丢内存 |
| 只改 `hibernatemode` 数值 | 已确认问题不在数值，而在 RTC/ACPI 唤醒路径 |
| 修改 DSDT 中 RTC `_CRS` 长度 | 与坏区写入失败无因果关系，改动风险大于收益 |
| 关闭 hibernation 相关 kext | 会同时失去休眠能力，且未解决唤醒失败 |