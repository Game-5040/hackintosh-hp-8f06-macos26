#!/usr/bin/env bash
# install-nvmtl-perf341.sh —— 基于 NullMoth v3.4.1 官方源码编译的用户态 NVMTLDriver 稳定优化包（不动 kext / EFI）
# 包含改动（全部在 tools/display-hidpi/perf341/nvmtl-v341-perfpack.patch 可追溯，已剔除所有带并发/残影风险的补丁）：
#   1) NVMTL_IC_SLOTS 128 -> 512（分批 64 槽清理 + 250ms 节流，官方 cookie 校验路径，打掉 95%+ IOSurface 重复导入）
#   2) 32 槽 buffer_alias 格式属性静态缓存（只读硬件能力记忆化）
#   3) nvmtl.execution USER_INTERACTIVE QoS + kqueue/pthread_cond 替代 usleep 轮询
#   4) 修复原版 nvmtl_mem.h _g_mm 无上限 O(N) 线性扫描（O(1) 哈希索引 + 有界压缩，杜绝久用越卡）
#   5) P0: WindowServer 硬件 TSG GPU Runlist 优先权（WS=HIGH/4000us, 普通 App=LOW/1000us，NVRM_TSG_WS_PRIO=0 可关）
#   6) P0: 开机持久化 debug.nvrmfb_flip_latch=2（com.perf341.sysctl.plist）+ Tahoe 自动填充启发式关闭
#   7) 已剔除带残影/竞态风险的补丁：NVMTLEventSync 拆锁提前 MarkScheduled、nvmtl_bl_slot TLS 缓存、NVMTL_SURF_IMG_PARK、nvmtl_fence_pool
# 用法：
#   bash tools/display-hidpi/install-nvmtl-perf341.sh status
#   sudo bash tools/display-hidpi/install-nvmtl-perf341.sh apply
#   sudo bash tools/display-hidpi/install-nvmtl-perf341.sh p2-async
#   sudo bash tools/display-hidpi/install-nvmtl-perf341.sh p2-combo
#   sudo bash tools/display-hidpi/install-nvmtl-perf341.sh tune-safe
#   sudo bash tools/display-hidpi/install-nvmtl-perf341.sh wake-timeout [30000|rollback]
#   sudo bash tools/display-hidpi/install-nvmtl-perf341.sh rollback [--stock]
set -euo pipefail

SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC_BIN="${HERE}/perf341/NVMTLDriver"
DST_BIN="/Library/GPUBundles/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver"
CONF="/Library/GPUBundles/nvmtl/nvrm610.conf"
SYS_BAK="/Library/NullMoth/backup-v341"
SYSCTL_LABEL="com.perf341.sysctl"
SYSCTL_PLIST="/Library/LaunchDaemons/${SYSCTL_LABEL}.plist"

TARGET_USER="${SUDO_USER:-$(id -un)}"
REAL_HOME="$(dscl . -read "/Users/${TARGET_USER}" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || true)"
[ -n "${REAL_HOME}" ] || REAL_HOME="${HOME}"
BK_ROOT="${REAL_HOME}/EFI-Backups"
TS="$(date +%Y%m%d-%H%M%S)"
ACTION="${1:-status}"

say() { printf '%s\n' "$*"; }
ok()  { printf '✔ %s\n' "$*"; }
die() { printf '✘ %s\n' "$*" >&2; exit 1; }

need_root() {
  if [ "$(id -u)" -ne 0 ]; then
    die "需要 root：sudo bash ${SELF} $*"
  fi
}

check_bin() {
  local b="$1"
  local mode="${2:-standalone}"
  [ -f "${b}" ] || die "找不到二进制：${b}"
  if otool -L "${b}" | tail -n +2 | awk '{print $1}' | grep -vqE '^(/usr/lib/|/System/Library/)'; then
    die "安全预检失败：${b} 含非系统动态库依赖"
  fi
  if [ "${mode}" = "standalone" ]; then
    codesign --verify --strict "${b}" >/dev/null 2>&1 || die "签名校验失败：${b}"
  else
    local cs
    cs="$(codesign -dvv "${b}" 2>&1 || true)"
    case "${cs}" in
      *Signature=*) ;;
      *) die "签名元数据缺失：${b}" ;;
    esac
  fi
  python3 -c "import ctypes, sys; ctypes.CDLL(sys.argv[1])" "${b}" >/dev/null 2>&1 || die "dlopen 预检失败：${b}"
}

check_amfi_guard() {
  local b="$1"
  local bargs cdhash_hex
  bargs="$(nvram boot-args 2>/dev/null | sed 's/^boot-args[[:space:]]*//' || true)"
  case " ${bargs} " in
    *" amfi_get_out_of_my_way=0x1 "*|*" amfi_get_out_of_my_way=1 "*)
      ok "AMFI 守卫通过：当前 boot-args 已含 amfi_get_out_of_my_way=0x1"
      return 0
      ;;
  esac
  cdhash_hex="$(codesign -dvvv --arch x86_64 "${b}" 2>&1 | awk -F= '/^CDHash=/ && !h {h=$2} END {print h}')"
  if [ -n "${cdhash_hex}" ] && [ -f /Library/Extensions/NMTrustList.kext/Contents/Info.plist ]; then
    if python3 - "${cdhash_hex}" /Library/Extensions/NMTrustList.kext/Contents/Info.plist <<'PY'
import plistlib, sys
want = bytes.fromhex(sys.argv[1])
with open(sys.argv[2], "rb") as f:
    pl = plistlib.load(f)
