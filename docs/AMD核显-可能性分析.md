# AMD 核显驱动可能性分析（Ryzen 9 9955HX / Fire Range iGPU）

> **结论先行：现阶段装好可用双显卡仍然不可行，但社区已经出现多条探索路线。**
> 早先的三条阻塞里，「设备没暴露」这一条**已经消失**（现在系统能看见核显了，见第一节）；
> 社区也并非完全无人尝试 RDNA2 iGPU（见 3.3 节 6 个相关项目调研），但**目前没有任何项目**
> 能同时满足「裸机 + macOS 26.7.3 + `1002:13C0` (`gfx1036`) + 物理显示/与 NullMoth 共存」。
> 相比 Intel Xe + NVIDIA 已具备「核显主屏驱动 + 独显副卡」共存条件，AMD 端仍缺真机可用的核显驱动。
>
> 证据等级：`[已验证]` 实机数据 · `[假设]` 有推理未实测 · `[猜测]` 仅直觉

---

## 一、本机基线（本文所有结论的参照系）

| 项目 | 实测值 |
| --- | --- |
| 机型 | HP OMEN 16-ap1xxx，主板 **8F06**（ACPI `pci103c,8f06`） |
| SMBIOS 伪装 | `MacBookPro16,2`，board-id `Mac-5F9802EFE386AA28` |
| CPU | **AMD Ryzen 9 9955HX** 16 核 / 32 线程（Zen 5，Fire Range） |
| 内存 | 16 GB DDR5-5600（Samsung，单条） |
| 独立显卡 | **NVIDIA RTX 5070 Laptop 12 GB**，`10de:2d18`，PCIe **x8**，Metal 4 |
| 核显 | **AMD `1002:13C0` rev `0xd8`**（`gfx1036` / 2 CU / `DCN 3.1.5` / `SMU 13.0.5`，与 Granite Ridge 共用 IOD），ACPI `_SB/PCI0/GP17/VGA@0`，PCIe x16 `[已验证]` |
| 核显的音频功能 | `1002:1640`，class `0x040300`，ACPI `…/GP17/D02B@1`（同一颗芯片的 HDMI 音频） |
| 内屏 | 2560×1600 @240 Hz，HiDPI 1280×800，**由 NVIDIA 驱动**（Main Display） |
| 系统 | macOS **26.7.3 (25G342)** / Darwin 25.6.0 |
| 引导 | OpenCore 1.0.8，`PickerMode=External`、`PickerVariant=Acidanthera\GoldenGate`、`PickerAttributes=0x11` |
| 显卡驱动 | NullMoth **3.4.1**（`NVRM` / `NVRMFB` / `NVRMAGDC` / `NVAccel`），BAR1 开到 8 GB |


---

## 二、现在的状态：核显已经能被系统看见了

这一点和最初的分析不同，值得单独记一笔，因为它决定了「阻塞到底在哪」。

| 时间 | `ioreg` 里看到的 AMD 设备 | 说明 |
| --- | --- | --- |
| 2026-12-13 21:44 | 只有 `1002:1640 class=040300`（音频功能） | display function（`D026 _ADR 0x00080000`）在 PCI 上没枚举 |
| 2026-12-13 22:30 | `1002:13C0`（显示，x16）+ `1002:1640`（音频） | **display function 出现了** |

现在系统报告里它是这样一个设备 `[已验证]`：

```
Display:
  Type: GPU            Bus: PCIe        PCIe Lane Width: x16
  Vendor: AMD (0x1002) Device ID: 0x13c0 Revision ID: 0x00d8
  Kernel Extension Info: No Kext Loaded      ← 关键
```

`ioreg` 里它只匹配到一个 `AMDSupport` 节点，而 `AMDSupport` 的匹配条件是
`IOPCIMatch = 0x00001002&0x0000FFFF`——**任何 AMD 设备都会挂上这个通用 nub**，它不代表驱动工作。
真正干活的 `AMDRadeonX6000`（加速器）和帧缓冲一个都没 attach，所以是「看得见、动不了」。

**为什么会出现？** `[假设]` 固件的显卡模式变了（MUX / Hybrid）。`D026` 在 DSDT 里一直没有 `_STA`，
关掉它的是固件层；切换模式后 function 0 被枚举出来，而我们面板的 Main Display 仍然挂在 NVIDIA 上——
说明核显目前是**没有任何输出端口的「无头设备」**。

---

## 三、真正的阻塞：没有驱动

### 3.1 Apple 从没写过 AMD APU 核显驱动 `[已验证]`

直接读系统自带 RDNA2 驱动的白名单：

