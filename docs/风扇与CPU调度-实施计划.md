# 风扇与 CPU 调度 · 外部方案调研与实施计划

- 日期：2026-12-09
- 依据：`docs/风扇与CPU调度-技术要求.md`（下称"原要求"）、本机 `acpi/DSDT.dsl`、`STATE.md`、6 个外部项目
- 标注：`[已验证]` 有实测/源码/ACPI 证据 · `[社区]` 有他人实测但本机未复验 · `[假设]` 有推理未测 · `[猜测]` 直觉

---

## 0. 结论先行

1. **"风扇寄存器未知"这个前提已经过时。** 同一块主板（`103c:8f06`）有人做了完整方案 **Zfan**（`xiaoyizpast/Hackintosh-OMEN-8f06`，MIT），给出风扇、EC 功耗墙、CPPC 限频三套控制，本机 DSDT 与它的寄存器名一一对得上。`[社区]+[已验证-DSDT]`
2. **原要求里的写入口 `0x2C/0x2D` 应作废**：OmenMon 在 8E5F 上实测该板自动模式下 `0x2C/0x2D` 读到 `0xFF/0x64` 等无意义值；可靠的是 **setpoint `0x34/0x35`**（DSDT 字段名 `SRP1/SRP2`，WMI `GM2E` 正是写它）。`[社区]+[已验证-DSDT]`
3. **CPU 功耗墙不需要 WMI**：DSDT `GM29`（WMI 0x29）就是写 `OSPT/OSPL`（EC `0x37/0x38`），Zfan 绕过 WMI 直接写 EC，实测 25 W 锁 `25.0±0.1 W`。而 Zfan 的 `kern.wmipl` 注释明确写 **WMI 在 macOS 会死锁**。→ WMI 路线放弃。`[社区]`
4. **真正没解决的未知只有一个**：EC 地址空间。DSDT 把 `FS1H/FS1L` 定义在 `0x530/0x531`（超出 ACPI EC 的 0–255），而 Zfan 从 `0xB0–0xB3` 读转速。必须用只读探针确认哪套映射是真的（见 §2.3、P1）。
5. **风险形态明确了**：手动模式最危险的失败是 **0 RPM / 风扇停转**（Linux 8C77 案例：自动模式下发 0 直接停转），不是"转速不对"。所以任何写入方案都必须带 **内核级看门狗 + 用户态心跳**，失联即回 `auto`。
6. **计划总量：3–4 次重启、约 5 个工作日**；先只读（P1–P2），再写入（P3–P4），最后曲线与标定（P5–P6）。C3"调度"只做用户态 QoS，**不做绑核**（macOS 无公开 API）。

---

## 1. 外部项目盘点

| 项目 | 平台/形态 | 与 8F06 的关系 | 可直接复用 | 结论 |
|---|---|---|---|---|
| **Zfan**（`xiaoyizpast/Hackintosh-OMEN-8f06`）2.4.0 | macOS，kext + Swift App + CLI + 开机守护 | **同板 8F06、同 CPU 9955HX**，作者称 macOS 26.x 实测 | 寄存器地图、`kern.*` sysctl ABI、`fan` CLI、曲线/预设、开机守护 | **主参考**；但 raw 端口绕过 `AppleACPIEC`、未处理 `0x63` 倒计时、无内核看门狗 |
| **OmenMon-Reborn** issue #263（8E5F） | Windows/C#，PawnIO | 同代 Victus/Omen，EC 布局近亲 | `0x62=0x06` 手动、`0x63` 手动倒计时 95–119 s、`0x2C/0x2D` 不可靠、`0x95` 性能模式 | **关键旁证**：倒计时必须处理 |
| **Linux `hp-wmi` 补丁**（2026-05，8A13） | Linux 内核 | 同系列，走 WMI `GM2E` | 风扇 PWM 映射（pwm 60→1600 RPM、200→5700 RPM）；"自动模式发 0 会停转"事故 | 只作失败形态参考，**不照搬 WMI** |
| **SMCAMDProcessor** 3.34.0（已装） | macOS kext | 通用 | 已提供温度/电压/PState；**不带笔记本 EC 风扇** | 保留；注意 CPPC 可能与它抢 MSR |
| **RyzenAdj** 0.19（PR #359 Fire Range） | 用户态 + SMU 驱动 | 支持 Dragon/Fire Range | 功耗墙交叉验证、SMU 指标 | 备选对照，不作主路径（需要额外 SMU 驱动） |
| **nbfc-linux** | Linux 配置库 | 无 8F06 配置 | 配置结构（寄存器/曲线/读写步骤）可参考 | 无直接可用配置 |
| imacos.top 8F06 文章（2026-11-10） | 教程 | 同板 | 指向上述 Zfan 仓库的 Release 包 | 只是转载，不新增信息 |