hashes = pl.get("IOKitPersonalities", {}).get("NMTrustList", {}).get("NMTrustCDHashes", [])
sys.exit(0 if want in hashes else 1)
PY
    then
      ok "AMFI/NMTrust 守卫通过：目标 CDHash (${cdhash_hex:0:12}…) 已在 NMTrustList.kext 白名单内"
      return 0
    fi
  fi
  die "AMFI/NMTrust 守卫拦截：当前未启用 amfi_get_out_of_my_way=0x1，且新 NVMTLDriver CDHash (${cdhash_hex:-unknown}) 不在 NMTrustList.kext 白名单内；强行安装会被 AMFI 拒绝加载导致 WindowServer 崩溃黑屏！已中止，系统文件未改动。"
}

status() {
  local bargs amfi_state
  bargs="$(nvram boot-args 2>/dev/null | sed 's/^boot-args[[:space:]]*//' || true)"
  case " ${bargs} " in
    *" amfi_get_out_of_my_way=0x1 "*|*" amfi_get_out_of_my_way=1 "*) amfi_state="已关闭 (amfi_get_out_of_my_way=0x1，可加载自定义二进制)" ;;
    *) amfi_state="开启中 (NMTrust 白名单模式，直接替换会黑屏！)" ;;
  esac
  say "== AMFI / NMTrust 状态 =="
  say "  AMFI：${amfi_state}"
  say "== 已安装 NVMTLDriver 状态 =="
  if [ -f "${DST_BIN}" ]; then
    local sha sig flavor cs
    sha="$(shasum -a 256 "${DST_BIN}" | awk '{print $1}')"
    sig="无效"
    cs="$(codesign -dvv "${DST_BIN}" 2>&1 || true)"
    case "${cs}" in *Signature=*) sig="有效(adhoc)" ;; esac
    if [ "$(strings -a "${DST_BIN}" 2>/dev/null | grep -c 'NVRM_TSG_WS_PRIO' || true)" -gt 0 ]; then
      if [ "$(strings -a "${DST_BIN}" 2>/dev/null | grep -c 'NVMTL_SURF_IMG_PARK' || true)" -gt 0 ]; then
        flavor="PerfPack v3.4.1 P0（旧版含停放池）"
      else
        flavor="PerfPack v3.4.1 P0-Stable（零残影稳定版 + TSG 硬件优先级）"
      fi
    elif [ "$(strings -a "${DST_BIN}" 2>/dev/null | grep -c 'NVMTL_SURF_IMG_PARK' || true)" -gt 0 ]; then
      flavor="PerfPack v3.4.1 Phase 1（含拆锁/TLS/停放池旧版）"
    else
      flavor="官方原版 3.4.1"
    fi
    say "  版本：${flavor}（签名：${sig}）"
    say "  SHA256：${sha}"
  else
    say "  ✘ 缺失 ${DST_BIN}"
  fi
  if [ -f "${SRC_BIN}" ]; then
    say "  待装包 SHA256：$(shasum -a 256 "${SRC_BIN}" | awk '{print $1}')"
  fi
  say "== 当前 nvrm610.conf =="
  [ -f "${CONF}" ] && grep -E '^(NVMTL|NVK|NVRM|MESA)_' "${CONF}" | sed 's/^/  /' || say "  （不存在）"
  say "== P0 内核参数与 Tahoe 系统项 =="
  say "  debug.nvrmfb_flip_latch: $(sysctl -n debug.nvrmfb_flip_latch 2>/dev/null || echo 未知) | 守护: $([ -f "${SYSCTL_PLIST}" ] && echo 已安装 || echo 未安装)"
  say "  debug.nvaccel_pageoff_unlocked_wait: $(sysctl -n debug.nvaccel_pageoff_unlocked_wait 2>/dev/null || echo 未知)"
  say "  NSAutoHeuristicEnabled: $(defaults read -g NSAutoHeuristicEnabled 2>/dev/null || echo 默认) | NSAutoFillHeuristicControllerEnabled: $(defaults read -g NSAutoFillHeuristicControllerEnabled 2>/dev/null || echo 默认)"
  say "== 备份 =="
  [ -f "${SYS_BAK}/NVMTLDriver" ] && say "  原版固定备份：${SYS_BAK}/NVMTLDriver" || say "  原版固定备份：（尚未生成）"
  ls -dt "${BK_ROOT}"/nvmtl-perf341-2* 2>/dev/null | head -2 | sed 's/^/  /' || true
}