```
AMDRadeonX6000 / AMDRadeonX6000HWServices 的 IOPCIMatch：
0x7310 0x7312 0x7318 0x7319 0x731A 0x731B 0x731F
0x7340 0x7341 0x7343 0x7347 0x734F
0x7360 0x73A2 0x73A3 0x73AB 0x73BF 0x73E0 0x73E3 0x73FF
```

全是 **Navi 21/22/23 独显**的 id。核显的 `0x13C0`、`0x1640`、`0x1681`、`0x1506` **一个都不在**。
原因很朴素：Apple 卖过的 Mac 里没有一台是 AMD APU，这部分代码从来没写过。

### 3.2 NullMoth 的 `RDNA2iGPU` 处于实验性 bring-up，未在真机验证 `[已验证]`

这次要更正早先的说法：1401 的 `rdna2i` 列表**确实包含** `1002-13C0`：

```js
rdna2i: ["1002-1681","1002-164E","1002-13C0","1002-1506"]
vegaapu: ["1002-15DD","1002-15D8","1002-15E7","1002-1636","1002-1638","1002-164C"]
```

也就是说，本机现在是那个开关**认得的芯片**。结合 `nullmoth/nvidia-macos-driver` 的 `package/rdna2igpu` / `docs/RDNA2-IGPU.md` 与 `nullmoth-setup.sh`：

- 装一个 `RDNA2iGPU` kext（Lilu 插件，`MinKernel 25.0.0`，即 Tahoe 起）
- 加启动参数 `-nmrdna2igpu`（关掉它的开关是 `-nmrdna2igpuoff`）
- 实现思路比早期认知更进一步：它不仅做芯片识别，还从 Linux `amdgpu`（MIT）移植了 **SMU 13 电源管理层**，试图通过 Lilu 挂钩 Apple 原生 RDNA2 驱动栈
- 但目前仍明确处于 **experimental bring-up**（默认关闭），1401 的界面文字也写明「从未在真机上跑过」「失败时加 `-nmrdna2igpuoff`」，且不保证能接管 `1002:13C0` 的完整显示/加速路径。

### 3.3 社区相关项目逐一排查（2026-12 调研）`[已验证]`

本机核显的底层 IP 组合是 **`gfx1036`（2 CU，Radeon 610M 级别）+ `DCN 3.1.5` + `SMU 13.0.5`**。按这一硬标尺核对社区所有相关项目：

| 项目 | 路线 | 目标硬件 / 系统 | 能否用于本机双显卡 | 现状与阻塞 |
| --- | --- | --- | --- | --- |
| **NullMoth `RDNA2iGPU`**<br>(`nullmoth/nvidia-macos-driver` `package/rdna2igpu`) | Lilu 插件 + 移植自 `amdgpu` 的 SMU 13 电源层，挂钩 Apple RDNA2 驱动 | 含 `1002-13C0`；macOS 26 (Tahoe) 起 | ⚠️ **唯一同生态可低成本试一次，大概率无果** | 实验性 bring-up、默认关闭（`-nmrdna2igpu`），无真机日用验证 |
| **NullMoth `nmhybrid` + `NMGopFB`**<br>(`hy_amd_gop()`) | 接管固件 GOP 帧缓冲，独显渲染后拷回核显屏幕 | 白名单含 `13C0`/`164E`；macOS 26 | ❌ **不适合（开倒车）** | 给**无 MUX 混合本**保底点亮内屏用，**不是** AMD 硬件加速驱动；本机内屏已直连 RTX 5070 (240 Hz)，走它多一次跨卡拷贝且无核显加速 |
| **`icex/macos-raphael-igpu`**<br>(`RaphaelGPU.kext`) | Lilu 插件补丁预链接 AMD kext；已做出 Metal + IOSurface + H.264/HEVC 硬解硬编 | **Raphael (`164E`) / Granite Ridge (`13C0`)**；Sequoia (`24G830`) | ❌ **裸机 Tahoe 不可直接用** | 三大硬伤：① 针对 **Linux QEMU/KVM 直通虚拟机**（需匹配 KDK + 关 `csrutil`）；② **不支持物理显示器输出**（仅 Screen Sharing）；③ 目标是 Sequoia 而非 Tahoe 26.7.3，未测与 `NVRM` 共存 |
| **`FranciumOS-org/Radeonized`**<br>(`RembrandtGPU.kext` + `RBAMDFramebuffer`) | Lilu 插件 + 自定义帧缓冲；真机 Metal 3 + 亮度 + 高刷 | **Rembrandt (`1681`, 680M/660M)**；支持到 Tahoe 26 | ❌ **架构不对口** | Rembrandt 是 `gfx1035` + `DCN 3.1.2`，与本机 `gfx1036` + `DCN 3.1.5` + `SMU 13.0.5` IP 版本、CU 拓扑与 VBIOS 流程均不匹配 |
| **`ownback/Ryzentosh-GPU`**<br>(`RyzentoshGPU.kext`) | 号称 clean-room 单 kext 驱动（Metal / RADV / DCN 3.1.5 / 双卡 offload） | Navi 31 + Raphael (`gfx1036`)；Tahoe | ❌ **未完工（研究原型）** | README 明确标注研究阶段（*“Nothing here is ready to install yet”*），由 AI agent 工作流构建，无可用发行版 |
| **`AppleHax/NootedRed`** / **`Cobalt64`** | `NootedRed` 已迁 `git.chefkiss.dev/AppleHax`；`Cobalt64` 攻 RDNA3/4 独显 | Vega/GCN 核显；RDNA3/4 独显 | ❌ **不支持** | `NootedRed` 至今官方仍不支持 RDNA2/RDNA3 核显；`Cobalt64` 不做 `13C0` |

