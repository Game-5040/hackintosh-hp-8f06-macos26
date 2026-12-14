# 连续互通 AWDL 驱动改动记录

> 记录时间：2026-12-05 16:20（Asia/Shanghai）
> 机器：`MacBookPro16,2` / AMD Ryzen 9 9955HX / macOS 26.7.3 `25G342` / xnu `12377.161.15.701.48~2`
> 底座：`watchthelight-labs/WTLWireless` 0.15.5 + `KSLengYu/WTLWireless` PR #17 `bbbeb1c`
> 目标：让这台 MT7925 机器具备 AWDL，从而启用 AirDrop、连续互通相机/麦克风、Sidecar

---

## 1. 一句话结论

**AWDL 已经从“无法创建”推进到“Mac 能建 awdl0/llw0、能收发 AWDL MIF、能和 iPhone 互相发现”；但 AirDrop 的实际数据传输仍未成功，iPad 侧仍显示等待，连续互通相机/麦克风/Sidecar 还未完成运行验证。**

当前不是“驱动没有 AWDL”，而是**AWDL 发现层基本通了，数据层/对端解析还没收尾**。

---

## 2. 当前实现状态

| 能力 | 状态 | 证据等级 |
|---|---|---|
| `awdl0` 创建 | ✅ | 已验证：`ifconfig awdl0` 存在，`flags=8843<UP,...>` |
| `llw0` companion 创建 | ✅ | 已验证：`aa:aa:03:00:00:00`，UP/RUNNING，有 IPv6 link-local |
| Mac 收 AWDL MIF | ✅ | 已验证：`MtkAwdlAct mif 49`、`MtkAwdlPeers` 出现 iPad/iPhone |
| Mac 周期性发 MIF | ✅ | 已验证：`MtkAwdlStats ... miftx 284` 持续增长 |
| iPhone 能看到 Mac（A/B 原版 + Everyone） | ✅ | 已验证：iPhone 端 AirDrop 列表出现 Mac |
| AirDrop 实际传输 | ❌ | 未成功：`MtkAwdlData rx 0`，iPad/Mac 都停在等待 |
| 连续互通相机 | ⚠️ 设备已枚举，未出图 | `ContinuityCaptureAgent` 在跑，AVFoundation 能枚举 iPhone 相机；未验证取帧 |
| 连续互通麦克风 | ⚠️ 设备已枚举，未取音 | `SPAudioDataType` 有 iPhone 麦克风；系统输入仍默认 AMD PDM |
| Sidecar | ⚠️ 依赖已装，未验证 | `SidecarFix-NV` 已安装，AWDL/LLW 数据层未通 |
| 通用控制 / Handoff / 剪贴板 | ❌ | 依赖同一 AWDL 数据层，未单独验证 |

---

## 3. 为什么不是从零写驱动

从零实现 AWDL 需要同时逆向/实现：

1. `IO80211Family` / `IO80211AWDLPeerManager` 私有虚函数契约（vtable 571 槽，实例大小 `0x130`）；
2. `wifip2pd` 的 peer election、master indication、PSF、服务发现；
3. MT7925 固件的 ROC（remain-on-channel）、STA_REC、BA、TXS 完成；
4. 单射频下 AWDL 与 infra（`en1`）的时分共存。

`DrogaBox/RTL8814Native` 90 个 commit 仍停在“能建 awdl0、enableAWDL、无空中 peer”；`WCN7850-macOS` 用 GPL 的 ForbiddenItlwm AWDL 也只有 58 kB/s。**独立重写不现实。**

现实路径是：**在 PR #17 的 AWDL 骨架上，补 LLW、MIF 广播、数据 TX/BA、per-build ABI**。

---

## 4. 代码改动总览

工作副本：`wtl/awdl/WTLWireless`（基于 PR #17 `bbbeb1c`，分支工作区）。
`git diff --stat`：

```text
 src/core/MtkNet.cpp                |  58 ++++++++++++++--
 src/core/WTLWireless.hpp           |  11 +++-
 src/native/WTLWirelessAwdlIf.cpp   | 132 +++++++++++++++++++++++++++----------
 src/native/WTLWirelessAwdlIf.hpp   |  10 ++-
 src/native/WTLWirelessNative.cpp   |  55 ++++++++++++++++
 src/native/WTLWirelessNative.hpp   |   4 ++
 src/native/WTLWirelessNativeIf.cpp |  12 +++-
 7 files changed, 237 insertions(+), 45 deletions(-)
```

### 4.1 启用链路：`setInterfaceEnable` 推 core 状态

`IO80211AWDLPeerManager` 用 `setInterfaceEnable()` 驱动 AWDL，而不是 `enable()`。PR #17 原实现只调 `super`，core 永远收不到 `awdl_set_state`，所以 `awdl0` 虽然存在但 `MtkAwdlVif up 0`。

`src/native/WTLWirelessAwdlIf.cpp:343`：

```cpp
void WTLWirelessAwdlIf::setInterfaceEnable(bool enabled) {
    nativeTrace(ctl, "awdl:setInterfaceEnable=%u llw=%u", enabled, llwMode);
    super::setInterfaceEnable(enabled);
    if (!llwMode) {
        pushCoreAwdlState(enabled);
        if (enabled) enableDatapath(); else disableDatapath();
    }
}
```

`enable()` / `disable()` / `setRunningState()` 也做了对称推送。`pushCoreAwdlState()` 通过 `coreLoop()->runAction(gatedSetAwdlState)` 调 `ops7->awdl_set_state(core, on, mac, socialCh)`。

> 注意：`nativeCall(ctl, 'A', ...)` 只是写 `MtkNativeCalls` 的 trace 辅助，**不是核心 op**；最初误以为它已推状态，绕了一圈。

### 4.2 AWDL 数据 TX 丢包修复

PR #17 的 `submitPackets()` 用异步 `runAction(gatedTxAwdlData)` 提交，然后立刻读 `t.result`；结果默认是 `MTK_TX_DROPPED`，**所有 TX 包都被当成失败丢掉**。这是 AirDrop“能看到但传不过去”的直接原因。

`src/native/WTLWirelessAwdlIf.cpp:391` 起改为：

```cpp
uint32_t WTLWirelessAwdlIf::submitPackets(IOSkywalkPacket *const *packets, uint32_t count) {
    if (txInFlight) return 0;
    // 把 packet 复制进 pendingTx，置 txInFlight，然后异步提交
    txInFlight = true;
    ...
    return count;
}
```

`gatedTxAwdlData` 里真正调 `ops8->awdl_tx_data`，统计 `dataTxOkCount` / `dataTxDropCount`，清 `txInFlight`，再 `txTimer->setTimeoutMS(1)`；`txTick` 在 `txInFlight` 时只续 timer，避免 packet 被提前 `completeTx` 释放。

### 4.3 LLW companion 接口（相机 / Sidecar 的数据通道）

Apple 的 AWDL 相机/Sidecar 走 `llw0`（companion low-latency Skywalk interface），不走 `awdl0` 控制队列。

新增 `WTLWirelessNative::createLlwInterface()`（`src/native/WTLWirelessNative.cpp:424`）：

```cpp
static const uint8_t llwAddr[6] = { 0xaa, 0xaa, 0x03, 0x00, 0x00, 0x00 };
WTLWirelessAwdlIf *llw = WTLWirelessAwdlIf::withOptions(this, (const ether_addr *)llwAddr, "llw", true);
...
llw->setParentInterface(awdl);
llw->setLowLatencyEnabled(true);
awdl->setCompanionLowLatencySkywalkInterface(llw);
```

开关：`mtkllw` 默认 1（AWDL 开时建 `llw0`）；`mtkllw=0` 关闭。
RX 分流：`WTLWirelessNativeIf.cpp:480` `cbRxAwdlData()` 按源/目的 MAC 是否 `aa:aa:03:00:00:00` 分流到 `llw0`，其余到 `awdl0`。

LLW 自身在 `WTLWirelessAwdlIf` 里：

- `withOptions(..., bool lowLatency)` 设 interface id 3、BSD 前缀 `llw`；
- `enable/disable` 跳过 `pushCoreAwdlState`（LLW 不参与 election）；
- `awdlTick` 对 LLW 只做 TX/RX 泵，不跑 PSF/election；
- `startWithInfo` 里 `setLowLatencyEnabled(true)`。