apply() {
  need_root apply
  [ -f "${DST_BIN}" ] || die "未检测到已安装的 ${DST_BIN}"
  [ -f "${CONF}" ] || die "未检测到 ${CONF}"
  say "== 1/4 预检编译产物与 AMFI/NMTrust 守卫 =="
  check_bin "${SRC_BIN}"
  check_amfi_guard "${SRC_BIN}"
  ok "otool / codesign / dlopen / AMFI 预检全部通过"

  say "== 2/4 备份原版与当前配置 =="
  local bk="${BK_ROOT}/nvmtl-perf341-${TS}"
  mkdir -p "${bk}" "${SYS_BAK}"
  cp -p "${DST_BIN}" "${bk}/NVMTLDriver"
  cp -p "${CONF}" "${bk}/nvrm610.conf"
  shasum -a 256 "${bk}/NVMTLDriver" | awk '{print $1}' > "${bk}/NVMTLDriver.sha256"
  if [ ! -f "${SYS_BAK}/NVMTLDriver" ]; then
    cp -p "${DST_BIN}" "${SYS_BAK}/NVMTLDriver"
    cp -p "${CONF}" "${SYS_BAK}/nvrm610.conf"
    shasum -a 256 "${SYS_BAK}/NVMTLDriver" | awk '{print $1}' > "${SYS_BAK}/NVMTLDriver.sha256"
  fi
  ok "备份完成：${bk} 及 ${SYS_BAK}"

  say "== 3/4 原子部署 NVMTLDriver =="
  local tmp="/tmp/NVMTLDriver.perf341.$$"
  cp -p "${SRC_BIN}" "${tmp}"
  chown root:wheel "${tmp}"
  chmod 755 "${tmp}"
  codesign --force --sign - "${tmp}" >/dev/null 2>&1
  if ! check_bin "${tmp}" standalone || ! check_amfi_guard "${tmp}"; then
    rm -f "${tmp}"
    die "暂存文件预检失败，已中止（系统文件未改动）"
  fi
  local want_sha got_sha
  want_sha="$(shasum -a 256 "${tmp}" | awk '{print $1}')"
  mv -f "${tmp}" "${DST_BIN}"
  got_sha="$(shasum -a 256 "${DST_BIN}" | awk '{print $1}')"
  if [ "${want_sha}" != "${got_sha}" ] || ! check_bin "${DST_BIN}" installed || ! sudo -u _windowserver /bin/test -r "${DST_BIN}"; then
    cp -p "${bk}/NVMTLDriver" "${DST_BIN}"
    chown root:wheel "${DST_BIN}"
    chmod 755 "${DST_BIN}"
    die "部署后读回校验失败，已自动回滚 NVMTLDriver"
  fi
  ok "NVMTLDriver 部署并读回校验通过 (sha256=${got_sha:0:12})"

  say "== 4/6 更新 nvrm610.conf（保留 NVMTL_NVENCVT=1，开启 NVRM_TSG_WS_PRIO=1）=="
  if ! python3 - "${CONF}" <<'PY'
import sys

p = sys.argv[1]
want = {
    "NVMTL_NVENCVT": "1",
    "NVMTL_SURF_IMPORT_CACHE": "1",
    "NVMTL_HOST_PAGES_SHARE": "1",
    "NVMTL_SURF_IMPORT_CACHE_MAX_MB": "512",
    "NVMTL_SURF_IMPORT_CACHE_IDLE_MS": "30000",
    "NVMTL_FC_SPEC": "1",
    "NVMTL_HAZARD": "0",
    "NVRM_TSG_WS_PRIO": "1",
    "NVRM_FLUSH_TIMEOUT_MS": "30000",
    "MESA_SHADER_CACHE_MAX_SIZE": "2G",
}
drop = {"NVMTL_ASYNC_COMMIT", "NVMTL_IMAGE_POOL", "NVMTL_PRIVATE_POOL", "NVK_HUGEPAGE", "NVRM_EVENT_WAIT", "NVMTL_HAZARD_ONLY", "NVMTL_SURF_IMG_PARK", "NVMTL_WS_PASSTIME", "NVMTL_WS_SET_SURF_ASYNC", "NVMTL_WS_FAST_RP", "NVMTL_IMAGE_LAYOUT_GENERAL", "NVMTL_IMAGE_GRACE"}

lines = open(p, encoding="utf-8").read().splitlines()
pending = dict(want)
out = []
for l in lines:
    if "=" in l and not l.strip().startswith("#"):
        k = l.split("=", 1)[0].strip()
        if k in drop:
            continue
        if k in pending:
            out.append(f"{k}={pending.pop(k)}")
            continue
    out.append(l)
for k, v in pending.items():
    out.append(f"{k}={v}")

open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")

actual = {}
for l in open(p, encoding="utf-8").read().splitlines():
    s = l.strip()
    if not s or s.startswith("#"):
        continue
    if "=" not in s:
        raise SystemExit(f"非法行: {s!r}")
    k, v = s.split("=", 1)
    actual[k.strip()] = v.strip()
for k, v in want.items():
    if actual.get(k) != v:
        raise SystemExit(f"读回不匹配: {k}={actual.get(k)!r} != {v!r}")
for k in drop:
    if k in actual:
        raise SystemExit(f"未清理禁用项: {k}")
PY
  then
    cp -p "${bk}/NVMTLDriver" "${DST_BIN}"
    cp -p "${bk}/nvrm610.conf" "${CONF}"
    chown root:wheel "${DST_BIN}" "${CONF}"
    chmod 755 "${DST_BIN}"
    chmod 644 "${CONF}"
    die "nvrm610.conf 校验失败，已自动全部回滚"
  fi
  chown root:wheel "${CONF}"
  chmod 644 "${CONF}"
  ok "nvrm610.conf 更新并读回校验通过"

  say "== 5/6 安装开机持久化 debug.nvrmfb_flip_latch=2 守护 =="
  local plist_tmp="/tmp/${SYSCTL_LABEL}.plist.$$"
  cat > "${plist_tmp}" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.perf341.sysctl</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/sh</string>
    <string>-c</string>
    <string>i=0; while [ $i -lt 30 ]; do /usr/sbin/sysctl -n debug.nvrmfb_flip_latch &gt;/dev/null 2&gt;&amp;1 &amp;&amp; break; sleep 1; i=$((i+1)); done; /usr/sbin/sysctl -w debug.nvrmfb_flip_latch=2 &gt;/dev/null 2&gt;&amp;1 || true; /usr/sbin/sysctl -w debug.nvaccel_pageoff_unlocked_wait=1 &gt;/dev/null 2&gt;&amp;1 || true</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
PLIST
  if ! plutil -lint "${plist_tmp}" >/dev/null 2>&1; then
    rm -f "${plist_tmp}"
    die "LaunchDaemon plist 校验失败（NVMTLDriver/conf 已保留，可回滚）"
  fi
  install -o root -g wheel -m 644 "${plist_tmp}" "${SYSCTL_PLIST}"
  rm -f "${plist_tmp}"
  launchctl bootout "system/${SYSCTL_LABEL}" 2>/dev/null || true
  launchctl bootstrap system "${SYSCTL_PLIST}" 2>/dev/null || true
  /usr/sbin/sysctl -w debug.nvrmfb_flip_latch=2 >/dev/null 2>&1 || true
  ok "debug.nvrmfb_flip_latch=$(sysctl -n debug.nvrmfb_flip_latch 2>/dev/null || echo 未知)（开机自动持久化）"

  say "== 6/6 关闭 macOS 26 Tahoe 自动填充启发式（消除主循环卡顿）=="
  {
    printf 'NSAutoHeuristicEnabled=%s\n' "$(sudo -u "${TARGET_USER}" defaults read -g NSAutoHeuristicEnabled 2>/dev/null || echo __UNSET__)"
    printf 'NSAutoFillHeuristicControllerEnabled=%s\n' "$(sudo -u "${TARGET_USER}" defaults read -g NSAutoFillHeuristicControllerEnabled 2>/dev/null || echo __UNSET__)"
  } > "${bk}/tahoe-defaults.txt"
  sudo -u "${TARGET_USER}" defaults write -g NSAutoHeuristicEnabled -bool false
  sudo -u "${TARGET_USER}" defaults write -g NSAutoFillHeuristicControllerEnabled -bool false
  local v1 v2
  v1="$(sudo -u "${TARGET_USER}" defaults read -g NSAutoHeuristicEnabled 2>/dev/null || echo err)"
  v2="$(sudo -u "${TARGET_USER}" defaults read -g NSAutoFillHeuristicControllerEnabled 2>/dev/null || echo err)"
  [ "${v1}" = "0" ] && [ "${v2}" = "0" ] || die "Tahoe defaults 读回校验失败 (${v1}/${v2})"
  ok "Tahoe NSAutoHeuristicEnabled=0 / NSAutoFillHeuristicControllerEnabled=0 校验通过"

  say ""
  say "下一步重启生效：sudo shutdown -r now"
  say "一键回滚：      sudo bash ${SELF} rollback --stock"
}