---

## 2. 本机 DSDT 交叉验证

### 2.1 FAN0 是空壳（原判断成立）`[已验证]`

- `_SB.FAN0`（`PNP0C0B`，行 20815）：`_FSL` 只写 `FSLV`（20844–20848），不碰 EC；`_FST` 返回 `{0, FSLV, F1CS}`，转速来自 EC `FS1H/FS1L`（20853–20854）。
- `_DSM` 只给 4 档阈值（1500/1700/1900/2400 RPM），没有实际控制路径。
- 所以 macOS 侧**必须自建**：SMC 键（给 istat/第三方看）+ 控制通道（给自己用）。

### 2.2 EC 字段名与偏移（DSDT 原文）`[已验证]`

| 名称 | 偏移 | 含义 | 与 Zfan 对照 |
|---|---|---|---|
| `SRP1/SRP2` | `0x34/0x35` | 风扇 1/2 setpoint | Zfan 写 `0x34/0x35` ✅ |
| `OSPL/OSPT/OFPT` | `0x37/0x38/0x39` | 长/短/快速功耗墙（W） | Zfan 写 `0x37/0x38` ✅ |
| `OMCC` | `0x62` bit0 | 手动模式相关位（待 F0 确认） | Zfan 写 `0x62=0x0E` ⚠️（bit0 并未置位） |
| `FS1H/FS1L` | `0x530/0x531` | 风扇 1 转速 | Zfan 读 `0xB0–0xB3` ❌ 地址不一致 |
| `FMR1/FMR2` | `0x527/0x52F` | 风扇模式 | 未使用 |
| `NSPL/NSPT/NFPT` | `0x29–0x2B` | 第二组功耗墙 | 未使用 |
| `BTPL/BTPH` | `0x30/0x31` | 电池功率 | Zfan 旧注释曾误当 PL1 |
| `SHPM` | `0x61` | 性能模式 | Zfan 用 `0x95`（HPCM） |

WMI 方法（`_SB.WMID`）：

- `GM29`（WMI cmd `0x29`）：`OSPT=Arg0`、`OSPL=Arg1`，随后 `WSMI(0x00020008,0x29,...)` — 与 Zfan `kern.wmipl` 的 buffer 完全一致。
- `GM2E`（WMI cmd `0x2E`）：`SRP1=Arg0`、`SRP2=Arg1`，同样先 `WSMI`。
- → **功耗墙和风扇 setpoint 的语义由 HP 自己证实**；但两条 WMI 路径都进 SMI，macOS 上不能走。

### 2.3 真正的未知：EC 地址空间越界 `[假设]`

`OperationRegion (ERAM, EmbeddedControl, 0, 0xFF)` 只声明 256 字节，但同一 Field 里的偏移一直排到 `0x8CC`（`FS1` 在 `0x530`，`FMR` 在 `0x527`）。这有两种解释：

- **A**：EC 有 bank/扩展地址，`AppleACPIEC` 对 `>0xFF` 的访问会报错或截断 → `FS1` 是死字段，2.4.0 社区版从 `0xB0` 读才是真路径；
- **B**：`0x530 ≡ 0x30`（截断）→ 转速其实在 `0x30/0x31`，`0xB0` 是另一组引擎/镜像。

两者只能实测区分：P1 同时读 `0x30/0x31`、`0xB0/0xB1`、`0xB2/0xB3`，开全核负载看谁跟着变、谁像 RPM（0–5500 的 LE16）。**这是 P1 的唯一目的。**