> 这部分是“接口层已通”：`llw0` 能注册、能拿 MAC、能挂 companion 指针；**相机是否真的出帧还没验证**。作者实测相机/Sidecar 还依赖未 push 的 core 改动（LLW TID 7/AC_VO TX BA、sampled TXS、ROC 7 槽、`rtgOnInfra`）。

推荐 TID 7 的 core 改动也已加上：

- `AwdlDataTxItem` 增加 `uint8_t tid`（`src/core/WTLWireless.hpp:580`）；
- `opAwdlTxData` 对 LLW MAC 置 `tid=7`；
- `txAwdlDataFrame(..., uint8_t tidHint)` 在非控制帧强制 `qos=true, tid=tidHint&7`。

### 4.4 Mac 主动 MIF 广播（解决“iPad 看不到 Mac”）

问题：Mac 能收 iPad 的 MIF（`MtkAwdlAct mif` 增长），但 iPad 收不到 Mac 的 MIF，所以 iPad 的 AirDrop 列表没有这台 Mac。**MIF 是单向的。**

处理：

1. core 保存最后一条收到的 MIF payload：
   - `src/core/MtkNet.cpp:2036` `awdlCopyLastMif()`；
   - `rxAwdlCheck()` 里 `f[24]==0x7f && f[30]==3` 时把 `f+32` 起的内容存进 `awdlLastMif[1024]`。
2. native 每 ~120 ms 用这份 payload 重新构造 MIF 并广播：
   - `src/native/WTLWirelessAwdlIf.cpp:872` `sendPeriodicMif()`；
   - 目的 MAC 广播，源 MAC 用本机 `awdlMac`，`f[24]=0x7f`、`f[26..28]=00 17 f2 08`、`f[30]=0x03`；
   - payload 从 offset **32** 开始（MIF 布局，不能套用 action frame 的 40）；
   - `MtkAwdlStats` 增加 `miftx`。
3. `awdlTick()` 里与 `sendPeriodicPsf()` 一起调用。

**这是权宜方案：** 直接复用最后一条对端 MIF 的 payload。它能让 Mac 发出“像 MIF 的帧”，但不保证 service TLV 正确；如果 iPad 仍看不到，需要抓完整 MIF 并构造 AirDrop service TLV。

### 4.5 AWDL 统计与调试属性

core 新增（`MtkNet.cpp` / `WTLWireless.hpp`）：

- `MtkAwdlAct`：`all/short/mif/ba/add/skip/last MAC/len/f24`；
- `MtkAwdlStats ... miftx`：Mac 已发送的 MIF 数；
- `MtkAwdlVif` 增加 `up/dev/bss/flt/acq/ab/rocst/grants/rocrx/snif`；
- `MtkAwdlStats` 增加 `sync/ch/aw/afs/miftx`。

读取：

```bash
ioreg -l -w0 | grep -E 'MtkAwdl(Act|Peers|Data|Ba|Stats|Vif)'
```

---

## 5. 关键运行时证据

### 5.1 信道是第一个真凶

Mac 默认把 AWDL 钉在 **149**，iPad/iPhone 在 **44/6**，MIF 根本收不到。

`src/core/MtkNet.cpp:1928` 增加 `mtkawdlch`：

```cpp
uint32_t forceCh = 0;
PE_parse_boot_argn("mtkawdlch", &forceCh, sizeof(forceCh));
if (forceCh >= 1 && forceCh <= 165) socialCh = (uint8_t)forceCh;
```

设 `mtkawdlch=44` 后：

```text
MtkAwdlAct   = all 114 short 0 mif 109 add 109 skip 5 last ae:a5:d0:41:72:17 len 928 f24 7f
MtkAwdlPeers = 7217:w2:a1:r-35:c44
```

`f24 7f` 就是 AWDL MIF；peer 出现，说明发现层通了。

### 5.2 Mac 在发 MIF，但传输仍无回包

最新一次（MIF 广播版）：

```text
MtkAwdlStats = rxq 50 rxinj 50 ... dtx 50 ... sync 1 ch 149 aw 846 afs 0 miftx 284
MtkAwdlAct   = all 75 ... mif 49 ... last 30:7b:ac:af:ae:f1 len 33 f24 03
MtkAwdlPeers = ff59:w2:a1:r-32:c44
MtkAwdlData  = rx 0 tx 50 drop 0 exp 0 held 0 q 0 dup 0 pdup 0
MtkAwdlBa    = rx a0 s0 w0 buf 0 dup 0 to 0 bar 0 del 0 | tx s0 w2:q1:st0:r0
```

解释：

- `miftx 284`：Mac 确实在周期性发 MIF；
- `rx 0`：iPad 没有回任何数据帧；
- `MtkAwdlBa tx s0`：TX BA 会话没有建立（`s0`）；
- `MtkAwdlAct` 最后一条 `f24 03` 是 BA，不是 MIF；说明最近收到的是 AP/对端的 BA，不是新的 MIF。

> 注：上面 `MtkAwdlStats` 里的 `ch 149` 是当时 `MtkAwdlVif` dev info 的旧值；实际 `mtkawdlch=44` 已生效，以 `MtkAwdlAct` 里持续出现 `mif` 和 `MtkAwdlPeers` 为准。

### 5.3 A/B 证明“原版能发现，TX 修才能传”

- A/B 原版（只补 `setInterfaceEnable`）：iPhone **能看到 Mac**，但传不过去；
- 原版 + `txInFlight` 修复：TX 不再被丢，但仍无回包；
- 结论：发现路径和 TX 路径是两件事；不能只用“可见”判断驱动是否工作。

---

## 6. 构建与安装

### 6.1 构建

```bash
cd wtl/awdl/WTLWireless
ABI=25G332 ./build.sh
```

必须显式 `ABI=25G332`：仓库没有 `abi/25G342` 目录；25G332 的 `abi.json` 的 `Xnu` 是 `xnu-12377.161.15.701.48~2`，与本机 25G342 内核一致，运行时 ABI guard 按 XNU 字符串匹配，因此能加载。

### 6.2 当前产物

路径：`wtl/awdl/dist/WTLWireless-AWDL-0.15.5-25G332.kext`

```text
core   sha256 6ebf9a1667d385892ca4649a61915d9443610147bf8d98c31d31dd141f3f288b
native sha256 774fd5b3c91749741ecd53a0dde50ff82d9bda262edf9cb0c1c51e55c9cee5c2
bt     sha256 670632a237894214da9de01f4e3e9ccd30395dd3a5e560cd846404e2f3468c23
```

`bash tools/wf/check-kext.sh ...` PASS。

### 6.3 安装

```bash
sudo bash wtl/awdl/install-awdl.sh install --awdl
```

会：

- 备份到 `wtl/awdl/backup/<ts>/`；
- 复制 3 个 kext 到 ESP 的 `EFI/OC/Kexts/WTLWireless.kext`；
- 在 `config.plist` 的 `Kernel > Add` 里启用三条 WTL 条目；
- 写 boot-args：`mtkawdl=1 mtkllw=0 mtkawdlch=44`；
- 逐二进制 sha256 校验，`plutil -lint`；
- 生成回滚脚本。

当前 ESP 备份：`wtl/awdl/backup/20261205-160939`。

### 6.4 回滚

```bash
sudo bash wtl/awdl/install-awdl.sh rollback
# 或指定
sudo bash wtl/awdl/install-awdl.sh rollback wtl/awdl/backup/20261205-160939
```

ESP 上还有 `EFI/WTL-AWDL-ROLLBACK/`（旧 config + 旧 kext + `RESTORE.txt`）。

---

## 7. 当前启动参数

```text
-amfipassbeta revpatch=sbvmm,cpuname nvfb=1 nvaccel=1 nvfbheads=4
-nvkmsnosmooth amfi_get_out_of_my_way=0x1 amfi=0x80 ipc_control_port_options=0
gfxrst=4 mtkfe=native mtknativeif=1 nvrmacpibl=1 revcpu=1 nvfbhidpi=1
-vi2c-force-polling s0ar=1 nvrmtgp=1 nvfbvrr=1
mtkawdl=1 mtkllw=0 mtkawdlch=44
```

