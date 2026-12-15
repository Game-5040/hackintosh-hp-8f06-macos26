#!/usr/bin/env bash
# probe-hidpi.sh —— HiDPI / 全屏动画 5 秒定量采样探针（只读，输出 <=40 行）
# 用法：
#   bash tools/display-hidpi/probe-hidpi.sh status      # 查当前分辨率、conf、上次采样文件
#   sudo bash tools/display-hidpi/probe-hidpi.sh run    # 5 秒采样 WindowServer + 内核计数（期间请切 2 次全屏）
set -euo pipefail

SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
ACTION="${1:-run}"
TAG="${2:-hidpi}"
OUT="/tmp/ws-${TAG}-sample.txt"

need_root() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "需要 root 采样 WindowServer：sudo bash $SELF $ACTION"
    exit 1
  fi
}

status() {
  echo "== 显示模式 =="
  system_profiler SPDisplaysDataType 2>/dev/null | grep -E 'Resolution:|UI Looks like:|Framebuffer Depth:' | sed 's/^ */  /' || true
  echo "== WindowServer / GPU =="
  ps -Ao pid,pcpu,rss,comm | awk 'NR==1 || /WindowServer$/ || /Antigravity Helper$/' | head -5
  ioreg -r -c NVAccel -d 1 -l -w0 2>/dev/null | grep -m1 '"PerformanceStatistics" =' | sed 's/^ */  /' || true
  echo "== 上次采样 =="
  if [ -f "$OUT" ]; then
    ls -lh "$OUT"
  else
    echo "  （尚无 ${OUT}）"
  fi
}

