# 风扇与 CPU 调度 · 交付文档

> 机器：HP OMEN（主板 `103c:8f06`，Ryzen 9 9955HX）· macOS 26
> 文档生成：2026-12-09 18:40 · 最后更新：2026-12-10 22:10 · 作者：本机实测 + 上游 Zfan（MIT）
> 状态：**风扇曲线、CPU 频率上限、AC/电池自动切换、SSDT-AC、跨系统关机清理（kext 0.2.7）均已上线**；功耗墙与 SMC 风扇键未做（见 §9）

---

## 0. 一句话结论

用「Zfan fork 的 `ECFanPMIO.kext` + 两个用户态守护 + 一个菜单栏 App」把三件事跑通了：

1. **风扇**：EC 手动模式（`0x62=0x0E`）+ 目标转速（`0x34/0x35`），用户态曲线守护按 CPU 温度调速，带 EMA 平滑、升降档确认、租约看门狗、0 RPM 兜底；
2. **CPU 频率上限**：AMD CPPC `MSR 0xC00102B3` 全核钳位；实测 `MaxPerf=105`(3.0 GHz) 时 8 线程 30–33 W，四档 `76/115/135/226` ≈ 2.18/3.30/3.87/不限频；
3. **电源状态**：插拔 AC 1–10 s 内自动切「性能/节能」，并修好了原 EFI 里旧版 `SSDT-AC` 导致拔电显示慢的问题；
4. **跨系统**：macOS 关机/重启时内核钩子清掉 EC 手动位并复位 CPPC，进 Windows 后风扇自动模式正常（0.2.5–0.2.7，2026-12-10 实测）。

---

## 1. 背景与目标

目标来自 `docs/风扇与CPU调度-技术要求.md`：

- 原厂风扇曲线偏保守，编译/重载时温度冲高、噪音大；
- 希望「低温安静、高温压得住」，并且能按电源状态自动切 CPU 功耗/频率策略；
- 安全底线：不改电压、不改 P-State 表、不碰 WMI/SMI，异常可一键回滚。

本机 DSDT 里 `FAN0` 是空壳（无 `_HID`、无 `_FST`），SMC 风扇键未实现，所以最终走了 **EC 直写** 路线（详见 §7 决策记录）。

---

## 2. 环境

| 项 | 值 |
|---|---|
| 机型 | HP OMEN 8F06（`103c:8f06`） |
| CPU | AMD Ryzen 9 9955HX（Zen 5，CPPC 可用） |
| macOS | 26.x（Darwin 25），OpenCore |
| 构建工具 | Xcode 26.1.1 / CLT，`MacKernelSDK`（本机已有） |
| 关键 kext | `ECFanPMIO.kext 0.2.7`（fork，自编译；含关机钩子） |
| 权限 | 安装/写 EFI 需 sudo；日常读 `sysctl` 任意用户 |

---

## 3. 关键发现（寄存器与固件行为）

### 3.1 EC 寄存器地图 `[已验证]`

| 地址 | 含义 | 取值/单位 | 状态 |
|---|---|---|---|
| `0x34` / `0x35` | 风扇 1/2 目标转速 | 100 RPM 单位，`0x32`=5000 RPM；`0xFF`=交回 EC | ✅ 实测 |
| `0x62` | 风扇模式 | `0x0E`=手动；`0x00`=自动；bit1 是手动位（`0x06` 也为 1） | ✅ 实测 |
| `0x57` | CPU 温度 | °C | ✅ |
| `0xB7` | GPU 温度 | °C | ✅ |
| `0x47` | 第二温度点（t2） | 本机恒 0 | ✅ |
| `0xB0–0xB3` | 风扇 1/2 实际转速（低/高字节） | RPM | ✅（与目标基本一致） |
| `0x37` / `0x38` | OSPL / OSPT 功耗墙 | 1 W，15–85，`0xFE`=不限 | ⚠️ 只读为 0，写入未在本机验证 |
| `0x39` | OFPT（fast PPT） | 1 W | ⚠️ 同上 |
| `0x40` | AC 状态 | bit0：插电 1 / 电池 0（本机电池态读到 `0x12`） | ✅ |
| `0x95` | 热配置（HPCM） | `0x30` 平衡 / `0x31` 性能 | ⚠️ 未使用 |