- `mtkawdl=1`：启用 AWDL；
- `mtkllw=0`：当前关闭 companion `llw0`，先把 AirDrop 跑通；
- `mtkawdlch=44`：AWDL social channel 固定 44（与 iPhone/iPad 一致）。

---

## 8. Sidecar / 相机 / 麦克风

### 8.1 设备枚举

- `system_profiler SPCameraDataType` 已列出 `“iPhone 12 mini”的相机`（`iPhone13,1`，`319B2347-BA74-4122-9590-AB2E00000001`）；
- `system_profiler SPAudioDataType` 已列出 `“iPhone 12 mini”的麦克风`（1ch/48kHz）；
- `ContinuityCaptureAgent` 在运行；
- 终端没有相机 TCC，无法自动抓帧；系统默认输入仍是 `AMD ACP PDM Microphone`。

### 8.2 SidecarFix-NV

已安装 `KSLengYu/SidecarFix-NV`（Apache-2.0，纯用户态）：

- 原 `libnvencvt.dylib` 备份为 `libnvencvt_user.dylib`（md5 `655126764c681592ba234a38054a8cf7`）；
- 替换后 `libnvencvt.dylib` md5 `e2c29eb25603a39b1dd08409e212ed6a`，`strings` 含 `SidecarFix-NV`；
- sysctl `debug.nvaccel_pageoff_unlocked_wait=1`；
- LaunchDaemon `com.sidecarfix-nv.sysctl` 已加载。

它解决的是 Sidecar 的 HEVC 4:4:4 编码问题；**AWDL/LLW 数据层不通时，Sidecar 仍然连不上**。

---

## 9. 已知失败与教训

1. **`nativeCall` 不是 core 调用**：它只写 trace；`awdl0` 起来但 `MtkAwdlVif up 0`，根因是没推 `awdl_set_state`。
2. **异步 `runAction` + 立即读结果**：TX 全丢；必须 `txInFlight` 门控。
3. **信道不一致**：Mac 149、iPhone/iPad 44/6，MIF 收不到；`mtkawdlch` 是必需开关。
4. **MIF 单向**：Mac 收得到 iPad，iPad 收不到 Mac；需要主动广播 MIF。
5. **`llw0` 会抢 AWDL 服务请求**：`wifip2pd` 把 `AWDL_PEER_SERVICE_REQUEST` 发给 `llw0`，`awdl0` 反而拿不到；调试 AirDrop 时先 `mtkllw=0`。
6. **A/B 不要混用变量**：`DiscoverableMode=Everyone` 需要写入 `SDAirDropEveryoneModePrivacyAlertHasShownKey=1`，否则 `sharingd` 重启会删掉；A/B 时必须固定 `sharingd` 状态。
7. **`nm -g` 的 `T` 不等于 kext 可链接**：`apple80211setCOMPANION_SKYWALK_IF_CREATE` 在 KC 里是 private，linkcheck 报 `not exported by the collection`；不要硬调。
8. **音频断流与 AWDL 无关**：`awdl0 down` 后 AirPlay 仍断，别把问题算到 AWDL 头上。

---

## 10. 下一步（按优先级）

### P0：让 AirDrop 真正传一个文件

当前 `miftx` 已增长、`MtkAwdlPeers` 有对端，但 `MtkAwdlData rx 0`、`MtkAwdlBa tx s0`。

要查：

1. iPad 是“看不到 Mac”，还是“看到但拖过去等待”？
   - 看不到 → MIF service TLV 不对，需要抓完整 MIF 解析；
   - 看到但等待 → 数据/BA 路径，查 `MtkAwdlDataTxs` 的 ACK 和 `MtkAwdlBa`。
2. 打开 `MtkNativeTrace` 看 `awdl:tx_data` 返回码、`awdl:ba_req` 是否发出；
3. 若 BA 不建立，检查 `awdlDataTxQ` 的 `tid` 与 `awdl_tx_ba_request` 条件（`qosOn`/`txDataSeen`/`txUcCount>=8`）；
4. 用 iPhone 做对照（A/B 已证明 iPhone 可见），排除 iPad 端 AirDrop 缓存。

### P1：连续互通相机 / 麦克风

数据层通后：

- `llw0` 建起来（`mtkllw=1`）；
- 抓 `ContinuityCaptureAgent` / `AVConference` 日志，确认 `llw0` 有 SNAP 帧；
- 若相机黑屏，补作者未 push 的 LLW TID 7 TX BA / sampled TXS / ROC 7 槽；
- 用 `AVFoundation` 枚举 + 取第一帧验证，不依赖 GUI。

### P2：Sidecar

- 确认 `SidecarFix-NV` 的 `libnvencvt` 被 `SidecarDisplayAgent` 加载；
- 有线/无线各测一次；
- 若卡在配对，先解决 AWDL 数据层，再谈编码。

### P3：通用控制 / Handoff / 剪贴板

同一套 AWDL + LLW 数据层；相机通了再验证。

---

## 11. 关键文件索引

| 文件 | 作用 |
|---|---|
| `wtl/awdl/WTLWireless/src/native/WTLWirelessAwdlIf.cpp` | AWDL VIF、TX/RX、MIF 广播、LLW 模式 |
| `wtl/awdl/WTLWireless/src/native/WTLWirelessAwdlIf.hpp` | VIF 接口与计数 |
| `wtl/awdl/WTLWireless/src/native/WTLWirelessNative.cpp` | `awdl0`/`llw0` 创建、启停 |
| `wtl/awdl/WTLWireless/src/native/WTLWirelessNativeIf.cpp` | LLW RX 分流 |
| `wtl/awdl/WTLWireless/src/core/MtkNet.cpp` | `awdl_set_state`、TX/RX、BA、MIF 存储 |
| `wtl/awdl/WTLWireless/src/core/WTLWireless.hpp` | core 结构、`AwdlDataTxItem.tid` |
| `wtl/awdl/install-awdl.sh` | 安装/回滚/boot-args |
| `wtl/awdl/postboot.sh` | 重启后采集 |
| `wtl/awdl/capture-logs.sh` | 一次性抓 `sharingd`/`wifip2pd`/AirDrop 日志 |
| `wtl/awdl/dist/` | 构建产物与 SHA256 |
| `wtl/awdl/backup/` | 每次安装前备份 |

---

## 12. 许可

- `WTLWireless` 新文件：ISC；
- `KSLengYu/SidecarFix-NV`：Apache-2.0；
- `ForbiddenItlwm` / `RTL8814Native` / `WCN7850-macOS`：GPL-2.0，**只读思路，不抄代码**。

---

## 13. 2026-12-05 16:2x：信道跟随修复（mif 单向的根因）

### 观测

- `en1` 实际工作在 **ch149 (5GHz, 80MHz)**（`system_profiler SPAirPortDataType`）。
- 对端 `ff59`（iPad）的 PSF 调度 `MtkAwdlSync ... ch=149,149,149,0,0,0,0,149,6,...`，
  `MtkAwdlLastSub13 ch 149`、`MtkAwdlPeerRx c149` —— 对端在 **149/6**，不在 44。
- Mac 被 `mtkawdlch=44` 钉在 44：`MtkAwdlLastTx ch 44`（MIF 发在 44）、
  `MtkAwdlGrant ... 0x2c`（ROC 批到 44）。
- Mac 能收到对端 PSF/MIF，只是因为 ROC 间隙/驻留 149 时“顺带”收到；
  自己发的 MIF/PSF 全在 44，对端永远听不到 → MIF 单向、发现靠 BLE 兜底。
- `MtkAwdlDataTxs w18`（wcid 0x18 = `AWDL_BMC_WCID`）且没有 `MtkAwdlUcTxs`：
  **从没发过一条 AWDL 单播数据**，谈不上 BA/传输。

### 改动（`src/core/MtkNet.cpp`）

1. `opAwdlSetState`：`linkUp && tgtCh > 14` 时 `socialCh = tgtCh`，不再受 `mtkawdlch` 硬覆盖；
   另加 `mtkawdlforce=1` 作为需要强制时的逃生口（默认关）。
2. `awdlService`：漫游后 `tgtCh` 变化时自动把 `awdlSocialCh` 跟过去，并置 `awdlDevDirty`
   重新下发 `UNI_DEV_INFO/BSS_INFO(RLM)`；原来信道只在 enable 时算一次。
