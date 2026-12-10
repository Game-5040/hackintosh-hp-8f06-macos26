# Zfan 复用评估（2026-12-09）

> 对象：[xiaoyizpast/Hackintosh-OMEN-8f06](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06) `zfan/`，commit `e46db91f3e96b724ed944755e53a596f77d9297e`（2026-12-09 01:28，MIT）。
> 本机：OMEN 8F06 / 9955HX / macOS 26.5 / Xcode 26.5（SDK MacOSX26.5）。

## 0. 结论

**可以复用，建议整仓 fork + 打 6 处补丁，不重写。**

- 复用面约 90%：EC 寄存器地图、EC 事务、CPPC/ECPL 写入、sysctl ABI、CLI、Swift App、开机守护、预设全部现成。
- 但不能**原样**安装：有 2 个安全相关缺陷（手动位判断错、自动退出无效），外加无看门狗、无 `0x63` 续期、App 在本机 Xcode 26 下编译失败。
- 预估：fork+补丁 1–2 天可到 P3（写入层）；重写要 5 天。
- 复用契约是 **sysctl 名称与字符串格式**：保持它们，`fan` CLI、`Zfan.app`、`zfan-boot.sh` 零改动（App 只改编译 target）。

## 1. 本机实测（已验证）

| 项 | 结果 |
|---|---|
| clone | `e46db91`，目录 `/tmp/zfan-audit`，`zfan/` 共 10 项 |
| `bash zfan/build.sh` 的 kext | **成功**（152 条警告，多为 signedness）；产物 `ECFanPMIO.kext/Contents/MacOS/ECFanPMIO` = 60,416 B |
| `tools/wf/check-kext.sh` | **PASS**；`kmod_info.start=0x1b4a` 非零；唯一 WARN 是“自定义桩、未走 `__start`”，装上后看类注册 |
| 未定义符号 | 只有 `IODelay/IOLock*/OSMetaClass/IORegistryEntry` 等标准 KPI，无私有依赖 |
| `kextutil -n` | macOS 26 已移除该模式（build.sh:87 用 `|| echo` 吞掉）；装载校验改用 `kextutil -t`（需装后） |
| App 编译 | **失败**：`unable to load standard library for target 'x86_64-apple-macosx12.0'`（build.sh:67） |
| 改 `-target x86_64-apple-macosx15.0` 后 | **成功**，`/tmp/FanControl-test` = 290,600 B |

## 2. 复用面逐项

| 组件 | 复用 | 说明 |
|---|---|---|
| EC 事务（`ec_read/write/stable`、IBF/OBF、双读） | ✅ 原样 | 与本机 EC 模型一致，`AppleACPIEC` 之外的独立路径 |
| 寄存器地图（`0x34/0x35`、`0x62`、`0x37/0x38`、`0xB0–0xB3`、`0x57/0xB7`） | ✅ 原样 | 与 DSDT `SRP1/SRP2/OSPT/OSPL` 对齐 |
| `kern.ecfan/ecfan_set` | ✅ 语义，⚠️ 实现 | 见 S1/S2/S6 |
| `kern.ecpl/ecpl_set` | ✅ 原样 | 15–85 W + `0xFE`，双写 `0x37/0x38`，读回校验 |
| `kern.cppc/cppc_set` | ✅ 原样 | 全核 `mp_rendezvous_no_intrs` 写 `0xC00102B3`；`mhz=` 换算 ×28.65 |
| `kern.cpupower/cpufreq` | ✅ 原样 | RAPL / APERF-MPERF |
| `fan` CLI（88 行 bash） | ✅ 原样 | `status/auto/30-100/max/power/cppc/profile` |
| `Zfan.app`（1258 行 Swift） | ✅ 几乎原样 | 2 s `tick()`、曲线 3% 滞回、电池 25W 自动、睡眠回 auto、`/Users/Shared/zfan-state.plist` |
| `zfan-boot.sh` + LaunchDaemon（106 行） | ✅ 原样 | 登录前按 state 恢复；但只跑一次，曲线需 daemon 续期 |
| `setup.sh`（119 行） | ⚠️ 改 | ESP 探测假设唯一 `EFI EFI`、固定 `/Volumes/EFI`；改成按 `diskutil info` 校验后再用 |