**没找到**：`0x63` 倒计时（P1 实测恒 0，手动位保持 3 分钟不掉）、`0x2C/0x2D` 写入口（证伪）。

### 3.2 AMD CPPC `[已验证]`

| MSR | 用途 |
|---|---|
| `0xC00102B0` | CAP1：lowest / low_nl / nominal / highest（本机 `37 / 45 / 76 / 176–216`，随供电/配置文件变） |
| `0xC00102B1` | ENABLE（bit0） |
| `0xC00102B3` | REQ：`[7:0] MaxPerf`、`[15:8] MinPerf`、`[23:16] DesPerf`、`[31:24] EPP` |

- 全核写用 `mp_rendezvous_no_intrs`，先校验 CPUID `AuthenticAMD` + `X86_FEATURE_CPPC (0x80000008 EBX[27])`；
- 频率线性区 `MaxPerf 45–155` 满足 `MHz ≈ MaxPerf × 28.65`（误差 <0.5%）；
- `MaxPerf >155` 后该公式失真（`est_max_mhz` 只作参考）。

### 3.3 SSDT-AC：旧版 vs 作者 v2 `[已验证]`

| | 原 EFI（旧） | 作者 v2（已换） |
|---|---|---|
| 大小 | 403 B | 260 B |
| md5 | `5e31651ddddee949aabee1e2a82deee2` | `2e8578ac550bacb0259c54501f564212` |
| `_PSR` 读 | `H2RA` 窗口的 `R400/R820`（macOS 恒 0） | **EC RAM `0x40` bit0** |
| 插拔通知 | 无 | `_Q20` → `Notify(ACAD, 0x80)` |
| 表现 | 靠系统轮询，显示延迟 | 1–2 s 翻转 |

配套 config 两条 patch：`_PSR→XPSR`、`_Q20→XQ20`（本机一直 Enabled，只换了 AML）。
**证据**：换后用户确认“拔电显示快了”；`cpuctl.log` 显示插拔 AC 到策略切换 ≤10 s。

---

## 4. 架构

```text
                 ┌─────────────────────────────┐
   CPU 温度 0x57 │  ECFanPMIO.kext (0.2.7)     │  ECM 0x62/0x34/0x35
   ─────────────▶│  - EC 读写 + IOLock 互斥     │──────────────▶ 风扇
                 │  - 双读一致性 / 写后回读      │
                 │  - sysctl: ecfan/ecfan_set/  │
                 │    fanhb/cppc/cppc_set/      │
                 │    ecpl/ecpl_set/...         │
                 └──────────┬──────────────────┘
                            │ sysctl
        ┌───────────────────┼─────────────────────┐
        ▼                   ▼                     ▼
  /usr/local/bin/fand  /usr/local/bin/cpuctl  /Applications/CPUctl.app
  （风扇曲线，root）    （CPPC 策略，root）     （菜单栏切换，用户）
        │                   │                     │
   /var/log/fand.log   /var/log/cpuctl.log   ~/Library/LaunchAgents
   /var/run/fand.lock  /Users/Shared/.cpuctl-mode
```

### 4.1 组件职责