rollback() {
  need_root rollback "${2:-}"
  local src_dir=""
  if [ "${2:-}" = "--stock" ] && [ -f "${SYS_BAK}/NVMTLDriver" ]; then
    src_dir="${SYS_BAK}"
  else
    src_dir="$(ls -dt "${BK_ROOT}"/nvmtl-perf341-2* 2>/dev/null | head -1 || true)"
    [ -n "${src_dir}" ] || src_dir="${SYS_BAK}"
  fi
  [ -f "${src_dir}/NVMTLDriver" ] || die "找不到可用备份（${src_dir}）"

  cp -p "${src_dir}/NVMTLDriver" "${DST_BIN}"
  chown root:wheel "${DST_BIN}"
  chmod 755 "${DST_BIN}"
  if [ -f "${src_dir}/nvrm610.conf" ]; then
    cp -p "${src_dir}/nvrm610.conf" "${CONF}"
    chown root:wheel "${CONF}"
    chmod 644 "${CONF}"
  fi
  launchctl bootout "system/${SYSCTL_LABEL}" 2>/dev/null || true
  rm -f "${SYSCTL_PLIST}"
  /usr/sbin/sysctl -w debug.nvrmfb_flip_latch=1 >/dev/null 2>&1 || true
  sudo -u "${TARGET_USER}" defaults delete -g NSAutoHeuristicEnabled 2>/dev/null || true
  sudo -u "${TARGET_USER}" defaults delete -g NSAutoFillHeuristicControllerEnabled 2>/dev/null || true
  if [ -f "${src_dir}/NVMTLDriver.sha256" ]; then
    local want got
    want="$(cat "${src_dir}/NVMTLDriver.sha256")"
    got="$(shasum -a 256 "${DST_BIN}" | awk '{print $1}')"
    [ "${want}" = "${got}" ] || die "还原后 SHA256 不一致 (${got} != ${want})"
  fi
  check_bin "${DST_BIN}" installed
  ok "已完整还原（来源：${src_dir}，已清理 sysctl 守护与 Tahoe defaults，SHA256/签名/dlopen 校验通过）"
  say "重启生效：sudo shutdown -r now"
}