## 3. 必须先修的缺陷（按严重度）

### S1 手动位判断恒为假 —— 每次 set 都重切换（安全相关）

`kext/ECFanPMIO.cpp:567`：

```cpp
if ((ctrl & 0x01) == 0) {      // 判断 bit0
    ec_write(0x62, 0x00);
    IODelay(20000);
    ec_write(0x62, 0x0E);      // 写 0x0E：bit0=0，bit1/2/3=1
```

`0x0E & 0x01 == 0`，`0x06 & 0x01 == 0`（OmenMon 实测读数）——**bit0 在手动/自动下都是 0**，判断永远成立。于是每次 `fan 40` 都执行 `0x00 → 0x0E`，把风扇瞬间踢回自动再切手动；boot 脚本连续 `fan profile` + App 曲线叠加时会出现转速抖动。

修：按 `0x02`（bit1）判断，或“读到 `0x0E/0x06` 即视为手动”。`[代码验证]`

### S2 自动退出无效 —— 若此时转速为 0，会保持 0 RPM（安全相关）

`kext/ECFanPMIO.cpp:531-533`：

```cpp
if (gManual && f1 == 0) {
    ec_write(0x62, ctrl & ~1);   // 0x0E & ~1 = 0x0E，原样写回
    gManual = false;             // 但软件认为已回自动
}
```

对 `0x0E` 清 bit0 无任何效果；`gManual` 却置 false，之后不再重试。若当时风扇恰为 0 RPM（手动写入失败/EC 拒绝），**0 RPM 会一直保持**，而读取结果只显示 `manual=0`。

修：写 `0x62=0x00` + `0x34/0x35=0xFF`，读回确认位已清；失败保留 `gManual` 并告警/重试。`[代码验证]`

### S3 无看门狗 —— 守护进程崩溃后手动值永久保留

`Zfan.app` 退出/崩溃后，kext 仍处手动，setpoint 停在最后值；温度升高不会自动加速。`[代码验证]`

修：`kern.fanhb`（RW）心跳 + kernel 5 s 定时器；30 s 无心跳 → 调 S2 的 auto 函数；`stop()` 同样回 auto。

### S4 无 `0x63` 续期 —— 手动可能 ≤2 分钟被 EC 收回

OmenMon（8E5F）称 `0x63` 是手动模式倒计时（95–119 s），Zfan 未处理。App 只在 `|ΔT|≥3°C` 时写 set（`main.swift` tick），稳态温度下可能 2 分钟无写 → 若倒计时存在，EC 回自动而 App 仍显示手动。`[假设，待 P1 确认]`

修：P1 读 `0x63` 并做“写入后 60 s/120 s 观察是否回落”实验；确认后在 set 与心跳里续期（值待标定）。

### S5 App 编译 target 过期

`build.sh:67` 的 `-target x86_64-apple-macosx12.0` 在 Xcode 26 下无对应 stdlib。改 `15.0` 即可（实测通过）；`Info.plist` 的 `LSMinimumSystemVersion` 同步改。

### S6 读侧用非 stable 读 + 在 read handler 里写 EC

`cpp:524` 用 `ec_read(0x62)`（非 `ec_read_stable`），偶发 `0x90` 脏读会把手动误判为自动；且 `ecfan_read` 带写副作用（S2）。修：`ec_read_stable`；自动退出统一走写路径/看门狗。

### S7（P2）SMC 风扇键缺失