> **2026-12-09 P1 已实测**：`0xB0–0xB3` 是真实 RPM（`kern.ecfan` 读到 2487/2725），`0x530` 那套不需要再探。

---

## 3. 三条技术路线

### Track A（推荐）：ACPI 方法 + kext，复用 `AppleACPIEC` 的锁

```
用户态 fan/曲线 ──sysctl──► FanCtl.kext ──evaluateObject──► SSDT-ECRW(动态 OperationRegion)
                                                              │
                                                     AppleACPIEC（串行、持锁）
                                                              ▼
                                                             EC
```

- 复用本机已验证的 `SSDT-ECRB`（`tools/ecprobe/SSDT-ECRB.dsl`）模式：`OperationRegion(ECRW, EmbeddedControl, Arg0, One)`，写版本加 `ECWB(offset,value)`。
- 好处：EC 事务由 `AppleACPIEC` 串行化，和电池/温度轮询不打架；失败会返回 ACPI 错误而不是把 EC 状态机搞乱。
- 代价：未见 macOS 上写 EC 字段的公开先例，需 1 次重启验证；若 `>0xFF` 或写字段被拒，转 Track B。
- 复用：Zfan 的 `kern.ecfan/ecfan_set/ecpl/ecpl_set/cppc` **sysctl 名字与语义**，这样 `fan` CLI 和 Zfan.app 的只读/控制逻辑可以少改。

### Track B（后备/对照）：Zfan 原样的 raw 端口

- `inb/outb 0x62/0x66`，作者同板跑通，最快见效。
- 硬伤：`AppleACPIEC 6.1` 正在轮询电池/温度（本机已加载），raw 事务可能在 `0x66` 命令/数据之间被插入 → EC 收到错位字节；作者的 `IOLock` 只锁自己，锁不到苹果驱动。
- 只在 Track A 失败时启用，且必须加：写前写后双读、失败即 `auto`、内核看门狗。

### Track C（否决）：WMI `WMAA/GM29/GM2E`

- Zfan 注释 `"disabled, deadlocks on macOS"`；DSDT 里这些方法都 `WSMI`（触发 SMI）。macOS 上 SMI 路径死锁风险最高，**不做**。

---

## 4. 目标架构

```
┌ 用户态 ────────────────────────────────────────────────┐
│ fan CLI（兼容 Zfan 语法）  菜单栏 App（可选）            │
│ 曲线守护：温度→PWM、AC/电池切换、每 10 s 心跳            │
└───────────────┬────────────────────────────────────────┘
                │ sysctl kern.fanctl.* / kern.ecfan*
┌ 内核 ─────────▼────────────────────────────────────────┐
│ FanCtl.kext                                             │
│  · 只读遥测：转速/温度/功耗（RAPL）/频率（APERF-MPERF）  │
│  · 写：setpoint 0x34/0x35、0x62 手动位、0x37/0x38、CPPC  │
│  · SMC 键发布：FNum/F0Ac/F0Mn/F0Mx/F0Tg/F0ID            │
│  · 看门狗：30 s 无心跳 → 自动回 auto，清手动位           │
└───────────────┬────────────────────────────────────────┘
                │ AML（Track A）
┌ 固件 ─────────▼────────────────────────────────────────┐
│ EC：风扇/功耗墙/模式       SMU：CPPC（0xC00102B3）       │
└────────────────────────────────────────────────────────┘
```

SMC 键的发布方式复用本机 `GPUTemp.kext`（VirtualSMC `VirtualSMCAPI::addKey`）的成熟写法，不新造轮子。

---

## 5. 分阶段计划

> 每阶段的脚本都按 AGENTS.md：**备份 → 写入 → 回读校验 → 失败自动回滚**，带 `status` / `rollback`，输出 ≤40 行；一次 sudo、一次重启。

### P0 审计与构建（0 重启，0.5 天）

