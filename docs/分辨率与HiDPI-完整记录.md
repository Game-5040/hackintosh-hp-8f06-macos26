# 显示分辨率与 HiDPI 完整记录

- **机型**：HP OMEN 16（8F06）· Ryzen 9 9955HX · RTX 5070 Laptop 12 GB · 内屏 2560×1600 240 Hz
- **系统**：macOS 26.7.3（25G342）· NullMoth NVIDIA 驱动 3.4.1
- **记录时间**：2026-12-13
- **结论先行（2026-12-13 最终定案，`[已验证]`）**：已通过与同机型朋友（HP OMEN 16 `8F06` · RTX 5060 8 GB · 逐字节 SHA256 相同的 NullMoth 3.4.1 / GSP `620.70.06`）的严格对照实测**彻底锁定根因**——本机 RTX 5070 Laptop 12 GB（`10DE:2D18`）在 NullMoth 3.4.1 上创建/释放单张 `3200×2000` Private Metal 纹理耗时 **`54.1 ms`**（`alloc 24.8–29.4 ms + free 25.7–28.0 ms`），而朋友同机型 RTX 5060 8 GB（`10DE:2D19`）仅需 **`4.37 ms`**（`2.34 ms + 2.03 ms`），**整整慢 12.4 倍**！98% 耗时落在 GPU 页表操作（`NV50_MEMORY_VIRTUAL 0x50a0` + `MAP_MEMORY_DMA` + `FREE`）。开 HiDPI 后每帧显存分配量从 1× 的 `6.0 MB/帧` 暴涨至 `33.9 MB/帧`（5.65×），叠加 `NVRMUserClient::esc` 全局 `_IOLockLock` 直接跌至 **10.5 fps**。硬件链路本身完全健康（PCIe 10.79 GB/s、VRAM 259.7 GB/s、空提交 0.016 ms），属驱动层 Bug；详细英文 Issue 报告见 [`docs/issue-5070-12gb-vaspace-12x.md`](issue-5070-12gb-vaspace-12x.md)。

---

## 1. 一句话结论

| 问题 | 结论 | 证据 |
|---|---|---|
| 2560×1600 1× 流畅吗 | 是 | 主观流畅；WindowServer 负载明显低 |
| HiDPI 为什么卡 | 每帧 IOSurface 纹理创建 + 命令提交 + fence 同步，全部落在 CPU/驱动层 | WindowServer 采样 |
| 换 60 Hz 有用吗 | 没用 | 60 Hz HiDPI 仍卡 |
| 关掉 GPU 满频/省电有用吗 | 没用 | GPU 一直 13–18%，不是算力问题 |
| 关掉台前调度能验证吗 | 不能 | 关了就没有切换动画，对照无效 |
| 能修吗 | 配置层只能缓解；根治要改驱动 | 采样热点在 `NVMTL*` / `nvk_*` |

---

## 2. 硬件与系统基线

| 项 | 值 |
|---|---|
| 主板/机型 | HP OMEN 16，`103c:8f06` |
| CPU | AMD Ryzen 9 9955HX（16C/32T） |
| GPU | NVIDIA GeForce RTX 5070 Laptop，12 GB |
| 内屏 | 2560×1600，240 Hz（eDP） |
| 系统 | macOS 26.7.3（25G342） |
| 驱动 | NullMoth 3.4.1（`NVRM` / `NVRMFB` / `NVRMAGDC`） |
| 当前显示模式 | **1600×1000 1× @ 240 Hz** |
| 台前调度 | 当前关闭（`GloballyEnabled=0`） |

当前 `boot-args`（`nvram boot-args`）：

```text
debug=0x100 -amfipassbeta -vi2c-force-polling
nvfb=1 nvfbheads=4 -nvkmsnosmooth
mtkfe=native mtknativeif=1
nvfbhidpi=1 nvfbhdr=1 nvfbdsr=1 mtkawdl=1
revcpu=1
```

> 注意：没有 `nvfbvrr=1`（内屏 240 Hz 下作者明确建议不要开）。

---

## 3. 概念：为什么“像素一样多”，HiDPI 却更慢

