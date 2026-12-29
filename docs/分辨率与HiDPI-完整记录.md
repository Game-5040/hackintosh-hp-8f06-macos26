# 显示分辨率与 HiDPI 完整记录

- **机型**：HP OMEN 16（8F06）· Ryzen 9 9955HX · RTX 5070 Laptop 12 GB · 内屏 2560×1600 240 Hz
- **系统**：macOS 26.7.3（25G342）· NullMoth NVIDIA 驱动 3.4.1
- **记录时间**：2026-12-13
- **结论先行（2026-12-15 已彻底根治，`[已验证]`）**：
  - **根因**：NullMoth 3.4.1 默认的 `bar1-resize-8gb` 将 BAR1 限制在 `8192 MB`。朋友同机型 RTX 5060 8 GB（`VRAM 8151 MB ≤ 8192 MB`）自动开启 **`Static BAR1`**（`3200×2000` 纹理分配+释放仅 `4.37 ms`）；而本机 RTX 5070 Laptop 12 GB（`VRAM 12231 MB > 8192 MB`）因 BAR1 覆盖不了全部显存无法开启 Static BAR1（`scanout by-handle`），导致 `NV50_MEMORY_VIRTUAL 0x50a0` / `MAP_MEMORY_DMA` / `FREE` 慢了 **12.4–13.0 倍（`54.1 ms`）**，HiDPI 下帧率跌至 **10.5 fps**。
  - **已验证根治方案**：在 OpenCore `config.plist` 中配置 `UEFI.Quirks.ResizeGpuBars = 14`（16 GB）+ `Booter.Quirks.ResizeAppleGpuBars = -1` + `boot-args` 加 `-nvrmkeepbar1`（由 [`tools/display-hidpi/test-bar1-16g.sh`](../tools/hidpi/test-bar1-16g.sh) 一键写入）。重启后 `NVRM` 成功放置 **`BAR1 16384 MB live at 0xf800000000` → `scanout static-bar1`**，`3200×2000` Private Texture 从 **`54.1 ms` 骤降至 `4.10–4.20 ms`（提速 13.0×，略快于朋友 5060 的 `4.37 ms`）**！详细英文 Issue 与更新见 [`docs/issue-5070-12gb-vaspace-12x.md`](./issue-5070-12gb-vaspace-12x.md)。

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
NVMTL_FC_SPEC=0
NVMTL_ASYNC_COMMIT=1
```

| 参数 | 作用 | 实测 |
|---|---|---|
| `NVMTL_SURF_IMPORT_CACHE=1` | 缓存 IOSurface 导入 | 分配热点 414 → 5 |
| `MAX_MB=2048` | 缓存上限 2 GB | 生效（配 1 小时空闲） |
| `IDLE_MS=3600000` | 1 小时不清 | 生效 |
| `NVMTL_FC_SPEC=0` | 禁用 Vulkan SpecConstant 路径 | **必须为 `0`**（2026-12-28 实测证伪 `=1`：清缓存后会导致 macOS 26 `RenderBox` 将全部静态 App 图标画成全透明；免重启修复见 [`tools/hidpi/fix-nvmtl-icons.sh`](../tools/hidpi/fix-nvmtl-icons.sh)） |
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
- [`docs/issue-5070-12gb-vaspace-12x.md`](./issue-5070-12gb-vaspace-12x.md)

---

## 10. 2026-12-15 最终根治：16 GB BAR1 触发 Static BAR1（提速 13.0×，`[已验证]`）

### 10.1 中间排查（已证伪，永久不再折腾）
- `nvregdwords=RMInstLoc=0x01000001`（将 `GMMU PDE/PTE` 搬到一致性系统内存）：安全进桌面且确认生效，但 `3200×2000` 仍为 `46.5–54.5 ms`；同时测得纯系统内存 `MTLStorageModeShared` 同样 `50.8 ms`、`5×` 核态耗时 `sys=242.2 ms / nvcsw=0`，排除了 VRAM 页表位置本身。

### 10.2 根治配置（1 次重启生效）
通过 [`tools/display-hidpi/test-bar1-16g.sh`](../tools/hidpi/test-bar1-16g.sh) 在 `EFI/OC/config.plist` 仅改三项：
- `UEFI.Quirks.ResizeGpuBars = 14`（原 `-1`）
- `Booter.Quirks.ResizeAppleGpuBars = -1`（原 `0`，此前一直把 BAR1 压成 64 MB）
- `NVRAM.Add[7C436110-...].boot-args` 增加 `-nvrmkeepbar1`（避免 `NVRM::placeLargeBar1()` 截断回 8 GB）

### 10.3 实测核验数据
- `ioreg`：`"nvrm-bar1-firmware-mb" = 16384`、`"nvrm-bar1-mb" = 16384`、`"nvrm-rebar" = "on"`、`"VRAM,totalMB" = 12231`
- `NVRM` 启动日志：
  - `NVRM-xnu: bar1: PLACED — BAR1 16384 MB live at 0xf800000000`
  - `NVRM-xnu: gpu profile: Blackwell GB206, ..., BAR1 16384 MB of 12231 MB VRAM -> scanout static-bar1`（此前 8 GB BAR1 为 `scanout by-handle`）
- `3200×2000` Private Texture 基准（原厂 5 行 + `NVMTL_NVENCVT=1`）：
  - **修复前（8 GB BAR1 / `by-handle`）**：`alloc=24.8–29.4 ms / free=25.7–28.0 ms`（合计 **`54.1 ms`**）
  - **修复后（16 GB BAR1 / `static-bar1`）**：`alloc=2.21–2.90 ms / free=1.90–2.03 ms`（稳态 **`4.10–4.20 ms`，提速 13.0×**，略快于朋友 RTX 5060 的 `4.37 ms`）

### 10.4 叠加 5 项安全缓存最终实测（三阶段对比，`[已验证]`）
在 16 GB BAR1 生效后（`40.8 fps`），采样 `ws-bar1-16g-sample.txt` 抓到剩余 **75.3%** 帧时间堵在重复的 `nvmtl_surface_image_create → nvRmApiSurfShare`（5.4 s 重复导入 262 次 / 2,930 MB）。通过 [`tools/hidpi/tune-nvrm-conf.sh`](../tools/hidpi/tune-nvrm-conf.sh) 启用 4 项已验证 0 花屏缓存（`NVMTL_SURF_IMPORT_CACHE=1`、`NVMTL_HOST_PAGES_SHARE=1`、`NVMTL_SURF_IMPORT_CACHE_MAX_MB=2048`、`NVMTL_SURF_IMPORT_CACHE_IDLE_MS=3600000`，锁定 `NVMTL_FC_SPEC=0` 并保留 `NVMTL_NVENCVT=1`）后彻底起飞：

| 阶段 | 配置 | HiDPI 帧率 | 5.5 s 显存分配（次 / 总量） | drop / late / timeout | 主瓶颈 |
|---|---|---:|---:|---|---|
| 基线（卡顿） | 8 GB BAR1 + 原厂 conf | `10.5 fps` | 179 次 / `1,965 MB` | 0 / 0 / `+1` | 80.3% 卡在 VA 页表锁 |
| + 方案 C | 16 GB BAR1 (`static-bar1`) + 原厂 conf | `40.8 fps` | 262 次 / `2,930 MB` | 0 / 0 / `+0` | 75.3% 卡在重复 `nvRmApiSurfShare` |
| **终版（德芙级丝滑）** | **16 GB BAR1 + 5 项安全缓存 + `gpuboost=1`** | **`153.8 fps`（14.6×）** | **14 次 / `63.8 MB`（-97.8%）** | **0 / 0 / `+0`** | **无阻塞，纯 Metal 渲染（GPU 66%）** |

### 10.5 附带收尾（2026-12-15，`[已验证]`）
1. **Antigravity 前台显存风暴根治与持久化**：
   - Antigravity（Electron/Chromium）默认开启 `--enable-zero-copy --enable-gpu-memory-buffer-compositor-resources`（且禁用 `CalculateNativeWinOcclusion`），前台可见时每帧新建/销毁 `11.5 MB (0xb80000)` `IOSurface` 触发每秒 ~50 次内核 `os_map_kernel_space`（5.5 s 分配 `273 次 / 3,099 MB`，将 `1280×800 HiDPI` 拖回 `37.0 fps`）。
   - 通过自签启动器脚本 [`tools/display-hidpi/antigravity-smooth.sh`](../tools/hidpi/antigravity-smooth.sh) 生成 `~/Applications/Antigravity Smooth.app`（含 `Assets.car` 液态玻璃图标，不动本体签名且免疫自动更新），经系统 `open -a /Applications/Antigravity.app --env NVMTL_PROCESS_ENV=1 --env NVRM_EVENT_WAIT=1 --args --disable-gpu-memory-buffer-compositor-resources --disable-zero-copy` 启动后，前台 5.4 s `VRAM alloc` 降至 **`5 次 / 30.6 MB`（降 99% / 101×）**。
2. **开机早期进度条定格/不出现（选择维持现状等上游）**：
   - 反汇编 `NVRM::placeLargeBar1()` 证实 3.4.1 自动放大 BAR1 硬编码封顶 8 GB（`0x2000`, `1<<33`），必须借助 OpenCore `ResizeGpuBars=14` + `ResizeAppleGpuBars=-1` + `-nvrmkeepbar1` 维持 16 GB BAR1；期间 `IOPCIFamily` 到 `NVRMFB` 接管前的 ~5–8 s 控制台未解码属纯视觉现象。已将 16 GB 自动放大建议写入 [`docs/issue-5070-12gb-vaspace-12x.md`](./issue-5070-12gb-vaspace-12x.md) 待上游支持。