| 项 | 内容 |
|---|---|
| 目的 | 确认 Zfan 可编译、可审计；确定 Track A/B |
| 改动 | 只读：clone 到 `/tmp/zfan-src`；`bash zfan/build.sh`（Xcode 已装，`Kernel.framework` 在 `MacOSX26.5.sdk` 内，`libcc_kext.a` 缺失会被脚本自动跳过） |
| 验证 | `bash tools/wf/check-kext.sh /tmp/zfan-src/zfan/kext/ECFanPMIO.kext`；`nm -m` 看 `_kmod_info`；通读 `ECFanPMIO.cpp` 确认无隐藏写 MSR/EC 的启动路径（已确认 `start()` 只注册 sysctl） |
| 判定 | kext 编译通过 + `check-kext.sh` PASS；`/tmp` 与仓库都不进 EFI |
| 失败形态 | 编译报 `Kernel.framework not found` → 改用本地 `MacKernelSDK/`（`tools/gputemp/build.sh` 同款） |
| 回滚 | 删 `/tmp/zfan-src` |
| 产出 | 决策记录：Track A（默认）或 B |

同时做两件不花钱的事：

1. `bash tools/wf/preflight.sh` 存档当前状态（当前 EFI 无 `ECFanPMIO`、`/Library/Extensions` 无相关 kext、`kern.ecfan` 不存在，均已确认）。
2. 备份 ESP `config.plist` 到 `backups/`（P1 的 install 脚本自带，但先留一份）。

### P1 F0：只读探针（✅ 已完成 2026-12-09，未装 ECProbe，用 fork kext 实测）

| 项 | 内容 |
|---|---|
| 目的 | 定位真实转速/温度/手动位寄存器；解决 §2.3 的地址歧义 |
| 改动 | 用现成 `tools/ecprobe/`：`sudo bash tools/ecprobe/install.sh install && sudo bash tools/ecprobe/install.sh enable`；重启；**只读**，v0.3 的 45 s 延迟、8 字节/回调、失败即停全部保留 |
| 读哪些 | 建议偏移（`SSDT-ECRB` 动态 region，≤0xFF）：`0x30 0x31 0xB0 0xB1 0xB2 0xB3 0x34 0x35 0x37 0x38 0x57 0x62 0x63 0x47 0xB7`，分 2–3 批 |
| 负载对照 | 空闲 60 s → 单核 `yes >/dev/null` 30 s → 全核 16 个 `yes` 30 s；每档重复读 3 次 |
| 判定 | 至少 2 个字节随风扇阶跃变化且量级像 RPM（LE16 0–5500）；`0x62` 在自动模式下值稳定且 bit1/bit0 可解释；`0x63` 是否为倒计时 |
| 失败形态 | `ec-read-failed` + `ECProbeFailOffset` = 该偏移 ACPI 拒绝（尤其 `>0xFF`）；全 0xFF = 该偏移无意义；卡苹果标（v0.2 事故）→ 惰性启动 + `rollback` |
| 回滚 | `sudo bash tools/ecprobe/install.sh rollback`（清 boot-arg、kext、SSDT） |
| 注意 | 探针不写任何字节；读不到就停，不试第二个偏移 |

**P1 结果（2026-12-09 17:42，已完成）**

- 自动态：`fan1=2487 fan2=2725 cpu=79 gpu=59 ctrl=0x00 srp1/2=255 manual=0`——`0xB0–0xB3` 就是真实 RPM，`0x530` 映射不必再探。
- `fan 55` → `ctrl=0x0e`、`manual=1`、`srp1/2=30`、`fan1≈2998/3003`：setpoint 单位 100 RPM，目标 3000，无过冲。
- `fan auto` → `ctrl=0x00`、`srp1/2=255`、`manual=0`，转速回落 2495/2722。
- 手动保持 180 s 稳定；EC `0x63` 读为 `0x00`，**没有倒计时**，不需要续期。
- 租约：写一次 `kern.fanhb=1` 后停写，约 30 s 后 `manual=0`、自动回 auto（与 `0x63` 无关）。
- 未测：0 RPM 兜底（要真的停扇，风险不值当）、`0x37/0x38` 写入（留 P3）。

### P2 只读层：FanCtl 只读 + SMC 风扇键（1 重启，1 天）