- **pt（逻辑点）** 与 **px（物理像素）**：2560×1600 面板在 1× 下 1 pt = 1 px；HiDPI 下 1 pt = 2 px（1280×800 逻辑 → 2560×1600 物理）。
- **1× 2560×1600**：App 直接按 2560×1600 画，WindowServer 直接合成，无缩放。
- **HiDPI 1280×800**：App 按 1280×800 逻辑画，驱动为每个 layer 准备 **2× 后备纹理**（2560×1600），再合成到屏幕。像素总数相同，但**每帧多了一遍“后备纹理创建/绑定/提交”**。
- **HiDPI 1600×1000**：后备 3200×2000，像素是 1× 的 1.56 倍，代价更高。
- **非整数缩放**（如 1728×1080）：WindowServer 还要做 Lanczos 重采样，代价最高。
- 本机日志里能看到：

```text
(NVMTLDriver) NullMoth: reflection:
UberResampleLanczosFragmentBGRA has no AIR — cannot be reflected
```

说明这条重采样路径在驱动里没有对应的 AIR 变体，只能走通用/回退路径。

---

## 4. 时间线（2026-12-13）

### 4.1 HiDPI 解锁

1. 使用作者仓库 `tools/display-hidpi/install.sh` 生成 Apple Display Override：
   `DisplayVendorID-9e5/DisplayProductID-cd1`
2. 原版 override 含三层条目：
   - 2× 后备（`w*2, h*2`，flags `0x1`）
   - 1× 逻辑（`w, h`，flags `0x1`）
   - 带 HiDPI 标记（flags `0x9`，`0x00A00000`）
3. 重启后系统设置出现 1440×900 / 1600×1000 / 1680×1050 / 1728×1080 / 1920×1200 / 2048×1280 @240 的 HiDPI 选项。
4. 过程中写过一版 `fix-override.sh`（只保留 2× 后备并升序），用于排查“override 格式导致模式不出现”；最终模式能出现，但**卡顿与 override 版本无关**。

### 4.2 测试矩阵（主观 + 采样）

| 模式 | 主观 | WindowServer | GPU 利用率 |
|---|---|---|---|
| 2560×1600 1× @240 | **流畅** | 低 | — |
| 1600×1000 1× @240 | **流畅** | 低 | — |
| 1280×800 HiDPI（2×）@240 | 卡 | 70–96% | 13–18% |
| 1600×1000 HiDPI @240 | 卡 | 90%+ | 13–18% |
| 1920×1200 HiDPI @240 | 卡 | 90%+ | 13–18% |
| HiDPI @60 Hz | 仍卡 | 59–68% | 17% |

结论：**只要走 HiDPI 就卡，与刷新率、分辨率高低、GPU 算力都无关。**

### 4.3 采样证据

**采样 1（空闲，`/tmp/ws.txt`，1740 样本）**

```text
CA::OGL::MetalContext::draw_elements
  → nvk_AllocateMemory
    → nvkmd_dev_import_dma_buf
      → nvRmApiAlloc / nvRmApiMapMemoryDma
        → nvrm_xnu_ioctl                     414 / 1740 ≈ 24%
```

**采样 2（切台前调度，`/tmp/ws-switch.txt`，主线程 3565）**

```text
主线程：CGXUpdateDisplay 2265
多线程：vk_common_WaitForFences → nvrm_gsub_wait
        → nvrm_xnu_wait_event → io_connect_method   累计 1300+
```

**采样 3（启用 ASYNC_COMMIT 后，`/tmp/ws-switch2.txt`，主线程 4560）**

```text
update_display        2952
CompositorMetal       2482
nvmtlAdvancePart      2486   ← 每 command buffer 提交开销
newTextureWithDescriptor:iosurface:plane:  1019
nvk_AllocateMemory / import_dma_buf / alloc_va / va_free  各 870–897
vk_common_WaitForFences   9   ← fence 等待基本消失
```

**读法**：

- fence 等待被异步提交“换掉”了，但换成了 `nvmtlAdvancePart` 的 CPU 提交开销；
- 每帧仍在为 IOSurface **新建纹理**（缓存只覆盖导入，不覆盖这个包装）；
- 所以 `ASYNC_COMMIT=1` 在台前调度场景下是负优化，建议移除。

