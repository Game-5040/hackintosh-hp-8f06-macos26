# HiDPI 检测、调优与 RTX 5070 12 GB 修复工具箱

本目录包含 HP OMEN 16（`8F06` · RTX 5070 Laptop 12 GB · NullMoth 3.4.1）上解决 HiDPI 卡顿（`10.5 fps → 153.8 fps`）的完整工具：

| 文件 | 用途 | 权限 / 重启 |
|---|---|---|
| [`test-bar1-16g.sh`](test-bar1-16g.sh) | 写入/核验/回滚 **16 GB Static BAR1**（`ResizeGpuBars=14` + `ResizeAppleGpuBars=-1` + `-nvrmkeepbar1`），解决 5070 12 GB 页表慢 12.4×（`54.1 ms → 4.10 ms`）；自带双备份与 Windows 恢复指引 | `sudo` + 1 次重启 |
| [`tune-nvrm-conf.sh`](tune-nvrm-conf.sh) | 写入/回滚 `/Library/GPUBundles/nvmtl/nvrm610.conf` 5 项已验证零花屏缓存（保留原厂 5 行与 `NVMTL_NVENCVT=1`，自动禁用已知花屏项） | `sudo` + 1 次重启 |
| [`probe-hidpi.sh`](probe-hidpi.sh) | 5 秒定量采样 `WindowServer` 热点与 `NVAccel`/`NVRMFB` 帧率、显存分配、锁等待计数（输出 ≤ 40 行） | `sudo` / 免重启 |
| [`antigravity-smooth.sh`](antigravity-smooth.sh) | 构建自签启动器 `~/Applications/Antigravity Smooth.app`（含 macOS 26 `Assets.car` 图标，不动本体签名），通过 `open -a` 传入 `NVRM_EVENT_WAIT=1` 与 `--disable-gpu-memory-buffer-compositor-resources --disable-zero-copy`，消除 Electron 每帧 `11.5 MB` 显存风暴（降 99% / 101×） | 免 `sudo` / 免重启 |
| [`install-nvmtl-perf341.sh`](install-nvmtl-perf341.sh) | 部署/回滚自编 **PerfPack v3.4.1 `P2-Async`** 用户态 `NVMTLDriver`（见 `perf341/` 源码补丁与预编译件）：剔除上游 4 处导致跨窗残影的高危竞态补丁，新增 `NVRM_TSG_WS_PRIO`、`debug.nvrmfb_flip_latch=2` 守护与 `NVMTL_WS_SET_SURF_ASYNC=1`（绕过 `QuartzCore` 非 Apple Silicon 128-Pass 同步墙，访达台前调度 **`32.2 → 54.5 fps`，+69%**，零残影零闪屏）；内置 AMFI 守卫、SHA256/dlopen 校验与一键 `--stock` 还原 | `sudo` + 1 次重启 |
| [`restore-hidpi-bootargs.sh`](restore-hidpi-bootargs.sh) | 重装 NullMoth/1401 后一键恢复被清掉的 `nvfbhidpi=1 nvfbhdr=1 nvfbdsr=1` 与 16 GB BAR1 Quirks，并核验内屏 Display Override（双备份 + 读回校验 + `rollback`） | `sudo` + 1 次重启 |
| [`modes.c`](modes.c) | 枚举 CoreGraphics 暴露的所有显示模式并标出 HiDPI 项 | 免 `sudo` / 免重启 |

## 常用命令