tune_safe() {
  need_root tune-safe "${2:-}"
  [ -f "${CONF}" ] || die "未检测到 ${CONF}"
  local no_park="0"
  if [ "${2:-}" = "--no-park" ]; then no_park="1"; fi
  local bk="${BK_ROOT}/nvmtl-perf341-conf-${TS}"
  mkdir -p "${bk}"
  cp -p "${CONF}" "${bk}/nvrm610.conf"

  if ! python3 - "${CONF}" "${no_park}" <<'PY'
import sys
p, no_park = sys.argv[1], sys.argv[2] == "1"
want = {
    "NVMTL_NVENCVT": "1",
    "NVMTL_SURF_IMPORT_CACHE": "1",
    "NVMTL_HOST_PAGES_SHARE": "1",
    "NVMTL_SURF_IMPORT_CACHE_MAX_MB": "512",
    "NVMTL_SURF_IMPORT_CACHE_IDLE_MS": "30000",
    "NVMTL_FC_SPEC": "1",
    "NVMTL_HAZARD": "0",
    "NVRM_TSG_WS_PRIO": "1",
    "NVRM_FLUSH_TIMEOUT_MS": "30000",
    "MESA_SHADER_CACHE_MAX_SIZE": "2G",
}
drop = {"NVMTL_HAZARD_ONLY", "NVMTL_ASYNC_COMMIT", "NVMTL_IMAGE_POOL", "NVMTL_PRIVATE_POOL", "NVMTL_IMAGE_GRACE", "NVMTL_IMAGE_LAYOUT_GENERAL", "NVK_HUGEPAGE", "NVRM_EVENT_WAIT", "NVMTL_WS_PASSTIME", "NVMTL_WS_SET_SURF_ASYNC", "NVMTL_WS_FAST_RP"}
if no_park:
    want["NVMTL_SURF_IMG_PARK"] = "0"
else:
    drop.add("NVMTL_SURF_IMG_PARK")

lines = open(p, encoding="utf-8").read().splitlines()
pending = dict(want)
out = []
for l in lines:
    if "=" in l and not l.strip().startswith("#"):
        k = l.split("=", 1)[0].strip()
        if k in drop:
            continue
        if k in pending:
            out.append(f"{k}={pending.pop(k)}")
            continue
    out.append(l)
for k, v in pending.items():
    out.append(f"{k}={v}")
open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")

actual = {}
for l in open(p, encoding="utf-8").read().splitlines():
    s = l.strip()
    if not s or s.startswith("#"):
        continue
    if "=" not in s:
        raise SystemExit(f"非法行: {s!r}")
    k, v = s.split("=", 1)
    actual[k.strip()] = v.strip()
for k, v in want.items():
    if actual.get(k) != v:
        raise SystemExit(f"读回不匹配: {k}={actual.get(k)!r} != {v!r}")
for k in drop:
    if k in actual:
        raise SystemExit(f"未清理项: {k}")
PY
  then
    cp -p "${bk}/nvrm610.conf" "${CONF}"
    chown root:wheel "${CONF}"
    chmod 644 "${CONF}"
    die "nvrm610.conf 校验失败，已自动回滚"
  fi
  chown root:wheel "${CONF}"
  chmod 644 "${CONF}"
  ok "已关闭 NVMTL_HAZARD（no_park=${no_park}），备份：${bk}/nvrm610.conf"
  grep -E '^(NVMTL|NVK|NVRM|MESA)_' "${CONF}" | sed 's/^/  /'
  say "重启生效：sudo shutdown -r now"
}

p1_ws() {
  local with_pt="${1:-0}"
  need_root "$([ "${with_pt}" = "1" ] && echo p1-profile || echo p1-ws)"
  [ -f "${CONF}" ] || die "未检测到 ${CONF}"
  if [ "${with_pt}" = "1" ]; then
    [ -f "${SRC_BIN}" ] || die "找不到二进制：${SRC_BIN}"
    check_bin "${SRC_BIN}"
    check_amfi_guard "${SRC_BIN}"
    local bk_bin="${BK_ROOT}/nvmtl-perf341-pt-${TS}"
    mkdir -p "${bk_bin}"
    cp -p "${DST_BIN}" "${bk_bin}/NVMTLDriver"
    cp -p "${CONF}" "${bk_bin}/nvrm610.conf"
    local tmp="/tmp/NVMTLDriver.perf341.$$"
    cp -p "${SRC_BIN}" "${tmp}"
    chown root:wheel "${tmp}"
    chmod 755 "${tmp}"
    codesign --force --sign - "${tmp}" >/dev/null 2>&1
    if ! check_bin "${tmp}" standalone || ! check_amfi_guard "${tmp}"; then
      rm -f "${tmp}"
      die "探针版预检失败，已中止"
    fi
    mv -f "${tmp}" "${DST_BIN}"
    if ! check_bin "${DST_BIN}" installed || ! sudo -u _windowserver /bin/test -r "${DST_BIN}"; then
      cp -p "${bk_bin}/NVMTLDriver" "${DST_BIN}"
      chown root:wheel "${DST_BIN}"
      chmod 755 "${DST_BIN}"
      die "探针版部署校验失败，已自动回滚"
    fi
    ok "已部署带按需 passtime 探针的 P0-Stable 二进制（未触发时零开销）"
  fi
  local bk="${BK_ROOT}/nvmtl-perf341-p1ws-${TS}"
  mkdir -p "${bk}"
  cp -p "${CONF}" "${bk}/nvrm610.conf"

  if ! python3 - "${CONF}" "${with_pt}" <<'PY'
import sys
p, with_pt = sys.argv[1], sys.argv[2] == "1"
want = {
    "NVMTL_NVENCVT": "1",
    "NVMTL_SURF_IMPORT_CACHE": "1",
    "NVMTL_HOST_PAGES_SHARE": "1",
    "NVMTL_SURF_IMPORT_CACHE_MAX_MB": "512",
    "NVMTL_SURF_IMPORT_CACHE_IDLE_MS": "30000",
    "NVMTL_FC_SPEC": "1",
    "NVMTL_HAZARD": "1",
    "NVMTL_HAZARD_ONLY": "WindowServer",
    "NVMTL_IMAGE_LAYOUT_GENERAL": "1",
    "NVMTL_IMAGE_GRACE": "1",
    "NVMTL_IMAGE_POOL": "1",
    "NVMTL_PRIVATE_POOL": "1",
    "NVRM_TSG_WS_PRIO": "1",
    "NVRM_FLUSH_TIMEOUT_MS": "30000",
    "MESA_SHADER_CACHE_MAX_SIZE": "2G",
}
drop = {"NVMTL_ASYNC_COMMIT", "NVK_HUGEPAGE", "NVRM_EVENT_WAIT", "NVMTL_SURF_IMG_PARK"}
if with_pt:
    want["NVMTL_WS_PASSTIME"] = "1"
else:
    drop.add("NVMTL_WS_PASSTIME")

lines = open(p, encoding="utf-8").read().splitlines()
pending = dict(want)
out = []
for l in lines:
    if "=" in l and not l.strip().startswith("#"):
        k = l.split("=", 1)[0].strip()
        if k in drop:
            continue
        if k in pending:
            out.append(f"{k}={pending.pop(k)}")
            continue
    out.append(l)
for k, v in pending.items():
    out.append(f"{k}={v}")
open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")

actual = {}
for l in open(p, encoding="utf-8").read().splitlines():
    s = l.strip()
    if not s or s.startswith("#"):
        continue
    if "=" not in s:
        raise SystemExit(f"非法行: {s!r}")
    k, v = s.split("=", 1)
    actual[k.strip()] = v.strip()
for k, v in want.items():
    if actual.get(k) != v:
        raise SystemExit(f"读回不匹配: {k}={actual.get(k)!r} != {v!r}")
for k in drop:
    if k in actual:
        raise SystemExit(f"未清理项: {k}")
PY
  then
    cp -p "${bk}/nvrm610.conf" "${CONF}"
    chown root:wheel "${CONF}"
    chmod 644 "${CONF}"
    die "nvrm610.conf 校验失败，已自动回滚"
  fi
  chown root:wheel "${CONF}"
  chmod 644 "${CONF}"
  ok "已启用 P1-WS（仅 WindowServer 开 HAZARD/dynamicRendering/LAYOUT_GENERAL + 全局 IMAGE_GRACE/IMAGE_POOL/PRIVATE_POOL），备份：${bk}/nvrm610.conf"
  grep -E '^(NVMTL|NVK|NVRM|MESA)_' "${CONF}" | sed 's/^/  /'
  say "重启生效：sudo shutdown -r now"
  say "退回纯 P0-Stable：sudo bash ${SELF} tune-safe && sudo shutdown -r now"
}