3. 新增 `MtkAwdlCh = "soc %u tgt %u roc %u link %u scan %u tune %u"` 便于直接看 core 信道。

### 安装脚本

- `install --awdl` 不再自动加 `mtkllw=1`（llw0 会抢 `AWDL_PEER_SERVICE_REQUEST`），
  改为固定 `mtkllw=0`；并删掉旧的 `mtkawdlch=` 项（现在跟随基础设施信道）。

### 产物

- core `b425ea4c702aad04ca9e956c3c4785eab10d36a0fa8499ed733b233a8e5cb80c`
- native `774fd5b3…`、bt `670632a2…`（未变）
- `bash tools/wf/lint.sh` PASS，`check-kext.sh out/WTLWireless.kext` PASS。

### 验收（重启后）

```bash
bash wtl/awdl/postboot.sh
```

期望：`MtkAwdlCh soc 149 tgt 149 roc ...`；`MtkAwdlLastTx ch 149`；
对端还出现在 AirDrop 里；传文件后 `MtkAwdlData rx > 0` 且出现 `MtkAwdlUcTxs` / `MtkAwdlBa tx s>0`。

回滚：`sudo bash wtl/awdl/install-awdl.sh rollback wtl/awdl/backup/<时间戳>` 后重启。

---

## 14. 2026-12-05 16:3x：peer 注册 + 6 信道 rendezvous

### 观测（新 core `b425ea4c`，重启后 16:28-16:35）

- 信道跟随已生效：`MtkAwdlCh="soc 149 tgt 149 roc 149 link 1 scan 0 tune 0"`，
  `MtkAwdlLastTx ch 149`，`MtkAwdlGrant ... 0x95`（ROC 批到 149）。
- 但 AirDrop 发 iPhone 12 mini 仍失败：sharingd `Ask timed out`（16:28:57），
  16:29:02 `airdrop.send-finish failureSubType=missingEndpoint`；说明卡在 **Bonjour/发现**，
  不是传输中断。
- `MtkAwdlPeers="none"`，而 core 侧 `AWDLStateDump ... peers:1`；`MtkAwdlDataTxs` 全是
  `w18`（`AWDL_BMC_WCID`），单播全部降级成广播，`MtkAwdlBa tx s0`、`ndp -an` 只有自己。
- `MtkAwdlMgmtSub="... 13:4/5"`：整段只收到个位数 action 帧 —— Mac 停在 149，
  对端 的 PSF/MIF 主要在 **6**，我们几乎听不到（`MtkAwdlAct mif 0`）。
- core 自己广播的 `MtkAwdlChanSeq="6 0 149 0 0 0 0 0 6 0 149 0 0 0 0 0"`：
  期望约 25% 时间在 6、75% 在 149，但我们从不赴 6 的约，对端按我们的 PSF 对齐也会落空。

### 改动（`src/core/MtkNet.cpp`）

1. `rxAwdlCheck` 在过滤自身 SA 后，对任何合法 vendor action 的 SA 调 `noteAwdlPeer(..., true, logCh)`：
   不再只依赖 `rxFrame` 里那支（实测未触发的）注册分支；peer 表空是单播降级/BA 不发的直接原因。
2. `awdlService` 的 `rtgOnInfra` 分支：`wantCh` 在 `(awdlDwellPhase & 3) == 3` 时改为 **6**（原为 149），
   即每 ~4 个 dwell 用 80-100ms ROC 去 social 信道收/发 mDNS 与 MIF，其余时间留在 149。

### 产物

- core `1584697ed04e0664f217c774fac0cac007e1fdd278aebf83796031d4745d7793`
- native `59f0e28f89fcbe8823e5af7e30c4c762a630df0b45a7f2909be11c6ede0c2ea6`（`sendPeriodicMif` 不再回放收到的 MIF：其 body 把对端写成 master，从本机 MAC 广播等于宣告第二个 master；真正的 master MIF 走 `handleOobRequest` 由 core 构造）、bt `670632a2…`；`lint.sh`/`check-kext.sh` PASS；dist 已同步。

### 验收

重启后 `MtkAwdlPeers` 应出现 `ff59:w2`；传文件后 `MtkAwdlDataTxs` 出现 w2、
`ndp -an` 出现对端、`MtkAwdlData rx>0`；若 `MtkAwdlAct mif` 仍为 0，则说明 6 信道 rendezvous
的时隙没对齐，下一刀按 `MtkAwdlChanSeq` 的 16 槽精确轮转。

## 附录 A：常用命令

```bash
# 状态
ioreg -l -w0 | grep -E 'MtkAwdl(Act|Peers|Data|Ba|Stats|Vif)'
ifconfig awdl0; ifconfig llw0
nvram boot-args

# 起 AWDL（AirDrop 按需也会起）
sudo ifconfig awdl0 up

# 日志
sudo bash wtl/awdl/capture-logs.sh
log show --last 5m --predicate 'process == "sharingd" OR process == "wifip2pd"'

# 安装 / 回滚
sudo bash wtl/awdl/install-awdl.sh install --awdl
sudo bash wtl/awdl/install-awdl.sh rollback
```

## 附录 B：验收标准

| 阶段 | 通过标准 |
|---|---|
| AWDL 起 | `ifconfig awdl0` UP；`MtkAwdlVif up 1` |
| 发现 | 对端 AirDrop 列表出现本机；`MtkAwdlAct mif` 增长 |
| 传输 | `MtkAwdlData rx > 0`；实际文件到达 |
| 相机 | `AVCaptureDevice` 取到 iPhone 帧 |
| 麦克风 | `AVAudioEngine` 取到 iPhone 音频 |
| Sidecar | iPad 作为扩展屏/随航连接成功 |

## 15. 2026-12-05 17:18 音频回退：6 信道访问改为默认关闭

**现象**：iPhone 通过这台 Mac 放音频（AirPlay）能连上，但“放一下就会断掉”。

**原因**：上一轮为了让 AWDL 在对端 social 信道（6）上赴约，`awdlService` 在 `rtgOnInfra`（停泊在 en1 的 149）时每 4 个 dwell 切到 6 一次、每次 ~80ms ROC。AirPlay 音频走 en1 的基础设施流，对周期性离信道非常敏感。

**改动**（`src/core/MtkNet.cpp` `awdlService`）：

```cpp
static int awdlCh6Visits = -1;
if (awdlCh6Visits < 0) { uint32_t v = 0; PE_parse_boot_argn("mtkawdlch6", &v, sizeof(v)); awdlCh6Visits = v ? 1 : 0; }
uint8_t wantCh = awdlTuneCh ? awdlTuneCh
    : (rtgOnInfra ? ((awdlCh6Visits && ((awdlDwellPhase & 3) == 3)) ? 6 : tgtCh) : ...);
```

默认 `mtkawdlch6=0`：完全停泊在 149，不再离信道；需要 AWDL 发现赴约时加 `mtkawdlch6=1` 重启即可。

**构建**：core `0671178cb5634bfad5d76081e8d5b2aa3002a3d7a12500b1e5ea7df69aa67919`；native/bt 未变。`lint.sh`、`check-kext.sh` PASS，`dist/` 与 `SHA256SUMS.txt` 已同步。

**安装/回滚**：`sudo bash wtl/awdl/install-awdl.sh install --awdl && sudo reboot`；回滚 `sudo bash wtl/awdl/install-awdl.sh rollback`。

**验收**：音频连续播放不再断流；`MtkAwdlRoc` 不再增长（6 信道不再访问）；`MtkAwdlCh` 保持 `soc 149 tgt 149`；Mac→iPhone/iPad 投送仍可用。

**遗留**：反向 AirDrop（iPhone/iPad 发现这台 Mac）被 BLE 广告阻断，见 STATE.md 17:1x 定位，与本节无关。

## 16. 2026-12-05 17:32 音频断流：关联后不再做整域扫描

**日志证据**：17:22:30 起播放，17:22:35.6 `airportd` 发起 `IO80211ScanManager::startScan`（`awdl0: setScanningState:: Scan request from ScanManagerFamily`，距上次 21.5 s），17:22:36.7 内核把扫描叠到 AWDL 信道序列上，17:22:43.7 AirPlay 接收端 `Tearing down stream type 96`；同期还有 `APReceiverAudioSessionBufferedHoseSetRate` 的 `-72331` 错误。断流节律与扫描节律一致。