---

## 5. 配置调优（`nvrm610.conf`）

WindowServer 启动时读取 `/Library/GPUBundles/nvmtl/nvrm610.conf`，**改完必须重启**。

当前值（2026-12-13 18:29）：

```text
NVMTL_VRAM_WS_NONIMAGE_MB=0
NVMTL_VRAM_HEADROOM_MB=256
NVMTL_RES2_WS=1
NVMTL_GSUB_HOSTPTR_LIFT=1
NVMTL_NAK_ARR_SCRATCH=0
NVMTL_SURF_IMPORT_CACHE=1
NVMTL_HOST_PAGES_SHARE=1
NVMTL_SURF_IMPORT_CACHE_MAX_MB=2048
NVMTL_SURF_IMPORT_CACHE_IDLE_MS=3600000
NVMTL_FC_SPEC=1
NVMTL_ASYNC_COMMIT=1
```

| 参数 | 作用 | 实测 |
|---|---|---|
| `NVMTL_SURF_IMPORT_CACHE=1` | 缓存 IOSurface 导入 | 分配热点 414 → 5 |
| `MAX_MB=2048` | 缓存上限 2 GB | 生效（配 1 小时空闲） |
| `IDLE_MS=3600000` | 1 小时不清 | 生效 |
| `NVMTL_FC_SPEC=1` | 针对 Lanczos 缺 AIR 的变体 | 保留，未单独量化 |
| `NVMTL_ASYNC_COMMIT=1` | 异步提交 | 主观“更跟手”，但采样显示提交开销大；后期“更卡”，**建议删除** |

工具：`bash tools/fanctl/tune-nvrm-conf.sh status|apply|rollback`（自动备份到 `~/EFI-Backups/nvrmconf-*`）。

---

## 6. 可选方案（不开 HiDPI 也想字大/清晰）

### 6.1 纯 1× 档位

| 模式 | 观感 | 说明 |
|---|---|---|
| **2560×1600 1×** | 字最小、空间最大 | 原生点对点，最快 |
| 2048×1280 1× | 中间 | 仍 1×，字比 1280 大 |
| 1920×1200 1× | 较舒服 | 日常推荐 |
| 1600×1000 1× | 更大 | 当前在用 |
| 1280×800 1× | 太大 | 不建议 |

### 6.2 隐藏的全局 UI 缩放（非 HiDPI）

```bash
defaults write -g AppleDisplayScaleFactor 1.25
killall Finder Dock        # 建议注销重登
```

- 把 AppKit UI 整体放大 25%，仍在 1× 合成路径，不做 HiDPI 重采样；
- `1.35` 更大；恢复：

```bash
defaults delete -g AppleDisplayScaleFactor
```

- 缺点：部分第三方 App 不遵守，可能出现布局错位；系统菜单栏/Dock 不一定跟随。

### 6.3 继续用 HiDPI

| 模式 | 代价 |
|---|---|
| 1280×800 HiDPI | 0.5 逻辑分辨率，字大但空间小；仍卡 |
| 1600×1000 HiDPI | 空间与字较平衡；卡 |
| 1920×1200 HiDPI | 空间最大；最卡 |

> 如果只是轻办公/看视频，HiDPI 的卡顿可能可忍；重交互（台前调度、窗口拖拽）不建议。

---

## 7. 文件与脚本

| 路径 | 用途 |
|---|---|
| `tools/display-hidpi/README.md` | 作者原版说明（1440×900…2048×1280 @240） |
| `tools/display-hidpi/install.sh` | 生成/覆盖 Apple Display Override（三层条目） |
| `tools/display-hidpi/uninstall.sh` | 删除 override |
| `tools/display-hidpi/fix-override.sh` | 仅保留 2× 后备的修复版（备查） |
| `tools/fanctl/tune-nvrm-conf.sh` | 写/回滚 `nvrm610.conf` 6 项 |
| `tools/fanctl/fix-boot-args.sh` | 对齐作者 boot-args（含 `nvfbhdr/nvfbdsr`） |
| `docs/HiDPI-台前调度调优记录.md` | 采样与调优的简版记录 |
| `~/EFI-Backups/hidpi-*` | override 修改备份 |
| `~/EFI-Backups/nvrmconf-*` | conf 备份 |