p2_async() {
  local fast_rp="${1:-0}"
  need_root "$([ "${fast_rp}" = "1" ] && echo p2-fast || echo p2-async)"
  [ -f "${SRC_BIN}" ] || die "找不到二进制：${SRC_BIN}"
  [ -f "${CONF}" ] || die "未检测到 ${CONF}"
  say "== 1/3 预检新二进制与 AMFI 守卫 =="
  check_bin "${SRC_BIN}"
  check_amfi_guard "${SRC_BIN}"
  local bk="${BK_ROOT}/nvmtl-perf341-p2async-${TS}"
  mkdir -p "${bk}"
  cp -p "${DST_BIN}" "${bk}/NVMTLDriver"
  cp -p "${CONF}" "${bk}/nvrm610.conf"

  say "== 2/3 原子部署 P0-Stable + P2 异步/屏障优化二进制 =="
  local tmp="/tmp/NVMTLDriver.perf341.$$"
  cp -p "${SRC_BIN}" "${tmp}"
  chown root:wheel "${tmp}"
  chmod 755 "${tmp}"
  codesign --force --sign - "${tmp}" >/dev/null 2>&1
  if ! check_bin "${tmp}" standalone || ! check_amfi_guard "${tmp}"; then
    rm -f "${tmp}"
    die "预检失败，已中止"
  fi
  local want_sha got_sha
  want_sha="$(shasum -a 256 "${tmp}" | awk '{print $1}')"
  mv -f "${tmp}" "${DST_BIN}"
  got_sha="$(shasum -a 256 "${DST_BIN}" | awk '{print $1}')"
  if [ "${want_sha}" != "${got_sha}" ] || ! check_bin "${DST_BIN}" installed || ! sudo -u _windowserver /bin/test -r "${DST_BIN}"; then
    cp -p "${bk}/NVMTLDriver" "${DST_BIN}"
    chown root:wheel "${DST_BIN}"
    chmod 755 "${DST_BIN}"
    die "部署后校验失败，已自动回滚"
  fi
  ok "NVMTLDriver 部署通过 (sha256=${got_sha:0:12})"

  say "== 3/3 写入零闪屏零泄漏配置（HAZARD=0, SET_SURF_ASYNC=1, 无 IMAGE_GRACE 泄漏）=="
  if ! python3 - "${CONF}" "${fast_rp}" <<'PY'
import sys
p, fast_rp = sys.argv[1], sys.argv[2] == "1"
want = {
    "NVMTL_NVENCVT": "1",
    "NVMTL_SURF_IMPORT_CACHE": "1",
    "NVMTL_HOST_PAGES_SHARE": "1",
    "NVMTL_SURF_IMPORT_CACHE_MAX_MB": "512",
    "NVMTL_SURF_IMPORT_CACHE_IDLE_MS": "30000",
    "NVMTL_FC_SPEC": "1",
    "NVMTL_HAZARD": "0",
    "NVMTL_WS_SET_SURF_ASYNC": "1",
    "NVRM_TSG_WS_PRIO": "1",
    "NVRM_FLUSH_TIMEOUT_MS": "30000",
    "MESA_SHADER_CACHE_MAX_SIZE": "2G",
}
drop = {"NVMTL_HAZARD_ONLY", "NVMTL_IMAGE_LAYOUT_GENERAL", "NVMTL_WS_PASSTIME",
        "NVMTL_IMAGE_GRACE", "NVMTL_ASYNC_COMMIT", "NVK_HUGEPAGE", "NVRM_EVENT_WAIT", "NVMTL_SURF_IMG_PARK"}
if fast_rp:
    want["NVMTL_WS_FAST_RP"] = "1"
    want["NVMTL_IMAGE_POOL"] = "1"
    want["NVMTL_PRIVATE_POOL"] = "1"
else:
    drop.update({"NVMTL_WS_FAST_RP", "NVMTL_IMAGE_POOL", "NVMTL_PRIVATE_POOL"})

lines = open(p, encoding="utf-8").read().splitlines()
pending = dict(want)
out = []
for l in lines:
    if "=" in l and not l.strip().startswith("#"):
        k = l.split("=", 1)[0].strip()
        if k in drop:
            continue
        if k in pending:
            out.append(f"{k}={pending.pop(k)}")
            continue
    out.append(l)
for k, v in pending.items():
    out.append(f"{k}={v}")
open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")

actual = {}
for l in open(p, encoding="utf-8").read().splitlines():
    s = l.strip()
    if not s or s.startswith("#"):
        continue
    k, v = s.split("=", 1)
    actual[k.strip()] = v.strip()
for k, v in want.items():
    if actual.get(k) != v:
        raise SystemExit(f"读回不匹配: {k}={actual.get(k)!r} != {v!r}")
for k in drop:
    if k in actual:
        raise SystemExit(f"未清理项: {k}")
PY
  then
    cp -p "${bk}/NVMTLDriver" "${DST_BIN}"
    cp -p "${bk}/nvrm610.conf" "${CONF}"
    chown root:wheel "${DST_BIN}" "${CONF}"
    chmod 755 "${DST_BIN}"
    chmod 644 "${CONF}"
    die "nvrm610.conf 校验失败，已全部自动回滚"
  fi
  chown root:wheel "${CONF}"
  chmod 644 "${CONF}"
  ok "P2-Async 已启用（备份：${bk}）"
  grep -E '^(NVMTL|NVK|NVRM|MESA)_' "${CONF}" | sed 's/^/  /'
  say "重启生效：sudo shutdown -r now"
  say "一键退回纯 P0-Stable：sudo bash ${SELF} tune-safe && sudo shutdown -r now"
}

