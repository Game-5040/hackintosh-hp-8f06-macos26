# 风扇控制与 CPU 调度/功耗管理：技术要求

> 适用机器：HP OMEN 16-ap1xxx（board `8F06`），Ryzen 9 9955HX（Zen5 Fire Range，16C/32T），macOS 26.7.3 (25G342)，OpenCore 1.0.8。
> 编写时间：2026-12-09。证据等级按 `AGENTS.md` 标注：`[已验证]` 有实测、`[假设]` 有推理无实测、`[猜测]` 仅直觉。

---

## 0. 先划清边界

| 目标 | 现在的状态 | 本文件的态度 |
|---|---|---|
| 读到风扇转速、CPU/GPU 温度、EC 里的功耗状态 | 部分可行（SMC 有温度，没有风扇） | **要**，且必须先做 |
| 让 macOS 看见风扇（`istat`/`Macs Fan Control` 能显示） | 不行，SMC 里没有 `F0Ac` 等键 | **要**，这是"能用"的最低标准 |
| 手动设定风扇转速 | 不行，不知道 EC 手动位 | **有条件地要**：读到手动位才做 |
| 限制 CPU 功耗（STAPM/PPT）、降噪降温 | 不行，缺 NMSMN kext + RyzenAdj | **要**，风险最低、收益最直接 |
| 改 macOS 线程调度（指定核心、调度策略） | 不现实 | **不做**，说明见 §2.4 |
| 风扇曲线按温度自定义 | 依赖上面两项 | **最后做**，做在用户态 |

一句话：**先做"看得见"，再做"改得动"，调度那部分只做功耗墙，不碰线程调度。**

---

## 1. 风扇控制

### 1.1 事实基础（为什么难）

- `[已验证]` macOS 侧 SMC 键里**一个风扇键都没有**：`FNum`/`F0Ac`/`F0Mn`/`F0Mx`/`F0Tg` 全部缺失，`SMCAMDProcessor` 只提供温度与电压。所以系统里任何风扇软件都看不到风扇。
- `[已验证]` ACPI 里的 `FAN0` 是个空壳：`_FSL` 只写 `FSLV`，不碰 EC；BIOS 的风扇控制完全在 EC 固件里，操作系统只能通过 EC 寄存器干预。
- `[已验证]` 同型号的 Linux 项目（`nbfc-linux`、OmenMon、`omen-fan`）确实靠写 EC 实现风扇控制，说明**寄存器存在且可写**：
  - 常见写入口：`0x2C`（XSS1，风扇占空比/档位）、`0x2D`（部分机型）；
  - 常见读回：`0x2E`（RPM 或百分比）、`0xB0–0xB7`（多风扇 RPM 表）；
  - 手动模式标志：`0x62`（OMCC）附近、`0x63`（XFCD）——**具体位没有公开文档，必须实测**。
- `[已验证]` 我们已经具备只读通道：`SSDT-ECRB`（`ECRB(offset)` 动态 OperationRegion 读一个字节）+ `ECProbe.kext` v0.3.0（默认惰性、boot-arg `ecprobe=1` 门控、45 s 后才读、每回调 8 字节、失败即停）。
- `[已验证]` 曾有一次教训：v0.2 在启动 8 秒后一次性读 384 字节 → **卡苹果标**；说明"EC 读太快"本身就能搞死启动。写入的风险只会更高。

### 1.2 分级交付（每级独立可用、独立回滚）

#### F0：只读遥测（已具备，需验证）
- **输入**：`ECRB` 方法。
- **输出**：IORegistry 发布 `EC000_0FF`、`EC3D0_3FF`、`EC500_54F` 三个窗口 + `FanState`（set/get 百分比、`man=`、两路 RPM）。
- **验收**：`sudo bash tools/ecprobe/install.sh install` → 重启 → `enable` → 重启 → 登录 45 s 后 `status` 能看到 `ECProbeState=done`、三个窗口非全零、`fan1`/`fan2` RPM 与 BIOS/Windows 读数相差 < 10%。
- **失败形态**：卡苹果标（EC 被读崩）、`ECProbeState=no-ECRB-method`（SSDT 没注入）、窗口全 0（偏移不对）。
- **代价**：每次验证 1 次重启；卡住需长按电源。