> **P2b 已完成（2026-12-09，零重启）**：Windows 式 CPU 策略 `tools/fanctl/cpuctl.sh` + `cpuctl-install.sh`（LaunchDaemon）；AC 平衡 3.0 GHz / 电池 2.18 GHz / ≥92°C 降 2.75 GHz，实测 8 线程 30–33W。本机当前已静态限到 3.0 GHz（`37:105:192`）。
>
> **P2a 已完成（2026-12-09，零重启）**：用户态曲线守护 `tools/fanctl/fand.sh` + `fand-install.sh`（LaunchDaemon）；曲线 30/35/45/55/70/90%，10 s 心跳、30 s 租约、降档迟滞 30 s。SMC 键仍按下表做（可选，istat 可见才需要）。

| 项 | 内容 |
|---|---|
| 目的 | 让 macOS 能看见风扇（istat / Macs Fan Control），同时验证 Track A 的 ACPI 读路径 |
| 改动 | 新 `tools/fanctl/`：`FanCtl.kext`（匹配 `PNP0C09`）+ `SSDT-ECRW`（**先只放读方法**，写方法在 P3）；发布 `FNum=2`、`F0Ac/F1Ac`（RPM）、`F0Mn/F0Mx`、`F0Tg`、`F0ID` |
| 验证 | `ioreg -rc AppleSMC` 能看到新键；istat 显示 2 个风扇；与 P1 的原始值对比 |
| 判定 | 键值稳定、随负载变化；无 panic；`kern.ecfan` 只读可用 |
| 失败形态 | 键冲突（部分键已被 VirtualSMC/SMCAMD 占用）→ 换键名或只发 `F0Ac`；kext 加载失败 → 看 `kmutil showloaded`/`log show` |
| 回滚 | `sudo bash tools/fanctl/install.sh rollback` |
| 重启 | 1 次（先 kext 惰性，重启后才读） |

### P3 写入层：SSDT-ECRW + 写 sysctl（1 重启，1 天）

| 项 | 内容 |
|---|---|
| 目的 | 打通受控写：`0x62` 手动位、`0x34/0x35` setpoint、`0x37/0x38` 功耗墙 |
| 改动 | SSDT 加 `ECWB(Arg0,Arg1)`（**固定地址白名单在 kext 侧**，AML 只提供单字节写）；kext 加 `kern.ecfan_set`、`kern.ecpl_set`，语义与 Zfan 一致；写前读原值、写后 15 ms 双读校验 |
| 验证 | `sysctl kern.ecfan`（读）、`fan power status`（读 `0x37/0x38` 原值）——**先不写**；确认 ACPI 写方法存在且返回成功（写回原值即可测通） |
| 判定 | 写回原值后读回一致；无 panic；EC 无异常日志 |
| 失败形态 | `AE_NOT_FOUND`/写后读回不变 → Track A 失败，转 Track B（此时 P4 全部改走 Zfan raw）；EC 卡死 → 长按电源，进恢复模式删 kext |
| 回滚 | 同 P2 |
| 代价 | 1 次重启；最坏情况一次硬断电 |

### P4 受控写入实测（0 重启，0.5 天）

顺序固定，每步都有看门狗（shell 后台每 2 s 轮询，`RPM==0` 或 `TC0P>95` 或 `sysctl` 超时 → 立即 `fan auto`）：

1. **风扇 40%**：`fan 40` → 30 s → 读 RPM/温度 → `fan 60` → 30 s → `fan auto`。
   判定：RPM ≈ 2000/3000 ±10%，温度下降或不升；`fan auto` 后 30 s 内回到自动曲线。
2. **功耗墙**：`fan power 35` → RAPL 实测 30 s → `fan power default`。
   判定：封装功耗 35±2 W；写后读回 `ospl=35 ospt=35`；恢复 55 W。
3. **CPPC 限频**：`fan cppc mhz=3300` → `kern.cpufreq` 实测 → `fan cppc reset`。
   判定：频率上限 ≤3.3 GHz；reset 后回满血；无 panic（kext 启动不写 MSR，panic 只会来自显式命令）。
4. **失败演练**（可选）：`fan 30` 期间 `kill -9` 守护 → 内核看门狗 30 s 内回 `auto`。