| 组件 | 语言/形态 | 职责 |
|---|---|---|
| `ECFanPMIO.kext` | C++ kext | EC 访问原语；风扇手动/自动；CPPC 全核写；功耗墙读写；只读遥测 |
| `fand` | bash + LaunchDaemon | 每 5 s 读温度，按曲线写 `kern.ecfan_set`；10 s 心跳续租；EMA 平滑；EC 清手动位后重接管 |
| `cpuctl` | bash + LaunchDaemon | 每 10 s 看电源/温度/模式文件，切 `kern.cppc_set`；AC→office、电池→eco、≥92°C→thermal |
| `CPUctl.app` | Swift/AppKit | 菜单栏只显示温度；小组件点击打开 420×640 控制面板：CPU/GPU/双风扇/功耗四块、自动↔手动开关、手动后四档模式（静音/办公/均衡/狂暴）、风扇自动/内联温控曲线/手动拉条、高级折叠（频率/EPP/功耗墙）、趋势图/自检/设置；深浅色自适应；「功耗曲线…」3 分钟浮动窗口；弹窗内可隐藏菜单栏图标 |
| `install.sh` | bash | 全量备份 ESP → 装 kext → 改 config → 装 `fan` CLI；支持 rollback/restore |
| `fix-ssdt-ac.sh` | bash | 备份→换 SSDT-AC v2→md5 校验→失败回滚 |
| `verify.sh` | bash | 120–180 s 观察风扇手动位、RPM、租约/看门狗，EXIT 自动回 auto |

---

## 5. 交付物清单

| 路径 | 说明 | 状态 |
|---|---|---|
| `tools/fanctl/upstream/kext/ECFanPMIO.kext` | 源码 0.2.9（含 0 RPM / EC 冷却补丁） | ✅ 已装进 ESP |
| `tools/fanctl/upstream/kext/ECFanPMIO.cpp` | 源码（0.2.7，含 fork 补丁） | ✅ |
| `tools/fanctl/upstream/Zfan.app` | 上游 App 编译产物 316,816 B | ✅ 可编译（未装） |
| `tools/fanctl/fand.sh` | 风扇曲线守护（2 s 轮询、曲线热更新、EC 锁死防护） | ✅ 已装 `/usr/local/bin/fand` |
| `tools/fanctl/cpuctl.sh` | CPPC 策略守护 + AC 55 W / 电池 25 W 功耗墙 | ✅ 已装 `/usr/local/bin/cpuctl` |
| `tools/fanctl/app/CPUctl.app` | 菜单栏 App 3.x（面板 / 曲线 / 功耗墙） | ✅ 已装 `/Applications` |
| `tools/fanctl/install.sh` | kext/config/CLI 安装与回滚 | ✅ |
| `tools/fanctl/fix-ssdt-ac.sh` | SSDT-AC v2 替换 | ✅ 已执行 |
| `tools/fanctl/fand-install.sh` | fand 的 LaunchDaemon 安装 | ✅ |
| `tools/fanctl/cpuctl-install.sh` | cpuctl 的 LaunchDaemon 安装 | ✅ |
| `tools/fanctl/app/autostart.sh` | CPUctl 登录自启 | ✅ |
| `tools/fanctl/verify.sh` | 手动风扇观察/验收 | ✅ |
| `tools/fanctl/FORK.md` | 与 upstream 的差异、租约语义 | ✅ |
| `tools/ecprobe/` | 只读探针（未使用，Zfan fork 直接替代 P1） | 备用 |
| `docs/风扇与CPU调度-实施计划.md` | 调研/分阶段计划（更新到实际） | ✅ |
| `docs/风扇与CPU调度-技术要求.md` | 最初需求与安全边界 | ✅ |
| `docs/Zfan复用评估.md` | 上游审计 | ✅ |
| 本文档 | 交付/运维手册 | ✅ |

**ESP 备份**：`~/EFI-Backups/20261209-173236-8791`（695 文件 / 441 MB，含 md5 清单）
**SSDT 备份**：`~/EFI-Backups/ssdt-ac-20261209-181439-10856/SSDT-AC.aml.orig`

---

## 6. 部署与回滚

### 6.1 全新部署顺序

```bash
# 1) kext + config + fan CLI（唯一需要重启的一步）
sudo bash tools/fanctl/install.sh install
sudo reboot

# 2) 风扇曲线守护
sudo bash tools/fanctl/fand-install.sh install

# 3) CPU 策略守护
sudo bash tools/fanctl/cpuctl-install.sh install

# 4) 菜单栏 App + 登录自启
sudo cp -R tools/fanctl/app/CPUctl.app /Applications/
bash tools/fanctl/app/autostart.sh install

# 5) 可选：SSDT-AC v2（只影响电源显示，需重启）
sudo bash tools/fanctl/fix-ssdt-ac.sh apply
sudo reboot
```