```bash
# 1) 开启 16 GB Static BAR1（仅 12 GB+ 显卡需要，重启后可跑 bench 核验、cleanup 清理 ESP 临时备份）
sudo bash tools/hidpi/test-bar1-16g.sh apply
bash tools/hidpi/test-bar1-16g.sh bench

# 2) 应用 5 项安全缓存（保留 NVMTL_NVENCVT=1）
sudo bash tools/hidpi/tune-nvrm-conf.sh apply

# 3) 安装 Antigravity 防显存风暴启动器（免 sudo / 免重启）
bash tools/hidpi/antigravity-smooth.sh install
bash tools/hidpi/antigravity-smooth.sh status

# 4) 安装/升级 PerfPack v3.4.1 P2-Async（需已关 AMFI：amfi_get_out_of_my_way=0x1，访达台前调度 32.2 → 54.5 fps，含 NVRM_FLUSH_TIMEOUT_MS=30000 唤醒超时防护）
sudo bash tools/hidpi/install-nvmtl-perf341.sh p2-async
# 或仅放宽 S0ix 大显存唤醒超时（5000ms → 30000ms，零重编）：
# sudo bash tools/hidpi/install-nvmtl-perf341.sh wake-timeout 30000
# 回滚至官方原版 v3.4.1：
# sudo bash tools/hidpi/install-nvmtl-perf341.sh rollback --stock

# 5) 重装 NullMoth/1401 后若丢失 HiDPI，一键恢复 nvfbhidpi=1 nvfbhdr=1 nvfbdsr=1 + BAR1 + Display Override
sudo bash tools/hidpi/restore-hidpi-bootargs.sh apply

# 6) 5 秒定量采样验证流畅度
sudo bash tools/hidpi/probe-hidpi.sh run verify
```

> **重要避坑（实测淘汰/永久禁用项）**：
> - `NVMTL_IMAGE_GRACE=1`：触发上游 NullMoth v3.4.1 `nvmtl_vk.c` `pre->cb` 计数泄漏 Bug（`g_cmd_begun++` 未配对 `nvmtl_life_abandon()`），导致 `WindowServer` 死图回收队列堵死并漏光 ~8 GB VRAM，引发多窗口 `IOSurface` 导入失败变成全透明空壳/暗灰白板（`p2-async` 已默认移除并禁用）；
> - `NVMTL_IMAGE_LAYOUT_GENERAL=1`：触发桌面闪屏与更严重卡顿；
> - `NVMTL_HAZARD=1`（WindowServer）：频繁触发 `nvmtlHzRestart` 拆出额外空 Pass，实测从 `54.5 fps` 掉至 `49.6 fps`、CPU 升至 `93.7%`；
> - `NVMTL_IMAGE_POOL=1`：每次扩池触发 `nvmtl_vk_heap_zero → vkWaitForFences`，直接在 `ws_main_thread` 上同步阻塞；
> - 上游 `NullMoth-PerfPack` 的 `nvmtlSubmitAhead` 拆锁、`nvmtl_bl_slot` TLS 缓存、`NVMTL_SURF_IMG_PARK` 停放池存在并发/ABA 竞态，会引发跨窗口桌面残影，本目录 [`perf341/nvmtl-v341-perfpack.patch`](perf341/nvmtl-v341-perfpack.patch) 已全部回退至原版安全实现。

---

## `modes.c`：列出系统实际提供的显示模式（含 HiDPI）

macOS 的「显示器」列表容易误解：带「（低分辨率）」的是 1× 缩放，不带的才是 HiDPI。
这个小工具直接问 CoreGraphics 要完整模式列表，并标出 `像素宽 > 逻辑宽` 的 HiDPI 项。

```bash
clang -O2 -o modes modes.c -framework CoreGraphics -framework CoreFoundation
./modes
```

输出示例（2560×1600 面板，驱动 2.6.3 + `nvfbhidpi=1`）：

```
总模式: 36
  HiDPI 1280x800 (像素 2560x1600)
  HiDPI 1024x640 (像素 2048x1280)
  HiDPI 800x600 (像素 1600x1200)
  HiDPI 800x500 (像素 1600x1000)
HiDPI 数量: 9
```

完整排查记录见仓库根 [README.md](../../README.md) 第四节与 [docs/分辨率与HiDPI-完整记录.md](../../docs/分辨率与HiDPI-完整记录.md)。