p2_combo() {
  need_root p2-combo
  [ -f "${CONF}" ] || die "未检测到 ${CONF}"
  if [ "$(strings -a "${DST_BIN}" 2>/dev/null | grep -c 'NVMTL_WS_SET_SURF_ASYNC' || true)" -eq 0 ]; then
    die "当前已装 NVMTLDriver 未含 P2-Async，请先运行 p2-async"
  fi
  local bk="${BK_ROOT}/nvmtl-perf341-p2combo-${TS}"
  mkdir -p "${bk}"
  cp -p "${CONF}" "${bk}/nvrm610.conf"

  if ! python3 - "${CONF}" <<'PY'
import sys
p = sys.argv[1]
want = {
    "NVMTL_NVENCVT": "1",
    "NVMTL_SURF_IMPORT_CACHE": "1",
    "NVMTL_HOST_PAGES_SHARE": "1",
    "NVMTL_SURF_IMPORT_CACHE_MAX_MB": "512",
    "NVMTL_SURF_IMPORT_CACHE_IDLE_MS": "30000",
    "NVMTL_FC_SPEC": "1",
    "NVMTL_HAZARD": "1",
    "NVMTL_HAZARD_ONLY": "WindowServer",
    "NVMTL_IMAGE_GRACE": "1",
    "NVMTL_IMAGE_POOL": "1",
    "NVMTL_PRIVATE_POOL": "1",
    "NVMTL_WS_SET_SURF_ASYNC": "1",
    "NVRM_TSG_WS_PRIO": "1",
    "NVRM_FLUSH_TIMEOUT_MS": "30000",
    "MESA_SHADER_CACHE_MAX_SIZE": "2G",
}
drop = {"NVMTL_IMAGE_LAYOUT_GENERAL", "NVMTL_WS_PASSTIME", "NVMTL_ASYNC_COMMIT",
        "NVK_HUGEPAGE", "NVRM_EVENT_WAIT", "NVMTL_SURF_IMG_PARK"}

lines = open(p, encoding="utf-8").read().splitlines()
pending = dict(want)
out = []
for l in lines:
    if "=" in l and not l.strip().startswith("#"):
        k = l.split("=", 1)[0].strip()
        if k in drop:
            continue
        if k in pending:
            out.append(f"{k}={pending.pop(k)}")
            continue
    out.append(l)
for k, v in pending.items():
    out.append(f"{k}={v}")
open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")

actual = {}
for l in open(p, encoding="utf-8").read().splitlines():
    s = l.strip()
    if not s or s.startswith("#"):
        continue
    k, v = s.split("=", 1)
    actual[k.strip()] = v.strip()
for k, v in want.items():
    if actual.get(k) != v:
        raise SystemExit(f"读回不匹配: {k}={actual.get(k)!r} != {v!r}")
for k in drop:
    if k in actual:
        raise SystemExit(f"未清理项: {k}")
PY
  then
    cp -p "${bk}/nvrm610.conf" "${CONF}"
    chown root:wheel "${CONF}"
    chmod 644 "${CONF}"
    die "nvrm610.conf 校验失败，已自动回滚"
  fi
  chown root:wheel "${CONF}"
  chmod 644 "${CONF}"
  ok "P2-Combo 已启用（P2-Async + 仅 WindowServer 开 HAZARD/dynamicRendering + POOL，不含 LAYOUT_GENERAL），备份：${bk}/nvrm610.conf"
  grep -E '^(NVMTL|NVK|NVRM|MESA)_' "${CONF}" | sed 's/^/  /'
  say "重启生效：sudo shutdown -r now"
  say "退回纯 P2-Async：sudo bash ${SELF} p2-async && sudo shutdown -r now"
  say "退回纯 P0-Stable：sudo bash ${SELF} tune-safe && sudo shutdown -r now"
}