run_probe() {
  need_root
  echo ">>> [${TAG}] 准备采样 5 秒：请立刻连续切换 2 次全屏动画（或在卡顿应用内操作）..."
  python3 - "$OUT" "$TAG" <<'PY'
import subprocess, sys, time, re

out_path, tag = sys.argv[1], sys.argv[2]
disp_lines = [
    l.strip() for l in subprocess.check_output(["system_profiler", "SPDisplaysDataType"], text=True, stderr=subprocess.DEVNULL).splitlines()
    if any(k in l for k in ("Resolution:", "UI Looks like:", "Framebuffer Depth:"))
]
keys = [
    "debug.nvaccel_vm_alloc",
    "debug.nvaccel_vm_alloc_bytes",
    "debug.nvaccel_iop_flips",
    "debug.nvaccel_iop_flip_hit",
    "debug.nvaccel_iop_flip_miss",
    "debug.nvaccel_iop_src_res",
    "debug.nvaccel_iop_src_surf",
    "debug.nvaccel_iop_30bit",
    "debug.nvaccel_iop_half",
    "debug.nvaccel_iop_late",
    "debug.nvaccel_iop_async_drop",
    "debug.nvaccel_surface_gpu_marks",
    "debug.nvaccel_surface_gpu_waits",
    "debug.nvaccel_surface_gpu_timeouts",
    "debug.nvaccel_surface_gpu_wait_max_us",
    "debug.nvrmfb_flip_n",
    "debug.nvrmfb_flip_us_sum",
    "debug.nvrmfb_flip_us_max",
    "debug.nvrm_evt_posts",
    "debug.nvrm_evt_waits",
    "debug.nvrm_pageoff_coalesced",
    "debug.nvaccel_pageoff_unlocked_waits",
]

def rkeys():
    vals = subprocess.check_output(["sysctl", "-n"] + keys, text=True).splitlines()
    return dict(zip(keys, map(int, vals)))

t0 = time.monotonic()
a = rkeys()
p = subprocess.Popen(["sample", "WindowServer", "5", "-file", out_path],
                     stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
time.sleep(2.5)
gpu_line = ""
for l in subprocess.check_output(["ioreg", "-r", "-c", "NVAccel", "-d", "1", "-l", "-w0"], text=True).splitlines():
    if '"PerformanceStatistics" =' in l:
        gpu_line = l.strip()
        break
ws_cpu = ""
for l in subprocess.check_output(["ps", "-Ao", "pid,pcpu,comm"], text=True).splitlines():
    if l.strip().endswith("WindowServer"):
        ws_cpu = l.strip()
        break
_, err = p.communicate(timeout=20)
b = rkeys()
dt = max(time.monotonic() - t0, 0.1)

flips = b["debug.nvrmfb_flip_n"] - a["debug.nvrmfb_flip_n"]
fus = b["debug.nvrmfb_flip_us_sum"] - a["debug.nvrmfb_flip_us_sum"]
vm_n = b["debug.nvaccel_vm_alloc"] - a["debug.nvaccel_vm_alloc"]
vm_mb = (b["debug.nvaccel_vm_alloc_bytes"] - a["debug.nvaccel_vm_alloc_bytes"]) / (1024 * 1024)
waits = b["debug.nvrm_evt_waits"] - a["debug.nvrm_evt_waits"]
marks = b["debug.nvaccel_surface_gpu_marks"] - a["debug.nvaccel_surface_gpu_marks"]
gwaits = b["debug.nvaccel_surface_gpu_waits"] - a["debug.nvaccel_surface_gpu_waits"]
gto = b["debug.nvaccel_surface_gpu_timeouts"] - a["debug.nvaccel_surface_gpu_timeouts"]
poff = b["debug.nvrm_pageoff_coalesced"] - a["debug.nvrm_pageoff_coalesced"]
b30 = b["debug.nvaccel_iop_30bit"] - a["debug.nvaccel_iop_30bit"]
bhf = b["debug.nvaccel_iop_half"] - a["debug.nvaccel_iop_half"]
drop = b["debug.nvaccel_iop_async_drop"] - a["debug.nvaccel_iop_async_drop"]
late = b["debug.nvaccel_iop_late"] - a["debug.nvaccel_iop_late"]
fhit = b["debug.nvaccel_iop_flip_hit"] - a["debug.nvaccel_iop_flip_hit"]
fmis = b["debug.nvaccel_iop_flip_miss"] - a["debug.nvaccel_iop_flip_miss"]
sres = b["debug.nvaccel_iop_src_res"] - a["debug.nvaccel_iop_src_res"]
ssrf = b["debug.nvaccel_iop_src_surf"] - a["debug.nvaccel_iop_src_surf"]

print(f"=== [{tag}] 采样完成 ({dt:.1f}s) | {ws_cpu} ===")
print(f"Display: {' | '.join(disp_lines)}")
print(f"GPU: {gpu_line[:130]}")
print(f"Flips: {flips} ({flips/dt:.1f}/s) | avg={fus/flips if flips else 0:.0f}us max={b['debug.nvrmfb_flip_us_max']}us | hit={fhit} miss={fmis} src_res={sres} src_surf={ssrf} drop={drop} late={late} 30b={b30}")
print(f"VRAM alloc: {vm_n} ({vm_n/dt:.1f}/s, {vm_mb:.1f} MB) | marks={marks} ({marks/max(flips,1):.1f}/flip) | pageoff={poff}")
print(f"Waits: evt_waits={waits} ({waits/max(flips,1):.1f}/flip) | surf_gpu_waits={gwaits} timeouts=+{gto} max={b['debug.nvaccel_surface_gpu_wait_max_us']}us")

if p.returncode != 0:
    print(f"sample 失败: {err.strip()}")
    sys.exit(0)

txt = open(out_path, errors="ignore").read()
m = re.search(r"Sort by top of stack.*?\n(.*?)\n\n", txt, re.S)
print("=== WindowServer 非空闲栈顶 Top 8 ===")
if m:
    skip = ("mach_msg2_trap", "__psynch_cvwait", "kevent", "__workq_kernreturn", "start_wqthread", "semaphore_wait_trap")
    shown = 0
    for line in m.group(1).splitlines():
        if not line.strip() or any(s in line for s in skip):
            continue
        print(" ", line.strip()[:120])
        shown += 1
        if shown >= 8:
            break

m2 = re.search(r"Total number in stack.*?\n(.*?)\n\n", txt, re.S)
print("=== WindowServer NVMTL/NVK/CGX 调用栈 Top 10 ===")
if m2:
    shown = 0
    for line in m2.group(1).splitlines():
        if any(k in line for k in ("NVMTLDriver", "libvulkan_nouveau", "nvmtl", "nvk", "nvrm", "IOSurface", "Lanczos", "Compositor", "CGXUpdate", "FlattenNode", "Render")):
            print(" ", line.strip()[:120])
            shown += 1
            if shown >= 10:
                break
print(f"完整样本已保存: {out_path}")
PY
}

case "$ACTION" in
  status) status ;;
  run)    run_probe ;;
  *) echo "用法: bash $SELF status | sudo bash $SELF run"; exit 1 ;;
esac