**原因**：`src/core/MtkScan.cpp` 的 `scanStart()` 是整域 48 信道、每信道 60/120 ms 的固件扫描（`UNI_SCAN_REQ` + `SCAN_FUNC_SPLIT_SCAN`），执行时直接把射频拉离 en1 的 AP 信道，且不向 AP 发 null data、不随时隙；AirPlay 音频缓冲吃空即被拆。官方卡由固件在 null-data 服务窗内离信道并让 AP 缓存，所以不断。

**改动**（`src/core/MtkScan.cpp` `scanService()`，`src/core/WTLWireless.hpp` 加 `scanDeferred`）：

```cpp
if (awdlNoScan && awdlOn && linkUp && !userScanPending && scanEverDone && nBss > 0) {
    scanWanted = false; scanDeferred++; scanFinishedAt = ticks;
    publishScan(); feScanDone(...); setNum("MtkW4ScanCache", scanDeferred); cmKick = true; return;
}
```

默认 `mtkawdlnoscan=1`；`mtkawdlnoscan=0` 恢复真扫描。挂载时的首次 join 扫描（`scanEverDone` 前）和用户/回退扫描仍照常执行。

**产物**：core `89733e2f93b7e03a9b88b5e42be45b7ca1d52b12d8616228982810eb9dc8c4d2`，native/BT 不变；`lint.sh`/`check-kext.sh` PASS，dist 与 `SHA256SUMS.txt` 已同步。

**安装/回滚**：`sudo bash wtl/awdl/install-awdl.sh install --awdl && sudo reboot`；`rollback`。

**验收**：从 iPhone 连续放 3 分钟音频不再断；`MtkW4ScanCache` 增长；Wi-Fi 菜单里的网络列表可能变旧（设计代价）。

## 17. 2026-12-05 18:05 音频断流：暂停排查，结论单独成文

- 现象：iPhone 12 mini（iOS 27.2）→ 本机 AirPlay 几秒必断；同一台 iPhone 投其它接收端正常；iPad（同系统、同 Wi-Fi）→ 本机正常。
- 已做两刀都无效：① `awdlService` 的 6 信道访问默认关闭（core `0671178c…`）；② 关联后 `scanService()` 用 BSS 缓存应答、不再整域扫描（core `89733e2f…`，`MtkW4ScanReq=0` 已确认）。
- 抓包：PTP 25 包/秒全程稳定、UDP 无音频（走 TCP）、Mac 侧 TCP 0 重传 0 RST、断前接收端缓冲满（810 ms）后被 flush、`Stop due to HTTPConnectionClose` 由 iPhone 侧关闭。
- 已排除：扫描、音频设备/采样率（含 USB 声卡）、编解码（ALAC 44.1/AAC 48k）、Wi-Fi 丢包、接收端饥饿。
- 用户决定（2026-12-05 18:0x）：**先不改了**。完整证据、假设与复现工具见 `docs/AirPlay音频断流-排查记录.md`。
- 当前系统仍跑 core `89733e2f…`（未回滚）；Mac→iPhone/iPad 投送可用。

## 18. 2026-12-05 18:2x 相机/麦克风/Sidecar 收尾：BLE 广播栈 + GPU 编码器

- **Continuity 相机/麦克风**：设备枚举正常（`SPCameraDataType` 有 iPhone 12 mini 相机，`SPAudioDataType` 有其麦克风）；QuickTime 选 iPhone 相机后预览全黑，选其麦克风后电平不动、约 5 s 弹「音频已断开连接 — "iPhone 12 mini"的麦克风不可用」。
- 日志：`CMContinuityCaptureRapportClient ... stream activation timeout`、`reset complete with error Error Domain=ContinuityCapture Code=-536870186`，每 20 s 重试一次（15 分钟 32 次）。
- 根因：`bluetoothd [Server.LE.Advertise] Stack is not ready, waiting for the stack to start` 30 分钟 **505 次**；`CBAdvertiserDaemon` 反复 `NearbyActionV2 advertise ... stop for restart`，但底层不发；CoreBluetooth 仅名字的广告在空中也扫不到。→ **MT7925 的 LE 广播栈未启动**，与反向 AirDrop/接力不可见同源（见第 17 节前的 BLE 结论）。
- 可选路线：A. 插 USB 蓝牙适配器（Broadcom，几十元，零驱动改动，最稳）；B. 继续改 MT7925 蓝牙（boot-arg `-bluetoothmediatek`、BT kext id/固件时序），成功率不确定。
- **Watch 解锁**：硬件不支持。需要 T2/Apple Silicon（Apple 支持页 102392），本机无 Secure Enclave；`com.apple.AutoUnlock.System.AuthenticationHintsProvider is not active`。设置能勾上、永远解不了，**永久不做**。
- **Sidecar**：无线与 USB-C 有线都卡在 Connecting，连上后主屏被切到 60Hz 且分辨率异常。证据：
  - 直连实际建立：`en6` p2p 接口 UP（ether `76:29:80:3a:90:e2`，`fe80::7429:80ff:fe3a:90e2`），`rapportd` 在 en6 上 TCP 持续 55 s、收发 25/12 包、**0 重传**；
  - 但视频一帧都没出去：`VTEncoderXPCService (VCPRealtimeEncoder) H.264: video encoder failed to encode frame, err = -8969`，2 秒 **442 次**；
  - iPad 端等不到画面主动断开：`Abort reads ... kConnectionErr (Read EOF)` → `RPErrorDomain Code=-71143 "TCP cnx error"`。
- 结论：Sidecar 与蓝牙/AWDL 无关，卡在 **GPU（RTX 5070 + NVAccel）的 H.264 实时编码路径**；普通录屏编码正常（`screencapture -v -V 2` 出 611 KB、无 VT 报错），只有 Sidecar 的 VCP 实时编码 100% 失败。`[假设]` 根因在 NVAccel/NVKMS 的 VideoToolbox 编码支持，要修得动显卡驱动，暂不投入。

### 当前能力边界（2026-12-05 18:30）

- ✅ Mac→iPhone / Mac→iPad 隔空投送（AWDL，1275 B 实测成功）
- ❌ iPhone/iPad→Mac 反向发现（MT7925 BLE 广播栈未启动）
- ❌ 接力（Handoff）、Continuity 相机/麦克风（同上）
- ❌ Sidecar（GPU 实时编码失败）
- ❌ Apple Watch 解锁（无 T2/SE，硬件不支持）
- ⚠️ iPhone→Mac AirPlay 音频断流（已暂停，见 `docs/AirPlay音频断流-排查记录.md`）

---

*本文档记录的是 2026-12-05 当天的工作副本状态；`wtl/awdl/WTLWireless` 尚未提交 git commit，所有改动都在工作区。*

## 19. 2026-12-06 09:00 收数据方向：停泊期保持 RX 过滤

- 现象：BtLeDlFix 装上后 iPad 能发现 Mac，但照片传输卡 40%；`MtkAwdlData rx` ≈ 0.5 帧/秒（10 s +5 帧 / +6 KiB），对端单播根本没进来。
- 原因：停泊在 149 时 `awdlSetRxFilter` 保持 `bits=(1<<18)`，把发往 AWDL BSSID（非 AP BSSID）的单播过滤掉；promisc 只在 ROC 窗口开（`MtkNet.cpp:3163`），窗口一关又丢。
- 改动：`awdlSetRxFilter(bool promisc, bool sniff = true)`；停泊早返回处按需 `awdlSetRxFilter(true, false)`（过滤打开、不常开 sniffer）；ROC 结束时仅当离开停泊态才关闭。
- 产物：core `24a55e6ab7c856a97973962b68d36b7f90efa73118ce3421eade244e6534d874`（native `59f0e28f…`、BT `670632a2…` 未变）；lint/check-kext PASS；dist 已同步。
- 验收：iPad→Mac 照片走完；`MtkAwdlData rx` 快速增长；`MtkAwdlDataTxs` 出现 w2/w3 单播。回滚：`sudo bash wtl/awdl/install-awdl.sh rollback`。

