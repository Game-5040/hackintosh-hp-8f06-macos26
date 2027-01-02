# HP OMEN 16（8F06 · Ryzen 9 9955HX + RTX 5070）黑苹果 macOS 26 Tahoe 实战记录

> **毕业归档下载（[Releases `v1.0.0`](https://github.com/Game-5040/hackintosh-hp-8f06-macos26/releases/tag/v1.0.0)）**：已打包发布 **脱敏双模式完整 EFI**（`HP-OMEN-8F06-EFI-v1.0.0.zip`，OpenCore 1.0.8 RELEASE + 独显 240 Hz / 核显 240 Hz DSC 双配置模板，已通过 `ocvalidate`）与 **全套 8 组用户态控件与补丁包**（`HP-OMEN-8F06-Apps-and-Patches-v1.0.0.zip`，含 `OMEN Control v1.0.2`、`NVMTLDriver PerfPack + PR #757/#756`、`AMD610MShim v1.2`、`ACPMicPlugin`、`s0ix-agent`、`caps.dylib`/`sidecar-fit`、亮度持久化、`bt-ssv-pin`）。
>
> **联合维护姊妹仓库（强烈推荐先看）**：[**xiaoyizpast/Hackintosh-OMEN-8f06**](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06)（同主板 `103c:8f06` · RTX 5060/5070，由 [@xiaoyizpast](https://github.com/xiaoyizpast) 与 [@Game-5040](https://github.com/Game-5040) 联合维护，提供开箱即用的 GUI 安装器、Zfan 3.x、OpenCore 1.0.9、240 Hz HiDPI 与连续互通套件）。  
> **本仓库定位**：记录这台 RTX 5070 Laptop 12 GB 样机从 **macOS 15 → 26 全新安装**一路排障、反汇编、写自研驱动与踩坑取证的完整工程档案。
>
> - **当前系统与驱动基线（2027-01-02）**：**macOS 26.7.3（25G342）** · OpenCore **1.0.8 RELEASE** · **双显卡免 BIOS 三模式一键切换**（独显直连 NullMoth **3.4.1** 240 Hz + `NVMTLDriver PerfPack P2-Async` + `NVMTL_FC_SPEC=0` ⇄ 仅核显 **AMD Radeon 610M `1002:13C0`** `RembrandtGfx` **A3.23** **240 Hz eDP DSC** + 醒后 `1200 MHz` `dispclk` 保活 + 池化 GTT v2.5 + `AMD610MShim` v1.2 + 独显 0 W 物理断电 + 零黑闪关背光连续 S0ix 睡眠 + **59 fps 无线随航** ⇄ 混合双显）· `SleepHalt` **2.13.5** + `s0ix-agent`（真 32 核 CC6 日用睡眠、纯电池 `BTP=0x0000` 零 1 Hz SCI 合盖深睡、Phase 6 运行期 CC6 + 610M 降频 + ASPM L1 纯电池桌面 **`56.2 W → 37.9 W`**）· `OMEN Control` **v1.0.3**（原生 macOS 26 液态玻璃硬件控制中心 + 深度省电引擎）· `WTLWireless` **0.15.5**（纯净上游 `awdl-full-test` `3fc9f12`）· `BlueToolFixup` 2.7.2 · `LegionBtFix` 0.3.0 · `BtLeDlFix` 1.4.0 · `BtRpaFix` **0.3.2**（上游 Issue #42 根治，已退役 `bt-ssv-pin`）。
> - **本机原创独立开源组件**：
>   - **AMD 610M 核显满血驱动补丁 + 免进 BIOS 三模式 GPU MUX 一键切换**（`GpuMuxSwitch.efi` 纯 UEFI 驱动 + `RembrandtGfx` **A3.23** 240 Hz eDP DSC / 醒后 `1200 MHz` `dispclk` 保活 / GTT v2.5 / `WS VRAM cap=180 MB` + `AMD610MShim` v1.2 零 `os.dmgs1` 异步垫片 + `SleepHalt` v2.13.5 独显 0 W 断电 + 连续 S0ix 睡眠 + 59 fps 核显随航）：[Game-5040/gpumux-610m-macos](https://github.com/Game-5040/gpumux-610m-macos)
>   - **S0ix / Deep Idle 现代待机睡眠 & Phase 6 深度省电完整方案**（`SleepHalt.kext` **v2.13.5** + `SSDT-LPS0` + `s0ix-agent`：全 32 核真 CC6 `0x414` + `fixcbase=1`、纯睡 `~6.9 W`、电池合盖 `BTP=0x0000` 零 1 Hz SCI + fail-open 开盖秒醒、RTX 5070 物理断电、0 RPM 停扇、运行期 CC6 + 610M 降频 + 17/17 PCIe ASPM L1 压至 `37.9 W`）：[Game-5040/s0ix-sleep-macos](https://github.com/Game-5040/s0ix-sleep-macos)
>   - 原生 macOS 26 液态玻璃硬件控制中心（**v1.0.3**：风扇曲线 / CPPC 限频 / 功耗墙 / 免 F10 GPU 切换 / 实时刷新率 / 0.0% 隐藏后台 CPU / 深度省电引擎 CC6+ASPM+自动降刷 / 桌面小组件）：[Game-5040/omen-control-macos](https://github.com/Game-5040/omen-control-macos)
>   - 内置麦克风与 Siri（ACP6x PDM DMA kext v0.2.3 + HAL DSP 插件，支持 S0ix 睡醒恢复）：[Game-5040/acp6x-pdm-macos](https://github.com/Game-5040/acp6x-pdm-macos)
>   - Blackwell GPU 温度读取（SMC `TG0D`/`TG0P`）：[Game-5040/gputemp-macos](https://github.com/Game-5040/gputemp-macos)
>   - 关机变重启修复（xHCI PME + D3hot）：[Game-5040/s5usbkill-macos](https://github.com/Game-5040/s5usbkill-macos)
>   - 连续互通相机能力位垫片（v1.1 进程白名单 + Metal 预热）：[Game-5040/continuity-camera-caps](https://github.com/Game-5040/continuity-camera-caps)
>   - 随航虚拟屏 HiDPI 与 `1x1 bounds` 模糊死锁自愈守护：[Game-5040/sidecar-fit-macos](https://github.com/Game-5040/sidecar-fit-macos)
>   - AMD 触控板 GPIO 电平门控轮询 + 硬件 `Scan Time` 时间戳（146 Hz 零丢帧）：[Game-5040/voodooi2chid-amd-gpiopoll](https://github.com/Game-5040/voodooi2chid-amd-gpiopoll)
>   - NullMoth v3.4.1 `NVMTLDriver` 零残影性能优化包（`P2-Async`，绕过 `QuartzCore` 128-Pass 同步墙，`32.2 → 54.5 fps`，已锁定 `NVMTL_FC_SPEC=0`）：[Game-5040/nvmtl-perfpack-macos](https://github.com/Game-5040/nvmtl-perfpack-macos)
> - **当前主要缺口 / 已知边界**：电源键睡眠呼吸灯受限于硬件 `SLP_S0#` 不可软件控制；核显 2-CU 在 macOS 26 台前调度多窗口重度模糊下受限于物理像素填充算力（~35–55 fps）。（NullMoth 3.4.1 默认玻璃图标残影已通过合入上游 PR #757 + #756 彻底修复！）

## 机器基线

| 项目 | 值 |
|---|---|
| 机型 | **HP OMEN 16-ap1xxx**（主板 ID `8F06`，ACP `compatible` 报 `pci103c,8f06`） |
| CPU | AMD Ryzen 9 9955HX 16-Core（Zen 5, Fire Range） |
| 独立显卡 | NVIDIA GeForce RTX 5070 Laptop GPU 12 GB（`10DE:2D18`，GB206，PCIe Gen4 ×8） |
| 集成核显 | AMD Radeon 610M（`1002:13C0` rev `0xd8`，`gfx1036` / 2 CU / DCN 3.1.4 / 512 MB UMA，**已满血驱动 240 Hz eDP DSC + GTT v2.5 + `AMD610MShim` v1.2 + 免 BIOS 三模式切换 + 连续 S0ix 睡眠 + 59 fps 无线随航**） |
| 屏幕 | 2560 × 1600 @ 240 Hz（eDP） |
| 网卡 / 蓝牙 | MediaTek MT7925（Wi-Fi PCI `14C3:7925`，蓝牙 USB `0E8D:8C38`，ACP `1022:15E2` rev `0x62`） |
| 声卡 | Realtek ALC245（HDA `0x10EC0245`） |
| 系统 / SMBIOS | macOS **26.7.3 (25G342)** / Darwin 25.6.0 · `MacBookPro16,2` |
| 引导 | OpenCore **1.0.8 官方 RELEASE** |

## 结果总览（2027-01-02 实测）

| 功能 | 状态 | 方案 |
|---|---|---|
| 显示 / Metal 加速 | ✅ | NullMoth NVIDIA 驱动 **3.4.1**（内置 Blackwell NVENC） |
| GPU 温度 | ✅ | 自研 `GPUTemp.kext`：读 Blackwell THERM `0xAD0A90..0xAD0AA4`，发布 SMC `TG0D`/`TG0P`（见[第三节](#三显卡nullmoth-341gpu-温度与当前已知-bug)） |
| 硬件背光（亮度） | ✅ | `nvrmacpibl=1` + 自建 LaunchDaemon/Watchdog 记住亮度（见[第六节](#六硬件背光与亮度持久化)） |
| HiDPI / 240 Hz 缩放 | ✅ | `nvfbhidpi=1 nvfbdsr=1` + Display Override 解锁全档位 @ 240 Hz；**16 GB Static BAR1**（`ResizeGpuBars=14` + `ResizeAppleGpuBars=-1` + `-nvrmkeepbar1`）将 5070 12 GB 纹理页表从 `54.1 ms` 提速 **13.0×** 至 **`4.10 ms`**，叠加 5 项安全缓存 + Electron `--disable-zero-copy` + **`NVMTLDriver PerfPack P2-Async`**（绕过 `QuartzCore` 128-Pass 同步墙，访达台前调度 `32.2 → 54.5 fps` +69%、零残影零闪屏，见[第三、四节](#四hidpi-与-240-hz-显示缩放)） |
| AMD 核显 (`1002:13C0`) & 免 BIOS 三模式切换 | ✅ | 原创 [`gpumux-610m-macos`](https://github.com/Game-5040/gpumux-610m-macos)（`RembrandtGfx` **A3.23** + `AMD610MShim` **v1.2** + 纯 UEFI 驱动 `GpuMuxSwitch.efi` + `SleepHalt` **v2.13.5**）：免进 BIOS 一键切换 `igpu`（610M **`1440×900 HiDPI @ 240 Hz eDP DSC`** + 醒后 `1200 MHz` `dispclk` 保活零花屏/零 `stamp 40` 超时 + 独显 `01:00.0` `D3hot → PG00._OFF` 物理断电 **0 W**）/ `discrete`（RTX 5070 240 Hz）/ `hybrid`；合并上游 `v1.2.1` **池化 GTT v2.5** + `WS VRAM cap=180 MB`（`allocFail=0`、`gartUsedBytes` -75%）+ 仅作用于 `WindowServer` 的零 `os.dmgs1` 128-Pass 异步垫片（0 Safari `SIGBUS` / 0 Sandbox Deny）+ **连续 S0ix 睡眠（400 MHz 降频 + 真关背光 + 零黑闪）** + **核显 59 fps 无线随航**（见[第五节](#五amd-核显100213c0满血驱动免-bios-三模式切换与-s0ix-睡眠)） |
| Wi-Fi | ✅ | `WTLWireless` **0.15.5**（纯净上游 `awdl-full-test` `05331d4` + `53911c3` + `awdlDataRxBaToMs=36`） |
| 蓝牙 | ✅ | `WTLWireless.Bt` 0.15.5 + `BlueToolFixup` 2.7.2 + `LegionBtFix` 0.3.0 + `BtLeDlFix` 1.4.0 + `BtRpaFix` **0.3.2**（上游 Issue #42 根治 `EBADEXEC 85` 与核显快启动 USB 竞态，已退役 `bt-ssv-pin`） |
| AirDrop / 通用控制 / Watch 解锁 | ✅ | 纯净上游 AWDL + BLE 修复：`MtkAwdlSync` 命中率 **99.23%**，AirDrop 双向 30–45 MB/s，通用控制、Watch 解锁、iPhone 5 GHz 热点全部可用（见[第八节](#八连续互通与随航完整方案)） |
| 无线 / 有线 Sidecar（随航） | ✅ | 独显态 NullMoth 3.4.1 硬件 **NVENC HEVC 420**（`SidecarFix-NV`：**60 fps、`Enc_time 5.9–7.9 ms`、`drop_fps=0`**）；核显 `igpu` 断独显态自动切换 **`SidecarFix-Xe`**（`x264 + native420 + VBV=16000` + `waitUntilScheduled`：**`2732×2048` HiDPI 59 fps、`Enc_time 12.9–15.4 ms`**）+ 原创 [`sidecar-fit-macos`](https://github.com/Game-5040/sidecar-fit-macos) 守护（全屏/边栏/触控栏/Apple Pencil 全通，见[第八节](#八连续互通与随航完整方案)） |
| 连续互通相机 / 特效 / 桌上视角 | ✅ | 原创 [`continuity-camera-caps`](https://github.com/Game-5040/continuity-camera-caps) v1.1（进程白名单 `caps.dylib` + Metal 同步预热）：QuickTime / FaceTime / 人像影室光特效 / 无线桌上视角均可用 |
| 音频输出 | ✅ | `AppleALC` 1.9.9 + `SimpleHDA` 1.0.0 + layout 11；NullMoth `NMXAudio` 同步接管 ALC245 输出 |
| 内置麦克风 / Siri / 听写 | ✅ | 自研 [`acp6x-pdm-macos`](https://github.com/Game-5040/acp6x-pdm-macos) **v1.1.0**（`ACPCapture.kext` 0.2.0 + `ACPMicPlugin.driver`：512 点 vDSP STFT 双麦 GSC 波束成形 + 双窗 MCRA-2 底噪 + 持续长音保护，12.4 dB 风扇阶跃 0% 误触发 / `-69.5 dBFS`，暴露 `'imic'` 控件过 Siri 门槛，见[第十节](#十内置麦克风与-siri自研-acp6x-pdm-驱动)） |
| USB 端口映射 | ✅ | `USBToolBox` + 手工修正 `UTBMap`（9 端口，内部端口 255，见[第十一节](#十一usb-端口映射)） |
| 触控板 | ✅ | 自编 [`voodooi2chid-amd-gpiopoll`](https://github.com/Game-5040/voodooi2chid-amd-gpiopoll)（`vi2cgp=1`）：AMD GPIO pin 8 电平门控 1 ms 轮询 + 硬件 `Scan Time` 时间戳，**146.3 Hz / 0 丢帧 / 主机抖动降 17.6×**（见[第十二节](#十二触控板从盲轮询丢帧到-146-hz-零丢帧gpio-电平门控与-scan-time)） |
| 电池 / 充电状态 / CPU 名称 | ✅ | `SSDT-AC`（26 上实时更新）+ `RestrictEvents`（`AMD Ryzen 9 9955HX`） |
| 关机断电 | ✅ | 自研 [`s5usbkill-macos`](https://github.com/Game-5040/s5usbkill-macos)（PM 树 `systemWillShutdown` 清 xHCI PME + D3hot，见[第十四节](#十四关机变重启自研-s5usbkillkext)） |
| 风扇曲线 / CPPC 限频 / 功耗墙 | ✅ | 原生 macOS 26 液态玻璃控制中心 [**`omen-control-macos`**](https://github.com/Game-5040/omen-control-macos)（SwiftUI + Liquid Glass + WidgetKit，取代旧版 `CPUctl.app` / `Zfan.app`，内置 9955HX 实测标定、4 层防开机狂转、S0ix 睡眠停扇交接与免 F10 核显/独显切换）+ 上游 [Zfan](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06) `ECFanPMIO.kext`（见[第十五节](#十五风扇曲线cpu-频率上限与-ec-功耗墙)） |
| Windows / Ubuntu 三系统引导 | ✅ | `BlessOverride`（Windows）+ `OpenLinuxBoot` + `Ext4Dxe`（Ubuntu 直启内核） |
| 睡眠（S0ix / Deep Idle）& 电池续航 | ✅ | 自研 [`s0ix-sleep-macos`](https://github.com/Game-5040/s0ix-sleep-macos)（`SleepHalt.kext` **v2.13.5** + `SSDT-LPS0` + `s0ix-agent` + `ACPCapture` v0.2.3）：全 32 核真 CC6/PC6（`inb 0x414` + `fixcbase=1`, `loops=1`, 纯睡 `~6.9 W`）+ 电池合盖 `ec_clear_btp()` 消除 1 Hz `_Q22` SCI 与 fail-open 开盖秒醒 + RTX 5070 物理断电 + 0 RPM 停扇 + **Phase 6 运行期深度省电引擎（CC6 + 610M 600 MHz + 17/17 PCIe ASPM L1，纯电池桌面 `56.2 W → 37.9 W`）**，见[第十六节](#十六s0ix-现代待机睡眠自研-sleephaltkext--s0ix-agent) |
| 玻璃图标渲染残影 | ✅ | 已通过叠加 NullMoth 上游 [PR #757](https://github.com/nullmoth/nvidia-macos-driver/pull/757) + [PR #756](https://github.com/nullmoth/nvidia-macos-driver/pull/756) 至 [`nvmtl-perfpack-macos`](https://github.com/Game-5040/nvmtl-perfpack-macos) 并清 IconServices 缓存彻底修复 |

---

## 目录

- **第一阶段：系统安装与多系统引导**
  - [一、迁移路径：15.8.1 → 26.7.x（全新安装，不是原地升级）](#一迁移路径1581--267x全新安装不是原地升级)
  - [二、OpenCore 1.0.8 RELEASE、三系统引导与两个通用坑](#二opencore-108-release三系统引导与两个通用坑)
- **第二阶段：显卡、显示、核显与亮度**
  - [三、显卡：NullMoth 3.4.1、GPU 温度与当前已知 Bug](#三显卡nullmoth-341gpu-温度与当前已知-bug)
  - [四、HiDPI 与 240 Hz 显示缩放](#四hidpi-与-240-hz-显示缩放)
  - [五、AMD 核显（`1002:13C0`）满血驱动、免 BIOS 三模式切换与 S0ix 睡眠](#五amd-核显100213c0满血驱动免-bios-三模式切换与-s0ix-睡眠)
  - [六、硬件背光与亮度持久化](#六硬件背光与亮度持久化)
- **第三阶段：无线、蓝牙与连续互通全家桶**
  - [七、Wi-Fi 与蓝牙：`WTLWireless` + 蓝牙修复栈](#七wi-fi-与蓝牙wtlwireless--蓝牙修复栈)
  - [八、连续互通与随航完整方案](#八连续互通与随航完整方案)
- **第四阶段：音频、外设与整机电源/散热**
  - [九、音频输出：macOS 26 移除 AppleHDA 后的方案](#九音频输出macos-26-移除-applehda-后的方案)
  - [十、内置麦克风与 Siri：自研 ACP6x PDM 驱动](#十内置麦克风与-siri自研-acp6x-pdm-驱动)
  - [十一、USB 端口映射](#十一usb-端口映射)
  - [十二、触控板：从盲轮询丢帧到 146 Hz 零丢帧（GPIO 电平门控与 Scan Time）](#十二触控板从盲轮询丢帧到-146-hz-零丢帧gpio-电平门控与-scan-time)
  - [十三、电池状态与关于本机 CPU 名称](#十三电池状态与关于本机-cpu-名称)
  - [十四、关机变重启：自研 `S5UsbKill.kext`](#十四关机变重启自研-s5usbkillkext)
  - [十五、风扇曲线、CPU 频率上限与 EC 功耗墙](#十五风扇曲线cpu-频率上限与-ec-功耗墙)
- **第五阶段：未解决项与完整参考**
  - [十六、S0ix 现代待机睡眠：自研 `SleepHalt.kext` + `s0ix-agent`](#十六s0ix-现代待机睡眠自研-sleephaltkext--s0ix-agent)
  - [十七、当前最终配置参考与驱动版本管理](#十七当前最终配置参考与驱动版本管理)
  - [十八、踩坑清单（速查）](#十八踩坑清单速查)
  - [十九、参考项目与致谢](#十九参考项目与致谢)
  - [二十、后续计划与许可免责](#二十后续计划与许可免责)

---

---

# 一、迁移路径：15.8.1 → 26.7.x（全新安装，不是原地升级）

## 先说结论

**这台机器无法通过软件更新升级到 26。** 我们试过官方推荐路径，全部失败，最后采用的是：

```
1. 保留 15.8.1 不动
2. 全新安装 26.7.1 到一个新的 APFS 卷（双系统）
3. 从 15 里把 NVIDIA 驱动"写进" 26（文件复制 + 开机自动安装）
```

## 试过但失败的路径：软件更新 + 1401 的 Tahoe 准备

按 [NullMoth 1401](https://github.com/nullmoth/1401) 的文档，正确流程是：

1. 安装 `1401-Mac-*.dmg`
2. 点 **「Prepare this Mac for Tahoe」** —— 它会：
   - 把 NVIDIA 驱动升级到最新（自带 Tahoe 构建）
   - **停用（park）驱动**（安装期间不能有第三方显卡驱动占着 GPU）
   - **缩小 GPU BAR**（`ResizeAppleGpuBars 0` / `ResizeGpuBars -1`）
3. 走 **系统设置 → 通用 → 软件更新** 升级

**实际遇到两个失败：**

| 阶段 | 现象 |
|---|---|
| 准备阶段 | 弹窗「**未能准备软件更新。请重试。**」，`/Library/Updates` 里一个包都没下载 |
| 强行换完整安装器 | 安装器跑到「**剩不到一分钟**」卡死不动 |

可能的原因（未逐一验证）：

- 系统做过 SIP 定制（`csr-active-config 0x0A43`）+ AMFI 绕过（`amfi=0x80`）
- `/Library/Extensions` 里存在第三方驱动（NVIDIA），升级时要迁移它们
- 26 对 SMBIOS / 系统卷密封的要求更严

> 结论：**这台机器上，跨大版本"原地升级"走不通，别在这上面耗时间。**

## 实际采用的路径：全新安装到新卷

```
原盘布局（1 TB）
├── ESP              536 MB
├── Windows (NTFS)   214.8 GB
├── Data (NTFS)      674.7 GB
└── APFS 容器        ← 15.8.1

安装 26 之后
├── ESP
├── Windows
├── Data
├── APFS 容器 disk1   53.7 GB   ← 新装的 26.7.1
└── APFS 容器 disk2  134.2 GB   ← 原来的 15.8.1（完整保留）
```

**好处**：

- 15.8.1 原样保留，随时可以回退
- 26 装坏了删掉重来即可
- 两个系统独立，互不影响

**代价**：

- 26 里是**全新的系统**，没有驱动、没有音频、没有 Wi-Fi/蓝牙 —— 这些都要重装（见后文各节）
- 引导器要用能同时识别两个系统的 OpenCore

> 无线这套（`WTLWireless` + `LegionBtFix`）对系统构建是**白名单匹配**的：装成白名单外的小版本，
> 原生前端会拒绝加载（Wi-Fi 退回以太网端口、没有菜单），`bluetoothd` 也可能反复崩。
> 现在用 26.7.3（25G342）没问题，但每次升级小版本后都要回来确认一次（见第七节）。

## 关键：驱动要"从 15 写进 26"

新装的 26 里没有任何 NVIDIA 驱动，启动后只有一个鼠标光标（见下一节）。而看不到界面就进不了终端，
所以驱动是**在 15 里操作、由 26 自己完成安装**的：

```
在 15.8.1 里：
  1. 把驱动包完整解压到 26 的 /Users/Shared/nullmoth/
  2. 往 26 的 /Library/LaunchDaemons/ 放一个开机启动项
  3. 在 26 的 /Library/Extensions/ 里预先把 kext 放好

重启进 26：
  4. 开机时 LaunchDaemon 自动执行官方 install.sh
  5. install.sh 在 26 内部重建内核集合（这一步必须发生在 26 里）
  6. 脚本自动重启

第二次进 26：有画面了
```

详细原理与踩坑见下一节。

## 后续：回收 15.8.1 的空间

确认 26 稳定运行几天后，可以删除旧系统并把空间并入 26（**不可逆**，删前请确认个人文件已备份）：

```bash
# 1. 确认 disk2 是那个 134.2 GB 的旧系统容器
diskutil list disk2

# 2. 删除旧系统的整个 APFS 容器（含其中的 Time Machine 备份卷）
sudo diskutil apfs deleteContainer disk2

# 3. 把释放出来的连续空间并入 26 的容器（0 = 用满所有可用空间）
sudo diskutil apfs resizeContainer disk1 0

# 4. 验证
diskutil list && df -h /
```

本机结果：26 的容器从 **53.7 GB 扩到 187.9 GB**，可用空间从 14 GB 变成 138 GB。

> 注意：删除后就没有可回退的旧系统了，唯一救援介质是 1401 安装 U 盘和事先备份的 EFI。

---

# 二、OpenCore 1.0.8 RELEASE、三系统引导与两个通用坑

## 原理

```
固件 → EFI/Microsoft/Boot/bootmgfw.efi   （被替换成 OpenCore 引导器，24576 字节）
     → OpenCore 菜单
     → Select Windows 时按 BlessOverride 跳到 bootmgfw-orig.efi（原版引导器，3086680 字节）
```

## 步骤

1. 把原版 `bootmgfw.efi` 备份成 `bootmgfw-orig.efi`
2. 用 OpenCore 的 `BOOTx64.efi`（24576 字节）替换 `bootmgfw.efi`
3. `config.plist → Misc → BlessOverride` 加一条：

```
\EFI\Microsoft\Boot\bootmgfw-orig.efi
```

## Ubuntu：不要用 GRUB，让 OpenCore 自己起内核

装 Ubuntu 之后会出现两个问题，其实同一个根因：

1. macOS 进不去了（卡 `Halting on critical error`）；
2. OC 里选 Ubuntu 还要过一道 GRUB 菜单，图标也不对。

**根因**：Ubuntu 安装器会把 `EFI/Boot/bootx64.efi` 换成自己的 shim（966,768 字节，和 `EFI/ubuntu/shimx64.efi` 一模一样），固件于是走 shim→GRUB，OpenCore 根本没被加载；而 macOS 的 `boot.efi` 由 GRUB 拉起时，`boot\System\Library\KernelCollections\...` 这个只有 OC 才有的卷前缀就不成立，于是 `LD.LKC|R.2` 之后直接 `Halting on critical error`。

**做法**（`UEFI → Drivers` 两条，顺序在前）：

```
Ext4Dxe.efi        40960 B   ← 读 ext4
OpenLinuxBoot.efi  69632 B   ← 直接发现内核 + initrd
```

然后删掉手工的 `Misc → Entries`（指向 `\EFI\ubuntu\grubx64.efi` 的那条），OC 就会自己扫出 Linux 内核。想改条目名和图标，在 **ext4 根**写 BLSpec：

```bash
# Ubuntu 里执行（/boot 在 ext4 根上）
sudo mkdir -p /loader/entries
cat <<EOF | sudo tee /loader/entries/ubuntu.conf
title Ubuntu
version 7.0.0-44-generic
linux /boot/vmlinuz-7.0.0-44-generic
initrd /boot/initrd.img-7.0.0-44-generic
options root=PARTUUID=<你的 root 分区 PARTUUID> ro quiet splash
EOF

sudo cp /boot/efi/EFI/OC/Resources/image/Acidanthera/GoldenGate/Ubuntu.icns /.VolumeIcon.icns
echo Ubuntu | sudo tee /.contentFlavour
```

四个坑：

- **驱动条目要克隆完整字段**：手写 `Path/Enabled/LoadEarly/Arguments` 会被 `ocvalidate` 判 `Missing key Comment` / `HideVerbose`，`Serialisation returns 5 errors`；
- **`RequestBootVarRouting` 在 1.0.8 里不存在**，写进 `Misc → Boot` 或 `Misc → Security` 都报 `No schema for ...`；
- **BLSpec 只能放 ext4 根，不能放 ESP**：放 ESP 上 OC 会先读它、再去 ext4 找内核，日志里是 `LNX: /boot/vmlinuz-... not found`，条目必废；
- **别动 `PickerAttributes` 的 `USE_VOLUME_ICON` 位**：macOS 条目的图标唯一来源就是 Preboot 里的 `.VolumeIcon.icns`，去掉这一位 macOS 图标会变回通用图标。

还有一个容易误判的现象：在 Ubuntu 里**改过刷新率**之后 warm reboot，macOS 会卡 Logo 或直接 `Halting on critical error`；不改刷新率、或者改完**关机**（ACPI S5 真断电）就没问题。刷新率是 GPU/面板的运行时状态，不落盘，warm reset 不会复位它。

### Windows 引导的两个坑

- **`Misc → Entries` 只接受 UEFI 设备路径**，写文件路径会报"路径无效"。文件路径要用 `BlessOverride`。
- 如果复制的 EFI 里 `BlessOverride` 是空的，Windows 就进不去（表现为 OC 菜单里没有 Windows 条目）。

## 引导：把 1401 的 DEBUG 构建换成官方 RELEASE

1401 生成的 EFI 里，`OpenCore.efi` 是 **DEBUG 构建**（`872,448` 字节，版本串 `DBG-109-2026-10-19`）。它会在读 config **之前**先往屏幕上打十几行 `OC:` 横幅：

```
OC: Starting OpenCore...
OC: Loaded configuration of 62798 bytes
OCS: Missing key Base, context <Patch>!
OC: Watchdog status is 0
```

这些行来自 OpenCore 自己的初始化代码，**config 里的 `Misc → Debug → Target` 管不到**（`Target` 要等日志系统初始化后才生效，那已经是第 15 行之后的事了）。想彻底去掉只有换 RELEASE 构建：

```
1. 下载 OpenCore-1.0.8-RELEASE.zip，取 X64/EFI/OC/OpenCore.efi（626,688 字节）
2. 同版本的 BOOTx64.efi / OpenRuntime.efi / OpenCanopy.efi / ResetNvramEntry.efi 一起换
   （版本不一致会被拒载，这一组要整组换）
3. 换之前跑一遍 ocvalidate，把 config 修干净
```

`Misc → Debug → Target` 的位含义（顺带记一下）：

| 位 | 去哪 |
|---|---|
| `0x01` | 日志文件 |
| `0x02` | **屏幕 console** |
| `0x04` | DataHub |
| `0x08` | 串口 |
| `0x40` | 文件（非易失） |

本机用 `65`（`0x41` = 文件 + 日志，关掉屏幕）。换成 RELEASE 后，`opencore-*.txt` 里只剩下 boot.efi 自己写的 `AAPL:` 行。

整套替换脚本见 [`tools/oc-release-swap/install.sh`](tools/oc-release-swap/install.sh)（会先备份整个 `EFI` 再动手，并生成 `rollback.sh`）。

## 两个通用 OpenCore 坑

## ① `NVRAM → Add` 不会覆盖已存在的变量

OpenCore 日志里会这样写：

```
OCVAR: Setting NVRAM 7C436110-...:boot-args - ignored, exists
```

**只写不存在的键。** 所以想让配置里的 `boot-args` 生效，必须在 `NVRAM → Delete` 里同时登记这个键：

```xml
<key>NVRAM</key>
<dict>
  <key>Add</key>    <dict> ... boot-args = "-v ... 你的参数" ... </dict>
  <key>Delete</key> <dict> ... <array><string>boot-args</string></array> ... </dict>
</dict>
```

否则内核拿到的永远是 NVRAM 里残留的旧值 —— 我们就是这样"明明改了配置却没生效"查了半天。

## ② `MinKernel` / `MaxKernel` 用的是 Darwin 内核版本，不是 macOS 版本

| macOS | Darwin |
|---|---|
| 15 Sequoia | 24.x |
| **26 Tahoe** | **25.x** |

所以限制"只在 macOS 26 加载"要写 `MinKernel = 25.0.0`，写 `26.0.0` 永远不会匹配。

---

# 三、显卡：NullMoth 3.4.1、GPU 温度与当前已知 Bug

驱动仓库：<https://github.com/nullmoth/nvidia-macos-driver>

## 为什么需要"开机自动安装"

macOS 26 全新安装完成后，这个卷里**没有任何 NVIDIA 驱动**。首次启动的表现为：

> **只有一个鼠标光标，屏幕全黑。**

这里有个容易误判的细节：**能看到鼠标光标，说明 WindowServer 已经在跑**（画光标就需要帧缓冲），
所以不是"完全没有显示驱动"，而是**帧缓冲接管了、但画面没有合成出来**。

对比 macOS 15：在同样没有驱动的情况下，15 能显示一个**完整的软件渲染桌面** ——
Dock、菜单栏都在，只是动态壁纸加载不出来，显示成白底。这说明 15 的基础帧缓冲 + WindowServer 软件渲染是能用的。

到了 26，这条回退路径失效了：只剩光标，桌面出不来。具体是驱动模型变化还是别的原因，尚未确认，
但这已经不是"没驱动"能解释的了 —— 更像是 26 在无硬件加速时放弃合成桌面。

无论原因如何，结果一样：**看不到界面，也就进不了终端**，只能让系统**自己**在开机时把驱动装上。

## 关键坑：内核集合必须在目标系统里构建

驱动装到 `/Library/Extensions` 后，需要进内核集合（`AuxiliaryKernelExtensions.kc`）才会加载。我们一开始想从 15 系统跨卷给 26 构建，**全部失败**：

| 尝试 | 结果 |
|---|---|
| 从 15 把 kext 拷进 26 的 `/Library/Extensions` | 内核集合没重建，驱动不加载 |
| `kmutil install -R "/Volumes/Mac OS 26 - Data"` | 静默无效（集合文件没变） |
| `kmutil install -R "/Volumes/Mac OS 26"` | 静默无效 |
| `kmutil create` 从 15 跨卷构建 | 集合里嵌入的是 `/Volumes/...` 临时路径，26 启动时找不到 |

官方文档 [docs/MULTI-GPU.md](https://github.com/nullmoth/nvidia-macos-driver/blob/main/docs/MULTI-GPU.md) 说得很清楚：

> an isolated preflight collection can embed `/var/tmp/.../repo/*.kext` in `_PrelinkBundlePath` … **The next boot found the temporary paths and loaded none of the NVIDIA components.**

**集合里的路径必须是永久路径**（`/Library/Extensions/...`），所以只能在 26 里面构建。

## 解决方案：开机自动安装

没有画面就进不了终端，于是用 **LaunchDaemon 在开机时跑官方 `install.sh`**：

1. 把官方驱动包（`nullmoth-nvidia-<版本>.tar.gz`，注意要**完整解压**，包含 `SHA256SUMS`）放到 `/Users/Shared/nullmoth/`
2. 装一个 LaunchDaemon，开机执行：

```bash
#!/bin/bash
exec >>/var/log/nullmoth-bootinstall.log 2>&1
rm -f /Library/LaunchDaemons/com.nullmoth.bootinstall.plist   # 只跑一次
cd /Users/Shared/nullmoth/pkgroot && ./install.sh
/sbin/shutdown -r now
```

3. 重启后 26 会自己装完并重启，第二次启动就有画面了

> **踩坑记录**：第一次失败是因为我只解压了 `Library/` 和 `Users/` 两个目录，
> 缺了 `SHA256SUMS`、`MANIFEST.txt`、`VERSION`，安装器第 2 步完整性校验直接拒绝：
> `STOP: SHA256SUMS mismatch: re-download the package`。
> **一定要整包解压。**

## 驱动版本

`NVRM` / `NVRMFB` / `NVRMAGDC` 是通用部分，`NVAccel` 按系统分构建（`kexts/15`、`kexts/26`）。一路升上来的版本：

| 版本 | 关键变化 |
|---|---|
| 2.5.2 | 我们最早用的一版，`kexts/15` + `kexts/26` 分目录 |
| 2.6.3 | HiDPI「看起来像」尺寸（#354）、Dock/控制中心模糊修复（#363）、屏幕旋转 |
| 2.7 | **自带 Tahoe HD Audio 驱动**（`NMXAudio`，Realtek + NVIDIA HDMI/DP）、ARM apps 翻译器、内核 panic 修复 |
| 2.8 | 开源内核模块换到 **620.70.06**、DLSS 4/4.5 走 MetalFX、Metal 4 对象模型 |
| 2.9 | 关机/重启前把 GPU 静默、BAR 还给固件（#488）；笔记本亮度启动时不再覆盖已保存值（#525）；240/300Hz 面板 |
| 3.1 | 曾用稳定基线（26.7.3） |
| **3.4.1** | **当前使用中（26.7.3）**：原生内置 Blackwell NVENC（`com.nvmtl.videoencoder.hevc.nvenc`）、配合 `nvfbdsr=1` 支持非整倍 HiDPI |

版本之间不是只改 bug：2.7 把音频接管了，2.8 换的是内核模块本体，2.9 动的是关机路径 —— 升级前先看 release notes 再决定。

## GPU 温度：自研 `GPUTemp.kext`

驱动的 `NVAccel` 里有一个温度定时器，每 250 ms 读一次 TSENS，逻辑写死在反汇编里：

```
0001413b  movl 0x20460(%rax), %r14d     ; 固定偏移 0x20460
00014145  shrl $0x8, %r15d
00014150  andl $0x1ff, %r15d            ; 合法范围 1..125 °C
```

本机（GB206）这个偏移返回 `0xbadf1100`，于是日志只有一行就结束：

```
NVAccel: temperature: TSENS raw=0xbadf1100 outside 1..125 C -- not publishing
```

所以 `ioreg -rc NVAccel` 的 `PerformanceStatistics` 里永远没有 `Temperature(C)`。1401 也不读温度（`Resources/app.js` 里 `PerformanceStatistics`/`temperature` 都是 0 次命中），`Stats` 的 SMC 键白名单里也没有我们要的键 —— 想看温度只能自己读。

Blackwell 的温度不在 `0x20460`，而在 THERM 块 `0xAD0A90..0xAD0AA4` 六个 DWORD 里，每个是 Q8.8（低 16 位 = °C × 256，有效时高 16 位带 `0x4000` 标志）：

| 偏移 | 含义 |
|---|---|
| `+0x00` / `+0x04` / `+0x08` / `+0x0C` | 四个 die 传感器 |
| `+0x10` | 六个里的最大值（hotspot） |
| `+0x14` | edge（核心边缘） |

`GPUTemp.kext`（1.0.0，只读，不碰 `NVAccel`）就是读这六个字，然后发布两套：

- IORegistry：`TempS1..S6`、`TempMax`、`HeaderMask`/`RangeMask`/`ValidMask`
- SMC（`sp78`）：**`TG0D`**（edge）、**`TG0P`**（hotspot），任何认这两个键的工具都能显示

实测（macOS 26.7.3，`HeaderMask = 0x3F` 六个全有效）：

| 状态 | `TG0D` edge | `TG0P` hotspot |
|---|---|---|
| 空载 | 57.12 °C | 59.25 °C |
| 20 秒 Metal 压测 | 71.62 °C | 76.90 °C |
| 停止负载 8 秒 | 62.84 °C | 65.00 °C |

安装与验证：

```bash
kmutil showloaded | grep GPUTemp                 # org.shang.driver.GPUTemp (1.0.0)
ioreg -rc GPUTemp -w0 | grep -E "TempS|HeaderMask"
smcread TG0D TG0P                                # sp78 raw=391e => 57.12 °C
bash tools/gputemp/tools/temp.sh                 # 或换个能常驻的菜单栏 app
```

驱动与源码：[Game-5040/gputemp-macos](https://github.com/Game-5040/gputemp-macos)（MIT，含 `install.sh`、`GPUTempBar` 菜单栏程序与 `smcread`；[v1.0.0](https://github.com/Game-5040/gputemp-macos/releases/tag/v1.0.0) 有编译好的 zip，不需要 Xcode）。

一个顺带的结论：把驱动的偏移从 `0x20460` 换成 `0xAD0A90`，它原有的 `(raw >> 8) & 0x1FF` 正好能解出 `0x39 = 57 °C` —— 也就是说上游只需要按芯片选偏移，不需要改算法。

## NullMoth 3.4.1 当前已知 Bug 汇总（本机实测）

截至 **NullMoth 3.4.1**（GSP `620.70.06` / macOS `26.7.3`），本机（RTX 5070 Laptop 12 GB，`10DE:2D18`）已取证的驱动层缺陷如下（详细英文复现与数据见 [docs/issue-5070-12gb-vaspace-12x.md](docs/issue-5070-12gb-vaspace-12x.md) 与 [docs/分辨率与HiDPI-完整记录.md](docs/分辨率与HiDPI-完整记录.md)）：

| # | 现象 / Bug | 实机证据（`[已验证]`） | 当前状态 / 规避方式 |
|---|---|---|---|
| 1 | **RTX 5070 12 GB 默认 8 GB BAR1 无法启用 Static BAR1，GPU 页表慢 12.4×（HiDPI 掉至 10.5 fps）** | 与同主板 HP OMEN 16 `8F06` + **RTX 5060 8 GB**（`10DE:2D19`，逐字节 SHA-256 相同的 3.4.1 二进制与配置）对照：`3200×2000` Private Metal 纹理分配/释放 5060 仅 **`4.37 ms`**，5070 在 8 GB BAR1（`scanout by-handle`）下高达 **`54.1 ms`**。反汇编证实 `NVRM::placeLargeBar1()` 硬编码自动放大封顶 8 GB（`0x2000`），导致 12 GB 显存无法进入 `static-bar1` | **已根治（2026-12-15）**：OpenCore 设 `ResizeGpuBars=14` + `ResizeAppleGpuBars=-1` + `boot-args` 加 `-nvrmkeepbar1`（见 [`tools/hidpi/test-bar1-16g.sh`](tools/hidpi/test-bar1-16g.sh)），启用 **16 GB Static BAR1** 后 `3200×2000` 骤降至 **`4.10–4.20 ms`（提速 13.0×）**；唯一纯视觉代价是开机早期进度条定格 ~5–8 s 等 `NVRMFB` 接管，已向 NullMoth 提议上游将自动上限扩至 16 GB |
| 2 | **默认（玻璃）图标样式下部分系统图标串图层/残影** | 3.1 → 3.4.1 持续复现（非早期 #363 Dock 模糊问题，见上游 issue #89） | 系统设置 → 外观/图标样式切为「透明」可绕过 |
| 3 | **Blackwell GPU 温度不进 `PerformanceStatistics`** | `NVAccel` 硬编码旧架构偏移 `0x20460`，GB206 读回哨兵值 `0xbadf1100` 放弃上报 | 已用自研 [`GPUTemp.kext`](https://github.com/Game-5040/gputemp-macos) 读取 `0xAD0A90..0xAD0AA4` 发布 SMC `TG0D`/`TG0P` 绕过 |
| 4 | **重启/休眠唤醒后屏幕亮度复位 100%** | `NVRM` 的 `publishBacklight()` 未持久化上次亮度，唤醒后数百毫秒还可能二次覆写 | 已用 `brightness-early` + `brightness-watch` 守护绕过（见[第六节](#六硬件背光与亮度持久化)） |
| 5 | **NVENC `444f` 编码极慢；随航 `CGVirtualDisplay` 重配卡 `1x1 bounds` / 回退 `2560×1440`** | `2732×2048` 实测：`NVMTL_NVENCVT=1` 下 `420f` 仅 **`4.5–5.3 ms/帧`**，但 `444f` 首帧初始化 `4.9 s`、稳态 `55–75 ms/帧`；随航切换布局时 `WindowServer` 报 `Can't run fallback without surface` 与 `1x1 bounds`（导致黑边或永久模糊） | 随航强制用硬件 HEVC **420**（`SIDECARFIX_MODE=420`）+ 自研 [`sidecar-fit-macos`](https://github.com/Game-5040/sidecar-fit-macos) 常驻守护秒级自愈 |
| 6 | **非整倍 HiDPI 重采样缺 AIR 变体** | 日志报 `UberResampleLanczosFragmentBGRA has no AIR — cannot be reflected`，回退通用路径 | 优先使用整倍 `1280×800` HiDPI 或 `1×` 模式 |
| 7 | **`nvrm610.conf` 实验池参数风险 & Electron 零拷贝风暴** | ① `NVMTL_IMAGE_POOL=1`、`NVMTL_PRIVATE_POOL=1`、`NVK_HUGEPAGE=1` 会引发严重瓦片花屏，`OverrideFbSize`/`RMInstLoc` 已证伪；<br>② Electron/Chromium（如 Antigravity）默认 `--enable-zero-copy` 在 NullMoth 下每帧重建 `11.5 MB` `IOSurface` 触发 ~50 次/秒内核 `os_map_kernel_space` 风暴 | 永久禁用花屏项；`nvrm610.conf` 使用已验证 0 花屏的 **5 项安全缓存**（见 [`tools/hidpi/tune-nvrm-conf.sh`](tools/hidpi/tune-nvrm-conf.sh)）；Electron 应用加 `--disable-gpu-memory-buffer-compositor-resources --disable-zero-copy` 与 `NVRM_EVENT_WAIT=1`（见 [`tools/hidpi/antigravity-smooth.sh`](tools/hidpi/antigravity-smooth.sh)） |

---

# 四、HiDPI 与 240 Hz 显示缩放

> 完整测试矩阵、采样堆栈与 `nvrm610.conf` 对比见 [docs/分辨率与HiDPI-完整记录.md](docs/分辨率与HiDPI-完整记录.md)；RTX 5070 12 GB vs RTX 5060 8 GB 对照取证见 [docs/issue-5070-12gb-vaspace-12x.md](docs/issue-5070-12gb-vaspace-12x.md)。

## 1. 解锁 240 Hz 全档位 HiDPI（`nvfbhidpi=1 nvfbdsr=1` + Display Override）

早期 3.1 阶段只用 `nvfbhidpi=1` 时，系统列表只暴露整倍 2×（`1280×800`）。升级到 **NullMoth 3.4.1** 并配合 [@xiaoyizpast](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06) 的方案后，完整解锁步骤为：

1. **boot-args**：启用 `nvfbhidpi=1 nvfbdsr=1`（`nvfbdsr=1` 解锁非整数倍渲染后备缓冲，如 `3200×2000`；内屏固定 240 Hz 时**不要**开 `nvfbvrr=1`）。
2. **Display Override**：使用 `tools/display-hidpi/install.sh`（源自 `Hackintosh-OMEN-8f06`）为内屏生成 `/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-9e5/DisplayProductID-cd1`。
3. 重启后「显示器」即完整出现 `1280×800` / `1440×900` / `1600×1000` / `1680×1050` / `1728×1080` / `1920×1200` / `2048×1280 @ 240 Hz` HiDPI 选项。

## 2. RTX 5070 12 GB HiDPI 卡顿三步根治实录（`10.5 fps → 153.8 fps`，`[已验证]`）

此前本机 RTX 5070 12 GB 在任意 HiDPI 档位仅 `10.5 fps`，而同主板 RTX 5060 8 GB 完全丝滑。2026-12-15 通过逐层排查与反汇编定位出**三大叠加瓶颈**并全部解决：

1. **根因 #1 — 16 GB Static BAR1（解决 12.4× 页表退化，[`tools/hidpi/test-bar1-16g.sh`](tools/hidpi/test-bar1-16g.sh)）**：
   - OpenRM 仅在 `BAR1 ≥ VRAM` 时启用 `scanout static-bar1`。5060（`8151 MB ≤ 8192 MB`）默认命中；5070（`12231 MB > 8192 MB`）被 `ResizeAppleGpuBars=0` 与 `NVRM::placeLargeBar1()` 8 GB 封顶拦在 `by-handle` 慢路径。
   - 在 `EFI/OC/config.plist` 设 **`UEFI.Quirks.ResizeGpuBars = 14`**、**`Booter.Quirks.ResizeAppleGpuBars = -1`**、`boot-args` 加 **`-nvrmkeepbar1`** 后，重启实测 `BAR1 16384 MB of 12231 MB VRAM -> scanout static-bar1`，`3200×2000` 纹理基准从 **`54.1 ms` → `4.10–4.20 ms`（提速 13.0×）**。
   - *已知纯视觉副作用*：由于 `IOPCIFamily` 接不住 16 GB BAR1，开机早期进度条会定格 ~5–8 s 直到 `NVRMFB` 接管，不影响系统速度与稳定性（已提议上游扩至 16 GB 自动放大）。
2. **根因 #2 — 4 项零花屏缓存 + GPU 满频（解决 75.3% `nvRmApiSurfShare` 阻塞，[`tools/hidpi/tune-nvrm-conf.sh`](tools/hidpi/tune-nvrm-conf.sh)）**：
   - 在 `/Library/GPUBundles/nvmtl/nvrm610.conf` 保留原厂 5 行与 `NVMTL_NVENCVT=1`，仅追加经验证 0 花屏的 4 项：`NVMTL_SURF_IMPORT_CACHE=1`、`NVMTL_HOST_PAGES_SHARE=1`、`NVMTL_SURF_IMPORT_CACHE_MAX_MB=2048`、`NVMTL_SURF_IMPORT_CACHE_IDLE_MS=3600000`，并**必须锁定 `NVMTL_FC_SPEC=0`**（`NVMTL_FC_SPEC=1` 会导致 macOS 26 `RenderBox` 将全部静态 App 图标渲染为全透明；已踩坑机台可免重启运行 [`tools/hidpi/fix-nvmtl-icons.sh`](tools/hidpi/fix-nvmtl-icons.sh) 修复），配合 `gpuboost=1`。
   - **三阶段实测对比（`1280×800 HiDPI @ 240 Hz`，[`tools/hidpi/probe-hidpi.sh`](tools/hidpi/probe-hidpi.sh)）**：

| 阶段 | 配置 | HiDPI 帧率 | 5.5 s 显存分配（次 / 总量） | drop / late / timeout |
|---|---|---:|---:|---|
| 基线（卡顿） | 8 GB BAR1 + 原厂 conf | `10.5 fps` | 179 次 / `1,965 MB` | 0 / 0 / `+1` |
| + 16 GB BAR1 | 16 GB BAR1 (`static-bar1`) + 原厂 conf | `40.8 fps` | 262 次 / `2,930 MB` | 0 / 0 / `+0` |
| **终版（丝滑）** | **16 GB BAR1 + 5 项安全缓存 + `gpuboost=1`** | **`153.8 fps`（14.6×）** | **14 次 / `63.8 MB`（-97.8%）** | **0 / 0 / `+0`** |

3. **根因 #3 — Electron/Chromium 零拷贝显存风暴（[`tools/hidpi/antigravity-smooth.sh`](tools/hidpi/antigravity-smooth.sh)）**：
   - Antigravity 等 Electron 应用默认开启 `--enable-zero-copy --enable-gpu-memory-buffer-compositor-resources`，在 NullMoth 下每帧新建/销毁 `11.5 MB` `IOSurface` 触发 ~50 次/秒内核 `os_map_kernel_space` 风暴（5.5 s 狂刷 `273 次 / 3,099 MB`，把帧率拖回 `37 fps`）。
   - 通过原生自签启动器 `~/Applications/Antigravity Smooth.app`（保留本体签名与 macOS 26 `Assets.car` 液态玻璃图标，兼容自动更新与 `58321` 调试端口插件）传入 `NVMTL_PROCESS_ENV=1 NVRM_EVENT_WAIT=1` 与 `--disable-gpu-memory-buffer-compositor-resources --disable-zero-copy`，前台 5.4 s `VRAM alloc` 骤降至 **`5 次 / 30.6 MB`（下降 99% / 101×）**。

## 3. macOS 26 访达台前调度深度攻关：`NVMTLDriver PerfPack v3.4.1 P2-Async`（`32.2 → 54.5 fps`，`[已验证]`）

在解决上述三大显存瓶颈后，Safari 与常规应用已非常流畅，但 macOS 26 Tahoe **访达（Finder）在台前调度切换**仍仅 `32.2 fps`。2026-12-22 通过 600-Pass 硬件 GPU 时间戳探针（`VkQueryPool` + `VK_KHR_pipeline_executable_properties`）与 `QuartzCore` 反汇编完成闭环定位并落地零残影方案（工具与补丁见 [`tools/hidpi/install-nvmtl-perf341.sh`](tools/hidpi/install-nvmtl-perf341.sh) 与 [`tools/hidpi/perf341/nvmtl-v341-perfpack.patch`](tools/hidpi/perf341/nvmtl-v341-perfpack.patch)）：

1. **排除着色器慢 / 寄存器溢出**：硬件探针实测 600 个 Pass 全部 `spillM=0`、`fillM=0`、`warps=48`（满占用），满载 128 Pass 的单个 CommandBuffer 在 RTX 5070 上仅耗时 **`2.07–3.40 ms`**。
2. **定位真凶 — `QuartzCore` 非 Apple Silicon 128-Pass 同步墙**：反汇编 `CA::OGL::new_metal_context` 与 `CA::OGL::MetalContext::set_surface` 实锤，只要 GPU 不支持 `MTLGPUFamilyApple3`，`QuartzCore` 就会硬编码 `0xe38 = 128`——每切换 128 次离屏 Render Target 强行调用 `finish() → [cb waitUntilCompleted]`。Tahoe 访达台前调度单帧发出 ~150–300+ 离屏 Pass，令 `ws_main_thread` 40% 时间（`1,461 / 3,666` 样本）干等 GPU 排空。
3. **残影审计与零竞态 `P2-Async` 实现**：
   - 逐行审计上游 `NullMoth-PerfPack` 并**彻底回退 4 处导致跨窗残影的高危并发/缓存补丁**（`nvmtlSubmitAhead` 拆锁提前 `MarkScheduled`、`nvmtl_bl_slot` TLS 纪元 ABA 竞态、`NVMTL_SURF_IMG_PARK` 无 fence 停放池、`nvmtl_fence_pool`）；
   - 保留 100% 零竞态优化：`NVMTL_IC_SLOTS 128→512`（分批过期）、`_g_mm` O(1) 哈希索引、32 槽只读 `buffer_alias` 格式缓存、`NVRM_TSG_WS_PRIO=1`（WindowServer 硬件 `HIGH/4000 us` 队列优先级）、`debug.nvrmfb_flip_latch=2` 守护；
   - 新增精确作用域 **`NVMTL_WS_SET_SURF_ASYNC=1`**：仅在 `WindowServer` 且调用栈精确匹配 `MetalContext::finish → MetalContext::set_surface` 时将 `waitUntilCompleted` 降级为 `waitUntilScheduled`（保持同队列 FIFO 顺序、零闪屏零残影；截屏/睡眠/读回等其他调用 100% 不动）。

| 方案（`1280×800 HiDPI @ 240 Hz` 访达台前调度） | 帧率 | `ws_main` `waitUntilCompleted` | `evt_waits/flip` | 视觉稳定性 |
|---|---:|---:|---:|---|
| `P0-Stable`（去残影基线 + TSG） | `32.2 fps` | `1,461` | `75.1` | 零残影零闪屏 |
| **`P2-Async`（`NVMTL_WS_SET_SURF_ASYNC=1` + `HAZARD=0`，禁用 `IMAGE_GRACE`）** | **`54.5 fps`（+69%）** | **`0`（彻底清零）** | **`48.2`（-36%）** | **零残影零闪屏零泄漏（推荐终版）** |
| `P2-Combo`（叠加 `NVMTL_HAZARD=1`，淘汰） | `49.6 fps` | `0` | `51.4` | CPU 升至 93.7%（`nvmtlHzRestart` 拆 Pass） |
| `P2-Fast`（`NVMTL_WS_FAST_RP=1` + `IMAGE_POOL=1`，淘汰） | `37.4 fps` | `0`（`heap_zero` 阻塞 ~360） | `63.7` | 出现轻微残影（永久禁用） |

> - **严禁开启 `NVMTL_IMAGE_GRACE=1`**：上游 NullMoth v3.4.1 `nvmtl_vk.c` 的 pre-submit prologue `pre->cb` 只增 `g_cmd_begun++` 却未在退休时调 `nvmtl_life_abandon()`，开启 `NVMTL_IMAGE_GRACE=1` 会永久堵死 `g_grace_head` 回收并在 `WindowServer` 中漏光近 8 GB VRAM，导致客户端窗口变全透明空壳/暗灰白板（脚本已默认移除并禁用）。
> - **边界说明**：访达 ↔ Safari（即便空白页）双原生 Liquid Glass 窗口同时 3D 缩放时 `marks/flip` 会从 `12.3` 增至 `19.5`（+59%）直接吃满 100% GPU，系 macOS 26 双玻璃图层叠加的物理上限；若需全场景满帧，可在「辅助功能 → 显示」开启「降低透明度」。
> - **重装驱动后丢失 HiDPI 快速恢复**：NullMoth/1401 卸载重装会覆盖 `boot-args` 清掉 `nvfbhidpi=1 nvfbhdr=1 nvfbdsr=1`，运行 `sudo bash tools/hidpi/restore-hidpi-bootargs.sh apply` 即可一键恢复并核验 16 GB BAR1 与 Display Override。

---

# 五、AMD 核显（`1002:13C0`）满血驱动、免 BIOS 三模式切换与 S0ix 睡眠

> 完整独立开源项目、UEFI 驱动源码、补丁包与避坑数据见：[**`Game-5040/gpumux-610m-macos`**](https://github.com/Game-5040/gpumux-610m-macos)（早期调研档案保留在 [docs/AMD核显-可能性分析.md](docs/AMD核显-可能性分析.md)）。

## 一句话结论（2026-12-29 `[已验证]`）

**已彻底打通！** 在**不改任何隐藏 BIOS（不用 `Smokeless_UMAF`、保留官方 512 MB UMA）、不关闭 OpenCore `DisableVariableWrite=True`、零影响 Windows/Ubuntu 三系统**的前提下，Ryzen 9 9955HX 内置 **AMD Radeon 610M（`1002:13C0`）** 已实现：
- **免按 F10 三模式一键切换**（`igpu` 仅核显 0 W 物理断独显 / `discrete` 独显直连 240 Hz / `hybrid` 混合双显）；
- **240 Hz eDP DSC Retina HiDPI（`1440×900` / `2880×1800`，`CVDisplayLink 240.12 Hz`）** + 池化 GTT v2.5 + `AMD610MShim` v1.2 + 内屏原生硬件背光 + 无闪烁登录缩放 + **59 fps 核显无线随航**；
- **连续 S0ix 深睡/秒醒（S1/S2/S3+ 全通）+ 彻底消除醒后 ~550 ms 黑闪 + 睡眠真关背光与 400 MHz 降频**。

## 1. 免进 BIOS 三模式一键切换（`GpuMuxSwitch.efi` + `gpumux.sh`）

| 模式 | 命令 | BIOS MUX | macOS 实测状态 | Win/Linux 影响 |
| :--- | :--- | :--- | :--- | :--- |
| **`igpu`（仅核显省电）** | `sudo bash scripts/gpumux.sh switch igpu && sudo shutdown -r now` | 官方 Hybrid | 610M 120 Hz + `-nvoff` + 开机自动 `D3hot → PG00._OFF` 物理断独显电（`01:00.0 VID=0xffff`, `EC gpu=0°C`, **0 W**）+ 连续 S0ix 睡眠无黑闪 | **零影响**（Win 玩游戏独显照常在线） |
| **`discrete`（独显直连）** | `sudo bash scripts/gpumux.sh switch discrete && sudo shutdown -r now` | 官方 Discrete | 自动单次冷复位切硬件 MUX，内置盘直进 **RTX 5070 12 GB @ 240 Hz** | 同步切为独显直连 |
| **`hybrid`（混合双显）** | `sudo bash scripts/gpumux.sh switch hybrid && sudo shutdown -r now` | 官方 Hybrid | 自动单次冷复位切硬件 MUX，610M 120 Hz 主显 + RTX 5070 在线 | 同步切为混合模式 |

- **纯标准 UEFI 2.x 驱动 `GpuMuxSwitch.efi`（`16,384 B`，零 SMM / 零 ACPI / 零 SSE）**：置于 OpenCore `UEFI -> Drivers[0]`（早于 `OpenRuntime.efi`），通过 NVRAM 差量锁定 HP 8F06 BIOS F.03 官方 F10 仅改动的 2 字节（`Setup+0x0dd` 可写返回 `EFI_SUCCESS`，冷复位 POST 时由 BIOS 自动同步 `AMD_PBS_SETUP+0x002` 并翻硬件 MUX）；执行前先删 `\EFI\OC\gpumux.req` 杜绝死循环。
- **0 W 物理断独显（`SleepHalt` v2.12.1 + `com.shang.igpu-dgpu-off`）**：在 `-nvoff` 硬门控下先对 `01:00.1` / `01:00.0` 清 BME/MSE 切入 **D3hot** 再调 `\_SB.PEP.GPOF`（`PG00._OFF()`），避免早启动 `PEGP._INI` 断电触发 PCIe Sync Flood 重启；同步在 `SSDT-LPS0` 中保护 `GPOF` 使 S0ix 醒来不误拉起独显。

## 2. Fire Range 610M（512 MB UMA）驱动与性能优化（**A3.23**，基于 `Yangcheng811/raphael-610m-gfx` + 合并上游 `v1.2.1` GTT v2.5）

1. **Fire Range `1002:13C0` 支持**：补全 PCI ID 识别并伪装 `0x73ff` 挂载苹果原生 `AMDRadeonX6000` 驱动栈 + 46,592 B 增强 VBIOS。
2. **池化 GTT v2.5 + `WS VRAM Fast-Path cap=180 MB`（A3.19 → A3.22，`[已验证]`）**：合并上游 `v1.2.1`（`7707f18c`）同步 CPU `bzero` + `flushProcessorCacheForOut` + `pruneOrphanedMappings()`（`cpuZero=pruned=17,991, fail=0, allocFail=0`），`gartUsedBytes` 降 **~75%**（`2.08 GB → 477 MB`）；叠加本机 `WS VRAM Fast-Path cap=180 MB` 将 WindowServer 热表面留存在 VRAM（`live=179.7 MB / peak=199.8 MB, kept=4,155`）。
3. **仅作用于 `WindowServer` 的零 `os.dmgs1` 异步垫片 `AMD610MShim` v1.2（A3.20，`[已验证]`）**：`probe.cpp` 在 `copyProperty("MetalPluginName")` 中按 `proc_selfname` 仅对 `WindowServer` 路由至 `/Library/GPUBundles/AMD610MShim`，保留 `-rmbnoqcasync` 彻底杜绝 Safari `SIGBUS`，同时 `WebKit.GPU` 等沙盒进程 100% 走原生驱动（`Sandbox Deny = 0`）；配合 `/Users/Shared/rmb-qcshim-waitsched` 兼容 `CGDisplayStream` 无线随航。
4. **240 Hz eDP DSC + 零黑闪 + 醒后 `1200 MHz` `dispclk` 保活（A3.21 / A3.23，`[已验证]`）**：反汇编 `displaypolicyd` 证实 `shouldEnableDSC` 仅查 bit 12（`0x1000`）而 `shouldEnableFEC` 仅查 bit 10（`0x0400`）；`-rmbkeepdsc` 仅清 `0x0400` 保留 `0x1000`（`CVDisplayLink 240.12 Hz` 且醒后 `link is good` 零黑闪）；**A3.23** 根治 240 Hz（`1175.04 MHz`）S0ix 唤醒后 `dmub.cpp` 写死重投 `600 MHz` 且 `voteDispClk` 静态缓存跳过恢复引发的 ~50 s 花屏与 `DisplayPipe0 (stamp 40)` 超时：给 `vbiosSmcSend` 加 `IOLock`，醒后直接按活跃流重投 `1187 → 1200 MHz` 并在 `HasPoweredOn` 幂等兜底，实测醒后 `grant=1200/1200MHz, dmubRel=2, wake=1, allocFail=0` 零花屏零超时。
5. **SMU 13.0.5 锁底频 + 睡眠 400 MHz 降频（A3.17）**：唤醒态稳在 `1800–2200 MHz`（4 层合成 `5.25 ms`、13-tap 模糊 `8.16 ms`），入睡自动降至 `400 MHz`（`smuclk slp=1/1`）。
6. **外科手术式 PAT `PA6=WB` 内核补丁（保留 `PA2/3/7=UC`）**：裸带宽达 VRAM `28.2 GB/s`、GART `26.8 GB/s`，同时不破坏 NullMoth `NVRM` MMIO。
7. **开机与核显随航打磨**：`SetApfsTrimTimeout=0` 将 NVMe 开机同步 TRIM 从 **`14.50 s → 0.000000 s`**；`igpu` 模式同步隐藏 `01:00.1 (NHDA@1)` 防 AppleALC 误抢板载 ALC245；`sidecar-igpu.sh` 按 `-nvoff` 自动切换 `SidecarFix-Xe`（`x264 + native420 + VBV=16000 + waitsched`，`2732×2048` HiDPI **59 fps**）与 `SidecarFix-NV` 硬编。

## 3. 核显连续 S0ix 睡眠毕业、醒后黑闪根治与睡眠真关背光（`RembrandtGfx` A3.12 → A3.16）

- **连续睡眠/唤醒全通（A3.12 + `SleepHalt` v2.12.1 + `PEGP@0` 隔离隐藏）**：
  1. **`SleepHalt` v2.12.1**：`s0full=1` 默认关闭 `gEnableIgpuD3`（核显激活态强切 `06:00.0` D3hot 会触发 AMD SoC Sync Flood 重启），且 `GPOF` 增加 `VID == 0x10DE` 守卫；
  2. **`PEGP@0` 四项 Dortania 隐藏键（仅 `igpu` 模式注入、`discrete`/`hybrid` 自动清除）**：阻断 `-nvoff` 后孤儿 `IONDRVFramebuffer` 挂载独显，解决 `IOGraphicsFamily` 90 s 睡眠通知超时与 60 s 开机 `GPUWrangler` 等待；
  3. **S0ix 对称保活 + DMCUB 复位竞态修复**：`-rmbnos3psp -rmbnos3mode2` + `AmdTtlServices` / `AMDHardware::powerOff/powerUpHW` 对称保活消灭 5 s KIQ 超时与 `DMUB SCRATCH0 = 0`；在 `wrapWrite(DmcubCntl/DmcubInbox1Wptr)` 同步复位 DMCUB 并禁止 `checkDmubStall()` 从 CPU 裸读 `RDPCSTX0`（此前第 2 次睡眠误读 72 次打死 PHY A 致黑屏）——实测连续 S1/S2/S3+ 睡眠 100% 秒醒亮屏。
- **醒后 ~550 ms 黑闪根治（A3.15，`[已验证]`）**：
  - `/var/log/displaypolicy/displaypolicyd.6:0:0.log` 实锤：开机时 `AMDRadeonX6000_AmdAgdcServices::getCapabilitiesOfPort` 上报 `kAGDCPortCapability = 0x103141f`（含 `0x1400 = FEC | DSC`），但 DCN 3.1.4 在 Navi23 DAL 下从未跑起 FEC（开机即报 `ERROR: FEC is NOT running`）；每次唤醒 `checkLink` 查得物理链路完全健康（`bitRate 20:20`、`laneCount 4:4`、`status 77/77`），仅因 `FEC enabled but not running` 误判 `link is bad` 并强行 `FB[0] - OFF` → `DP link down` → ~550 ms 重连；
  - **A3.15 修复**：挂钩 `getCapabilitiesOfPort`，仅对内部 eDP 端口（`flags & 0x20000`）原子清除 `0x1400`（逃生口 `-rmbkeepfec`；内屏 `2560×1600 @ 120 Hz 8 bpc` 仅需 `14.10 Gbps < 17.28 Gbps` 4×HBR2 未压缩带宽，根本无需 DSC/FEC）。实测开机 `FEC disabled`、连续唤醒直接命中 `Port non-scanned FB[ 0 ] link is good` → `Device addr 1.0 is same`，**零下线、零黑闪**。
- **睡眠/息屏背光彻底熄灭（A3.16，`[已验证]`）**：
  - 修复 `setBacklight(0)` 强抬 10% + `PANEL_BLON=1` 及 `wrapPanelDoIntSet` 在 `dsyp==0` 息屏态误翻 `dsyp 0 → 2` 导致睡眠全程背光常亮的问题：在 `bklt/brgt/ABM=0` 与 `WillSleep` 时清零 `BL_PWM_CNTL` 占空比并仅清除 `PsCntl` bit 0（`PANEL_BLON`: `0x30011 → 0x30010`，保留 bit 4 面板 VDD 不伤 eDP 链路，逃生口 `-rmbnobloff`），唤醒 `WillPowerOn` 秒恢复原亮度，实测连续睡眠背光完全熄灭且 A3.15 零黑闪零回归。

## 4. 关键避坑记录（核显相关）

- **严禁注入 `CFG_LINK_FIXED_MAP=1`**：无 Apple 原厂 AMD GOP 机型注入会导致 `AGDP ModesetCallback #2` 返回 `1:1:0` → 冷启动永久黑屏（内屏上线后本就已是 `isBuiltIn=YES`）。
- **默认启用 `-rmbnoqcasync` 规避 Safari `SIGBUS` 崩溃（2026-12-29 `[已验证]`）**：macOS 26 `dyld_shared_cache_x86_64h` 位于 `UF_COMPRESSED` 封存卷 `os.dmgs1`（16 KB SHA-256 校验块）；通过 `cs_validate_page` 原地改写 `QuartzCore + 0x258ce4`（`CA::OGL::new_metal_context` 128-Pass 补丁）会污染共享页缓存，导致 Safari 缺页读同一 16 KB 块内的 `QuartzCore + 0x25a76e`（`CAML::Context::push`）时触发 `apfs_announce_hash_mismatch` → `EBADMSG (94)` → `SIGBUS`。加上 `-rmbnoqcasync` 后 `QuartzCore` 保持 100% 原生，Safari 崩溃彻底消失（独显 `P2-Async` 改在 `/Library/GPUBundles/NVMTLDriver` 不碰系统封存卷，因此完全免疫）。

---

# 六、硬件背光与亮度持久化

DSDT 里本来就有背光设备（`\_SB.PCI0.GP17.VGA.LCD`，带 `_BCL`/`_BCM`），但 NVIDIA 驱动默认不去驱动它。

> **实际操作**：这个开关是 [1401](https://github.com/nullmoth/1401) 应用里的一个选项（「打开背光」）。
> 勾选后它会往 boot-args 写入 `nvrmacpibl=1`，不需要手动改配置。

在 boot-args 加 `nvrmacpibl=1` 后：

```bash
ioreg -c AppleBacklightDisplay -w0 | grep -c AppleBacklightDisplay   # 3
ioreg -c NVRMBacklightHandler -w0 | grep -c NVRMBacklightHandler     # 1
```

亮度就变成**硬件背光**（不再是软件 gamma 调光）。

## 持久化：重启后记住亮度

驱动**不保存**亮度：`publishBacklight()` 里固定用 NVKMS 的初始值（100%），重启后回到最亮。macOS 原生靠 SMC 记住亮度，我们这里没有。

### 关键：三个亮度接口，行为不同

| 接口 | 现象 |
|---|---|
| `IODisplayParameters.brightness` | 写了不生效（滑块占位值） |
| `IODisplayParameters.linear-brightness` | **真正控制面板**，但滑块不动 |
| `DisplayServicesSetBrightness`（私有框架） | **面板 + 滑块一起动**（控制中心走的就是它） |

判断哪个是真的：按几下亮度键，看哪个参数跟着变。

`DisplayServices` 需要 GUI 会话（系统级 daemon 里调用会失败），`linear-brightness` 没有这个限制 —— 所以分两段：

```
daemon  brightness-early   开机(登录前)   写 linear-brightness        → 屏幕恢复
agent   brightness-watch   常驻 C 进程    写 DisplayServices           → 滑块同步
              ├─ IODisplayWrangler 1→4   → 只关显示器后唤醒          → 重新应用（持续 5 秒）
              ├─ 时钟跳变 >2 秒          → 整机睡眠恢复              → 重新应用（持续 5 秒）
              ├─ 亮度突变到 100%         → 系统重置                  → 重新应用
              └─ 用户改动                → 保存新值
```

实测：OpenCore 结束后、系统启动早期屏幕就已恢复；登录后约 1 秒滑块同步；显示器休眠唤醒后 3 秒内恢复。

完整实现见 [`tools/brightness/`](tools/brightness/README.md)。

### 落地的五个坑

1. **状态文件不能被清空** —— 安装脚本里的 `: > file` 会清零，脚本读到空值直接退出
2. **状态文件属主必须是登录用户** —— 属主为 root 时 agent 写不进去，看门狗永远读不到休眠状态
3. **`save` 不能 `RunAtLoad`** —— 登录瞬间它会抢在同步之前把状态写成当前（最亮）值
4. **`/usr/local/bin` 默认不存在** —— 安装脚本要 `mkdir -p`
5. **首版用了错的参数** —— `brightness` 是占位值，写进去读回来都对，但屏幕不动

### 唤醒后跳回最亮怎么办

看门狗用 `IODisplayWrangler` 的 `CurrentPowerState` 判断显示器状态：

```
只关显示器:  4 → 1      唤醒 1 → 4   → 检测到状态变化，重新应用
整机睡眠:    进程被挂起  唤醒后时间跳变  → 检测到"时钟跳变 >2 秒"，重新应用
进程被杀:    KeepAlive 拉起  → 脚本启动即应用一次
```

它同时区分了两种情况：**唤醒**时恢复保存值，**用户改动**时保存新值 —— 所以不会和手动调节打架。

唤醒后不是只写一次：驱动可能在几百毫秒后**再次**把面板重置成最亮（表现为"滑块对、面板最亮"），所以检测到唤醒后会**持续 5 秒、每 0.3 秒重写一次**，把后置的重置压住。

看门狗是常驻 **C** 进程（0.3 秒轮询），直接调 `DisplayServices` 和 IOKit 属性，**零 fork**，CPU 占用 < 0.1%，唤醒后 0.3 秒内恢复。

---

# 七、Wi-Fi 与蓝牙：`WTLWireless` + 蓝牙修复栈

## Wi-Fi：`WTLWireless` 0.15.5（三合一）

仓库：<https://github.com/watchthelight-labs/WTLWireless>

0.15.0 起，原来三个独立项目（`mt7925-hackintosh-wifi` 的 `MtkWlan`、`-native` 的 `MtkWlanNative`、`-bluetooth` 的 `MtkBt`）合并成**一个包**：

```
WTLWireless.kext
└── Contents/PlugIns/
    ├── WTLWirelessNative.kext   原生 Wi-Fi 前端（IO80211 菜单）
    └── WTLWirelessBt.kext       蓝牙固件加载器
```

旧仓库已归档或跳转到新仓库。三个 kext **不能与旧的 `MtkWlan` / `MtkWlanNative` / `MtkBt` 共存**，升级时要把旧的三条一起删掉。

## 安装

```
1. 从 EFI/OC/Kexts 移除 MtkWlan.kext、MtkWlanNative.kext、MtkBt.kext
2. 放入 WTLWireless.kext（两个插件在 Contents/PlugIns 里，跟着主体走）
3. Kernel → Add 删掉旧三条，按顺序加三条：
     WTLWireless         ← 主体
     WTLWireless.Native  ← 插件
     WTLWireless.Bt      ← 插件
4. boot-args 保持：mtkfe=native mtknativeif=1
5. BlueToolFixup 2.7.2、LegionBtFix 0.3.0 保持不动
```

> 主体必须排在插件之前。插件依赖主体里的符号，顺序反了会加载失败。

## 验证

```bash
kmutil showloaded | grep watchthelight
# org.watchthelight.WTLWireless (0.15.5)
# org.watchthelight.WTLWireless.Native (0.15.5)
# org.watchthelight.WTLWireless.Bt (0.15.5)

ioreg -r -c WTLWireless -l -w0 | grep -E '"MtkState"|"MtkFrontEndActive"|"MtkCountry"|"MtkChipName"'
# MtkState = "W6 pass: en1 passing traffic"
# MtkFrontEndActive = "native"
# MtkChipName = "MT7925"
```

`MtkScan` 是驱动自己的扫描缓存，一行一个网络：`SSID/信道/RSSI/加密`，末尾带 `!` 表示**不可加入**（比如企业级 `wpa2!`）。

### 版本与 ABI

原生前端靠 `MtkNativeAbi` 做**白名单硬匹配**：`MtkNativeAbi` 里的 `Builds` 列出它认的系统构建，不匹配就拒绝加载（回退成以太网前端 `en1`，菜单消失）。本机 26.7.3（`25G342`）与 `25G332` 同内核 ABI（`xnu-12377.161.15.701.48~2`），驱动会回退到 `25G332` 正常运行；从源码编译 AWDL 构建时需指定 `ABI=25G332 ./build.sh`。

## 蓝牙：三件套 + 两个 NVRAM 键

加载器：<https://github.com/watchthelight-labs/WTLWireless>（蓝牙是包里的 `WTLWireless.Bt` 插件）
补丁：<https://github.com/watchthelight-labs/WTLLegionBtFix>（`LegionBtFix` 0.3.0，仓库已改名）

> `LegionBtFix` 0.2.0 用 SHA-1 校验 `bluetoothd` 的页面，**只对 26.7.1（25G241）有效**；
> 0.3.0 改成按指令窗口特征匹配，25G241 / 25G332 都能匹配（26.7.3 上实测正常）。升级系统后必须同步升级，否则 `bluetoothd` 会反复 SIGABRT 崩溃。

## 一个被推翻的误判

我们一开始以为"蓝牙设备的 USB 设备级 class 是 `0xEF`（复合设备），Apple 的传输层只认 `0xE0`，所以不可能支持"——**这个结论是错的**。

实际上 macOS 的蓝牙**不走内核传输层**，而是 `bluetoothd` 在用户态直接驱动这个 USB 设备。那个 `BCM_4350C2 / Transport: UART` 只是"还没接管"时的占位符。

## 真正缺的是两个 NVRAM 键

BlueToolFixup 2.7.0 起，`bluetoothd` 要求：

```
bluetoothExternalDongleFailed   = <00>                              1 字节
bluetoothInternalControllerInfo = <0000000000000000000000000000>   14 字节（不能多不能少）
```

**16 字节会让 `bluetoothd` 报 `CFDataGetLength != 14` 并退回 UART 占位符。**

## 三件套

| kext | 作用 |
|---|---|
| `BlueToolFixup` 2.7.2 | 让 `bluetoothd` 接受第三方控制器 |
| `WTLWireless.Bt` 0.15.5 | 给 MT7925 灌蓝牙固件（原 `MtkBt`；0.15.0 起并进 WTLWireless 包，支持 `0E8D:8C38`） |
| `LegionBtFix` 0.3.0 | 修 `bluetoothd` 的 LE 连接崩溃（按指令窗口匹配，不再锁单个系统构建） |

`LegionBtFix` 名字带 Legion 但不是联想专用：它补的是苹果 `bluetoothd` 的机器码（按页面哈希匹配），与笔记本品牌无关。

成功标志：

```
MtkBtState = ready
MtkBtSectionsSent = 3
MtkBtBytesSent = 447872
State: On, Chipset: THIRD_PARTY_DONGLE
```

---

# 八、连续互通与随航完整方案

> 完整攻关日志（2026-12-05 至 12-14，含全部证伪假设、实测数据与上游 Issue #18 交互）：[docs/连续互通攻关全过程-2026-12-05至12-08.md](docs/连续互通攻关全过程-2026-12-05至12-08.md)；按编号维护的改动档案：[docs/连续互通-AWDL改动记录.md](docs/连续互通-AWDL改动记录.md)。

## 1. 为什么原版驱动不能连续互通

watchthelight 原版 `WTLWireless` 只实现基础设施 Wi-Fi 与蓝牙，没有 `awdl0` / `llw0`。而 AirDrop、通用控制、随航（Sidecar）、连续互通相机、Apple Watch 解锁全部建立在 **AWDL + BLE 广播** 之上。

**版权与来源说明**：AWDL 驱动本体来自 **KSLengYu** 的 [WTLWireless PR #17 / `awdl-full-test`](https://github.com/watchthelight-labs/WTLWireless/issues/18)，蓝牙修复 `BtLeDlFix` / `BtRpaFix` 与硬件编码垫片 `SidecarFix-NV` 主体也归属 KSLengYu；本机完成的是 ABI 构建适配、NullMoth 3.4.1 NVENC 420 适配、根因排障，以及两个原创用户态组件（[`continuity-camera-caps`](https://github.com/Game-5040/continuity-camera-caps) 与 [`sidecar-fit-macos`](https://github.com/Game-5040/sidecar-fit-macos)）。

## 2. 2026-12-14 最终架构（替代 12-12 旧方案）

12-12 曾采用「本地 `31/32` 信道留守补丁 + CPU `SidecarFix-Xe`（x264 吃 300%+ CPU）+ 全局无白名单注入」的临时方案。12-14 实测发现：**校园网漫游到 DFS 信道 52 时，`31/32` 补丁反而会在空闲/发现期每 ~5 s 强钉 ch 52 饿死 149 探测，导致 `MtkAwdlBa` 88% 重排超时与反复 `Device Lost`**。因此 12-14 已全面重构为更干净的四层现行方案（全部 `[已验证]`）：

| 层级 | 组件 | 作用与实测指标 |
|---|---|---|
| **1. AWDL 链路** | **纯净上游 `WTLWireless.kext`**（`awdl-full-test` `05331d4` + `53911c3` + `awdlDataRxBaToMs=36`，**移除 `31/32` 本地补丁**） | `MtkAwdlSync` 命中率 **99.23%**，`MtkAwdlBa` 重排超时从 88% 降至 **6.7%**，`MtkLlwStats` 零丢包；AirDrop 双向 30–45 MB/s，iPhone 5 GHz 热点直连 |
| **2. 蓝牙广播与 RPA** | `BlueToolFixup` 2.7.2 + `LegionBtFix` 0.3.0 + `BtLeDlFix` 1.4.0 + `BtRpaFix` 0.2.0 | 解决反向发现（设备能看见 Mac）与 Apple Watch 解锁（注：若偶发 `bluetoothd` SIGBUS 崩溃，可用 `bt-toggle.sh btrpa-off` 隔离） |
| **3. 随航硬件编码** | **NullMoth 3.4.1 `NVMTL_NVENCVT=1`** + 升级版 **`SidecarFix-NV`**（动态匹配 `*hevc*nvenc*` → `com.nvmtl.videoencoder.hevc.nvenc`，默认 **`420`** 零回读模式） | 彻底淘汰 300%+ CPU 的 x264 软编！2732×2048 实测 **`60 fps`、`Enc_time 5.9–7.9 ms`、`PreProc 0.00 ms`、`drop_fps=0`、`RemoteBWE 60001 kbps`、`PLR 0%`**（注：444f 模式实测 55–75 ms/帧不可用，故默认走 420） |
| **4. 两个原创用户态组件** | ① [`continuity-camera-caps`](https://github.com/Game-5040/continuity-camera-caps) v1.1（`caps.dylib` 加 `getprogname()` 进程白名单 + Metal 同步预热）<br>② [`sidecar-fit-macos`](https://github.com/Game-5040/sidecar-fit-macos)（无界面 AppKit 常驻守护 `--watch`） | ① 只注入 `ContinuityCaptureAgent`/`avconferenced`/`SidecarDisplayAgent`，不再污染其他 GUI App，解锁连续互通相机/特效/无线桌上视角；<br>② 1 秒内自动修复 NullMoth 下随航退回 `2560×1440` 黑边和切换边栏/触控栏时的 `1x1 bounds` 永久模糊，全屏/边栏/触控栏/Apple Pencil 全部实测通过 |

## 3. 能力矩阵（2026-12-14 实测）

| 能力 | 状态 | 实测说明 |
|---|---|---|
| AirDrop 双向（Mac ↔ iPad / iPhone） | ✅ | 同 149 信道 30–45 MB/s；见下方跨信道提示 |
| 通用控制（Universal Control） | ✅ | 流畅无一秒一卡 |
| 无线 / 有线 Sidecar（全屏/边栏/触控栏/Pencil） | ✅ | 60 fps 硬件 NVENC 420 + `sidecar-fit-macos` 自动 HiDPI / 解除模糊 |
| 连续互通相机（QuickTime / FaceTime / 特效 / 无线桌上视角） | ✅ | 白名单 `caps.dylib`（仅改 5 能力位，不伪造 `usable/magic`） |
| 连续互通麦克风 / Apple Watch 解锁 / AirPlay 音频 | ✅ | 均已复测通过 |
| Sidecar 运行期间同时用 AirDrop | ❌ | 单射频时分复用物理限制，断开 Sidecar 即恢复 |

## 4. 一键运维与跨信道使用提示

```bash
# 查看连续互通 + 随航 + 守护完整状态
bash wtl/awdl/fix-continuity.sh status

# 整套安装（纯净 AWDL kext + NVENC 420 + 白名单 caps + sidecar-fit 守护，需重启一次）
sudo bash wtl/awdl/fix-continuity.sh install

# 零重启、免 sudo 单独更新/回滚 sidecar-fit 守护
bash wtl/awdl/fix-continuity.sh fit-install
bash wtl/awdl/fix-continuity.sh fit-rollback

# 零重启切换随航编码器（NVENC 420 <-> x264 备用）
sudo bash wtl/awdl/fix-continuity.sh switch-nv
sudo bash wtl/awdl/fix-continuity.sh switch-xe

# 一键完整回滚
sudo bash wtl/awdl/fix-continuity.sh rollback
```

> **多 AP / 校园网跨信道物理边界（`[已验证]`）**：当 Mac 与 iPad 关联在 `ch 149`、而 iPhone 关联到同一 SSID 的另一颗 AP（如 `ch 157`，空闲仅 `2/16` 槽在 149）时，iPhone 隔空投送稳定但握手等待偏长，无线连续互通相机也会有轻微帧间隔抖动。在 iPhone 控制中心**断开当前 Wi-Fi 关联（保持 Wi-Fi 开关打开）**后，AirDrop 发送立刻明显变快——这是单射频跨信道调度的物理边界，不需要再叠本地驱动补丁。

---

# 九、音频输出：macOS 26 移除 AppleHDA 后的方案

## 病因

从 **Tahoe Beta 2 起，苹果删掉了 `AppleHDA.kext`**（所有支持 26 的 Mac 都有 T2 芯片，苹果认为不需要了）。

`AppleALC` 的补丁对象就是 AppleHDA —— 没有它，ALC245 自然没声音。

```
$ ls /System/Library/Extensions/AppleHDA.kext
不存在
$ kextstat | grep -i hda
（只有 AppleUSBAudio）
```

## 方案：SimpleHDA（OpenCore 注入，不碰系统分区）

项目：<https://github.com/laobamac/SimpleHDA>

另一条路是把 AppleHDA 重新装回 `/S/L/E`，但那会破坏系统卷密封、需要关 SIP，每次系统更新都可能失效。

**SimpleHDA 用 OpenCore 注入原版 AppleHDA 载荷**，系统分区不动。

> **后来的变化**：驱动 2.7 起，NullMoth 自己也带了一个 Tahoe 音频驱动（`NMXAudio.kext`），
> 实测它接管了 ALC245 的模拟输出（`system_profiler SPAudioDataType` 里 Manufacturer 是 `NullMoth`），
> SimpleHDA + AppleALC 仍然加载着、也能用。两套同时在，默认输出走 `Realtek ALC245 (Analog)`。

## 安装

```
1. SimpleHDA.kext 放进 EFI/OC/Kexts/
2. Kernel → Add 顺序：Lilu → AppleALC → SimpleHDA
3. DeviceProperties 加：
   PciRoot(0x0)/Pci(0x8,0x1)/Pci(0x0,0x6) → layout-id = 11
4. boot-args 需要 keepsyms=1（本来就有）
```

要求：Lilu ≥ 1.7.1、AppleALC、有效的 `layout-id`。

## ALC245 的 layout

AppleALC 1.9.9 里 ALC245 只有 layout **11 / 12 / 13**：

- 11：能用（输出正常，引脚命名不完整）
- 12 / 13：在 macOS 15 上会破坏输出

---

# 十、内置麦克风与 Siri：自研 ACP6x PDM 驱动

> 代码与详细设计在独立仓库：<https://github.com/Game-5040/acp6x-pdm-macos>
> 这一节只记结论、关键数据和踩过的坑。

## 现象：麦克风不在声卡上

- 录音只有底噪、说话没声；录音时扬声器跟着波形响（那是把输出当成了输入）
- Windows 下正常
- ALC245 的输入节点在 macOS 里存在，但实测 peak = **0.000275**（就是噪声）

三条证据说明它挂在 AMD ACP6x 上，不在 Realtek codec 上：

1. **BIOS 没给 codec 配 DMIC**：AppleALC 的 layout 11/12/13 都不写 `ConfigData`，读到 `0x12 = 0x411111f0`（未连接）就是 BIOS 默认值；有 DMIC 的机器是 `0x90a60130`。
2. **DSDT 里有 AMD ACP**：`Device (ACP) { _HID "AMDI0063" }`，另有 `HID0`（`AMDI0063`，`_CRS` 给 `0xFEC13000/0x200`）。
3. **Windows 设备管理器**：麦克风挂在 **AMD Audio CoProcessor** 下。

## 为什么没有现成驱动

- [`AMDMicrophone`](https://github.com/qhuyduong/AMDMicrophone) 只支持 Renoir（ACP3x），代码里 `if (revisionId == 0x1)`，我们的 ACP 是 **`0x62`**，直接 `return NULL`
- 搜遍 15 个 fork，没有一个扩展到新平台
- [`acp6x-omen-dkms`](https://github.com/NevetScar/acp6x-omen-dkms) 是同款机器的 **Linux** 补丁（board `8F06`），macOS 加载不了 —— 但它是蓝本

## 先证明硬件能录（Phase 0）

在 Ubuntu 里装那个 DKMS 补丁，`arecord` 立刻能录到人声（开头有一声爆破音）。这一步很重要：**在写任何 macOS 代码之前，先确认"硬件 + 时钟 + 供电"这条链是通的**。

顺手纠正一个此前的误判：`acp6x_chip_offset_byte.h` 里的 `0x1242C04` 是**绝对地址**，Linux 的 `acp6x_readl(base + REG)` 会减掉 `ACP6x_PHY_BASE_ADDRESS (0x1240000)`，所以真实访问是 **BAR0 + 0x2C04**。256 KB 的 BAR 完全够用，之前"寄存器在 18 MB 外"的结论是读错了头文件。

## 探针：先只读，别写

`probe/ACPProbe.kext` 是分级只读探针（`stage 0` 只读 PCI 配置空间，`stage 1/2` 才碰 MMIO）。本机结果：

```
stage 0: revision=0x62  vendor=0x1022 device=0x15e2
         classcode=0x048000  barPhys=0xFC980000  barLen=0x40000
stage 1: pinConfig=4      pgfsmStatus=0
stage 2: PDM_CLKDIV=192   WOV_CLK_CTRL=1   DECIMATION=2
         NO_OF_CHANNELS=1 MISC_CTRL=0      PDM_ENABLE=0   DMA_ENABLE=0
         RINGBUFADDR/SIZE/WATERMARK=0  ATU_BASE/PAGE=0  SCRATCH_REG_0=0x427C00C3
```

两个结论：

- `pinConfig = 4` **不在** Linux 的 `ACP_CONFIG_{0,1,2,3,9,15}` 白名单里 → BIOS 已经把 ACP 配成 PDM/DMIC 模式，不需要我们改引脚；
- `pgfsmStatus = 0` = `ACP_POWERED_ON` → **ACP 已经上电，不需要任何电源序列**（Linux 那套 `acp_init()` 全砍）。

## 三道坎（都是"报错信息骗人"）

1. **`_kmod_info`**：没有 Xcode，`ld -kext` 不生成这个符号，OC 只报 `Prelinked injection ... - Invalid Parameter`（真实原因是 `Kext->Context.VirtualKmod == 0` → `EFI_UNSUPPORTED`，被上层折成了 `EFI_INVALID_PARAMETER`）。解法是按 `KMOD_INFO_64_V1` 的 196 字节布局手写一个：`pragma pack(4)`、`info_version=1`、`id=0xffffffff`、`name[64]`、`version[64]`、`reference_count=-1`、`start/stop` 指向桩函数；**源码里的变量名必须写 `kmod_info`**（写 `_kmod_info` 会变成 `__kmod_info`）。
2. **Info.plist 依赖**：缺 `com.apple.iokit.IOPCIFamily` 和 `com.apple.kpi.unsupported`（或 `kpi.*` 版本写成 `8.0.0`）时，OC 报的是**同一条** `Invalid Parameter`。最后是拿一个能正常注入的 kext 的 plist 当模板才拆开。
3. **`start()` 里写硬件 = 断电**：把 PTE 表写进 `start()`，开机在进度条处直接黑屏断电，**没有 panic 文件**（AMD 平台上是机器检查，不是软件崩溃）。最终 `start()` 只做 `IOService::start` + 取 BAR 长度 + `registerService()`，所有寄存器写入都由用户态方法触发。

## DMA 与采样

- 环 32 KB、周期 8 KB、4 MB 连续缓冲；PTE 表写在 `ACP_SCRATCH_REG_0`（`ATU_BASE_ADDR_GRP_1 = 0x03800000 | BIT(31)`、页大小 4 KB、每页 8 字节 low/high）
- **`ACP_WOV_PDM_NO_OF_CHANNELS` 要写 `0`（TWO_CH）**，`DECIMATION_FACTOR = 2`；本机固件留的是 `1`，于是硬件按 4×32bit 出帧（后两路恒 `0x80000000`）
- 使能前先 `FIFO_FLUSH` + 20 ms，再丢前 200 ms 样本，爆音就没了
- 数据是 **S32_LE / 2ch / 48 kHz**，但带巨大直流偏置（左 -0.138、右 -0.424 FS），必须高通；相邻样本差比绝对值平滑得多，说明确实是 32-bit 而不是 16/24-bit

## 用户态 DSP（HAL 插件：v1.0 → v1.1.0 双麦波束成形与稳健底噪）

`ACPMicPlugin.driver` 是 input-only 的 `AudioServerPlugIn`：2 通道 / 48 kHz / float32，按 `writeBytes` 增量从 4 MB 环取数。

v1.0 初版采用时域单通道链路（`180 Hz HPF → DC 阻断 → 3.5 kHz +7 dB → 语音包络 AGC → 迟滞门限 → tanh 软限幅`），踩出过几个核心经验：

- **一阶高通的 `1/(1-R)` 是 2000 倍**：把原始 `x` 存进上一级的历史变量，稳态会变成 `-2000 × 直流`，语音被整个压没（表现是"录不到音"，但 kext 的 `writeBytes` 在涨）；
- **逐块 AGC 会模糊**：音节之间反复上下，听感是"闷、不清楚"；改成语音包络（快的跟、慢的落）之后就干净了；
- **句尾被切是门限关门太快**：加迟滞 + 300+ ms hangover；
- **硬件时钟**：`GetZeroTimeStamp` 必须用 kext 的 `writeBytes` 做 discipline，否则纯主机时钟与 PDM 时钟漂移，最后每个 IO 周期都 `kIOReturnIsoTooOld`。

### v1.1.0 进阶升级（2026-12-16）：双麦 GSC 波束成形 + 双窗 MCRA-2 + 内核 v0.2.0

先用 `tools/calib/record-calib.sh` 直采 4 段原始 48 kHz / 2ch / S32_LE WAV 完成声学标定，拿到几项关键真机事实：

- **硬件 L/R 物理反接**：左侧发声 `TDOA = -3.21 smp`、右侧发声 `+4.06 smp`（Ch0 实为右麦、Ch1 为左麦）；等效麦距 **$d_{\text{eff}} \approx 2.6\text{–}3.0\text{ cm}$**；直流偏置 `L ≈ -0.145 / R ≈ -0.430 FS`，交流增益比 `g_R = 0.954 (-0.41 dB)`。
- **风扇噪声全频带且自带方向性**：实测风扇阶跃 **`12.4 dB`**（`-55.8 → -43.4 dBFS`），能量遍布 300 Hz–8 kHz 且带固定 `TDOA = -2.46 smp`；在 `120–2000 Hz` 相干度达 `0.80–0.95`（适合 GSC 对消），在 `2–8 kHz` 复相干 $\text{Re}\{\Gamma_{LR}\}$ 跌至 `+0.18 / -0.33`，而正前方人声维持 `+0.51 / +0.59`。

据此将全部 DSP 抽成独立 RT 安全纯 C 模块（`plugin/dsp/acp_dsp.{h,c}`，系统 `Accelerate/vDSP` 512 点 STFT / 256 hop = 5.33 ms，**每 512 帧仅耗时 14–18 µs** ≈ 0.15% 单核 CPU，IO 线程零 `malloc`、零文件 I/O）：

```text
double 首帧预热 DC 阻断 + 170 Hz HPF + L/R 方位校正 & 慢速增益均衡
→ 512 点 sqrt(Hann) STFT (256 hop)
→ 频域宽边 GSC（非语音期尺度无关 Leaky-NLMS）+ 复相干空间后置滤波
→ 双窗 MCRA-2 底噪估计（1.5 s 追风扇阶跃 + 谐波峰度/宽边相干持续长音保护）
→ 非对称 Decision-Directed（~9 ms 快攻 / 50 ms 回落）平方根 Wiener + 仅语音段 +7 dB Presence
→ iSTFT OLA → 静音冻结语音包络 AGC + -26 dB 扩展器 + 逐样本斜坡平滑 + tanh 软限幅（Dual-Mono 输出）
```

离线真机 WAV A/B 实测对比（`tools/dsp-bench/dsp_bench`）：

| 测试场景 | 旧版 v1.0 | 新版 v1.1.0（`BEAM_NS`） | 改善 |
|---|---|---|---|
| **风扇 12.4 dB 阶跃（`01_fan`）** | `-34.5 dBFS` / 误开 VAD **48%** | **`-69.5 dBFS` / 误开 VAD 0%** | 降噪 **35 dB**（比关双麦单通道还多压 32.6 dB） |
| **12 s 连续正前说话（`02_front`）** | `-26.6 dBFS` / 底噪漂移 **`+12.4 dB`** | **`-25.2 dBFS` / 漂移 `-2.2 dB`** | 0 漂移，开头平稳不突兀 |
| **噪声+说话混合（`04_mix`）** | 底噪漂移 **`+12.5 dB`** / 峰值 `0.98` 削波 | **漂移 `-1.9 dB` / 峰值 `0.84`** | 2–8 kHz 辅音清晰、背景干净、零削波 |
| **8 s 持续不变长音（`"啊——"`）** | — | **`-22.6 → -19.1 dBFS` / `VAD=1`** | 谐波+相干保护冻结底噪，长音不衰减 |

同步完成的系统级稳定性修复：
- **HAL 插件**：移除 RT 线程 `fopen`/`fprintf` 探针写入；消除 `GetZeroTimeStamp` 跨锁调用 IOKit IPC 的竞态；音量/静音/帧长改原子操作；修正 Mute `BaseClass`、`ItemName` `'imic'` 校验、Volume 双属性通知并上报真实输入延迟（1280 帧）；`plugin/install.sh` 补齐 `status` / 自动备份 / 失败自动回滚 / `rollback`。
- **内核 `ACPCapture.kext` v0.2.0**：修复 `timerTick()` 在硬件位置未前进时早返回漏续期导致定时器永久停摆的 Bug；64 位 `LINEARPOSITIONCNTR` 改 `hi1/lo/hi2` 防 3.1 小时回绕撕裂；8 字节帧对齐 + 最新环掉队恢复；新增 `IOCommandGate` 串行化；`GetStatus` 热路径改为 2 秒节流发布 IORegistry 属性；`start()` 保持绝对惰性。实机加载验证：`driverVersion="0.2.0"`、`ticks=4285`、`stallTicks=0`、`overruns=0`。
- **关于扬声器外放**：`ACPMicPlugin.driver` 是纯输入插件，不含硬件 AEC，裸录音软件录到扬声器外放属正常现象；微信/Zoom/FaceTime 等通话软件自带应用/系统层 `VoiceProcessingIO` 软件 AEC。

## Siri 的门槛：一个叫 `'imic'` 的数据源

麦克风在系统里能录、浏览器能用、听写能用，但 Siri 一直显示"连接麦克风"。查 TCC 是白费：`corespeechd` 自带 `com.apple.private.tcc.allow`，日志里是 `Auth:Allowed (Entitled)`。

真正的原因写在 [LatSOFAudio](https://github.com/shubhambanekar/LatSOFAudio) 的 `ARCHITECTURE.md`「Siri's microphone gate」里：

- `+[AVVCAudioDeviceManager IsDeviceBuiltIn:]` 只在 transport 是 `'bltn'` **且输入作用域的 `kAudioDevicePropertyDataSources`（`'ssc#'`）第一项是 `'imic'`** 时返回真；
- CoreSpeech 按 transport 分类路由，`'bltn'` 设备必须报 `'imic'`/`'emic'`，否则路由为 nil —— 即使录音路径完全正常；
- `'usb '`、`'blue'`、`'line'` 不做这个检查（所以 USB/蓝牙麦一直能用）。

关键实现细节：**不能直接给设备回 `'ssc#'`**。coreaudiod 是从设备的 `kAudioObjectPropertyControlList` 里找 `'dsrc'`（`kAudioDataSourceControlClassID`）控件**合成**这两个属性的，直接答设备属性会一直返回 `'who?'`（`kAudioHardwareUnknownPropertyError` = 2003332927）。所以必须新增一个控件对象：

```
kObjectID_DataSource_Input = 6
  BaseClass     = 'slct'   (selector control)
  Class         = 'dsrc'   (data source)
  AvailableItems= ['imic']
  CurrentItem   = 'imic'
  ItemKind      = 'dsrc'
```

并且把设备的 `ControlList` 从 2 项改成 3 项（`ACPMic_ControlDataSize` 里那个 `2 * sizeof(AudioObjectID)` 也要改，只改 getter 不改 size 会出现 `size=8` 却返回 3 个）。改完之后 `DataSource('ssrc')` 返回 `'imic'`、`DataSources('ssc#')` 返回 1 项，**Siri 就认了**。

## 安装

```bash
# 1) kext（需要先在 config.plist 的 Kernel → Add 里加一条）
cd capture && ./build.sh
sudo ../tools/install-capture.sh install     # 备份 config、逐文件校验、ocvalidate，失败自动回滚
# 重启

# 2) HAL 插件（不需要重启）
cd ../plugin && ./build.sh
sudo ./install.sh                            # 拷到 /Library/Audio/Plug-Ins/HAL/ 并重启 coreaudiod
```

验证：

```bash
ioreg -rc ACPCapture -l | grep -E 'writeBytes|dmaEnable|ticks'
# 应该看到 writeBytes 在涨、dmaEnable=3、ticks 在涨；不动就说明 DMA 没起来

system_profiler SPAudioDataType | grep -A3 "AMD ACP PDM"
# 应该出现 AMD ACP PDM Microphone（2 通道 / 48000）

sudo ./tools/acpcap/acpcap 5 /tmp/test.wav   # 直接录 5 秒
```

---

# 十一、USB 端口映射

## 为什么需要

macOS 每个 XHCI 控制器最多识别 **15 个端口**，而且**内部设备的端口必须标记为 `255`**（Internal），否则系统会把它当成可移除设备，影响蓝牙、摄像头和睡眠。

本机三个控制器共 9 个端口，端口数不是问题，主要收益是内部端口标记正确 + 类型标注准确。

## 工具：1401 内置的「USB ports」

`1401.app` → **USB ports** 标签页：

1. 点 `Start` 开始监听
2. 逐个物理口插入 USB3 设备（USB-C 正反各一次），端口变绿表示已记录
3. 在列表里给每个口选类型，点 `Write the map`

它底层写的是 `USBToolBox.kext` + `UTBMap.kext`（`com.dhinakg.USBToolBox.kext`）。

> **不要用 USBMap（CorpNewt）**：macOS 26 上有已知问题 ——
> [USB 3.0 只跑 2.0 速度](https://github.com/corpnewt/USBMap/issues/69)、[端口定义未适配 26](https://github.com/corpnewt/USBMap/issues/66)。

## 1401 的一个 bug（必须手工修正）

1401 生成的映射用**类名**当端口键：

```
AppleUSB20XHCIPort  →  port 2
AppleUSB30XHCIPort  →  port 4
```

同一个控制器上的**第二个 USB2 端口会覆盖第一个**，所以它永远只能记录「1 个 USB2 + 1 个 USB3」，机器上另外的物理口全部失效（表现为只有一个 USB-A 能用）。

**修正方法**：把 `UTBMap.kext/Contents/Info.plist` 里的 ports 键改成唯一名字（`HS01`/`SS01`/`HS02`/`SS02`），并补全缺失的端口。

## 本机端口表（实测）

用插拔设备读 `locationID` 得到：

| 物理口 | 控制器 | USB3 端口 | USB2 端口 | 类型 |
|---|---|---|---|---|
| USB-C | XHC0（`15B6`） | 3 | 1 | `9` USB-C(带回转) |
| USB-A ② | XHC0（`15B6`） | 4 | 2 | `3` / `0` |
| USB-A ① | XHC1（`15B7`） | 3 | 1 | `3` / `0` |
| USB-A ③ | XHC1（`15B7`） | 4 | 2 | `3` / `0` |
| 内部 Hub（蓝牙/摄像头/键盘） | XHC2（`15B8`） | — | 1 | `255` Internal |

端口号与 `locationID` 的关系：

```
controller = locationID & 0xFF000000
port       = (locationID >> 20) & 0xF
```

## 类型码

| 值 | 含义 |
|---|---|
| `0` | USB 2.0 Type-A |
| `3` | USB 3 Type-A |
| `8` | USB-C（仅 USB2） |
| `9` | USB-C（带 switch，正反同端口） |
| `10` | USB-C（无 switch，正反不同端口） |
| `255` | Internal |

## 配套 kext

```
USBToolBox.kext   Enabled = true    ← 注入器，必须保留
UTBMap.kext       Enabled = true    ← 自定义映射
UTBDefault.kext   Enabled = false   ← 通用映射，停用
```

## 验证

仓库外的辅助脚本 `usb-test.py`（实时监控插拔）：

```bash
python3 usb-test.py          # 实时监控，插拔时报告控制器/端口/速度/映射
python3 usb-test.py --list   # 列出当前设备
python3 usb-test.py --map    # 打印映射表
```

输出示例：

```
[12:38:03] 插入  iPhone  XHC0  端口 1  HighSpeed(USB2 480M)  → 映射 USB-C(带回转) (HS01)
```

## 验收标准

| 检查 | 期望 |
|---|---|
| 3 个 USB-A 口 | 插 USB3 设备显示 `SuperSpeed(USB3 5G)` |
| USB-C 正反 | 都能识别，都映射到 `XHC0 端口 3/1` |
| 每个口的 USB2 通道 | 插 USB2 设备能识别 |
| 蓝牙 | `Chipset: THIRD_PARTY_DONGLE`，重启后正常 |
| 重启后 | 映射仍生效（`UTBMap.kext` 正常加载），蓝牙自动就绪 |

> 2026-12-24 更新：本机现已通过自研 [`s0ix-sleep-macos`](https://github.com/Game-5040/s0ix-sleep-macos) 打通 S0ix / Deep Idle 睡眠，USB 键鼠、蓝牙与 Apple Watch 解锁在多次睡醒后均正常恢复（详见[第十六节](#十六s0ix-现代待机睡眠自研-sleephaltkext--s0ix-agent)）。

---

# 十二、触控板：从盲轮询丢帧到 146 Hz 零丢帧（GPIO 电平门控与 Scan Time）

## 症状

USB 鼠标指针平滑，内置触控板一格一格地跳。

## 这台机器的硬件路径

DSDT 里触摸板是：

```asl
Name (_HID, "SYNA3533")
Name (_CID, "PNP0C50")
I2cSerialBusV2 (0x002C, ..., 0x00061A80, ..., "\_SB.I2CA")
GpioInt (Level, ActiveLow, ExclusiveAndWake, PullNone, 0x0000, "\_SB.GPIO", 0x00, ...) { 0x0008 }
```

`\_SB.GPIO` 是 `AMDI0030`（AMD GPIO），`_CRS` = `Interrupt (Level, ActiveLow, Shared) { 7 }`，即中断号 7、引脚 8。

`VoodooGPIO` 里其实**有** AMD 支持（`VoodooGPIOAMD.cpp`，提交 `e0ca3d2e` "Add AMD support"，2023-06），本机 `ioreg -rc VoodooGPIOAMD` 也确实加载并 `IONameMatched = AMDI0030`。所以问题不是"没支持"，而是"支持跑不通"。

目前 `boot-args` 里带 `-vi2c-force-polling`：轮询节奏由 `VoodooI2CHIDDevice.hpp` 的 `INTERRUPT_SIMULATOR_TIMEOUT 5 / _BUSY 2 / _IDLE 50` 加 `IOSleep(1)` 决定，400 kHz 下 62 字节报文约 1.44 ms，一轮约 **4.4 ms ≈ 230 Hz**（USB 鼠标 1000 Hz）。这就是"一格一格"的来源。

## 只读探针测到的硬件事实

写了一个只读、零寄存器写、只把读数发布到 IORegistry 的探针 kext（`IOLog` 不进 unified log，`dmesg` 也不稳，IORegistry 才是可靠的观测点）：

```
masterReg = 0xFF00A000    # bit29 = EOI，恒为 1（从不欠 EOI）
pin8Reg   = 0x08152B00    # LevelTrig=1 ActiveLow=1 ENABLE=1 MASK=0
status1   = 0x1F000000    # pin8 在组 2（8/4=2）
```

配合计数器实测（触摸 5 秒前后）：

| 指标 | 值 | 含义 |
|---|---|---|
| `touchRise` | 1 → 115 | 硬件报告了 115 次触摸 |
| `irqRise` | 1 → 115 | 中断状态位同步升起，**一一对应** |
| `irqStuckMax` | 10 个采样（100 ms） | 没有长期挂住 |
| `masterEOI` | 恒 1 | 从不欠 EOI |

结论：**硬件侧正常**，"中断没产生"和"EOI 丢失"两个假设同时被否掉。

## 试过且失败的路径

| # | 改动 | 结果 |
|---|---|---|
| 1 | PR #22（补 EOI） | 卡死 |
| 2 | `IOSleep(1)`→0、BUSY/IDLE 减半 | 更卡（总线占用 33%→60%+） |
| 3 | ACPI 把 SCL 提到 1 MHz | 无改善；与 #2 同开仍卡 |
| 4 | 换 `VoodooRMI 1.4.3`（RMI4） | 仍 `"Interrupt mode" = "Polling"` |
| 5 | 按 Linux 语义重写 `InterruptOccurred`（含重入守卫、跳过 handler 内的 provider `disableInterrupt`） | 仍卡死 |

源码里确实有两处与 Linux 不一致（都改了、都不够）：

```cpp
// 移植版（错）：irq 恒为 0，等于每个正常中断都被当成 spurious，
// 而且清的是 ENABLE（直接关中断源），不是 MASK
if (irq == 0) regval &= ~BIT(INTERRUPT_ENABLE_OFF);

// Linux（对）：只有该 pin 没登记 IRQ 时才屏蔽，清的是 MASK
if (!gpiochip_line_is_irq(gc, irqnr + i)) regval &= ~BIT(INTERRUPT_MASK_OFF);
```

以及 `VoodooI2C` 的 `handleInterrupt()` 进门就 `nub->disableInterrupt(0)` → 一路调到 `provider->disableInterrupt(0)`，即**在自己的中断处理里关自己的中断源**。

## 一个容易带偏的观察

失败时开屏日志最后一行是：

```
NVRM-xnu: bar1: placing BAR1 8192 MB 0xfc0000000, BAR3 32 MB ..., root port window ...
```

看着像死在显卡 BAR 重排——但**正常启动时最后也是这几行**（显卡接管屏幕后就不再往屏幕打日志）。所以：**开屏日志的最后一行只是"不再输出"的位置，不是"不再运行"的位置**；判断卡点要靠行为对照（能否进桌面、Caps Lock、指示灯），不能只看日志截断。

## 重编 `VoodooI2CHID` 的尝试（失败）

思路不是修 GPIO，而是绕开它：既然轮询太慢，就把轮询做聪明一点——**两段式轮询**，先只读 2 字节长度前缀（400 kHz 下约 0.05 ms），非零才读 62 字节整包，1 ms 一拍，理论上延迟从 4.4 ms 降到 1–1.5 ms。

代码写完了，但**一次都没跑到过**，因为二进制加载这一层就没过：

| 版本 | 结果 |
|---|---|
| 只加两段式轮询 | `VoodooI2CDeviceNub` 在，`VoodooI2CHIDDevice` 实例 0，nub `busy 17,865 ms`（正常约 500 ms） |
| 加 `probe()` 失败点标记 | `HIDProbeOK = yes`（描述符地址与描述符本身都读到了），实例仍 0 |
| 加 `start()` 阶段标记 | 同一份二进制两次开机，一次 `HIDProbeOK = yes`、一次 `HIDProbeFail = getHIDDescriptor failed` → 时序竞争 |
| 描述符读加重试 | `HIDStartStage = fully started`，但 `HIDStartFail = IOHIDDevice::start returned false` |
| 报告描述符读也加重试 | **卡进度条，进不去系统** |

结论：`probe` 和 `start` 都过了、苹果的 `IOHIDDevice` 却拒绝，差异在 `-lcc_kext` / `kextsymboltool` 那套苹果私有链接流程。本机只有 Command Line Tools（`xcrun --find kextsymboltool` 不存在、SDK 里没有 `libcc_kext.a`），手工凑出来的二进制在 `IOHIDDevice` 这一层就是不稳。要做这件事的前提是先装完整 Xcode，用 `xcodebuild` 出二进制，再拿同样的探针标记做对照。

## 2026-12-14 突破：P0 量化根因 → P1 GPIO 电平门控 + P2 Scan Time 时间戳（已解决）

完整源码、补丁、预编译产物与测速工具已独立开源至 [**Game-5040/voodooi2chid-amd-gpiopoll**](https://github.com/Game-5040/voodooi2chid-amd-gpiopoll)（GPL-3.0）。

### 1. P0 量化推翻「230 Hz 轮询太慢」的旧假设

用用户态工具同时抓 `MultitouchSupport` 回调与原始 HID Report ID 3（单指匀速画圈 10 秒）后，发现真实根因完全不是轮询频率低：

- **硬件原生并不慢**：`SYNA3533` 的 `ReportDescriptor` 里自带 100 µs 精度硬件 `Scan Time`（`0x0D/0x56`），原生扫描周期 **6.80 ms（147.1 Hz）**。
- **官方 2.9.1 盲轮询丢掉 51.4% 的硬件帧**：每 ~4.72 ms 在无数据时盲发一次 64 字节 I2C 读（占总线 ~1.5 ms），`478 / 930` 个间隔里硬件 `Scan Time` 跳 `13.6–13.8 ms`（整整丢掉 1 帧）、到达间隔跳 `14.16 ms`（3 拍轮询），有效帧率被腰斩到 **95.3 Hz**（局部连跳 `14/15/14 ms` ≈ 69 Hz）。盲读的 STOP 条件会撞毁/清掉从设备正在准备的下一帧，这也解释了为什么此前把轮询调快反而更卡。
- **3 倍时间戳抖动**：`VoodooI2C` 用到达时刻打时间戳，相邻帧 Δt 在 `4.0–15.0 ms` 间跳变（`SD = 4.25 ms`），导致 macOS 指针加速曲线估算速度跳变 2–4×。

### 2. 绕开 IRQ 7：借中断引脚电平，走轮询外壳（P1 + P2）

早前的只读探针已证实 AMD GPIO pin 8 的物理电平完全正常。既然注册 IRQ 7 进 macOS/IOAPIC 必卡死，我们**保留 `-vi2c-force-polling`（不注册任何中断）**，在 `VoodooI2CHID` 中加入两项改动（通过 boot-arg `vi2cgp=1` 开关，默认关闭）：

- **P1（GPIO pin 8 电平门控轮询）**：`ready_for_input` 后只读映射 `0xFED81500`（`0x400` 字节）；活跃期每 **1 ms**（空闲 >1.5 s 降为 **5 ms**）花 ~1 µs 读一次 pin 8 bit 16（ActiveLow）。高电平时 **0 次 I2C 读**直接返回；低电平时按规范整包读取 64 字节（最多连读 4 次直到回高）并去掉 `IOSleep(1)`。遇 `0xFFFFFFFF` 或连续 100 次低电平读空自动退回原版盲轮询。
- **P2（硬件 `Scan Time` 时间戳重建）**：在 `VoodooI2CMultitouchHIDEventDriver` 解析 `0x0D/0x56`，于 `forwardReport()` 前按硬件 Δt 重建单调无漂移的 `AbsoluteTime`。

### 3. 扫清上次重编失败的两个隐藏 ABI 坑

装上完整 Xcode 26.5 后，反汇编比对官方 2.9.1 二进制，额外定位并修复了此前重编失败的两处根因：

1. **结构体 ABI 错配**：旧源码树来自 `master`，`VoodooI2CMultitouchEvent` 含 `external_buttons` 共 24 字节（栈传参），而官方 `VoodooI2C 2.9.1` 为 16 字节（`%esi`/`%rdx` 寄存器传参），已对齐回 16 字节。
2. **vtable 目标版本**：必须指定 `MACOSX_DEPLOYMENT_TARGET=10.12` + `MacKernelSDK` 编译，避免引入 macOS 11+ `IOHIDDevice` `IORPC` 槽位差异。

### 4. 实机前后对照（10 s 单指匀速画圈）

| 指标 | 优化前（官方 2.9.1 盲轮询） | 优化后（**`vi2cgp=1` P1+P2**） | 改善 |
|---|---:|---:|---|
| 10 秒有效帧数 | 931 帧 | **1,446 帧** | **+55.3%** |
| 有效帧率 | 95.3 Hz（局部 69 Hz） | **146.3 Hz**（吃满 147.1 Hz） | **+53.5%** |
| 硬件丢帧（`ScanTime > 12 ms`） | 478 / 930（**51.4%**） | **0 / 1,445（0.00%）** | **彻底清零** |
| 硬件 `ScanTime Δt` | 6.80–13.80 ms（SD 3.43） | **6.70–6.80 ms（SD 0.02）** | 满血无丢帧 |
| 主机到达 `Δt` | 4.70–14.79 ms（SD 4.23） | **5.84–7.87 ms（SD 0.24）** | **抖动降 17.6×** |
| 驱动 TS `Δt`（MT2 1 ms 刻度） | 4.0–15.0 ms（SD 4.25，P50 14.0） | **6.0–9.0 ms（SD 0.48，P50/P95 7.0）** | **抖动降 8.9×** |
| `> 12 ms` 卡顿次数 | 478 次 | **0 次** | **100% 消除** |

开机运行实测 `VI2CGpioPoll = active+scantime`、`emptyLow = 0`（零空读）、`VI2CScanTimeTS = on`，跟手度与原生触控板无异，且全程零中断风暴风险。

---

# 十三、电池状态与关于本机 CPU 名称

## 电池与充电状态（`SSDT-AC`）

HP 的 DSDT 里 `_PSR` 读的是一个永远不置位的 EC 字段（`R400`），所以要自己算。

## SSDT-AC

从 EC 的 `R830` bit15 推导交流电状态，并接管 `_Q20` 通知。

## ACPI 重命名

```
ACPI → Patch:
  _PSR → XPSR   （requires SSDT-AC.aml）
  _Q20 → XQ20   （requires SSDT-AC.aml）
ACPI → Add:
  SSDT-AC.aml
```

验证：

```bash
pmset -g batt
# Now drawing from 'AC Power'
# -InternalBattery-0  77%; charging; 0:31 remaining present: true
```

> **macOS 26 上的表现和 15 有差异：**
>
> - ✅ **充电状态实时更新**：插拔充电器后，电量与充电状态立刻变化（15 上有约 60 秒轮询延迟）
> - ⚠️ 但"**已连接电源适配器**"这个状态指示不再显示 —— `ioreg` 里 `ExternalConnected` 仍然是 `Yes`，只是系统 UI 不呈现
>
> 这是 26 上 `AppleSmartBattery` 行为变化带来的副作用，不影响实际充电。

## 关于本机 CPU 名称（`RestrictEvents`）

装好之后「系统报告 → 硬件 → 处理器名称」显示的是：

```
Processor Name: 16-Core Intel Xeon W
```

而真实 CPU 是 `AMD Ryzen 9 9955HX 16-Core Processor`。

## 原因：Apple 专有的 SMBIOS 131 号表

`PlatformInfo → Generic → ProcessorType` 对应的不是标准 SMBIOS 的处理器字符串，而是 **Apple 专有的 131 号表**。macOS 用「处理器类型 + 核心数」查这张表生成名字：

```
<0F01> 16 cores → "16-Core Intel Xeon W"
```

苹果从没用过 AMD CPU，所以表里**没有 AMD 名称**。而且：

- 设为 `0`（自动）时，OpenCore 对 AMD（family F）推断出的就是 `0x0F01`
- 设为表里没有的值（如 `65535`）→ 显示 `Unknown`
- 改 `UpdateSMBIOS = false` 风险太高（会丢机型身份）

所以**靠 SMBIOS 这条路走不通**。

## 解法：RestrictEvents 的 CPU 名称补丁

[RestrictEvents](https://github.com/acidanthera/RestrictEvents)（本机已装）支持运行时替换 CPU 品牌字符串：

| 参数 | 作用 |
|---|---|
| `revpatch=…,cpuname` | 允许自定义 CPU 名称 |
| `revcpu=1` | 启用品牌字符串补丁 |
| `revcpuname=<名称>` | 自定义名称（最多 48 字符） |

### 注意：名称带空格不能写进 boot-args

boot-args 用空格分隔，带空格的值会被截断。所以名称要走 **NVRAM 变量**：

```
NVRAM → Add → 4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:revcpuname
                 = "AMD Ryzen 9 9955HX 16-Core Processor"
```

最终配置：

```
boot-args:  ... revpatch=sbvmm,cpuname revcpu=1
NVRAM:      4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:revcpuname
```

### 生效条件

OpenCore 的 `NVRAM → Add` **只写不存在的键**。如果 `boot-args` 已在 NVRAM 里，新的值不会写入 —— 要么把它加进 `NVRAM → Delete` 先删再写，要么手动清一次 NVRAM（本机用的是后者：开机时按空格 → Reset NVRAM）。

清 NVRAM 不影响 OpenCore 自己注册的启动项（`LauncherOption`），也不影响固件里的 Windows 启动项。

---

# 十四、关机变重启：自研 `S5UsbKill.kext`

## 症状

插着任意 USB 设备（鼠标、U 盘都算）关机：**先正常断电，1–2 秒后又自己上电**。拔掉 USB 设备再关机就一切正常。同一台机器上 Windows 关机不会这样。

这一条卡了很久，因为几乎每个"看起来该有效"的方向都试过了，全都没用。

## 三个被证伪的方向

### 一、ACPI 补丁：macOS 关机时根本不调 `_PTS`

按 Dortania 的 [Fixing Shutdown/Restart](https://dortania.github.io/OpenCore-Post-Install/usb/misc/shutdown.html) 和 OC-little 的做法，思路是把 `_PTS` 改名成 `ZPTS`，用 SSDT 接管 `_PTS(5)`，在 S5 时清 `XHC.PMEE`、写 `PMCSR = D3hot`、清 `PME_Status`、清 GPE0 使能位。

这台机器（DSDT 里 `XHC0/XHC1` 在 `GP17` 下、`XHC2` 在 `GP19` 下，`_PRW` 是 `GPRW (0x19, 0x03)` / `GPRW (0x1A, 0x03)`）我写了五版 SSDT，从"清 PMEE + D3hot"一路加到"清 PME_Status + 清 GPE0 的 bit 25/26 使能 + 改桥的 `_PRW` 唤醒等级"。**全部零效果。**

最后用一个"可见探针"定案：在 SSDT 的 `_PTS(5)` 分支开头塞 4 个 `Sleep (2000)`（纯延时，不改寄存器）。如果 `_PTS` 被调用，关机会明显多等 8 秒。

结果：**关机时长一点没变**。

结论：这台机器上 macOS 关机时**不调用 `_PTS`**，所以此前十几轮 ACPI 改动全是死代码。这也是 Windows 不受影响的原因——Windows 的 USBXHCI 驱动自己在关机前就停了控制器，不依赖固件帮它收尾。

顺带记两个取证坑：

- `Misc → Debug → SysReport = True` 在这台上不产出 `SysReport/` 目录，ACPI 表只能从 Ubuntu 的 `/sys/firmware/acpi/tables/` 拷；
- FADT 解析要按 ACPI 6.x 的偏移来（`GPE0_BLK` 在 0x80 处），偏移错 4 字节会得出完全错误的 GPE 结论。本机实测：`PM1a_CNT_BLK 0x804`、`GPE0_BLK 0x820` 长度 8 字节、`LOW_POWER_S0_IDLE_CAPABLE = 1`（再次确认没有 S3）。

### 二、USB 映射：关掉 `UTBMap` 一样重启

AMD 社区常见说法是"关机变重启多半是 USB 映射不对"（Edhawk 在 AMD OS X 论坛的标准回答）。把 `UTBMap.kext` 停用后仍然重启，`SSDT-USB-Reset` / `SSDT-USBX` 一起停也一样。**不是映射问题。**

### 三、BIOS：没有 USB Wake 相关项

OMEN 的 BIOS 里找不到任何 "USB wake / Wake on USB / ERP" 之类的开关。也确认了：关机后再插 USB 不会自己开机，只有"关机时已经插着"才会——所以不是 EC/VBUS 这一侧。

## 正确做法：一个挂进电源管理树的 kext

思路反过来：既然 ACPI 侧没人调，那就让内核在关机流程里叫我们，然后直接把 xHCI 的 PME 关掉。

`tools/s5usb/kext/` 里的 `S5UsbKill.kext` 只做三件事（mode 1）：

1. 清 `PMCSR` 的 `PME_En`；
2. 往 `PME_Status` 写 1（RW1C，清掉挂起的状态位）；
3. `PMCSR` 置 D3hot。

mode 2 更激进（`USBCMD.RS = 0` 停控制器、端口 `PLS = Disabled`、清 `PP` 断端口电），**实测不需要**，mode 1 就够，而且不会让关机变慢或卡住。

### 三个绕不过去的坑

**坑 1：`IOMatchCategory` —— 不写它，要么匹配不到，要么把别人的驱动顶掉**

`IOPCIDevice` 上的驱动是按"匹配类别"裁决归属的：

- 写了 `IONameMatch` 但**不写** `IOMatchCategory` → 设备已被 `AppleUSBXHCI` 占了默认类别，我们被判重复匹配，直接拒掉。表现是 kext 加载了、`IOKitDiagnostics` 里能看到类名，但**实例数是 0**；
- 反过来，"盯住所有 `IOPCIDevice` 再在 `start()` 里筛"（高 `IOProbeScore`、无匹配键）→ 把 xHCI 的默认类别抢走，`AppleUSBXHCI` 起不来，**键盘鼠标全灭**，只能回滚。

正确写法是并列挂载：

```xml
<key>IONameMatch</key>
<array><string>pci1022,15b6</string><string>pci1022,15b7</string><string>pci1022,15b8</string></array>
<key>IOMatchCategory</key><string>org.shang.driver.S5UsbKill</string>
<key>IOProbeScore</key><integer>2000</integer>
```

同仓库的 `ACPCapture.kext` 一开始就写了 `IOMatchCategory`，所以它从来没出过这个毛病——这个对照很有用。

**坑 2：`systemWillShutdown` 只发给电源管理树里的服务**

这个 kext 最初是个裸 `IOService`（`IOPCIDevice` 的子服务）。它加载正常、三个实例都挂上了 xHCI，但关机时 `systemWillShutdown` **一次都没被调用**。`registerSleepWakeInterest()` 也不行——它只覆盖睡眠/唤醒，关机路径不走它。

真正生效的是把服务挂进 PM 树：

```cpp
static IOPMPowerState pmStates[2] = {
    { kIOPMPowerStateVersion1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
    { kIOPMPowerStateVersion1, kIOPMPowerStateVersion1, kIOPMDeviceUsable,
      kIOPMPowerOn, kIOPMPowerOn, 0, 0, 0, 0, 0, 0, 0 }
};
PMinit();
provider->joinPMtree(this);
registerPowerDriver(this, pmStates, 2);
```

加上这三行之后，`systemWillShutdown(kIOMessageSystemWillPowerOff)` 立刻就被调用了，关机不再自启。

**坑 3：IOLog 进不了 unified log，NVRAM 面包屑也不落盘**

验证"钩子到底有没有跑"比写钩子更难：

- kext 里的 `IOLog` 在这台机器上**完全不出现在 `log show`** 里（`log show --predicate 'process == "kernel"'` 只有 `IOPCIFamily` 自己的行）；
- 关机末期往 `IODTNVRAM` 写变量，重启后 `nvram -p` 也查不到（那时 NVRAM 基本已经封存）。

最后能用的办法是**制造一个用户能感知的副作用**：在钩子里 `IOSleep(delayMs)`，把延时做成 `Info.plist` 里的 `debugDelay`（调试时 15000，定稿设 0）。关机明显变慢 = 钩子被调用——这个判据骗不了人。

一个有用的副作用观察：定稿版里 `debugDelay = 0`、关机也不再变慢，但**确实修好了**，因为它走的是 PM 树路径（没有延时），而不是带延时的 `registerSleepWakeInterest` 路径。这两者的差别正好反过来印证了哪条路才通。

## 验证

```bash
ioreg -rc S5UsbKill | grep -E "pmTree|pmInterest|killMode"   # 三个实例都该在
```

然后带着 USB 设备关机两三次、再重启一次：关机应彻底断电停住，重启应正常重启。

## 文件

- `tools/s5usb/kext/`：`S5UsbKill.cpp`、`kmod_info.cpp`、`Info.plist`、`build.sh`、`install.sh`（`install [1|2]` / `mode` / `uninstall` / `status`）、`check-ran.sh`、`diag.sh`
- `tools/s5usb/cleanup.sh`：撤销全部 ACPI 实验痕迹（`SSDT-S5USB`/`SSDT-S5T` + 四条 `_PTS`/`_PRW` 补丁）
- `tools/s5usb/{install.sh,prw-off.sh,usb-toggle.sh,verify.sh,read-fadt.sh}`：ACPI 路线留下的工具，留着当反面教材和取证脚本
- 补丁代码单独成库：[s5usbkill-macos](https://github.com/Game-5040/s5usbkill-macos)

---

# 十五、风扇曲线、CPU 频率上限与 EC 功耗墙

> **独立开源硬件控制中心（2026-12-28 上线，2026-12-30 更新至 `v1.0.2`，取代旧版 `CPUctl.app` / `Zfan.app`）**：[**`Game-5040/omen-control-macos`**](https://github.com/Game-5040/omen-control-macos)（原生 SwiftUI + AppKit + macOS 26 Liquid Glass + WidgetKit 桌面小组件 + 浅/深/透明三态液态玻璃应用图标 + 实时 `CGDisplay` 刷新率 + 隐藏面板 `0.0%` CPU + 44 项单元测试与一键安装/升级/回滚）。
>
> 这一节的寄存器地图、`sysctl` 接口与曲线思路**来自上游** [Zfan / Hackintosh-OMEN-8f06](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06)（MIT）：同板 `103c:8f06`、同 CPU 9955HX。本机做的是用户态原生重写 + 实测标定 + 4 层安全防护，**作者出处见本节末尾的致谢**。

## 2026-12-28 正式升级：OMEN Control（原生 macOS 26 液态玻璃控制中心）

基于实机长期使用中暴露的开机狂转、EC `0x57` 脏读、睡醒电源态错乱及 `Zfan` 频率斜率偏差问题，重写为单写者原生应用 [**`OMEN Control`**](https://github.com/Game-5040/omen-control-macos)：

- **macOS 26 Liquid Glass 界面与双显卡适配**：固定 `380 × 684 pt` 零高度跳变面板、6 套浅/深双模式主题、浅/深/透明三态原生 `.icon` 应用图标与 18×18 pt 裂菱状态栏模板图标（左图标右温度）；静态 Bento 卡不叠玻璃保护 610M 性能，全原生 SwiftUI `Path` 曲线避免独显 `NVMTLDriver` 渐变异常；内置 `OMENWidget.appex` 小组件支持 `omencontrol://dashboard` 呼出。
- **9955HX 真频标定与冷启动自启**：按本机硅片实测斜率 **`33.1 MHz/perf`** 重标定 `CPPCMapper`（`节能 76/2.52 GHz · 办公 100/3.31 GHz · 均衡 120/3.97 GHz · 狂暴 226/5.40 GHz`），冷启动检测 `CPPC en=0` 自动启用，滑条与四档模式实时联动；面板隐藏自动跳过 `kern.cpufreq`/`kern.cpupower` 省电，`iGPU` 态零 `NVRM` 打开，`kern.ecdump1 (0xBA)` 仅离电限频按需读取。
- **4 层防开机狂转 + EC 偏移追平 + S0ix 睡眠停扇闭环**：内置 60 s 开机静音窗（EMA ≤60 °C / 曲线 ≤50%）、延迟 ≥2 采样接管、`5..110 °C` 脏读过滤、EMA + 非对称迟滞 + `≥10 s` 官方驱动节流与 `srp1` 静默回落自动追平；通过 `IORegisterForSystemPower`（`kIOMessageSystemWillSleep`）在入睡/关机/切卡重启前阻塞封锁写队列并读回验证 `ctrl=0x00 / manual=0`，实测连续 3/3 次 S0ix 睡眠顺利交由 `SleepHalt` 0 RPM 停扇，醒后延迟 `1.8 s` 重判真实 AC/电池状态。
- **一键单写者部署与幂等回滚**：`install.sh`（`status | install | upgrade | smoke-test | rollback`）自动备份停用旧版 `Zfan.app` / `com.local.fancontrol` / `com.local.zfanboot`，落盘白名单 `root:wheel 0755` Helper 与 `visudo` 校验的 `0440` sudoers，并执行 5 项非破坏性实写冒烟验收。

---

## 早期演进与底层寄存器参考（保留归档）

## 结论

原厂风扇曲线保守，重载时温度冲高、噪音大；本机 `FAN0` 是空壳（无 `_HID`/`_FST`），`AppleSMC` 也没有风扇键，所以最终走 **EC 直写**：

1. **风扇**：EC 手动模式（`0x62 = 0x0E`）+ 目标转速（`0x34`/`0x35`），用户态 `fand` 每 2 s 读温度调速（曲线改完下一轮即生效，无需重启），带 EMA 平滑、升降档确认、10 s 心跳租约、30 s 无心跳自动交还 EC、0 RPM 兜底；
2. **CPU 频率上限**：AMD CPPC `MSR 0xC00102B3` 的 `MaxPerf` 全核钳位，不改电压、不碰 P-State 表；
3. **电源状态**：插拔 AC 1–10 s 内自动切「性能/节能」；
4. **功耗墙**：EC `0x37 OSPL` / `0x38 OSPT` 实测可写（25/35/45 W 分别钳在 ±0.5 W），`cpuctl` 插电 55 W、电池 25 W，App 里滑条 15–55 W 松手即写；
5. **跨系统**：macOS 关机/重启时清 EC 手动位并复位 CPPC，进 Windows 后风扇恢复自动。

## EC 寄存器（本机实测）

| 地址 | 含义 | 取值 |
|---|---|---|
| `0x34` / `0x35` | 风扇 1/2 目标转速 | 100 RPM 单位，`0x32` = 5000 RPM，`0xFF` = 交回 EC |
| `0x62` | 风扇模式 | `0x0E` 手动 / `0x00` 自动（bit1 是手动位） |
| `0xB0`–`0xB3` | 风扇 1/2 实际转速 | 低/高字节，RPM |
| `0x57` | CPU 温度 | °C（插拔 AC 时偶发脏读 `0xF2`，必须过滤） |
| `0xB7` | GPU 温度 | °C |
| `0x40` | AC 状态 | bit0：插电 1 / 电池 0 |

**证伪的**：`0x63` 倒计时（手动位保持 3 分钟不掉，恒 0）、`0x2C/0x2D` 写入口、WMI `WMAA/GM29`（macOS 下死锁）。功耗墙 `0x37/0x38` 早期误判为只读，**2026-12-11 已实测可写并启用**（25/35/45 W 均在 ±0.5 W 内精准生效）。

## CPPC：频率上限怎么算

`MSR 0xC00102B3` 的 `[7:0] MaxPerf`，线性区 `MaxPerf 45–155` 满足 `MHz ≈ MaxPerf × 28.65`（误差 < 0.5%）：

| 档位 | `MaxPerf` | 约合频率 | 用途 |
|---|---|---|---|
| eco | 76 | 2.18 GHz | 电池 |
| office | 115 | 3.30 GHz | 插电日常 |
| balanced | 135 | 3.87 GHz | 编译/多任务 |
| full | 226 | 不限 | 基准测试 |

实测：`MaxPerf=105`（3.0 GHz）时 8 线程满载 30–33 W；不限频同负载 > 50 W。

## 三个组件

| 文件 | 形态 | 职责 |
|---|---|---|
| `ECFanPMIO.kext` **0.2.9** | C++ kext | 只做 EC 原语：读写互斥、双读一致性、写后回读、`kern.ecfan*`（`0–100`）/ `kern.cppc*` / `kern.ecpl*`（`15–55`），以及关机钩子和 0 RPM 支持 |
| `fand` | bash + LaunchDaemon | 每 **2 s** 读 `0x57`，按曲线写 `kern.ecfan_set`，10 s 心跳续租；曲线存 `/Users/Shared/.fand-curve`，改完热生效 |
| `cpuctl` | bash + LaunchDaemon | 每 10 s 看电源/温度/模式文件，切 `kern.cppc_set`（AC→office、电池→eco、≥92 °C→thermal），并在电源变化时写功耗墙（AC 55 W / 电池 25 W） |
| `CPUctl.app` **3.x** | Swift/AppKit | 菜单栏只显示温度；点击弹 420 宽面板：自动/手动、四档模式、风扇（自动/曲线/手动 0–100%）、高级（EPP/功耗墙）、趋势图/自检/设置；深浅色自适应 |

策略留在用户态是刻意的：曲线可以随时改、崩了有租约兜底、kext 里不跑策略。

## 与上游的差异（fork 了什么）

上游 0.2 有两个真 bug，fork 后修掉并补了保护：

- **手动位判断恒假** → `fan 55` 不生效；
- **`auto` 退出无效** → 交不回 EC；
- 新增**心跳租约**（10 s 续、30 s 到期回 auto）与**内核看门狗**；
- EC 读取改**双读一致性**，`0x57` 走 `ec_read_stable`，用户态再叠 `5–110 °C` 过滤（插拔 AC 那次 `0xF2` 脏读导致 70 s 狂转，就是这条过来的）；
- **关机钩子**（0.2.5–0.2.7）：`systemWillShutdown` 里清手动位 + 复位 CPPC，避免带着 `0x0E` 进 Windows。

## 实测记录

| 项目 | 结果 |
|---|---|
| `fan 55` | `ctrl=0x0e srp=30`，fan1 ≈ 2998 RPM（目标 3000，无过冲） |
| `fan auto` | `ctrl=0x00 srp=255`，交回 EC |
| 180 s 稳定 | 手动位保持、RPM 稳定、`0x63 = 0` |
| 租约 | 单次心跳后停写，30 s 自动回 auto |
| 重启自启 | `fand` / `cpuctl` / `CPUctl` 全部起来；电池 → eco 2.18 GHz，插 AC → office 3.30 GHz（≤ 10 s） |
| 关机 | S5 与热复位都清手动位，进 Windows 风扇自动模式正常 |
| 功耗墙 25 W | 实测 24.65 / 24.90 / 25.04 W |
| 功耗墙 35 W | 实测 34.89 / 35.36 / 35.76 W |
| 功耗墙 45 W | 实测 43.9–44.9 W（55 W 时负载本身到顶 47.3 W，不是墙） |
| App 手动风扇 | 0–100%（0% 需 kext 0.2.9）；进入手动跟随当前转速，不套上次值 |

## 已知未做

- ~~功耗墙~~：2026-12-11 已实测可写并启用（见上表）；
- **EC 手动状态机锁死**：`ctrl=0x0e`、目标可读回但风扇不跟随，`auto`/`0x62=0` 也清不掉；最可能是高频 `0x00↔0x0E` 重进时 EC 收到中间态写入。已缓解（仅 manual bit=0 时重进 + 1.5 s 冷却 + App 10 s 节流），重启或彻底关机可恢复；
- **SMC 风扇键**：未实现，第三方风扇 App 看不到风扇；本方案不依赖它；
- **`kern.cpufreq`**：APERF/MPERF 估算，读数不可靠，判断限频看 `kern.cppc max` + `kern.cpupower` + 温度；
- **曲线仍偏保守**：85 °C 以上才拉 90%，重载可能到 85–90 °C，需要更安静/更凉可以自己改档。

## 回滚

```bash
sudo bash tools/fanctl/fand-install.sh remove      # 交还 EC，风扇回自动
sudo bash tools/fanctl/install.sh rollback         # 卸 kext + 还原 config
sudo bash tools/fanctl/fix-ssdt-ac.sh rollback     # 还原 SSDT-AC（需重启）
```

最坏情况：删掉 ESP 上的 `ECFanPMIO.kext` 与 config 里那一条，风扇就回到 EC 自动。

## 致谢

**这一节的数据与代码出处归上游作者**：[@xiaoyizpast](https://github.com/xiaoyizpast) 的 [Hackintosh-OMEN-8f06](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06)（MIT 许可）——同板同 CPU 的 EC 寄存器地图、`kern.ecfan*` / `kern.cppc*` 的接口设计、`fan` CLI 与曲线思路都来自那里。没有这份上游数据，这台机器上这些路一条都走不通。

`SSDT-AC` v2（读 EC `0x40` + `_Q20` 通知，把拔电显示从「等轮询」变成 1–2 s）来自 1401 生成的 EFI，一并致谢。

详细文档：

- [风扇与 CPU 调度 · 实施计划](docs/风扇与CPU调度-实施计划.md)（调研、三条技术路线、P0–P6 分阶段）
- [风扇与 CPU 调度 · 交付文档](docs/风扇与CPU调度-交付文档.md)（寄存器、架构、验证记录、运维手册、决策记录）
- [风扇与 CPU 调度 · 技术要求](docs/风扇与CPU调度-技术要求.md)（最初的需求与安全边界）
- [Zfan 复用评估](docs/Zfan复用评估.md)（上游审计：能用什么、哪些是死代码）

---

# 十六、S0ix 现代待机睡眠：自研 `SleepHalt.kext` + `s0ix-agent`

> **独立开源仓库（含源码、预编译产物、一键安装/回滚脚本与完整逆向报告）**：[**Game-5040/s0ix-sleep-macos**](https://github.com/Game-5040/s0ix-sleep-macos)

本机固件仅声明 **Modern Standby（`LOW_POWER_S0_IDLE_CAPABLE=1`）**，强行注入传统 `_S3` 会在 BIOS Resume 卡死。2026-12-23 至 12-25 经 Phase 0→4B 全链路逆向与实测，通过走 **Apple Deep Idle（sleep type 7 / S0ix）** 并攻克全 32 核 `MSR 0xC0010073` 被覆写问题，正式实现 **`< 10 W` 真 CC6 日用睡眠**：

| 维度 | 实机验收结论（`SleepHalt v2.10.0`，2026-12-25） |
|---|---|
| 全 32 核真 CC6 / PC6 突破 | 定位到 macOS 启动后期将全 32 核 `MSR 0xC0010073 (CStateBaseAddr)` 从 `0x0413` 覆写为 `0x00F0`，导致此前 `inb(0x414)` 空转耗电 `31.08 W`。`v2.10.0` 在进入 `inb(0x414)` 前于全 32 核临时写回 `0x0413` 并在退出时还原（`fixcbase=1` + `lowp=1` + `nobmrld=1`），实测 11 分钟纯电池 **`loops=1` 零弹回**、31 从核 `exitHalt` + `pmSendIPI` 100% 命中（避开触发 Sync Flood 的 `0x415` C3；`s0mode=2` 可一键退回旧 `MWAIT`） |
| 独显真断电与唤醒防护 | 在 `NVRM` 完成 `STANDBY` 后调用 `\_SB.PEP.GPOF/GPON`（`PG00._OFF/_ON`）物理切断/恢复 RTX 5070 供电（`VID 0x10DE→0xFFFF→0x10DE`），同步保存/恢复 `01:00.1` NVIDIA HDMI Audio PCI 头（`nvhda`）将唤醒从 15 s 压至 **~3 s**；配置 `NVRM_FLUSH_TIMEOUT_MS=30000` 消除大显存（>2 GB）唤醒 5000 ms 超时导致 `WindowServer` 崩回登录屏 |
| 风扇停转与 `< 10 W` 功耗 | 入睡前经 3 次重试过滤 EC `0x57` 偶发 `242 °C` 脏读，`< 70 °C` 时自动停扇 `0 RPM`（11 分钟静睡 CPU **`51→42 °C` `-9 °C`**、GPU `46→38 °C`），醒后立即回 `auto`；11 分钟纯电池实测（`659.9 s` 真睡 / `686 s` 全窗）掉电 `147 mAh / 1.64 Wh` → **全窗 `8.62 W`、纯睡眠稳态 `~6.9 W`**（较 `MWAIT` `~15.5 W` 再降 >55%，比原生 Ubuntu 99.7% S0i3 的 `18.83 W` 省电 2.5 倍以上） |
| 入睡提速 | `CoreRCPlugin.plist`（`CEC=false`，-30 s）+ `iognotifyto=1`（-89 s）+ `DarkWake Linger Duration=0`（-15 s），入睡耗时由 **~135 s 压缩至 ~15–25 s** |
| 合盖睡 / 开盖醒 / Watch 解锁 | `s0ix-agent` 事件监听 `AppleClamshellState` 自动锁屏入睡；`SleepHalt` 放开 `GPE0 bit 7` 实现开盖秒醒（`lidwake=1 lid=1->0`）；实测开盖后 **1.04 s** 完成 `Wi-Fi Ranging Code=0` + `AKS Unlock succeeded` 自动进桌面 |
| 内置麦克风 & Wi-Fi | `ACPCapture.kext` `v0.2.3`（`ensureAcpPoweredOn()`）+ `WTLWireless` `0.15.5`，合盖/开盖睡醒后麦克风、Wi-Fi 与 Watch 解锁全部正常 |
| 硬件层不可控边界 | 电源键呼吸灯由 HP EC 固件随硬件 `SLP_S0#` 驱动，不可软件控制；AMD SMU `status=Fail/None` 因 macOS 无 `amdgpu` 驱动挂起核显 VCN/GFXOFF（开启 `fixcbase=1` 后 SMU `#15` 阻塞已从 100% 降至 `0.02%`） |
| **电池合盖 1 Hz SCI 根治 & Phase 6 运行期省电（`v2.13.1–v2.13.5`，2027-01-02）** | `ec_pmio_read_lid()` 三次重试 fail-open + `ec_clear_gpe7()` 电平校验消除低电黑屏死锁；`ec_clear_btp()` 经零锁 `H2RA` 清零 HP EC `BTPL/BTPH (0x30/0x31)` 消除 `<80%` 电池 1 Hz `_Q22` SCI 风暴（纯电池合盖 `loops=1` 0 RPM 开盖秒醒）；新增运行期 AMD CC6（`kern.s0halt_rt_cstate=1`，Core -71%）、610M 600 MHz 动态封顶（`kern.s0halt_gfx_max_mhz`，PKG -9.6 W）与全机 `17/17` 链路 PCIe ASPM L1（`kern.s0halt_aspm_en=2`），配合 `OMEN Control v1.0.3` 离电自动降刷将纯电池核显桌面功耗从 **`56.2 W` 压至 `37.9 W`（-32.6%）** |

---

# 十七、当前最终配置参考与驱动版本管理

## 1. 当前版本基线（2027-01-02）

| 驱动 / 组件 | 版本 | 来源 |
|---|---|---|
| NullMoth NVIDIA（`NVRM` / `NVRMFB` / `NVAccel` / `NVRMAGDC` / `NMXAudio`） | **3.4.1**（`P2-Async` + `NVMTL_FC_SPEC=0`） | `nullmoth/nvidia-macos-driver` · [nvmtl-perfpack-macos](https://github.com/Game-5040/nvmtl-perfpack-macos) |
| AMD 610M 核显 + 免 BIOS MUX 切换（`RembrandtGfx` + `AMD610MShim` + `GpuMuxSwitch.efi`） | **A3.23** / shim v1.2 / v2 | [Game-5040/gpumux-610m-macos](https://github.com/Game-5040/gpumux-610m-macos)（基于 `Yangcheng811/raphael-610m-gfx` `v1.2.1`） |
| `WTLWireless`（Core + Native + Bt 三合一） | **0.15.5**（`awdl-full-test`） | `watchthelight-labs/WTLWireless`（PR #17） |
| `BlueToolFixup` | 2.7.2 | Acidanthera（`BrcmPatchRAM`） |
| `LegionBtFix` / `BtLeDlFix` / `BtRpaFix` | 0.3.0 / 1.4.0 / **0.3.2** | `watchthelight-labs` / KSLengYu（Issue #42） |
| `ACPCapture.kext` + `ACPMicPlugin.driver` | **1.1.0**（kext **0.2.3**，S0ix 睡醒恢复） | [Game-5040/acp6x-pdm-macos](https://github.com/Game-5040/acp6x-pdm-macos) |
| `SleepHalt.kext` + `SSDT-LPS0` + `s0ix-agent` | **2.13.5** | [Game-5040/s0ix-sleep-macos](https://github.com/Game-5040/s0ix-sleep-macos) · [gpumux-610m-macos](https://github.com/Game-5040/gpumux-610m-macos) |
| `GPUTemp.kext` | 1.0.0 | [Game-5040/gputemp-macos](https://github.com/Game-5040/gputemp-macos) |
| `S5UsbKill.kext` | 1.0 | [Game-5040/s5usbkill-macos](https://github.com/Game-5040/s5usbkill-macos) |
| `OMEN Control.app` + `ECFanPMIO.kext` | **v1.0.3** (26 Liquid Glass) / 2.0 | [Game-5040/omen-control-macos](https://github.com/Game-5040/omen-control-macos) · [xiaoyizpast/Hackintosh-OMEN-8f06](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06) |
| `caps.dylib` / `sidecar-fit` | v1.1 / v1.0 | [continuity-camera-caps](https://github.com/Game-5040/continuity-camera-caps) · [sidecar-fit-macos](https://github.com/Game-5040/sidecar-fit-macos) |
| `VoodooI2CHID`（P1+P2） | 2.9.1-gp | [Game-5040/voodooi2chid-amd-gpiopoll](https://github.com/Game-5040/voodooi2chid-amd-gpiopoll) |

## 2. boot-args（现行配置）

```text
debug=0x100 keepsyms=1 -amfipassbeta -vi2c-force-polling vi2cgp=1 revpatch=sbvmm,cpuname
nvfb=1 nvaccel=1 nvfbheads=4 gfxrst=4 nvrmacpibl=1
mtkfe=native mtknativeif=1 mtkawdl=1
nvfbhidpi=1 nvfbhdr=1 nvfbdsr=1 revcpu=1
```

| 参数 | 作用 |
|---|---|
| `nvfb=1 nvaccel=1 nvfbheads=4` | NullMoth 显卡帧缓冲与加速 |
| `nvrmacpibl=1` | 硬件背光 |
| `nvfbhidpi=1 nvfbhdr=1 nvfbdsr=1` | HiDPI、HDR 与非整倍渲染后备缓冲（240 Hz 内屏不开 `nvfbvrr=1`） |
| `gfxrst=4` | 关闭 WhateverGreen 启动画面拷贝（防登录 panic） |
| `-amfipassbeta`（配合 `AMFIPass.kext`） | 放宽 AMFI，允许第三方 kext 与用户态垫片加载 |
| `mtkfe=native mtknativeif=1 mtkawdl=1` | MT7925 原生 Wi-Fi 前端 + AWDL |
| `-vi2c-force-polling vi2cgp=1` | 触控板保持定时器模式（规避 IRQ 7 卡死）+ 开启 AMD GPIO pin 8 电平门控与 `Scan Time` 时间戳（146 Hz 零丢帧） |
| `revpatch=sbvmm,cpuname` + `revcpu=1` | RestrictEvents 自定义 CPU 品牌名 |

> 跑码 `-v` 平时不开，可用 [`tools/boot-verbose/boot-verbose.sh`](tools/boot-verbose/boot-verbose.sh) 随时切换。`/Library/GPUBundles/nvmtl/nvrm610.conf` 仅保留原厂 5 行 + `NVMTL_NVENCVT=1`。

## 3. ACPI 与 NVRAM

```text
ACPI Add:    SSDT-EC.aml, SSDT-PLUG-ALT.aml, SSDT-USB-Reset.aml, SSDT-USBX.aml,
             SSDT-XOSI.aml, SSDT-AC.aml
ACPI Patch:  _OSI → XOSI, _PSR → XPSR, _Q20 → XQ20

NVRAM (7C436110-AB2A-4BBB-A880-FE41995C9F82):
  boot-args                          见上
  bluetoothExternalDongleFailed      <00>
  bluetoothInternalControllerInfo    <0000000000000000000000000000> (必须 14 字节)
NVRAM (4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102):
  revcpuname                         "AMD Ryzen 9 9955HX 16-Core Processor"
```

## 4. 检查更新方法（API）

```bash
for repo in   watchthelight-labs/WTLWireless   watchthelight-labs/WTLLegionBtFix   nullmoth/nvidia-macos-driver ; do
  echo "== $repo"
  curl -s "https://api.github.com/repos/$repo/releases/latest"     | grep -E '"tag_name"|"published_at"' | head -2
done
```

---

# 十八、踩坑清单（速查）

| 症状 | 原因 | 解决 |
|---|---|---|
| 软件更新"未能准备更新" | 显卡驱动没 park、GPU BAR 太大 | 1401 的「Prepare this Mac for Tahoe」 |
| 安装卡在"不到一分钟" | 同上 | 同上 |
| 26 有鼠标没画面 | NVIDIA 驱动没进内核集合 | 内核集合必须在 26 内部构建（见第三节） |
| 改配置里的 boot-args 不生效 | NVRAM Add 不覆盖已有值 | 同时在 `NVRAM → Delete` 登记 |
| kext 加了却不在 26 上加载 | `MinKernel` 写成了 26.x | 用 Darwin 版本 25.0.0 |
| Wi-Fi 只有 `en1` 以太网 | 缺 `mtkfe=native mtknativeif=1` | 加 boot-args |
| 蓝牙 5 秒后自动关 | 缺两个 NVRAM 键 / 缺 LegionBtFix | 见第七节 |
| OC 菜单里没有 Windows | `BlessOverride` 为空 | 加 `\EFI\Microsoft\Boot\bootmgfw-orig.efi` |
| `Misc → Entries` 报路径无效 | Entries 只收 UEFI 设备路径 | 改用 `BlessOverride` |
| 26 上没声音 | AppleHDA 被移除 | SimpleHDA + AppleALC + layout 11 |
| 麦克风只有噪音 | 麦克风在 AMD ACP6x 上，不在 ALC245 codec | 自研 ACP6x PDM 驱动（见第十节） |
| Ubuntu 装完后 macOS 卡在 `Halting on critical error` | `EFI/Boot/bootx64.efi` 被 Ubuntu 的 shim 覆盖，`boot.efi` 由 GRUB 拉起 | 把 `bootx64.efi` 换回 OC（24,576 B），并用 `OpenLinuxBoot` 直启 |
| OC 报 `Prelinked injection ... - Invalid Parameter` | ① kext 缺 `_kmod_info`；② `Info.plist` 缺 `com.apple.iokit.IOPCIFamily` / `com.apple.kpi.unsupported` | 手写 `_kmod_info`；依赖抄能正常注入的 kext |
| 装了自己的 kext 后开机直接断电（无 panic） | `start()` 里写 ACP 寄存器 / 写 PTE 表，ACP 未就绪时触发机器检查 | 硬件动作全部挪到用户态方法里触发 |
| OpenLinuxBoot 条目报 `LNX: ... not found` | BLSpec `.conf` 被放到了 ESP 上 | 只放 ext4 根（`/loader/entries/`） |
| Siri 显示"连接麦克风"，但录音/听写都正常 | Siri 只认 transport `'bltn'` 且数据源为 `'imic'` 的设备 | HAL 插件必须提供 `'dsrc'` 数据源控件（见第十节） |
| 处理器名称显示 `16-Core Intel Xeon W` 或 `Unknown` | 名字来自 Apple 的 SMBIOS 131 号表（无 AMD 条目） | 用 RestrictEvents：`revpatch=…,cpuname` + `revcpu=1` + NVRAM `revcpuname`（见第十三节） |
| 重启后亮度不恢复（面板总是最亮） | 驱动不保存亮度；且 `brightness` 参数写了不生效，真正生效的是 `linear-brightness` | 读写 `linear-brightness` + 两个 LaunchDaemon（见第六节） |
| OC 菜单突然多出 Recovery / `1401:` 工具条目 | 1401 写配置时重置了 `HideAuxiliary`（且它会新装两个工具，默认非辅助） | `HideAuxiliary = true`，并把工具条目的 `Auxiliary` 设为 `true` |
| Wi-Fi 保存过的网络连不上（一直转圈后失败） | 旧的保存状态（密码/PMK/私有 MAC）与当前驱动不符 | 系统设置里**忘记此网络**后重新连接；必要时关闭「私有 Wi-Fi 地址」 |
| 蓝牙连一会儿自己关闭又打开 | 固件加载器 0.2.2 的重置循环 bug（bluetoothd 反复 SIGBUS 崩溃） | 升到 **0.2.4+**（0.2.3 修自动关闭、0.2.4 修重置循环；0.15.0 起并进 `WTLWireless.Bt`） |
| iPhone 个人热点在 Wi-Fi 菜单里点了没反应 / 报找不到网络 | 旧版本（无 AWDL）：菜单那条是**连续互通热点**，且 iPhone 的 5 GHz 热点 airportd 看不见 | 装含 PR #17 的 AWDL 构建后直接可用；旧版本只能降到 2.4 GHz，脚本见 [`tools/wifi/wifi-join.sh`](tools/wifi/wifi-join.sh) |
| Wi-Fi 扫描很慢 / 部分网络看不到 | `setCOUNTRY_CODE` 被驱动"只记录不执行"，区域码停在 `XZ`，DFS 频道只能被动扫描 | 路由器 5GHz 固定到 36–48 或 149–161（避开 52–144） |
| 硬断电后 `diskutil mount disk0s1` 报 `failed to mount`，但 `fsck_msdos` 说文件系统正常 | 多次硬断电留下 FAT 脏标记 | `sudo diskutil repairVolume disk0s1` 再挂载；文件系统本身没坏 |
| 自己编的 kext 注入 `Success`、`probe`/`start` 都过了，设备却始终不出现 | 手工链接（CLT + MacKernelSDK + 手写 `_kmod_info`）出的二进制在 `IOHIDDevice` 这层行为不稳定，同一份二进制两次开机结果不同 | 装完整 Xcode 用 `xcodebuild` 出二进制；没有 Xcode 时不要在这条路上继续猜 |
| 升级系统后 Wi-Fi 没菜单、蓝牙反复崩 | 前端 ABI 白名单没匹配当前构建；`LegionBtFix` 版本也没跟上 | 换 `WTLWireless` 0.15.0（三条 kext，主体在插件前）+ `LegionBtFix` 0.3.0 |
| 「显示器」里除了默认尺寸都很模糊 | 那些是 1× 缩放；HiDPI 需要整倍 2× 光栅 | 选不带宽「（低分辨率）」的条目，或装 BetterDisplay |
| 加了 `nvfbhidpi=1` 但没效果 | OpenCore 只写不存在的键，boot-args 被旧值占着 | 把 `boot-args` 加进 `NVRAM → Delete`，或用 `sudo nvram boot-args=...` |
| 关机变重启 | 插着 USB 设备关机后 1–2 s 自启；本机 macOS 关机不调用 ACPI `_PTS` | 自研 [`S5UsbKill.kext`](https://github.com/Game-5040/s5usbkill-macos) 挂 PM 树清 PME + D3hot（见第十四节） |
| 开机前固定十几行 `OC:` 横幅，改 `Target` 无效 | 1401 的 `OpenCore.efi` 是 DEBUG 构建，横幅在日志系统初始化之前打印 | 换官方 1.0.8 RELEASE（见第二节） |
| `Target` 改了屏幕还在打日志 | `0x02` 位才是屏幕输出；只改日志级别、或者改的是文件位都没用 | `Target = 65`（`0x41`：文件 + 日志，屏幕关） |
| `ocvalidate` 报 `Missing key Base, context <Patch>!` | `ACPI → Patch` 条目缺 `Base` / `BaseSkip` | 补两个键（值为空串 / 0） |
| `ocvalidate` 报注释含非法字符 | `Kernel → Add` 的 `Comment` 里有中文 | 注释改 ASCII，`ocvalidate` 要求 `No issues found` 再重启 |
| 默认图标样式下部分系统图标有残影/重叠 | macOS 26 RenderBox 调用 `memoryBarrierWithScope:(MTLBarrierScopeRenderTargets)` 在同 pass 采样附件，Vulkan 缺自依赖读出复用附件旧内容 | 已通过叠加 NullMoth 上游 [PR #757](https://github.com/nullmoth/nvidia-macos-driver/pull/757) + [PR #756](https://github.com/nullmoth/nvidia-macos-driver/pull/756) 到 [`nvmtl-perfpack-macos`](https://github.com/Game-5040/nvmtl-perfpack-macos)（`scripts/deploy-icon-overlap-fix.sh install`）并清图标缓存彻底根治 |
| `Reset NVRAM` / `Recovery` 从菜单**彻底消失**，按空格也不出现 | 停用了 `ResetNvramEntry.efi` 驱动（这是彻底移除），而不是设 `HideAuxiliary` | 驱动改回 `Enabled=true`，用 `HideAuxiliary=true` 隐藏（按空格可见） |
| 1401 做 USB 映射后只剩一个 USB-A 能用 | 它用类名（`AppleUSB20XHCIPort`）当端口键，同控制器第二个端口被覆盖 | 手工改成 `HS01/SS01/HS02/SS02` 并补全端口（见第十一节） |
| RTX 5070 12 GB 开 HiDPI 动画掉至 10.5 fps | NullMoth 3.4.1 页表操作慢 12.4×（`54.1 ms` vs RTX 5060 `4.37 ms`） | 等上游修复；切勿开 `NVK_HUGEPAGE=1`（花屏），日常可用 1× 或关闭台前调度（见第三、四节） |
| 随航退回 `2560×1440` 黑边，或开边栏后永久模糊 | `WindowServer` 虚拟屏 `1x1 bounds` 死锁不发 `CGXDisplaysDidReconfigure` | 安装无界面 AppKit 守护 [`sidecar-fit-macos`](https://github.com/Game-5040/sidecar-fit-macos)（零 sudo 零重启，见第八节） |
| 校园网漫游到 DFS ch 52 后 AirDrop 失败、随航断连 | 旧本地 `31/32` 调度补丁把空闲探测钉死在 ch 52，饿死 149 | 换回纯净上游 `awdl-full-test`（移除 `31/32`），跨信道时 iPhone 控制中心断开当前 AP 关联即可提速（见第八节） |
| 独显直连下静态应用图标大面积消失（全透明） | `nvrm610.conf` 开了 `NVMTL_FC_SPEC=1`，清缓存后 `RenderBox` 着色器损坏并与 `=0` 共用 `.fc1.*.spv` 缓存键 | 永久锁定 `NVMTL_FC_SPEC=0`，已踩坑机台免重启运行 [`tools/hidpi/fix-nvmtl-icons.sh`](tools/hidpi/fix-nvmtl-icons.sh) `apply` 即可恢复 |
| 核显 610M 注入 `CFG_LINK_FIXED_MAP=1` 冷启动永久黑屏 | 本机无 Apple 原厂 AMD GOP，`AGDP ModesetCallback #2` 返回 `1:1:0` → `FB:0` 永久离线 | 严禁注入 `CFG_LINK_FIXED_MAP`；醒后黑闪应通过 A3.15 清除 eDP `kAGDCPortCapability` `0x1400` (`FEC\|DSC`) 解决（见第五节） |
| 核显 610M 下 Safari 频繁 `SIGBUS` 崩溃（`QuartzCore + 0x25a76e`） | `cs_validate_page` 原地改写 `QuartzCore` 128-Pass 字节污染了 `os.dmgs1` 16 KB APFS 压缩校验块，导致 `CAML::Context::push` 触发 `apfs_announce_hash_mismatch` (`error 94`) | 核显 `boot-args` 加入 `-rmbnoqcasync` 保持 `QuartzCore` 原生纯净（见第五节） |

---

# 十九、参考项目与致谢

| 项目 | 用途 |
|---|---|
| [**xiaoyizpast/Hackintosh-OMEN-8f06**](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06) | **同板同 CPU 联合维护主仓库**（MIT）：EC 寄存器地图、Zfan 3.x、240 Hz HiDPI Override、GUI 安装器与大量联调验证 |
| [nullmoth/nvidia-macos-driver](https://github.com/nullmoth/nvidia-macos-driver) · [nullmoth/1401](https://github.com/nullmoth/1401) | NVIDIA Metal / Blackwell NVENC 驱动与一键配置工具 |
| [watchthelight-labs/WTLWireless](https://github.com/watchthelight-labs/WTLWireless) · [PR #17 / Issue #18](https://github.com/watchthelight-labs/WTLWireless/issues/18) | MT7925 Wi-Fi + 蓝牙三合一驱动；AWDL、蓝牙 BLE/RPA 修复与 `SidecarFix-NV` 来自 **KSLengYu** |
| [watchthelight-labs/WTLLegionBtFix](https://github.com/watchthelight-labs/WTLLegionBtFix) · [acidanthera/BrcmPatchRAM](https://github.com/acidanthera/BrcmPatchRAM) | `LegionBtFix` 与 `BlueToolFixup` |
| [laobamac/SimpleHDA](https://github.com/laobamac/SimpleHDA) · [acidanthera/AppleALC](https://github.com/acidanthera/AppleALC) | Tahoe AppleHDA 注入与 ALC245 layout |
| [Game-5040/gpumux-610m-macos](https://github.com/Game-5040/gpumux-610m-macos) · [Yangcheng811/raphael-610m-gfx](https://github.com/Yangcheng811/raphael-610m-gfx) | AMD 610M（`1002:13C0`）核显满血驱动补丁、免 BIOS 三模式切换 `GpuMuxSwitch.efi`、连续 S0ix 睡眠与零黑闪修复 |
| [Game-5040/s0ix-sleep-macos](https://github.com/Game-5040/s0ix-sleep-macos) · [Game-5040/nvmtl-perfpack-macos](https://github.com/Game-5040/nvmtl-perfpack-macos) | S0ix 真 32 核 CC6 现代待机睡眠方案与 NullMoth 3.4.1 `NVMTLDriver P2-Async` 零残影性能优化包 |
| [Game-5040/omen-control-macos](https://github.com/Game-5040/omen-control-macos) | 原生 macOS 26 液态玻璃硬件控制中心（风扇/CPPC/功耗墙/GPU 切换/小组件） |
| [Game-5040/acp6x-pdm-macos](https://github.com/Game-5040/acp6x-pdm-macos) | 原创内置麦克风与 Siri 驱动（ACP6x PDM kext + HAL DSP 插件） |
| [Game-5040/gputemp-macos](https://github.com/Game-5040/gputemp-macos) | 原创 Blackwell GPU 温度驱动（`TG0D`/`TG0P`） |
| [Game-5040/s5usbkill-macos](https://github.com/Game-5040/s5usbkill-macos) | 原创关机断电修复 kext（xHCI PME + D3hot） |
| [Game-5040/continuity-camera-caps](https://github.com/Game-5040/continuity-camera-caps) | 原创连续互通相机能力位垫片（v1.1 进程白名单 + Metal 预热） |
| [Game-5040/sidecar-fit-macos](https://github.com/Game-5040/sidecar-fit-macos) | 原创随航虚拟屏 HiDPI 与 `1x1 bounds` 模糊死锁自愈守护 |
| [Game-5040/voodooi2chid-amd-gpiopoll](https://github.com/Game-5040/voodooi2chid-amd-gpiopoll) | 基于 VoodooI2CHID 的 AMD GPIO 电平门控轮询 + 硬件 `Scan Time` 时间戳驱动（146 Hz 零丢帧，GPL-3.0） |
| [NevetScar/acp6x-omen-dkms](https://github.com/NevetScar/acp6x-omen-dkms) · [LatSOFAudio](https://github.com/shubhambanekar/LatSOFAudio) · [CmlSOFAudio](https://github.com/DexterSLamb/CmlSOFAudio) | Linux ACP6x 寄存器蓝本与 macOS HAL `'imic'` Siri 门槛参考 |

---

# 二十、后续计划与许可免责

## 后续计划

- [x] 内置麦克风与 Siri：自研 [`acp6x-pdm-macos`](https://github.com/Game-5040/acp6x-pdm-macos) 已完成
- [x] GPU 温度：自研 [`gputemp-macos`](https://github.com/Game-5040/gputemp-macos) 已完成
- [x] 关机断电：自研 [`s5usbkill-macos`](https://github.com/Game-5040/s5usbkill-macos) 已完成
- [x] 风扇曲线、CPPC 限频与 EC 功耗墙（15–55 W）：基于上游 Zfan 已上线并实测验收
- [x] 连续互通全家桶与硬件 NVENC 随航：纯净上游 `awdl-full-test` + NullMoth 3.4.1 NVENC 420（60 fps）+ 白名单 [`continuity-camera-caps`](https://github.com/Game-5040/continuity-camera-caps) + 原创 [`sidecar-fit-macos`](https://github.com/Game-5040/sidecar-fit-macos)（全屏/边栏/触控栏/Pencil 全通）
- [x] 240 Hz 全档位 HiDPI 解锁（`nvfbhidpi=1 nvfbdsr=1` + Display Override）
- [x] 触控板 146 Hz 零丢帧跟手修复：[`voodooi2chid-amd-gpiopoll`](https://github.com/Game-5040/voodooi2chid-amd-gpiopoll)（AMD GPIO pin 8 电平门控 + 硬件 `Scan Time` 时间戳，丢帧 51.4%→0%、主机抖动降 17.6×）
- [x] RTX 5070 12 GB HiDPI 12.4× 页表瓶颈与台前调度卡顿根治：16 GB Static BAR1 + 安全缓存 + [`nvmtl-perfpack-macos`](https://github.com/Game-5040/nvmtl-perfpack-macos) `P2-Async`（`10.5 → 153.8 fps` / 台前调度 `32.2 → 54.5 fps`）
- [x] AMD `1002:13C0`（Radeon 610M）核显满血驱动、240 Hz eDP DSC、池化 GTT v2.5、免 BIOS 三模式切换、0 W 独显物理断电、连续 S0ix 睡眠、醒后零黑闪、睡眠真关背光与 59 fps 核显无线随航：[`gpumux-610m-macos`](https://github.com/Game-5040/gpumux-610m-macos)（`RembrandtGfx` **A3.22** + `AMD610MShim` **v1.2** + `GpuMuxSwitch.efi` + `SleepHalt` v2.12.1）
- [x] NullMoth 3.4.1 默认玻璃图标重叠/残影修复：已合入上游 [PR #757](https://github.com/nullmoth/nvidia-macos-driver/pull/757) + [PR #756](https://github.com/nullmoth/nvidia-macos-driver/pull/756) 至 [`nvmtl-perfpack-macos`](https://github.com/Game-5040/nvmtl-perfpack-macos) 并实机验收通过
- [x] 核显 610M 不修改 `os.dmgs1` 封存页的无损 128-Pass 提速方案：`AMD610MShim` v1.2（`copyProperty("MetalPluginName")` 仅对 `WindowServer` 生效，零 Safari `SIGBUS` / 零 WebKit Sandbox Deny）
- [x] 麦克风进阶（v1.1.0）：双麦 GSC 波束成形 + 双窗 MCRA-2 稳健底噪估计 + 持续长音保护 + `ACPCapture.kext` v0.2.0（[`acp6x-pdm-macos`](https://github.com/Game-5040/acp6x-pdm-macos)）

## 许可与免责

本文档为个人技术折腾记录；Releases 仅提供已脱敏（清空 SMBIOS 三码）的 OpenCore EFI 集合与原创用户态控件/补丁包，不包含 Apple 二进制或 NullMoth `/Library/Extensions` 闭源驱动（请通过官方 `1401` 获取）。黑苹果涉及修改引导配置、降低 SIP/AMFI 安全策略，请自行评估风险并在部署前务必使用 GenSMBIOS 填入自己的三码。