### 6.2 回滚

```bash
sudo bash tools/fanctl/install.sh rollback     # 恢复 config + 删 kext + 删 fan CLI
sudo bash tools/fanctl/fand-install.sh remove
sudo bash tools/fanctl/cpuctl-install.sh remove
bash tools/fanctl/app/autostart.sh remove
sudo bash tools/fanctl/fix-ssdt-ac.sh rollback # 恢复旧 SSDT-AC
# 灾难恢复：install.sh restore <备份目录>（--delete 全量还原）
```

### 6.3 安全设计

- kext 启动时**不访问 EC、不写 MSR**，只在 sysctl 写入时动作；
- 风扇百分比硬上限 90%，`0x34/0x35` 硬上限 50（5000 RPM）；
- 心跳租约 30 s 无续期自动回 auto；手动下 15 s 连续 0 RPM 也回 auto；
- 绝不写 `0xC0010064`（P-State）或电压；CPPC 由 SMU 自动配压；
- EC 事务 `IOLock` 互斥 + IBF/OBF 超时 + 双读一致性 + 写后回读。

---

## 7. 验证记录（实测）

| 时间 | 项目 | 结果 |
|---|---|---|
| 17:36 | ESP 全量备份 | 695 文件 / 441 MB，md5 一致 |
| 17:42 | kext 加载 | `kern.ecfan`/`kern.fanhb` 出现，`err=0` |
| 17:42 | 风扇手动 | `fan 55` → `ctrl=0x0e srp=30 fan1≈2998`（目标 3000，无过冲） |
| 17:42 | 恢复自动 | `fan auto` → `ctrl=0x00 srp=255` |
| 17:45 | 180 s 稳定 | 手动位保持、RPM 稳定、`0x63=0`（无倒计时） |
| 17:45 | 租约 | 单次 `kern.fanhb=1` 后停写，30 s 自动回 auto |
| 18:15 | 重启自启 | fand / cpuctl / CPUctl 全部起来；电池 → eco 2.18 GHz，插 AC → office 3.30 GHz（≤10 s） |
| 18:17 | SSDT-AC v2 | 用户确认拔电显示变快；`0x40` 与作者定义吻合 |
| 18:21–18:24 | fand 修复 | EMA 平滑；强制 `auto` 后 5 s 内“重新接管 45%”；TERM ≤1 s 退出 |
| 18:25 | fand 重装 | `/usr/local/bin/fand` 6,043 B，新逻辑生效 |
| 18:29 | 电池策略 | `cpuctl.log`：`set max=76 epp=255` → 2.18 GHz |
| 19:05 | 插电狂转定位 | `fand.log`：`cpu=242C(ema=98) -> 90%`；EC 脏读 `0x57=0xF2` 触发立即 90%，fan1 升到 4889；已加 5–110°C 过滤 + kext 双读 |

CPU 限频实测（此前标定）：`MaxPerf=105` 时 8 线程 30–33 W；不限频同负载 >50 W。四档上限 `76/115/135/226` 约 2.18/3.30/3.87 GHz/不限频。

---

## 8. 运维手册

### 8.1 看状态

```bash
sysctl -n kern.ecfan     # fan1/fan2/cpu/gpu/ctrl/srp/manual
sysctl -n kern.cppc      # en/lowest/nominal/highest/min/max/epp
cat /Users/Shared/.cpuctl-mode   # auto|eco|office|balanced|full|off
pmset -g batt | head -1
tail -n 20 /var/log/fand.log
tail -n 20 /var/log/cpuctl.log
```

### 8.2 手动操作