## 20. 2026-12-06 09:05 传输期暂停 6 信道赴约

- 实测：09:00 版装机后，iPad→Mac 照片有数据但 `rx` 仅 +3 帧/15 s；`MtkAwdlRoc` ≈ 2 次/秒，说明传输期间仍在每 4 个 dwell 跳 6 信道（每次 ~80 ms），射频反复离信道。
- 改动：`wantCh` 的 6 信道条件改为 `awdlCh6Visits && !unicastActive && !dataActive && ((awdlDwellPhase & 3) == 3)`——只有链路空闲（>4 s 无单播/数据）才赴约，传输中停在 149。
- 产物：core `bb1a081f5269629bf1721272983c5096d511a90385500687cd9e2b570e98921e`；lint/check-kext PASS；dist 已同步。
- 若仍慢：A/B 关闭 6 信道赴约（`toggle-scan.sh ch6-off`）确认瓶颈；若关闭后无法发现对端，则改为“发现期跳 6、传输期不跳”的自动判定。

## 21. 2026-12-06 09:08 反向投送实测成功

- 09:05 版（core `bb1a081f5269629bf1721272983c5096d511a90385500687cd9e2b570e98921e`）装机后，iPad→Mac 连收两张照片：`IMG_7825 4.PNG`（510844 B）、`IMG_7826 2.PNG`（579468 B），均为有效 PNG；另有 `IMG_7817.jpg`。
- 接收速率约 66 帧/秒、74 KB/s；日志 `Decompression finished, sending UPLOAD response`；传输走 awdl0。
- 结论：反向（iOS→Mac）AirDrop 已打通；两处修复缺一不可——`awdlSetRxFilter(true,false)` 停泊期放行单播、`wantCh` 在 `unicastActive/dataActive` 时不赴 6 信道。
- 遗留：Mac→iPad 大文件（1.48 GB 曾报 `NWError-54`）未复测；74 KB/s 仍远低于应有速率，后续可查 BA 窗口/聚合。

## 22. 2026-12-06 10:00–11:00 反向传输速率收尾

### 22.1 现象
- 设备→Mac：进度条一开始有一段突发（`rel` 250–300 帧/秒，~300–450 KB/s），几十秒内掉到 10–30 帧/秒（20–40 KB/s），然后一直很慢；大文件/视频会停住。
- Mac→iPad：稳定 8.7 MB/s（10 s 86896 KiB / 60366 帧），不受影响。

### 22.2 已排除（各有数据）
| 假设 | 动作 | 结果 |
|---|---|---|
| BA 没协商 | `MtkBaDbg`：`req 24 ok 24 st 0 fl 15 rel 41787 dup 5` | 已协商、重排在跑，排除 |
| 发送速率被我们锁 6M | `awdlDevInfo` BSS 速率表 6→54M（core `143a62eb`） | 无变化 |
| 我们的公告窗口太小 | hot 时 PSF `pres=8` + 16×149 序列（core `c4145bae`/native `22730666`） | 无变化 |
| 6 信道跳频 | `toggle-scan.sh ch6-off`、`roc 6` 归零 | 无变化 |
| 启动扫描 | `mtkawdlnoscan=0`，`MtkW4ScanReq=0` | 已排除 |
| PSF 缺“能力 TLV” | 抓对端完整 PSF（`MtkAwdlPsfHex`）解码：`0x10` 是 ASCII `$17ddd72d-9117-4cb1-b06-42aca458f…`（服务 UUID），非能力表 | 该假设不成立 |

### 22.3 对端 PSF 结构（供后续对照）
`04:73 05:21 12:41 18:40 0c:47 07:9 11:14 10:40 0c:21 …`；我们的 PSF = native `04/05/12` + core 模板 `06/18/0c/07/11/15`，结构同类。

### 22.4 剩余假设
1. iOS 的速率控制对“接收端 ACK/BA 时序 + 缓冲反馈”的反应：起始用缓存速率快发，之后因某些反馈降到很低（`dup 16–19 / to 18–30` 说明有重传）。
2. macOS 25G342 与上游验证过的 25G332 的网络栈差异（BSS/能力模板由栈生成，我们无法用同一份 kext 抹平）。
3. 对端把我们的接收能力判低（但本机 PSF 无能力 TLV，`0x10` 已证伪）。

### 22.5 当前结论与下次起点
- **可用边界**：双向照片（1–3 MB）可传完；Mac→设备 8.7 MB/s；设备→Mac 持续 ~20–40 KB/s，视频/大文件不可用。
- 下次最快的验证路径：向上游作者索取 25G332 上的 `MtkAwdlSync`/`MtkAwdlTpl`/`MtkAwdlBaDbg` 原始输出，与我们 25G342 的三项逐字段对照；若模板一致，则转向 ACK/BA 时序（firmware 级），那里没有现成钩子，需要另立专题。

### 22.6 当前装机
- core `2afd95087cd10d0b496cf582a044ad30acee9ef1e7ab9f25fbd9b38ce8b73fd5`、native `22730666…`、BT `670632a2…`
- boot-args：`mtkllw=0 mtkawdlnoscan=0 mtkawdl=1`（ch6 关）
- 安装 `wtl/awdl/install-awdl.sh install --awdl`，回滚 `... rollback`

---

## 23. 2026-12-06 11:35 现状与「上游差异」分析单独成文

- 新增 `docs/2026-12-06-连续互通现状与上游差异.md`：功能矩阵、工作树 9 文件 diff 说明、整机/SMBIOS/系统/信道差异表、Watch 解锁的 `lock mode` 门控证据、以及「原版驱动 A/B」实验方案。
- 结论：我们跑的是改版不是原版；Watch 解锁卡在 `loginwindow` 的锁屏模式判定；反向速率瓶颈仍未定论，优先做原版 A/B 分离环境与代码。

## 24. 2026-12-08 相机跑通：AVConference 能力位门 + usable/magic 补丁

**根因（只读探针确认）**

`VCHardwareSettingsMac` 在本机（AMD + RTX 5070）报：

```
isRemoteCameraSenderSupported = 0
canDoHEVC                    = 0
canDoHiDefEncoding           = 0
isGVAEncoderAvailable        = 0
supports1080pEncoding        = 0
```

而 `isExternalCameraSupported = 1`、`supportsAVFCapture = 1`。真 MacBookPro16,2 这些位应为 1。
后果链：`VCVideoRuleCollectionsRemoteCameraMac +sharedInstance = nil` → `AVCMediaStreamNegotiatorSettings` `mode=3` 初始化失败 → `32033` → 10 s 后 `-536870186`（kIOReturnTimeout），iPhone 亮绿点但无帧。

**补丁（`~/Library/DSH/combo.dylib`，DYLD 注入 ContinuityCaptureAgent）**

1. swizzle `VCHardwareSettingsMac` 的 5 个 getter → YES（让原厂规则集合自行构建，32033 消失）；
2. swizzle `CMContinuityCaptureTransportRapportDevice -usable` → YES；
3. swizzle `CMContinuityCaptureMagicStateMonitor -magic` → YES。

**结果**：Photo Booth 选 iPhone 相机，画面出现；`VTDecoderXPCService` 有解码活动。有线时走 en4（USB Direct），无线时走 AWDL/LLW。

**持久化**：`~/Library/DSH/install-camera-caps.sh install|uninstall|status`，LaunchAgent `com.dsh.camera-caps` 在登录时 `launchctl setenv DYLD_INSERT_LIBRARIES`。该注入对所有新启动 GUI 进程可见，异常时用 uninstall 回退。

**待办**：确认 `usable` / `magic` 两处 swizzle 是否必需（做最小集）；无线下复核相机；把该根因补进给作者的回复（`docs/reply-to-upstream-2026-12-07c.md`）。

### 24.1 最小集与 avconferenced（2026-12-08 08:47 收尾）