| 失败形态 | 处置 |
|---|---|
| 风扇 0 RPM | 立即 `fan auto`；EC 不响应 → 长按电源；EC 状态异常一般断电即恢复 |
| 手动模式 2 分钟后失效（`0x63` 倒计时） | 守护每 30 s 续期；不续期只会回自动，不危险 |
| 功耗墙不生效 | 先确认 `HPOmenCap` 一类固件覆盖（Zfan 实测停用后才纯 EC 生效）；读回不一致即停 |
| CPPC 无效/与 SMCAMDProcessor 冲突 | 先卸载 SMCAMDProcessor 对照；无效即放弃 CPPC，只保留 EC 功耗墙 |

### P5 曲线守护 + 看门狗（0 重启，1 天）

- `fanctl-daemon`（launchd `com.local.fanctl`，开机即起，先于登录）：温度→PWM 折线（默认 45°C/40%、64°C/54%、75°C/85%、92°C/100%，与 Zfan 一致），滞回 3°C。
- **内核看门狗**：kext 里 30 s 没收到 `kern.fanhb` 心跳 → 写 `0x62=0`、`0x34/0x35=0xFF` 回自动；这是与 Zfan 的关键差异。
- 用户态二次保护：守护自身每 10 s 检查 `kern.ecfan`，连续 3 次失败 → `fan auto` + 通知。
- AC/电池：`pmset -g batt` 判 AC；电池 → `25W + CPPC 76`（eco），插回 AC → 用户配置。
- 睡眠已永久不做，**不需要** sleep hook；重启后由 `zfan-boot.sh` 同类守护重新应用（EC RAM 重启不清零，必须重新下发）。

### P6 功耗/频率预设标定（0 重启，0.5 天）

- 四套预设按 Zfan 的标定复验：`eco 25W/76/255`、`office 35W/115/192`（默认）、`balanced 45W/135/128`、`full 55W/226/0`。
- 每套跑 10 min：RAPL、`kern.cpufreq`、TC0P、RPM、Cinebench R23 单/多核。
- 产出：本机标定表（`docs/风扇与CPU调度-标定数据.md`），替换 Zfan 的"作者机"数据。

### P7 收尾（0 重启，0.5 天）

- 删 `/tmp/zfan-src`、ECProbe 的 boot-arg、临时 kext；ESP 上 `*.bak-*` 清理。
- `fan auto` + `fan power default` + `fan cppc reset` 回到原厂行为，然后确认重启后默认仍是自动。
- 更新 `README.md`、`STATE.md`、原 `docs/风扇与CPU调度-技术要求.md`（把 `0x2C/0x2D`、WMI 两条标成"证伪"）。
- 新代码仓库（可选）：`Game-5040/fanctl-macos`，MIT，注明 Zfan 版权。

**总代价：3–4 次重启（P1/P2/P3 各 1，P7 验证 1），最坏 1 次硬断电；约 5 个工作日。**

---

## 6. 风险登记

| # | 风险 | 触发 | 表现 | 缓解 |
|---|---|---|---|---|
| R1 | EC 并发（`AppleACPIEC 6.1` 已加载）`[已验证]` | Track B raw 端口 | 电池读数异常、EC 卡死、风扇停转 | 默认 Track A；Track B 只在 A 失败时用，且写前后双读 |
| R2 | 手动模式 0 RPM | 下发 0 或 setpoint 越界 | 风扇停、温度飙升 | 内核 30 s 看门狗 + 用户态 5 s 轮询 + setpoint 下限（≥30% / 1600 RPM） |
| R3 | `0x63` 手动倒计时 | OmenMon 实测 95–119 s | 2 分钟后回自动（不危险，体验差） | P1 确认；存在则每 30 s 续期 |
| R4 | `OMCC` 位定义不一致 | Zfan `0x0E` / OmenMon `0x06` / DSDT bit0 | 写入无效或读回不符 | 只在"写后读回一致且 RPM 跟随"时继续；否则停 |
| R5 | CPPC 与 SMCAMDProcessor 冲突 | 两者都碰 MSR | 频率显示异常/写后无效 | 先只做 EC 功耗墙；CPPC 单独一轮，失败即弃 |
| R6 | 第三方 kext 启动风险 | 新增 kext | 卡苹果标（v0.2 事故） | 惰性启动（无 boot-arg 不动 EC）、一次只加一个、ESP 备份、恢复 U 盘 |
| R7 | 功耗墙被固件覆盖 | `HPOmenCap`/SMI 策略 | RAPL 不降 | 写后读回 + RAPL 实测双判定；不生效就停 |
| R8 | SMC 键冲突 | 键已存在 | istat 显示错乱 | 先 `ioreg -c AppleSMC` 查占用；只发缺失键 |