```bash
fan status | fan 70 | fan max | fan auto      # 风扇（CLI 一次性，粘滞）
cpuctl eco | cpuctl office | cpuctl balanced | cpuctl full | cpuctl auto
cpuctl status
```

> `fand` 运行期间手动 `fan auto` 会在 5 s 内被曲线守护重新接管；要交还 EC：
> `sudo bash tools/fanctl/fand-install.sh remove`。

### 8.3 常见故障

| 现象 | 可能原因 | 处理 |
|---|---|---|
| `kern.ecfan: No such file` | kext 没加载 | `kmutil showloaded | grep ECFan`；检查 config `Kernel→Add` 与 `Enabled` |
| `kern.ecfan` 里 `err≠0` | EC 忙/端口冲突 | 停 App/fand 重试；`kern.ecdump0` 看寄存器 |
| `manual=0` 但设了转速 | EC 清了手动位（AC 事件） | 新版 fand 5 s 内自动重接管；看日志 `重新接管` |
| 风扇 0 RPM 一会儿又回来 | 看门狗触发 auto | 属预期保护；检查 `0x34/0x35` 写入是否被 EC 拒绝 |
| 拔电显示慢 | 旧 SSDT-AC | `fix-ssdt-ac.sh status`，必要时 apply + 重启 |
| 守护起不来 `Bootstrap failed: 5` | 旧实例/旧 plist 还在 | `launchctl bootout system/com.zfan.fand` 后重装 |
| 温度不降 | 曲线档位/环境 | `fand --dry-run --once` 看计算；检查进风口 |

---

## 9. 已知问题 / 未做

| 项 | 说明 | 影响 |
|---|---|---|
| `0x63` 倒计时 | P1 实测恒 0，未实现续期 | 若某些固件版本有倒计时，靠 fand 的“重接管”兜底 |
| EC 清手动位 | 插拔 AC 时见过一次 `0x0e→0x08`；已加 5 s 重接管 | 已缓解，未再复现 |
| 功耗墙 `0x37/0x38` | 已实测可写：25/35/45 W 分别钳在 ±0.5 W；见 §14.1 | 已启用（App 滑条 + cpuctl 自动） |
| SMC 风扇键 | 未实现（`AppleSMC` 无风扇 key） | 第三方风扇 App 看不到风扇；本方案不依赖 |
| `kern.cpufreq` | APERF/MPERF 估算，读数不可靠（见过 3471/5140） | 判断限频用 `kern.cppc max` + `cpupower` + 温度 |
| 曲线主观调参 | 85°C 以上才 90%，重载时仍可能到 85–90°C | 可按需把 75–84 档调高 |
| EC 温度脏读 | 插拔 AC 时 `0x57` 偶发 `0xF2`(242°C)，撞上「≥92°C 立即 90%」→ 插电瞬间狂转约 70 s | 已修：fand 只接受 5–110°C（异常忽略并记日志）；kext 改用 `ec_read_stable(0x57)`（下次重启生效） |
| EC 手动锁死 | 目标可读回但风扇不执行；重启钩子已验证能清手动位；见 §14.3 | 已缓解（冷却 + 10 s 节流） |
| 重启进 Windows | 关机（S5）已实测正常；重启（热复位）钩子同样覆盖，但未单独复测 | 若异常，进 Windows 前改用关机 |
| `/options` 面包屑 | 本机始终写不进 `ecfan-shutdown`（关机时 NVRAM/DT 写入不可靠） | 仅诊断用，以 Windows 风扇行为为准 |

---

## 10. 风险与回滚成本

| 操作 | 风险 | 回滚 |
|---|---|---|
| 装/换 kext | 低（不自动写 EC）；最坏开机卡住 | 删 ESP kext + config 条目，或 `install.sh rollback` |
| 风扇手动写 | 中：EC 可能拒绝/抽风 | `fan auto`；kext 租约 30 s 兜底；硬断电 |
| CPPC 写 | 低：SMU 自动配压，不改电压 | `cpuctl performance` / `kern.cppc_set=reset`；重启复位 |
| SSDT-AC 替换 | 低：只影响 `_PSR`；最坏电源显示错 | `fix-ssdt-ac.sh rollback` + 重启 |
| 改 config | 中：写坏无法引导 | 全量备份 + `install.sh restore` |