### 3.4 对比：为什么 Intel Xe + NVIDIA 能做双卡共存，而 AMD `1002:13C0` 暂时不行 `[已验证]`

社区里确实有人在做 **Intel Xe 核显 + NVIDIA NullMoth 独显共存**（例如同用 WTLWireless 的 Legion 5 Pro 2025 / Intel ARL-HX 方案），但这套路目前**不能直接平移到 AMD `1002:13C0`**：

1. **Intel 侧是「1 + 1 共存」**：Intel 侧已经有能在 macOS Sequoia / Tahoe 裸机独立点亮 eDP 内屏、跑通 Metal 硬件加速与 UMA 零拷贝回读的核显驱动（`WhateverXe` / `WhateverXe Graphics` + `NMIntelFB`），且 Apple 原生系统里本就保留了完整的 Intel 核显帧缓冲与多卡调度框架；NullMoth 侧只需用 `NVPrimarySelector` / `nmhybrid` 做好主副卡匹配和避免帧缓冲冲突即可共存。
2. **AMD `1002:13C0` 侧仍是「0 + 1」**：缺的不是「和 NullMoth 怎么共存」，而是 **AMD `gfx1036` (`1002:13C0`) 在裸机 macOS 26 上还没有 `WhateverXe` 的对等物**——没有任何稳定驱动能在裸机 Tahoe 上接管 `DCN 3.1.5` 物理 eDP 屏并跑稳 Metal。
3. **本机额外现实约束** `[假设]`：
   - 本机当前最大显示痛点是 **RTX 5070 12 GB 在 NullMoth 3.4.1 上的 12.4× 页表性能 Bug（HiDPI 10.5 fps）**。若核显只能做无头副卡，WindowServer 仍走主 GPU，**救不了 HiDPI 卡顿**；
   - 就算未来有驱动把内屏切给核显，9955HX 核显只有 **2 CU（610M 级别）**，推 2560×1600 HiDPI @ 240 Hz 本身性能也很吃紧，而同机型 RTX 5060 8 GB 已实测单卡即可 4.37 ms 流畅跑 HiDPI `[已验证]`。

**未来值得重新评估的信号**（满足任一条再动手）：
- NullMoth `RDNA2iGPU` 在 `13C0` / `164E` 真机上出现实测成功的 `AMDRadeonX6000` attach 报告；
- `icex/macos-raphael-igpu` 走出 QEMU/KVM + Sequoia，补齐裸机 Tahoe 26 与 `DCN 3.1.5` 物理显示支持；
- `FranciumOS-org/Radeonized` 从 Rembrandt (`gfx1035`) 正式扩展到 Raphael / Granite Ridge / Fire Range (`gfx1036`)。

---

## 四、如果一定要试：路怎么走、代价多大

| 阶段 | 做什么 | 预期结果 | 代价 |
| --- | --- | --- | --- |
| 0 | ~~BIOS 开核显~~ | **已经完成了**：`1002:13C0` 现在可见 | — |
| 1 | 打开 1401 的 RDNA2iGPU 开关 | 装 kext + `-nmrdna2igpu`；可能什么都不发生，也可能卡启动 | 1 次重启 + 失败要 `-nmrdna2igpuoff` 才能进系统 |
| 2 | 把 `0x13C0` 伪装成 Navi 的 id 让它 attach | 寄存器/固件接口完全不同 → 卡代码或 panic | 每次实验 1 次重启 |
| 3 | 自己写 APU 驱动（GFX + VCN + 电源管理） | 才可能真正可用 | NullMoth 级别工程量（NVIDIA 从零到能用以「年」计） |