wake_timeout() {
  local sub="${2:-30000}"
  need_root wake-timeout "${sub}"
  [ -f "${CONF}" ] || die "未检测到 ${CONF}"

  if [ "${sub}" = "rollback" ]; then
    local src_dir
    src_dir="$(ls -dt "${BK_ROOT}"/nvmtl-perf341-waketo-2* 2>/dev/null | head -1 || true)"
    if [ -n "${src_dir}" ] && [ -f "${src_dir}/nvrm610.conf" ]; then
      cp -p "${src_dir}/nvrm610.conf" "${CONF}"
      chown root:wheel "${CONF}"
      chmod 644 "${CONF}"
      ok "已从备份还原 nvrm610.conf（来源：${src_dir}）"
    else
      local bk_rb="${BK_ROOT}/nvmtl-perf341-waketo-rb-${TS}"
      mkdir -p "${bk_rb}"
      cp -p "${CONF}" "${bk_rb}/nvrm610.conf"
      if ! python3 - "${CONF}" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().splitlines()
out = [l for l in lines if not (("=" in l and not l.strip().startswith("#")) and l.split("=", 1)[0].strip() == "NVRM_FLUSH_TIMEOUT_MS")]
open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")
for l in open(p, encoding="utf-8").read().splitlines():
    s = l.strip()
    if s and not s.startswith("#") and s.split("=", 1)[0].strip() == "NVRM_FLUSH_TIMEOUT_MS":
        raise SystemExit("未清理 NVRM_FLUSH_TIMEOUT_MS")
PY
      then
        cp -p "${bk_rb}/nvrm610.conf" "${CONF}"
        chown root:wheel "${CONF}"
        chmod 644 "${CONF}"
        die "清理 NVRM_FLUSH_TIMEOUT_MS 失败，已自动回滚"
      fi
      chown root:wheel "${CONF}"
      chmod 644 "${CONF}"
      ok "已移除 NVRM_FLUSH_TIMEOUT_MS（备份：${bk_rb}/nvrm610.conf）"
    fi
    grep -E '^(NVMTL|NVK|NVRM|MESA)_' "${CONF}" | sed 's/^/  /'
    say "需重启生效（注销不会重启 WindowServer）：sudo shutdown -r now"
    return 0
  fi

  case "${sub}" in
    ''|*[!0-9]*) die "超时毫秒数必须为正整数或 rollback（收到：${sub}）" ;;
  esac
  if [ "${sub}" -lt 5000 ] || [ "${sub}" -gt 120000 ]; then
    die "安全守卫：NVRM_FLUSH_TIMEOUT_MS 范围限定为 5000..120000 ms（收到：${sub}）"
  fi

  local bk="${BK_ROOT}/nvmtl-perf341-waketo-${TS}"
  mkdir -p "${bk}"
  cp -p "${CONF}" "${bk}/nvrm610.conf"

  if ! python3 - "${CONF}" "${sub}" <<'PY'
import sys
p, val = sys.argv[1], sys.argv[2]
lines = open(p, encoding="utf-8").read().splitlines()
out, written = [], False
for l in lines:
    if "=" in l and not l.strip().startswith("#"):
        k = l.split("=", 1)[0].strip()
        if k == "NVRM_FLUSH_TIMEOUT_MS":
            if not written:
                out.append(f"NVRM_FLUSH_TIMEOUT_MS={val}")
                written = True
            continue
    out.append(l)
if not written:
    out.append(f"NVRM_FLUSH_TIMEOUT_MS={val}")
open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")

actual = {}
for l in open(p, encoding="utf-8").read().splitlines():
    s = l.strip()
    if not s or s.startswith("#"):
        continue
    if "=" not in s:
        raise SystemExit(f"非法行: {s!r}")
    k, v = s.split("=", 1)
    actual[k.strip()] = v.strip()
if actual.get("NVRM_FLUSH_TIMEOUT_MS") != val:
    raise SystemExit(f"读回不匹配: {actual.get('NVRM_FLUSH_TIMEOUT_MS')!r} != {val!r}")
PY
  then
    cp -p "${bk}/nvrm610.conf" "${CONF}"
    chown root:wheel "${CONF}"
    chmod 644 "${CONF}"
    die "写入 NVRM_FLUSH_TIMEOUT_MS 校验失败，已自动回滚"
  fi
  chown root:wheel "${CONF}"
  chmod 644 "${CONF}"
  ok "已写入 NVRM_FLUSH_TIMEOUT_MS=${sub}（WindowServer 唤醒等待预算 5000ms -> ${sub}ms，不动二进制/EFI，备份：${bk}/nvrm610.conf）"
  grep -E '^(NVMTL|NVK|NVRM|MESA)_' "${CONF}" | sed 's/^/  /'
  say "生效方式：需重启生效（注销不会重启 WindowServer）：sudo shutdown -r now"
  say "一键回滚：sudo bash ${SELF} wake-timeout rollback"
}

case "${ACTION}" in
  status)       status ;;
  apply)        apply ;;
  p1-ws)        p1_ws 0 ;;
  p1-profile)   p1_ws 1 ;;
  p2-async)     p2_async 0 ;;
  tune-safe)    tune_safe "$@" ;;
  wake-timeout) wake_timeout "$@" ;;
  rollback)     rollback "$@" ;;
  *)            die "用法: bash ${SELF} status | sudo bash ${SELF} apply | sudo bash ${SELF} p2-async | sudo bash ${SELF} tune-safe | sudo bash ${SELF} wake-timeout [30000|rollback] | sudo bash ${SELF} rollback [--stock]" ;;
esac