---

## 11. 决策记录

1. **为什么不用 SMC 风扇键**：本机 `AppleSMC` 没有风扇 key，且写 SMC 需要逆向键协议；EC 直写有上游同板验证，风险更低。
2. **为什么不用 WMI `WMAA/GM29`**：上游实测 macOS 下 `WMAA` 会死锁/无效，EC `0x37/0x38` 才是纯固件路径。
3. **为什么限频用 CPPC 而不是 P-State**：CPPC 让 SMU 自己配压，安全；P-State 表（`0xC0010064`）不碰。
4. **为什么风扇用用户态守护**：曲线可改、可观测、崩溃有租约兜底；kext 只做原语，避免内核里跑策略。
5. **为什么 fork 而不是直接用上游**：上游 0.2 有 2 个真 bug（手动位判断恒假、auto 退出无效）+ 无看门狗；fork 修完再装（见 `FORK.md` S1–S7）。
6. **为什么换 SSDT-AC**：旧版 `_PSR` 在 macOS 读不到 `R400`，只能等轮询；作者 v2 读 EC `0x40` 并 `_Q20` 通知，1–2 s 生效。

---

## 12. 附录

### 12.1 sysctl 一览

| 名字 | 权限 | 说明 |
|---|---|---|
| `kern.ecfan` | RO | `fan1 fan2 cpu gpu t2 ctrl srp1 srp2 manual err` |
| `kern.ecfan_set` | RW | `auto` / `0–100`（0 需 kext 0.2.9；>58 °C 自动回 20%） |
| `kern.fanhb` | RW | 心跳（租约续期） |
| `kern.cppc` / `kern.cppc_set` | RO/RW | CPPC 状态 / `reset|eco|office|balanced|full|min:max:epp|max=N|mhz=M` |
| `kern.ecpl` / `kern.ecpl_set` | RO/RW | 功耗墙读 / `15–55|default|unlimited`（已启用，写 0x37/0x38） |
| `kern.cpupower` | RO | 封装功率 W（RAPL） |
| `kern.cpufreq` | RO | 估算频率 MHz（不可靠） |
| `kern.ecdump0/1` | RO | EC `0x00–0xFF` 转储（诊断用，勿频繁） |

### 12.2 文件位置

```text
ESP/EFI/OC/Kexts/ECFanPMIO.kext
ESP/EFI/OC/ACPI/SSDT-AC.aml                  # 作者 v2，260 B
/usr/local/bin/fand  /usr/local/bin/cpuctl
/usr/local/bin/fan                            # Zfan CLI
/Library/LaunchDaemons/com.zfan.fand.plist
/Library/LaunchDaemons/com.zfan.cpuctl.plist
~/Library/LaunchAgents/com.zfan.cpuctl.app.plist
/Applications/CPUctl.app
/var/log/fand.log  /var/log/cpuctl.log
/Users/Shared/.cpuctl-mode
/Users/shang/EFI-Backups/…
```

### 12.3 上游与许可

- 上游：https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06 `zfan/`，基线 commit `fa5850a`（2026-12-10），MIT；
- fork 差异与补丁清单：`tools/fanctl/FORK.md`；
- 本项目脚本同为 MIT 兼容使用；上游 `LICENSE` 保留在 `tools/fanctl/upstream/LICENSE`。

### 12.4 时间线