**阶段 2 是死路**：Apple 的 RDNA2 驱动绑定的是 Navi 的具体固件接口、IP 版本表、SMU/PSP 通信，
不是「芯片是 RDNA2」这个概念。伪装 id 只会让驱动拿着错的地图去摸硬件。

---

## 五、就算成功了，能换来什么

内屏由 NVIDIA 直连并正常工作，所以核显的价值不在「点亮屏幕」，而在：

- **硬解**：VideoToolbox 的 AV1/HEVC 可以交给核显，省电、降噪。`[猜测]` 收益有限。
- **无头计算**：Metal 上的轻量任务卸载。但 Quartz 合成走主 GPU，日常观感不会变。
- **外接输出**：OMEN 的 HDMI 通常直连 dGPU，USB-C 的 DP 是否走核显需要实机确认 `[假设]`。

代价：与 NVIDIA 驱动共存时的电源管理 / PCI 资源 / 显存映射冲突；唤醒路径多一个设备参与
（本机睡眠本来就是薄弱环节）；一旦内屏被核显接管而它没有驱动 → 黑屏。

---

## 六、建议

**现阶段不做双显卡。** 阻塞不是「怎么和 NVIDIA 共存」，而是「`1002:13C0` (`gfx1036`) 在裸机 macOS 26 上还没有类似 Intel `WhateverXe` 的可用核显驱动」。

- 1401 的 `RDNA2iGPU` 开关：是唯一同生态可低成本试一次的项，但**预期是大概率无变化或卡启动**；要试务必先确认 ESP 的 `EFI/OC` 已通过 `tools/oc/restore-oc.sh` 完整恢复并备好启动 U 盘，准备好 `-nmrdna2igpuoff` 逃生。
- 不要尝试往本机裸机 Tahoe 26.7.3 硬装 `Radeonized`（架构不匹配）、`macos-raphael-igpu`（KVM+Sequoia+无物理屏）、`Ryzentosh-GPU`（未完工）或 `NMGopFB`（会倒退掉独显直连）。
- 精力更值得投的事：跟进 NullMoth 上游修复 **RTX 5070 12 GB 12.4× 页表 Bug**（根本解决 HiDPI）、**睡眠（S3 实测）**、以及必要时像朋友 EFI 一样在 `DeviceProperties` 加 `disable-gpu` 屏蔽闲置核显降功耗。

---

## 七、复核命令（都在本机跑过）

```bash
# 1. 核显显示功能是否可见：要看到 class=030000 的那一条
ioreg -rw0 -c IOPCIDevice -l | python3 -c '
import sys, re
for b in sys.stdin.read().split("+-o ")[1:]:
    v = re.search(r"\"vendor-id\" = <([0-9a-f]+)>", b)
    d = re.search(r"\"device-id\" = <([0-9a-f]+)>", b)
    c = re.search(r"\"class-code\" = <([0-9a-f]+)>", b)
    if not (v and d): continue
    vid = int.from_bytes(bytes.fromhex(v.group(1)), "little")
    did = int.from_bytes(bytes.fromhex(d.group(1)), "little")
    cls = int.from_bytes(bytes.fromhex(c.group(1)), "little") if c else 0
    if vid == 0x1002 or cls == 0x030000:
        print(f"  {vid:04x}:{did:04x} class={cls:06x}")
'

# 2. 有没有驱动真的 attach（要看到 AMDRadeonX6000，而不是只有 AMDSupport）
ioreg -l -w0 | grep -E "class (AMDRadeonAccelerator|AMDFramebuffer|AMDSupport)"

# 3. Apple 的 RDNA2 驱动认哪些 id（对照有没有 13c0）
plutil -extract IOKitPersonalities json -o - /System/Library/Extensions/AMDRadeonX6000.kext/Contents/Info.plist | \
  python3 -c 'import json,sys; d=json.load(sys.stdin); s=set(); [s.update(v.get("IOPCIMatch","").split()) for v in d.values()]; print(sorted(s))'

# 4. 1401 的 RDNA2iGPU 认哪些 id
grep -o 'rdna2i[^;]*' /Applications/1401.app/Contents/Resources/app.js | head -1
```

---

*建立 2026-12-13 21:40；22:35 修订（核显 display function 已可见、1401 列表含 13C0、补充本机基线）；22:55 增补（`gfx1036`/DCN 3.1.5/SMU 13.0.5 规格、6 个社区 RDNA2 iGPU 项目调研、与 Intel Xe + NVIDIA 双卡共存路线对比及未来重评信号）。*