---

## 7. 验收指标

| 场景 | 指标 | 目标 |
|---|---|---|
| 待机（关 GUI 10 min） | 封装功耗 / TC0P / RPM | ≤15 W / ≤60 °C / ≤1800 RPM |
| 手动 40% / 60% | RPM | 2000 / 3000 ±10% |
| 35 W 限制 | RAPL | 35±2 W 稳定 10 min |
| 35 W 性能 | Cinebench R23 多核 | ≥ 默认 55 W 的 90% |
| 手动模式持续 | 30 min 不掉线 | 无回自动、无 0 RPM |
| 看门狗 | kill 守护后 | ≤35 s 回 `auto` |
| 恢复 | `fan auto` 后 | 30 s 内随温度/负载变化；重启后默认自动 |

---

## 8. 不做清单

- 不改电压、不改 P-State 表（`0xC0010064`）——CPPC 由 SMU 自动配压。
- 不走 WMI（`WMAA/GM29/GM2E`）——macOS 死锁。
- 不做 CPU 绑核：macOS 无公开 API，`THREAD_AFFINITY_POLICY` 只是提示，Apple Silicon 直接 `KERN_INVALID_POLICY`（错误 46）；x86 上 xnu 基本忽略。
- 不做睡眠 hook：睡眠已永久终止。
- 不做 GPU 功耗/频率：驱动不暴露。
- 不以"提高风扇转速上限"换性能：硬上限 5000 RPM，超过只有噪音。

## 9. C3"CPU 调度"能做到什么

| 能做 | 怎么做 | 效果 |
|---|---|---|
| 后台限速 | `taskpolicy -b <pid>`、`nice`、launchd `ProcessType=Background` | 前台更稳，功耗略降 |
| QoS 分级 | `pthread_set_qos_class_self_np`（App 内） | 调度优先级提示，非保证 |
| 频率上限 | CPPC `MaxPerf`（P3） | 比绑核更直接，温度/功耗可控 |
| 功耗墙 | EC `0x37/0x38`（P4） | 直接限封装功率 |
| 绑核 | **做不到** | 不要承诺 |

`[已验证-本机快照 2026-12-09 16:50]` 当前 `WindowServer` 91%、DSH Helper (Renderer) 85%——"空闲 88% CPU"很可能主要是 GUI 合成，不是后台进程。P6 之前先做一次对照：关 DSH 窗口 + 系统设置开"降低透明度"，复测待机功耗/温度；否则会把 GUI 的账算到风扇头上。`[假设]`

---

## 10. 需要拍板的三件事

1. **Track A 还是 B？** 推荐 A（多 1 次重启、换 EC 安全）；A 失败再退 B，不额外损失。
2. **默认预设**：office 35 W（推荐，≈3.3 GHz）还是 full 55 W？
3. **要不要菜单栏 App？** 复用 Zfan.app 省事但绑定它的状态文件/键名；纯 CLI + launchd 更轻，后续也能加 App。

---

## 11. 参考

- Zfan（同板）：<https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06>（`zfan/README.md`、`kext/ECFanPMIO.cpp`、`setup.sh`、`build.sh`、`boot/zfan-boot.sh`）
- OmenMon-Reborn #263（8E5F EC 表）：<https://github.com/seakyy/OmenMon-Reborn/issues/263>
- Linux `hp-wmi` 风扇/WMI 补丁（8A13）：<https://lore.kernel.org/platform-driver-x86/>
- SMCAMDProcessor：<https://github.com/trulyspinach/SMCAMDProcessor>
- RyzenAdj PR #359（Fire Range）：<https://github.com/FlyGoat/RyzenAdj/pull/359>
- nbfc-linux：<https://github.com/nbfc-linux/nbfc-linux>
- 本机：`acpi/DSDT.dsl`（FAN0 20815、EC 字段 21397–21530、GM29/GM2E 13400–13600）、`tools/ecprobe/`、`tools/gputemp/`