```text
12-09 上午   调研（Zfan / NullMoth / RyzenAdj / nbfc）→ 实施计划
12-09 17:2x  fork Zfan，修 S1/S2/S3/S5/S6，kext 编译 61,104 B
12-09 17:36  全量备份 ESP（695 文件/441 MB）→ 装 kext/CLI → 重启
12-09 17:42  P1 实测：手动/自动/租约/180 s 稳定
12-09 17:47  fand 上线；17:53 EMA 平滑；18:15 重启验证自启
12-09 18:02  CPPC 3.0 GHz 上限上线
12-09 18:07  CPUctl 菜单栏 App + 登录自启
12-09 18:14  SSDT-AC 旧版→作者 v2
12-09 18:21  fand 重接管/单实例/TERM 修复
12-09 18:25  重装 fand
12-10 12:35  四档 office/balanced/full 上线
12-10 13:5x  风扇手动锁存根因（0x62 重进）→ kext 0.2.2
12-10 14:43  开机静音 60 s（fand）
12-10 14:25  小组件点击 → cpuctl://popover 弹窗；隐藏菜单栏图标
12-10 17:1x  进 Windows 风扇不转 → 关机清理方案（0.2.3/0.2.4 用户态+简单内核钩子）
12-10 18:2x  0.2.5 匹配 PNP0C09 进 PM 树；0.2.6 关机重试+CPPC reset（debugDelay 3 s）
12-10 19:02  备份改只备份 ESP/EFI（修 .Spotlight ditto 失败）
12-10 19:19  0.2.6 关机进 Windows：风扇/频率恢复正常
12-10 21:40  0.2.7（debugDelay 500 ms，Version 9）安装并加载
12-10 22:08  Windows 实测风扇随温度正常触发，问题闭环
```

---

*本文档由实测数据整理；系统实时状态以 `sysctl kern.ecfan` / `kern.cppc` 与两个日志为准。*

## 13. 跨系统关机清理（2026-12-10，kext 0.2.5–0.2.7）

### 13.1 问题

macOS 关机进 Windows 后，风扇不转（EC 手动位残留），只有 OMEN Hub 选“最大”才转；CPU 显示 2.5 GHz（后确认是任务管理器空载显示基频，属正常，不是锁频）。

### 13.2 根因 `[已验证]`

- 上游 Zfan 的“退出清空 EC”是**用户态**行为（App 退出 / `fan auto`）。系统关机时 GUI App 常被 SIGKILL，`applicationWillTerminate` 不保证执行；只用 `fan` CLI 时更没人清。
- 上游 kext 只有 sysctl + `start/stop`，没有 `systemWillShutdown`；personality 匹配 `IOResources`，不在 PM 树里，内核关机通知到不了它。
- 关机尾段 EC 已准备进 S5，单次写 `0x62=0` 可能被忽略。

### 13.3 修复

- personality：`IOProviderClass=IOACPIPlatformDevice`、`IONameMatch=PNP0C09`、`IOProbeScore=2000`、`IOMatchCategory=ECFanPMIO`；
- `start()`：`PMinit()` + `provider->joinPMtree(this)` + `registerPowerDriver(this, gPmStates, 2)`，并 `setProperty("pmTree", true)` 便于检查；
- `systemWillShutdown`（poweroff / restart）→ `do_shutdown_hook()`：`ec_fan_auto()` 重试 3 次（间隔 150 ms）+ `cppc_reset_full()`（min=lowest、max=highest、epp=0）；
- `debugDelay`：0.2.6 = 3000 ms（诊断用），0.2.7 = 500 ms；`fand` trap 仍会 `kern.cppc_set=reset`，LaunchDaemon `ExitTimeOut=10` 兜底。

### 13.4 验证 `[已验证]`

| 时间 | 项目 | 结果 |
|---|---|---|
| 12-10 19:19 | 0.2.6 关机进 Windows | 风扇自动、频率正常 |
| 12-10 22:08 | Windows 负载 | 温度升高风扇正常触发，EC 自动模式已恢复 |
| 12-10 21:40 | 0.2.7 加载 | `debugDelay=500`、`pmTree=Yes`、`CFBundleVersion 9` |

### 13.5 运维注意