---

## 8. 回滚

```bash
# 1) 删除 HiDPI override
sudo bash tools/display-hidpi/uninstall.sh

# 2) 恢复 nvrm610.conf
sudo bash tools/fanctl/tune-nvrm-conf.sh rollback

# 3) 恢复 boot-args（作者模板）
sudo bash tools/fanctl/fix-boot-args.sh rollback

# 4) 重启
sudo shutdown -r now
```

---

## 9. 最终定位结论与上报驱动作者素材（2026-12-13 已实锤）

### 9.1 同机型 5060 8 GB vs 本机 5070 12 GB 决定性对照（`[已验证]`）

两台均为 **HP OMEN 16（`103c:8f06`）· Ryzen 9 9955HX · 独显直连 · macOS 26.7.3 (`25G342`)**，**3 个核心驱动二进制 SHA256 逐字节完全一致**（`NVRM` `ba9b1fcd...`、`libvulkan_nouveau.dylib` `aea0ff95...`、`NVMTLDriver` `ac0fcd1e...`），同 GSP `620.70.06`、同原厂 5 行 `nvrm610.conf`、同 `bar1-firmware=64` / `nvrm-bar1-mb=8192` / `nvrm-rebar=off`、同 EFI Quirks / 25 条 AMD 补丁 / `MacBookPro16,2`：

| 对比项 | 朋友（RTX 5060 8 GB，`10DE:2D19`） | 本机（RTX 5070 12 GB，`10DE:2D18`） | 结论 |
|---|---:|---:|---|
| `VRAM,totalMB` vs `nvrm-bar1-mb` | `8151 MB ≤ 8192 MB`（100% 显存在 BAR1 内） | `12231 MB > 8192 MB`（4 GB 超出 BAR1，尽管 ReBAR 最大支持 16384 MB） | 唯一显著底层差异 |
| `3200×2000` Private 纹理 `alloc` | **2.26–2.41 ms** | **24.77–29.38 ms** | **慢 11.7×** |
| `3200×2000` Private 纹理 `free` | **1.97–2.13 ms** | **25.67–27.96 ms** | **慢 13.0×** |
| 单张纹理合计 | **4.37 ms** | **54.1 ms** | **慢 12.4×** |

### 9.2 已排除项与永久禁用的危险参数（`[已验证]`）

- **已 100% 排除**：CPU 频率/功耗墙、全局 `DYLD_INSERT_LIBRARIES`、`SidecarFix` sysctl、`AMDRyzenCPUPowerManagement`/`SMCAMDProcessor`/`GPUTemp`、AMD 核显未 `disable-gpu`、`-nvkmsnosmooth`、`nvmtl-boost`（本机已在 P2 2.3–2.6 GHz）、PCIe/VRAM 硬件故障（上传 10.79 GB/s、显存拷贝 259.7 GB/s、空提交 0.016 ms）、16 GB 内存不足（空闲 64%、swap=0）。
- **为什么 `3200×2000 1×` 较顺而 `1600×1000 HiDPI` 卡**：同动作 5 秒 A/B 实测，1× 平均每次分配 `2.95 MB`（`6.0 MB/帧` → **35.7 fps**）；HiDPI 下 `FlattenNode` 按 `2×2` 放大为 `10.98 MB/次`（`33.9 MB/帧`，5.65×），叠加 12.4× 页表慢路径与 `NVRMUserClient::esc` 全局 `_IOLockLock` 跌至 **10.5 fps**。
- **永久禁用（实测导致严重渲染/瓦片错乱）**：`NVMTL_IMAGE_POOL=1`、`NVMTL_PRIVATE_POOL=1`、`NVK_HUGEPAGE=1`；另证实 `NVMTL_ASYNC_COMMIT=1` 在 3.4.1 本来就是默认值。

### 9.3 英文 Issue 报告

已整理完整可复现英文报告（含 10 行免 sudo 基准、SHA256、调用栈与 A/B 数据），可直接提交给 NullMoth 作者：
- [`docs/issue-5070-12gb-vaspace-12x.md`](issue-5070-12gb-vaspace-12x.md)