#### F1：让系统看见风扇（SMC 层，不动 EC）
- **需求**：写一个 VirtualSMC 插件（或独立 kext），注册 `FNum=2`、`F0Ac`/`F1Ac`（实际转速）、`F0Mn`/`F0Mx`（上下限）、`F0Tg`（目标）、`F0ID`。
- **数据来源**：F0 读到的 RPM；上下限先用保守常量（如 2000/6000），后续从 EC 读数修正。
- **验收**：`istat menus` / `Macs Fan Control` 能列出两个风扇并显示 RPM，数值随负载变化；**这一步不写 EC，风险接近零**。
- **依赖**：F0 必须先给出可信 RPM。
- **工作量**：`[假设]` 1–2 天（SMC 键的 keyinfo 格式是主要坑，VirtualSMC 源码里有 `SMCProcessor` 可抄）。

#### F2：手动设定转速（写 EC）
- **前置门槛（硬性）**：F0 必须**读到**手动模式位并确认语义——即"写某个位之后，风扇不再跟 EC 曲线走"。**读不到就停在这里，不做 F2。**
- **接口**：新增 `ECWR(offset, value)` SSDT 方法（`Store` 进动态 Region），权限只给内核侧；用户态通过 kext 的 `IOUserClient`（setFanPercent）下发。
- **安全联锁（缺一不可）**：
  1. 写值范围钳制在 `[固件下限, 100%]`，任何越界直接拒绝；
  2. 写入前先读回旧值，写入后 200 ms 读回校验，不一致即回滚；
  3. 连续 3 次写失败 → 停手并恢复自动模式；
  4. `stop()`/卸载/休眠唤醒后重新 arm，防止 EC 复位后停在半手动状态；
  5. 所有写操作有速率限制（≥ 1 s 一次），禁止在中断上下文写。
- **验收**：设 30% → 3 s 内 RPM 明显下降且稳定；设 100% → RPM 上升；`rollback` 后风扇回到自动曲线；连续 24 h 无异常；睡眠唤醒后仍可控（或明确记录"唤醒后需重新 arm"）。
- **失败形态**：风扇停转（**危险**，需立刻长按电源并清 NVRAM/回滚）、EC 锁死导致键盘/电源键异常、卡启动。
- **代价**：`[猜测]` 3–5 天，含至少 5–8 次重启；有一次"风扇不转"的实战风险。

#### F3：曲线控制（用户态）
- 守护进程按温度→占空比映射下发 F2；状态文件放 `/Users/Shared/fan.*`（沿用亮度守护进程的模式）。
- **验收**：负载上升 30 s 内转速跟上；温度回落 60 s 内降速；退出守护进程立即恢复自动。

---

## 2. CPU 调度与功耗管理

### 2.1 现状（为什么"调度"不能按字面做）
- `[已验证]` macOS 的调度器与 XCPM 都是闭源、且只认 Intel 的 `X86PlatformPlugin`；AMD 上 `machdep.xcpm.mode=0`，系统走的是"能跑就行"的通用路径。
- `[已验证]` 本机目前靠 `AMDRyzenCPUPowerManagement`（`wtf.spinach.*`）+ `SMCAMDProcessor` 提供 P-State 与温度；实测全核 4225 MHz、单核可达 5.4 GHz 档位（`[假设]`，未逐一验证）。
- 结论：**内核里没有合法的"改调度策略"接口**。`thread_policy_set` 只能从用户态对自己线程设亲和/QoS，kext 强行改属于越权，且 macOS 不保证遵守。

所以"CPU 调度技术要求"落地成三件事：**看得见（遥测）→ 限得住（功耗墙）→ 建议得了（QoS/亲和性，用户态）**。

### 2.2 C1：遥测（低风险，先做）
| 指标 | 来源 | 说明 |
|---|---|---|
| 每核频率 | MSR `0xC0010293`（CUR_FREQ）或 APERF/MPERF（`0xC00000E7`/`0xE8`） | 已有 `AMDRyzenCPUPowerManagement` 可读，先确认它发布到 IORegistry 的键名 |
| 封装功耗 | SMU PM Table（需要 SMN 访问）或 RAPL MSR `0xC001029B` | RAPL 在 AMD 上不一定可用，需实测 |
| 温度 | 已有：`TC0P/TC0D/TC0E/TC0F`、`SMCAMDProcessor` | `[已验证]` 空闲 82–83 °C、满负载 75.6 °C（读数本身可疑，需交叉验证） |
| 电流/功耗墙 | SMU mailbox 读 STAPM/PPT/TDC/EDC | 与 C2 共用通道 |

- **验收**：`tools/cpu/` 下一个脚本 40 行内打印"每核频率 + 封装温度 + 是否触发功耗墙"，与 `powermetrics`（Intel 才有）或 Windows 下 HWiNFO 的数值量级一致。