Zfan 不发布 `F0Ac` 等键，istat 仍看不见风扇。单独 `FanSMC.kext`（复用 `GPUTemp.kext` 的 `VirtualSMCAPI::addKey` 写法）或并入 ECFanPMIO；不阻塞控制功能。

### S8（策略）写 sysctl 是 `CTLFLAG_ANYBODY`

`cpp:582-604` 全部 ANYBODY：任何用户可改风扇/功耗墙。单机自用可接受（App 免 sudo），fork 保留并在 README 标注；若要收紧，App 需改走 helper。

## 4. 复用契约（改代码时必须保持）

名称与格式不变，App/CLI/boot 才不用改：

- `kern.ecfan`：`fan1=.. fan2=.. cpu=.. gpu=.. t2=.. ctrl=0x.. srp1=.. srp2=.. manual=0|1 err=..`
- `kern.ecfan_set`：`auto` | `30..100`
- `kern.ecpl`：`ospl=.. ospt=.. ofpt=.. hpcm=0x.. err=..`
- `kern.ecpl_set`：`15..85` | `ospl:ospt` | `default` | `unlimited`
- `kern.cppc`：`en=.. lowest=.. low_nl=.. nominal=.. highest=.. min=.. max=.. des=.. epp=.. est_max_mhz=..`
- `kern.cppc_set`：`eco|office|balanced|full|reset` | `N` | `max=N` | `mhz=M` | `min=N` | `epp=N` | `min:max:epp`
- `kern.cpupower`（W，字符串）、`kern.cpufreq`（MHz，字符串）

另：App `setFan` 夹 90，kernel 夹 100/5000 RPM（`cpp:560-564`）——两处上限不一致，fork 统一 90。

## 5. 不建议照搬

- `kern.wmipl`：作者自己标注 macOS 下死锁，死代码。
- `kern.ecwrite` 白名单含 `0x30`（旧注释误当 PL1，实为电池 `BTPL`），且读路径先取字符串再判 `newptr`；fork 删除或缩到 `0x34/0x35/0x37/0x38/0x62/0x95`。
- 旧 EPP 用户客户端（`eppConnection`/`amd-epp`）：依赖 SMCAMDProcessor，保留作 fallback 即可。
- `setup.sh` 的 ESP 探测：`diskutil list | awk '/EFI EFI/ {print $NF; exit}'` 假设唯一 EFI，且固定挂 `/Volumes/EFI`；我们的脚本要先 `diskutil info` 确认是哪块盘。

## 6. Fork 方案

目录：`tools/fanctl/`（`upstream/` 原样 vendor + 我方补丁，保留 MIT、作者与 commit）。

补丁顺序：

1. P0：`build.sh:67` target → 15.0；`Info.plist` LSMinimumSystemVersion 同步。
2. P0：S1（手动位）、S2（auto 函数）、S6（stable 读）。
3. P0：S3（`kern.fanhb` + 定时器 + `stop()` 回 auto）。
4. P1 探针后：S4（`0x63` 语义与续期）。
5. P2：S7（SMC 键）。

验证门（每步都跑）：`build.sh` → `check-kext.sh` → 只读 `sysctl kern.ecfan` → 装后 `kextutil -t` → `kill -9` 守护看 30 s 回 auto → `0x63` 观察。

## 7. 风险与未知

- **raw EC 与 `AppleACPIEC 6.1` 并发**：Zfan 自带 `IOLock` 但不与 AppleACPIEC 共享；同板长期使用未报故障 `[假设]`。P1 只读期间做电池/温度轮询压力测试，观察 `err` 是否升高。
- **`0x63` 语义未知**：P1 唯一必须回答的问题；不确认就上线只是“可能 2 分钟后失效”，不致命但会让曲线不可信。
- **SMC 键缺失**：只影响可见性，不影响控制。

## 8. 引用

- 仓库：https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06 （MIT）
- 本评估基于 commit `e46db91` 的源码与本机实测；行号均指该 commit。