- 实际最小集只有 5 个能力位；`usable` / `magic` 不需要，规则表也不需要伪造。之前“caps-only 失败”是因为构造函数里延迟 1.2 s 安装，赶不上协商——改为构造函数同步执行即成功。
- 客户端侧：QuickTime 的协商发生在 `ContinuityCaptureAgent`，但 **FaceTime 的采集在 `avconferenced`**（`VCVideoCaptureServer`）。avconferenced 若启动早于 `launchctl setenv`，就没加载垫片，表现为“通话无视频、手机不亮绿点、10 s 后 StartStream 被清理”。`killall avconferenced` 让 launchd 带环境重拉即可。
- 守卫 `~/Library/DSH/camera-caps-guard.sh`（LaunchAgent `com.dsh.camera-caps`，RunAtLoad + 20 s 周期）现在同时检查并自愈 `ContinuityCaptureAgent` 与 `avconferenced`；dylib 为 `~/Library/DSH/caps.dylib`（源 `caps.m`）。
- 验证：QuickTime 实时预览 + 录制 2 s 真实画面；FaceTime 通话正常。

## 25. 2026-12-10 晚：AP 不在 149 时的 AWDL 空转（UC/Sidecar 一秒一卡）

- 现象：通用控制与无线 Sidecar 都"一秒卡一次"；编码器 `VCPEnc` 28–34 fps、drop 0，不是编码问题。
- 现场：AP 在 161/80 MHz，`MtkAwdlChanSeq = 161 161 149 149 ...`；`MtkAwdlRoc` +127/5 s（25 次 ROC/s），每次 grant 都是 149（`00 95`），`MtkAwdlBa buf 918 to 663`。
- 机制：`src/core/MtkNet.cpp` 的 `awdlService()` 每轮 dwell 都把 `wantCh` 设成社交信道 149（上游 `offHome149` 分支，驻留上限 74 ms + 16 ms）；AP 非 149 时约一半空口时间在离信道，UC 小包被压成"一秒一批"，视频更明显。
- 作者 AP 在 149，永远命中 `rtgOnInfra`，所以他的机器看不到这个 bug——这解释了"同 kext、他顺我不顺"的一大半差异。
- 修复（`MtkNet.cpp:3624` 后）：`!awdlTuneCh && linkUp && tgtCh>14 && tgtCh!=149 && !rtgOnInfra && (social==149||6) && dwellPhase%32!=0` → `wantCh=tgtCh`，即 32 个 dwell 里 31 个留本信道，只 1 个回社交信道做发现。
- 结果（装机实测）：ROC 25→10 次/s；通用控制流畅；Sidecar 仍卡（视频需要更多空口，剩余 ROC 来自 `awdlFollowPeerCh:3630` 追 iPad 的 149 时隙）。
- 未采用：Sidecar 期间把 `wantCh` 钉死 149（会更顺，但期间 Mac 的 Wi-Fi 上网会停，用户否决）。
- 构建：core sha256 `4a9e054c7961962be23eb275…`，native `aa0a2a1e…`、bt `670632a2…`；备份 `wtl/awdl/WTLWireless/out/WTLWireless.kext.bak-rocfix`。
- 补充（2026-12-10 22:35）：Sidecar 连接期间 AirDrop 无法发现/传输，属**预期**——单射频时分，视频占满空口；断开 Sidecar 后 AirDrop 立即正常（已实测），说明本补丁未破坏发现路径。真 Mac 的硬件多信道可共存（会慢），我们这套驱动做不到，属能力边界，不是配置错误。

## 26. 无线 Sidecar 的 1 秒卡顿：原生 420 采集（2026-12-12）

**现象**：无线 Sidecar 播放视频/拖窗时，每几秒整体冻结约 1 秒；`CGDS_RATE` 的 FrameComplete 间隔 `gap_max ≈ 1000ms`，`VCPEnc repeat_fps 29–31`（编码器重复旧帧），但驱动计数干净（`MtkLlwTxs err 0`、`tdrop 0`、`tstall 0`）。

**根因**：`SidecarFix-Xe` 默认走 `cpu420`：在 CGDisplayStream 回调里把 WindowServer 的 BGRA surface 用 `IOSurfaceLock` 读锁后 CPU 转 420v。2732×2048 下 `lock_avg ≈ 14ms`（作者机器 0.01ms），每帧超过 16.6ms 预算，采集线程周期性积压成 1 秒空档。

**修复**：`SIDECARFIX_MODE=native420`——让 `CGDisplayStream` 直接输出 420f（WindowServer 侧转换），跳过 CPU 拷贝与源 surface 锁。

**验证**（iPad 屏播放视频 20s）：
- `lock_avg 14ms → 0.00ms`；
- `st0`（FrameComplete）254–291 帧/5s ≈ **50–58 fps**；
- `gap_avg 17–20ms`、`gap_max 44–70ms`（此前 ~1000ms）；
- `avconferenced` CPU 440% → 313%。

**持久化**：`~/Library/DSH/camera-caps-guard.sh`、`wtl/awdl/install-sidecarfix-xe.sh` 均写死 `SIDECARFIX_MODE native420`；env 已设。

**回退**：`launchctl setenv SIDECARFIX_MODE 420`（并同步改 guard/install 脚本）。

## 27. 现状总览（2026-12-12 14:5x）

### 27.1 能力矩阵

| 能力 | 状态 | 说明 |
|---|---|---|
| AirDrop Mac→iPhone/iPad | ✅ 30–45 MB/s | 上游 `awdl-full-test` 基线下 |
| AirDrop 设备→Mac | ✅ | BtLeDlFix 1.4.0 + BtRpaFix 0.2.0 后反向发现正常 |
| 通用控制 | ✅ | AP≠149 时用 31/32 ROC 补丁（§25），残留 ~10 ROC/s 来自 peer-follow |
| Sidecar 有线 | ✅ | 稳定，含特效/桌上视角 |
| Sidecar 无线 | ✅（可用） | `native420` + x264 threads=4：50–58fps、`gap_max 44–70ms`；非锁 60fps |
| 连续互通相机 | ✅ | caps 垫片（5 能力位）+ usable/magic；Photo Booth / QuickTime / FaceTime 均可 |
| 相机特效（背景虚化/人物居中） | ✅ | 12-12 用户复测：无线连续切换正常；见 §27.3 备注 |
| 桌上视角（Desk View） | ✅ | 12-12 用户复测无线可用；见 §27.3 备注 |
| 连续互通麦克风 | ✅ | |
| Watch 解锁 | ✅ | 12-12 复测稳定：信任/配对 + `BtRpaFix` 0.2.0 + `BtLeDlFix` 1.4.0 后正常解锁；偶发 `Ranging Timeout` 不改判定 |
| AirPlay 音频（iPhone→Mac） | ✅ | 上游基线下长播 ~12 min 无断流 |
| Sidecar 期间 AirDrop | ❌（预期） | 单射频时分，断开 Sidecar 后恢复 |

### 27.2 当前装机配置

- macOS 26.7.3（25G342），x86_64，MT7925。
- 驱动：`KSLengYu/WTLWireless` `awdl-full-test` `9558b3b` + 本地改动：
  - `awdlDataRxBaToMs=36` 作为默认（§24 后作者建议，`MtkAwdlBa to` ~8/s → ~1.5/s）；
  - AP≠149 时 31/32 dwell 留守本信道（§25）；
  - PSF-149、LLW accept-all、homeHold 3000 等实验补丁均已回滚（见 §25 前的对比记录）。
- 用户态垫片：
  - `~/Library/DSH/caps.dylib`：`VCHardwareSettingsMac` 5 个能力位 + `usable` + `magic`（§24）；
  - `/Library/GPUBundles/SidecarFixXe/libxevencvt.dylib`：x264 50–58fps 垫片，`SIDECARFIX_MODE=native420`、`CRF15/30M`、threads=4；
  - 注入：`launchctl setenv DYLD_INSERT_LIBRARIES "$HOME/Library/DSH/caps.dylib:/Library/GPUBundles/SidecarFixXe/libxevencvt.dylib"`，由 `com.dsh.camera-caps` LaunchAgent 每 20s 守卫。
- 蓝牙：BtLeDlFix 1.4.0 + BtRpaFix 0.2.0（ESP `config.plist` Kernel→Add，顺序 Lilu 之后）。

### 27.3 已知限制

1. Sidecar 无线 2732×2048 下 50–58fps（60Hz 有轻微 judder）；`threads=8` 反而 36–40fps，已回退。
3. ~~Watch 解锁不稳定~~：12-12 复测稳定（长时间使用未再出现持续失败）；早期 `-6723` 归因于 BLE 广播栈与 AWDL info exchange，两者都已修。
4. 单射频时分：Sidecar/相机大流量期间 AirDrop 不可用属预期。