### 2.3 C2：功耗墙（收益最大，风险中等）
- **本质**：等价于 1401 里那个 "Ryzen Laptop Power Profile"，即 RyzenAdj 的 `--stapm/--slow/--fast/--tctl-temp`。
- **前置依赖（当前全缺）**：
  | 依赖 | 状态 | 获取方式 |
  |---|---|---|
  | `NMSMN.kext`（SMN/PCI 间接访问 + 调用者 entitlement） | 未安装 | 完整 NullMoth 驱动包内的 `nullmoth-setup.sh --ryzen-power on` |
  | `nmsmn=1` boot-arg | 未设置 | 同上脚本自动写 config + NVRAM |
  | RyzenAdj 构建（哈希 `a97c6b71…`） | 未安装 | 同上（脚本只接受白名单哈希） |
- **支持性**：`[已验证]` RyzenAdj v0.19.0 的 changelog 明确写了 "Add basic Dragon Range and Fire Range support"（PR #359），9955HX 属于 Fire Range，**在支持范围内**；但 "basic" 意味着不是所有 SMU 字段都有，需要 `--info` 实测。
- **技术要求**：
  1. 只通过 `nullmoth-setup.sh` 安装（它会备份 config、重建 aux KC 并校验、失败自动回滚），**不手写 kext 注入**；
  2. 限值必须满足 `sustained ≤ slow ≤ fast`，温度 50–100；
  3. 默认 profile（13/14/15 W @70 °C）对 9955HX 过于保守，首测用 `25:30:35:90`；
  4. 守护进程 30 s 一次的写入属于"持续覆盖"，关闭时必须显式 `off`（清 job + kext + boot-arg），不能只删守护进程。
- **验收**：`--info` 能读出 SMU 版本与当前限值；设定后 `Cinebench R23` 多核下降可测（预期 −40%~−60%）、满载温度下降、风扇噪音下降；`off` 后重启恢复原状。
- **失败形态**：`--info` 报 "not supported"（SMU 表不匹配，无害）；aux KC 重建失败（脚本回滚，需重启一次）；写入非法值导致死机（`[猜测]` 概率低，SMU 一般返回错误）。
- **代价**：`[假设]` 半天，2–3 次重启 + 1 次性能测试。

### 2.4 C3：调度建议（用户态，只做"建议"）
- 允许做：`QOS_CLASS_USER_INTERACTIVE` 提升交互线程优先级、绑定 DSH/IDE 到大核（`thread_policy_set` + `THREAD_AFFINITY_POLICY`）、`taskpolicy -c` 调优。
- **不做**：kext 里改调度器、劫持 `sched_*`、伪造 P-State 表去骗 XCPM——历史上这类做法只会得到"能开机但随机卡顿"的结果。
- **验收**：**不设硬指标**，只记录"某应用卡顿是否因跑在小核/低频"，作为 C1 数据的应用层结论。

---

## 3. 交付顺序与判定门

```
F0 只读探针 ──► F1 SMC 风扇键 ──► [门 A: 读到手动位?] ──► F2 写 EC ──► F3 曲线
C1 遥测 ─────► C2 功耗墙（独立，可并行）
```

- **门 A（硬门槛）**：F0 的 `EC000_0FF` / `EC500_54F` 窗口里，能定位到"写 0x2C 后转速不再跟曲线"的位。**过不了门 A，F2/F3 永久搁置**（与 `STATE.md` 的「永久不做：风扇转速控制」一致）。
- **优先级**：C2 > F1 > F0 验证 > C1 > （门 A 之后）F2/F3。理由：C2 收益（降温降噪）最直接、风险最低、不碰 EC。

## 4. 通用工程要求（两个方向都适用）

1. **一次改动 = 一个脚本 = 一次 sudo = 一次重启**；脚本必须 `install|status|rollback`。
2. 任何写操作前备份，写后回读校验，失败自动回滚。
3. 诊断输出 ≤ 40 行，不要求用户贴全量 `ioreg`。
4. 结论标证据等级；给方案必须写清失败形态与代价。
5. 实验结束清 ESP 上的临时 kext/config 条目与 `*.bak-*`。
6. 不碰 EC 的读取必须"慢而少"：单次 ≤ 8 字节、间隔 ≥ 5 ms、失败即停（v0.2 卡启动的教训）。

## 5. 现在的下一步（按优先级）

1. **C2 可行性预检**：`--info` 能不能识别 25G342 上的 Fire Range SMU（需要先有驱动包）。
2. **F0 验证**：`tools/ecprobe/install.sh install` → `enable`，把三个窗口 dump 出来。
3. **F1 设计**：拿 F0 的 RPM 数据后写 VirtualSMC 插件，先做到"系统看得见"。