- `/options` 面包屑在本机写不进（`ioreg -rc ECFanPMIO` 看不到 `ecfan-shutdown`），**不要用它判断**，以 Windows 行为为准；
- 关机（S5）与重启（热复位）都覆盖；若重启进 Windows 异常，进 Windows 前改用关机；
- 若 `sysctl kern.ecfan` 不存在：kext 没加载，`sudo bash tools/fanctl/install.sh rollback` 后重启；
- 备份/恢复已改为只操作 `ESP/EFI`（不再 ditto 整个卷，避开 `.Spotlight-V100` 变动导致的失败）。

---

## 14. 2026-12-11～12 增量：App 3.x、功耗墙、EC 锁死

### 14.1 功耗墙（已验证）

- 寄存器：`0x37 OSPL` / `0x38 OSPT`，单位 1 W；写后立即生效；`0x39 OFPT` 读 0；`0x95 HPCM` 未使用。
- 实测（8 线程 `yes`，频率上限 3.3 GHz，RAPL 读数）：

| 写入 | 实测 |
|---|---|
| 25 W | 24.65 / 24.90 / 25.04 W |
| 35 W | 34.89 / 35.36 / 35.76 W |
| 45 W | 43.9–44.9 W |
| 55 W | 47.3 W（负载本身到顶，不是墙） |

- App：高级选项 → 功耗墙滑条 **15–55 W**，松手即写；每 2 s 从 `kern.ecpl` 回读同步，外部改过也会显示。
- `cpuctl`：电源变化时 AC → **55 W**、电池 → **25 W**；只在变化时写，AC 下手动设的值不会被周期覆盖。
- 恢复默认：`sudo sysctl kern.ecpl_set=default`（55 W）。

### 14.2 CPUctl App 3.x

- 菜单栏只显示温度；点击弹 **420 宽面板**：性能模式（自动/手动 + 频率滑条）、散热风扇（自动 / 温控曲线 / 手动拉条）、高级选项（EPP、功耗墙）、趋势图 / 环境自检 / 设置。
- 曲线编辑器：内嵌 6 点阶梯，横轴 40–90 °C、纵轴 0–100%，保存到 `/Users/Shared/.fand-curve`；改完不重启，下一轮 2 s 生效。
- 手动风扇：0–100%，进入手动时跟随当前实际转速，不套上次保存值；0% 需 kext 0.2.9（0.2.8 会钳到 30%）。
- 设置弹窗里含运行信息（kext / 守护 / 曲线路径 / 刷新率）。
- 细节：拖动滑条期间数字不被 2 s 刷新覆盖；EC 清位时手动模式最多每 10 s 重进一次。

### 14.3 EC 手动状态机锁死（已缓解；重启钩子可复位）

- **现象**：`ctrl=0x0e`、`srp1/2` 写入可读回，但 `fan1` 不跟随；`auto` / `0x62=0` / `0x34=0xFF` 也清不掉，风扇停在最后速度（常见 ~1880–1900）。
- **最可能原因**：高频 `0x00 ↔ 0x0E` 重进（旧 App 每 2 s 重写、EC 又频繁自清位），EC 在中间态收到目标写入 [假设]；`0xFF` 哨兵被当成 25500 RPM 次之。
- **恢复**：重启或彻底关机即可。2026-12-12 验证：0.2.9 + 重启钩子能清掉手动位，重启后手动/曲线恢复正常；若个别情况仍不跟随，再彻底关机。
- **已做缓解**：kext 仅当 manual bit=0 时重进，且 1.5 s 冷却；App 在 EC 清位后最多每 10 s 重进一次；进入手动不再套上次值。
- **未做**：完全不重进 + `0x63` 续期（`0x63` 语义未标定，待探）。

### 14.4 已知差异

- 曲线目标与 EC 自动值不一定相同：曲线用 EMA（τ≈20 s），EC 用自己的表；切换后短期转速会不同，不是故障。
- 风扇上调快、下降慢：EC 自身减速斜率；软件目标已即时下发，大跨度降速约 20–60 s。
- `kern.cpufreq` 仍是 APERF/MPERF 估算，不可靠；判断限频看 `kern.cppc max` + `kern.cpupower`。