**27.3 备注（12-12 更新）**：无线相机特效二次切换冻结、无线桌上视角黑屏，在 12-08 曾以 `caps+usable+magic` 组合垫片复现；12-09 起改用 **caps-only**（只改 `VCHardwareSettingsMac` 的 5 个能力位，不再伪造 `usable/magic`），12-12 用户复测**两者均正常**（特效连续切换、桌上视角有画面）。归因倾向 `usable/magic` 的伪造干扰了二次重协商/第二路流建立，但未做 A/B 隔离，标记为 `[假设]`。

### 27.4 回退与排障入口

| 操作 | 命令 |
|---|---|
| 驱动回退 | `sudo bash wtl/awdl/install-awdl.sh rollback` |
| Xe 垫片回退 | `sudo bash wtl/awdl/install-sidecarfix-xe.sh rollback` |
| 相机垫片停用 | `launchctl unsetenv DYLD_INSERT_LIBRARIES` + 卸载 `com.dsh.camera-caps` |
| Sidecar 采集模式回退 | `launchctl setenv SIDECARFIX_MODE 420` |
| 蓝牙修复回退 | `sudo bash wtl/awdl/install-btledlfix.sh rollback` / `enable-btrpa.sh disable` |
| 卡顿抓栈 | `sudo bash wtl/awdl/sample-sidecar.sh` |
| 状态总览 | `bash wtl/awdl/acceptance.sh` |

## 28. 2026-12-14 架构升级：撤除 31/32、切换 NullMoth 3.4.1 NVENC 420 与自动满屏（现行方案）

> 本节取代 §25（`31/32` 补丁）与 §26–§27.2（`SidecarFix-Xe` CPU x264 方案），作为当前推荐生产配置。

### 28.1 为什么要替换 12-12 方案（`[已验证]`）
1. **撤除 `31/32` 补丁**：校园网漫游到 **DFS 信道 52**（苹果设备绝不把 DFS 信道放进 AWDL）后，`31/32` 在发现/空闲期每 31 个 dwell（~5 s）钉死 ch 52，导致 `MtkAwdlBa` **88% 重排超时（130/148）**、`held=42785`、`SidecarRelay` 每 30–60 s `Device Lost`、iPhone AirDrop 等待极长甚至失败。改回纯净上游 `05331d4` + `53911c3` + `awdlDataRxBaToMs=36` 后，`MtkAwdlSync` 命中率 **99.23%**，BA 超时率降至 **6.7%**。
2. **用 NullMoth 3.4.1 原生 NVENC 420 替代 CPU x264**：
   - 3.4.1 内置 Blackwell NVENC，注册 ID 为 `com.nvmtl.videoencoder.hevc.nvenc`（原 `SidecarFix-NV` 硬编码 `org.nvenc.videoencoder.hevc` 会 `-12908`）。
   - `2732×2048` 微基准：`420f` 硬件 HEVC 仅 **`4.5–5.3 ms/帧`**（跳过 CPU 转换与 `IOSurfaceLock` 14 ms 显存回读）；`444f` 为 `55–75 ms/帧` + 4.9 s 首帧初始化（不可用）。
   - 实机无线 Sidecar：`VCPEnc (2732×2048, HEVC)` **`Enc_time = 5.9–7.9 ms`**、`PreProc = 0.00 ms`、`drop_fps = 0`、`RemoteBWE = 60001 kbps`、`PLR = 0.00%`，流畅且不断联，不再吃 300%+ CPU。
3. **清理全局注入与自动 4:3 满屏**：
   - `wtl/awdl/continuity-camera/src/caps.m` 增加 `getprogname()` 白名单（仅 `ContinuityCaptureAgent` / `avconferenced` / `SidecarDisplayAgent` 生效）+ Metal 同步预热；全局 `DYLD_INSERT_LIBRARIES` 移除 `libxevencvt.dylib`。
   - 新增 `wtl/awdl/sidecar-fit`（`sidecar-fit.swift`），由守卫每 20 s 自动将扩展模式 Sidecar 虚拟屏永久设为 iPad Pro 原生 4:3 HiDPI（`1366×1024 @ 2x = 2732×2048`），消除 16:9/16:10 黑边。

### 28.2 现行装机配置与一键运维

- **驱动**：`WTLWireless.kext`（纯净上游 `awdl-full-test` `05331d4` + `53911c3` + `awdlDataRxBaToMs=36`，core `e5824eea…` / UUID `20DFAB74`，native `7b0c5de3…`，bt `670632a2…`）。
- **显卡与随航**：NullMoth 3.4.1 + `/Library/GPUBundles/nvmtl/nvrm610.conf`（原厂 5 行 + `NVMTL_NVENCVT=1`）+ 升级版 `SidecarFix-NV`（`SIDECARFIX_MODE=420`）+ `debug.nvaccel_pageoff_unlocked_wait=1`。
- **用户态守卫**：`~/Library/DSH/caps.dylib`（白名单版）+ `~/Library/DSH/sidecar-fit` + `~/Library/DSH/camera-caps-guard.sh`（`DYLD_INSERT_LIBRARIES` 仅含 `caps.dylib`）。
- **一体化脚本**：`wtl/awdl/fix-continuity.sh`
  - 查看状态：`bash wtl/awdl/fix-continuity.sh status`
  - 一键安装：`sudo bash wtl/awdl/fix-continuity.sh install`
  - 零重启切换编码器：`sudo bash wtl/awdl/fix-continuity.sh switch-xe` / `switch-nv`
  - 完整回滚：`sudo bash wtl/awdl/fix-continuity.sh rollback`

### 28.3 跨信道使用提示（`[已验证]`）
多 AP 校园网下，若 Mac 与 iPad 在 `ch 149` 而 iPhone 漫游到其他 5 GHz 信道（如 `ch 157`，空闲仅 2/16 槽在 149），iPhone 隔空投送等待会偏长、连续互通相机有轻微抖动（`Lost=0`，`VRTCP Jitter 1575–5417`）。在 iPhone 控制中心**断开当前 Wi-Fi 关联（保持 Wi-Fi 开关开启）**后发送明显变快，已实测验证。

## 29. 2026-12-14 随航触控栏/边栏自愈守护（`sidecar-fit-macos`）

- **问题**：开启「显示触控栏」时 `WindowServer` 将虚拟屏 `0x3f0041` 回退至 `2560×1440 @ 1x`（上下黑边）；开启「显示边栏」时 `WindowServer` 卡在 `1x1 bounds` 且不发 `CGXDisplaysDidReconfigure`，导致 `SidecarDisplayAgent` 永远停在 `Begin Virtual Display Fade` 模糊状态。
- **方案**：升级 `wtl/awdl/sidecar-fit.swift` 为无界面 AppKit 常驻守护（LaunchAgent `com.dsh.sidecar-fit`，`--watch`），并独立开源至 [Game-5040/sidecar-fit-macos](https://github.com/Game-5040/sidecar-fit-macos)（MIT）：
  - 按 Apple 虚拟屏真实硬件 ID（`vendor=0x6161706c 'aapl'`、`model=0x69506164 'iPad'`）识别；
  - 动态选取虚拟屏当前布局的最大面积 HiDPI 模式（自动覆盖全屏 `1366×1024@2x`、边栏 `1302×1024@2x`、触控栏 `1366×946@2x`、边栏+触控栏 `1288×946@2x` 及任意 iPad）；
  - 通过 `NSApplication.shared (.prohibited)` 主线程事件循环泵送 SkyLight 端口（消除 `kCGSDisplayWillReconfigure` 250 ms 超时和模式缓存锁死），叠加 1 s `bounds < 100×100` 看门狗解除 `1x1` 模糊死锁；
  - 集成进 `wtl/awdl/fix-continuity.sh` 的零 `sudo`、零重启命令：`bash wtl/awdl/fix-continuity.sh fit-install` / `fit-rollback`。
- **验收（`[已验证]`）**：`~/Library/DSH/sidecar-fit.log` 连续 5 次切换全部 1 秒内命中恢复，`WindowServer` 零超时，全屏/边栏/触控栏/Apple Pencil 均正常。
